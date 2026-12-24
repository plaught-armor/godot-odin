package inspect

// A Report as text, for a terminal.

import "core:fmt"
import "core:strings"
import "core:time"
import "../codec"
import "../endpoint"

Print :: struct {
	top:     int, // lines of the lists of largest messages and of connections
	seconds: bool, // a line for every second too
}

report_print :: proc(b: ^strings.Builder, rep: ^Report, opt: Print) {
	secs := f64(rep.last_us - rep.first_us) / 1e6
	print_head(b, rep, secs)
	print_network(b, rep)
	print_way(b, rep, &rep.sent, "SENT", secs)
	print_way(b, rep, &rep.received, "RECEIVED", secs)
	print_conns(b, rep, opt.top)
	print_big(b, rep, opt.top)
	if opt.seconds { print_seconds(b, rep) }
}

@(private)
print_head :: proc(b: ^strings.Builder, rep: ^Report, secs: f64) {
	h := &rep.head
	at := time.unix(0, h.start_ns)
	y, mo, d := time.date(at)
	hh, mm, ss := time.clock(at)
	fmt.sbprintf(b, "Recorded by a %s from %d-%02d-%02d %02d:%02d:%02d UTC", "server" if h.server else "client", y, int(mo), d, hh, mm, ss)
	if h.tick_rate > 0 { fmt.sbprintf(b, ", %d ticks a second", h.tick_rate) }
	fmt.sbprintf(b, ".\n%.1f s, from %.1f to %.1f", secs, f64(rep.first_us) / 1e6, f64(rep.last_us) / 1e6)
	if rep.filter.conn >= 0 { fmt.sbprintf(b, ", connection %d alone", rep.filter.conn) }
	strings.write_string(b, ".\n")
	if rep.fault == .Bad_Record { strings.write_string(b, "The file is damaged; this is what comes before the damage.\n") }
	if stop, ok := rep.stop.?; ok {
		switch stop {
		case .Closed:
		case .Full: strings.write_string(b, "The recording stopped at its size limit.\n")
		case .Error: strings.write_string(b, "The recording stopped when the file took no more.\n")
		}
	}
}

@(private)
per :: proc "contextless" (a, b: f64) -> f64 { return a / b if b > 0 else 0 }

@(private)
print_network :: proc(b: ^strings.Builder, rep: ^Report) {
	t, secs, ok := report_total(rep)
	if !ok { return }
	fmt.sbprintf(b, "\n%-30s %10s %10s %10s\n", "NETWORK, all connections", "kB/s", "packets/s", "bytes each")
	line :: proc(b: ^strings.Builder, name: string, bytes, n: int, secs: f64) {
		fmt.sbprintf(b, "%-30s %10.2f %10.1f %10.1f\n", name, per(f64(bytes), secs * 1000), per(f64(n), secs), per(f64(bytes), f64(n)))
	}
	line(b, "sent", t.tx_bytes, t.tx_packets, secs)
	if t.resent_frags > 0 { line(b, "  sent again, unacked in time", t.resent_bytes, t.resent_frags, secs) }
	line(b, "received", t.rx_bytes, t.rx_packets, secs)
	if t.tx_full > 0 { fmt.sbprintf(b, "%d packets found the send queue full.\n", t.tx_full) }
}

@(private)
print_way :: proc(b: ^strings.Builder, rep: ^Report, w: ^Way, name: string, secs: f64) {
	if w.bytes == 0 { return }
	buf: [64]u8
	fmt.sbprintf(b, "\n%-30s %10s %7s %10s %10s %10s\n", fmt.bprintf(buf[:], "%s, by channel", name), "kB/s", "share", "messages/s", "bytes each", "largest")
	order: [len(w.channels)]Rank
	for c, i in w.channels { order[i] = {c.bytes, i} }
	rank(order[:])
	for o in order {
		c := w.channels[o.index]
		if c.messages == 0 { continue }
		fmt.sbprintf(b, "%-30s %10.2f %6.1f%% %10.1f %10.1f %10d\n", channel_name(rep, o.index, buf[:]),
			per(f64(c.bytes), secs * 1000), per(f64(c.bytes) * 100, f64(w.bytes)), per(f64(c.messages), secs), per(f64(c.bytes), f64(c.messages)), c.largest)
	}
	if w.unread > 0 { fmt.sbprintf(b, "%d packets could not be read with this codec.\n", w.unread) }
	print_kinds(b, rep, w, name, secs)
	print_messages(b, rep, w, name, secs)
}

@(private)
channel_name :: proc(rep: ^Report, i: int, buf: []u8) -> string {
	if i < len(rep.head.channels) && rep.head.channels[i].name != "" { return rep.head.channels[i].name }
	return fmt.bprintf(buf, "channel %d", i)
}

// One part of the snapshots, inputs or messages.
@(private)
print_part :: proc(b: ^strings.Builder, w: ^Way, name: string, bits, count: int, secs: f64) {
	fmt.sbprintf(b, "%-30s %10.2f %6.1f%% %10d %10.1f\n", name, per(f64(bits), secs * 8000), per(f64(bits) * 12.5, f64(w.bytes)), count, per(f64(bits), f64(count)))
}

@(private)
print_kinds :: proc(b: ^strings.Builder, rep: ^Report, w: ^Way, name: string, secs: f64) {
	cd := &rep.head.codec
	buf: [96]u8
	if w.snaps.packets + w.inputs.packets == 0 { return }
	fmt.sbprintf(b, "\n%-30s %10s %7s %10s %10s\n", fmt.bprintf(buf[:], "%s, by field", name), "kB/s", "share", "times", "bits each")
	order: [codec.KINDS_MAX]Rank
	n := len(cd.kinds)
	for i in 0 ..< n { order[i] = {codec.kind_bits(&w.snaps.kinds[i]), i} }
	rank(order[:n])
	for o in order[:n] { if o.weight > 0 { print_kind(b, w, &cd.kinds[o.index], &w.snaps.kinds[o.index], secs) } }
	if w.snaps.packets > 0 { print_part(b, w, "(snapshot headers)", w.snaps.head_bits, w.snaps.packets, secs) }
	if w.inputs.packets > 0 {
		if w.inputs.input.packets > 0 { print_kind(b, w, &cd.input, &w.inputs.input, secs) }
		print_part(b, w, "(input headers and acks)", w.inputs.head_bits, w.inputs.packets, secs)
	}
}

@(private)
print_kind :: proc(b: ^strings.Builder, w: ^Way, k: ^codec.Kind, z: ^codec.Kind_Size, secs: f64) {
	rows := z.spawned + z.changed
	print_part(b, w, k.name, codec.kind_bits(z), rows, secs)
	order: [64]Rank
	for f, i in z.fields[:k.fields] { order[i] = {codec.field_bits(f), i} }
	rank(order[:k.fields])
	buf: [96]u8
	for o in order[:k.fields] {
		f := z.fields[o.index]
		if o.weight > 0 { print_part(b, w, fmt.bprintf(buf[:], "  %s", field_name(k, o.index)), o.weight, f.spawns + f.changes, secs) }
	}
	if z.id_bits > 0 { print_part(b, w, "  (which ones)", z.id_bits, rows + z.despawned, secs) }
	print_part(b, w, "  (which fields)", z.mask_bits, rows, secs)
}

// Without the struct's name, which the line of the kind has already. The input's fields keep it: they
// are of several structs.
@(private)
field_name :: proc(k: ^codec.Kind, f: int) -> string {
	n := k.field_names[f]
	return n[len(k.name) + 1:] if len(n) > len(k.name) + 1 && strings.has_prefix(n, k.name) && n[len(k.name)] == '.' else n
}

@(private)
print_messages :: proc(b: ^strings.Builder, rep: ^Report, w: ^Way, name: string, secs: f64) {
	names := rep.head.codec.msgs.names
	any := false
	for m in w.messages { any ||= m.count > 0 }
	if !any { return }
	buf: [64]u8
	fmt.sbprintf(b, "\n%-30s %10s %7s %10s %10s\n", fmt.bprintf(buf[:], "%s, by message", name), "kB/s", "share", "times", "bits each")
	order := make([]Rank, len(w.messages))
	defer delete(order)
	for m, i in w.messages { order[i] = {m.bits, i} }
	rank(order)
	for o in order {
		m := w.messages[o.index]
		if m.count == 0 { continue }
		s := "(could not be read)"
		if o.index < len(names) { s = names[o.index] if names[o.index] != "" else "(no such message)" }
		print_part(b, w, s, m.bits, m.count, secs)
	}
}

// As it was in the endpoint: the slot, and how often it was used before.
@(private)
conn_name :: proc(conn: u32, buf: []u8) -> string {
	return fmt.bprintf(buf, "%d.%d", conn & 0xFFFF, conn >> 16)
}

@(private)
print_conns :: proc(b: ^strings.Builder, rep: ^Report, top: int) {
	if len(rep.conns) == 0 { return }
	fmt.sbprintf(b, "\n%-14s %8s %23s %17s %13s %17s\n", "CONNECTIONS", "seconds", "round trip, ms", "kB/s", "lost", "worst second")
	fmt.sbprintf(b, "%-14s %8s %7s %7s %7s %8s %8s %6s %6s %8s %8s\n", "", "", "least", "mean", "most", "out", "in", "out", "in", "out", "in")
	order := make([]Rank, len(rep.conns))
	defer delete(order)
	for c, i in rep.conns { order[i] = {c.last.tx_bytes - c.first.tx_bytes + c.last.rx_bytes - c.first.rx_bytes, i} }
	rank(order)
	buf: [32]u8
	for o in order[:min(len(order), max(top, 0))] {
		c := &rep.conns[o.index]
		secs := f64(c.last_us - c.first_us) / 1e6
		into, out := endpoint.link_loss(c.first, c.last)
		fmt.sbprintf(b, "%-14s %8.1f %7.1f %7.1f %7.1f %8.2f %8.2f %5.1f%% %5.1f%% %7.1f%% %7.1f%%\n", conn_name(c.conn, buf[:]), secs,
			f64(c.rtt_min) / 1e6, per(c.rtt_sum / 1e6, f64(c.rtt_n)), f64(c.rtt_max) / 1e6,
			per(f64(c.last.tx_bytes - c.first.tx_bytes), secs * 1000), per(f64(c.last.rx_bytes - c.first.rx_bytes), secs * 1000),
			out * 100, into * 100, c.worst_out * 100, c.worst_in * 100)
	}
	if len(order) > top { fmt.sbprintf(b, "and %d more\n", len(order) - max(top, 0)) }
}

@(private)
print_big :: proc(b: ^strings.Builder, rep: ^Report, top: int) {
	for w, i in ([2]^Way{&rep.sent, &rep.received}) {
		n := min(w.nbig, top)
		if n <= 0 { continue }
		fmt.sbprintf(b, "\n%-30s %10s %10s %14s\n", "LARGEST SENT" if i == 0 else "LARGEST RECEIVED", "bytes", "at second", "connection")
		buf, cbuf: [32]u8
		for x in w.big[:n] {
			fmt.sbprintf(b, "%-30s %10d %10.2f %14s\n", channel_name(rep, x.channel, buf[:]), x.bytes, f64(x.at_us) / 1e6, conn_name(x.conn, cbuf[:]))
		}
	}
}

@(private)
print_seconds :: proc(b: ^strings.Builder, rep: ^Report) {
	if len(rep.samples) < 2 { return }
	fmt.sbprintf(b, "\n%-10s %12s %12s %14s %14s\n", "SECOND", "kB/s sent", "kB/s received", "packets/s sent", "received")
	a := rep.samples[0]
	for s, i in rep.samples[1:] {
		if s.at_us - a.at_us < 1_000_000 && i != len(rep.samples) - 2 { continue }
		secs := f64(s.at_us - a.at_us) / 1e6
		t := total_sub(s.total, a.total)
		fmt.sbprintf(b, "%-10.1f %12.2f %12.2f %14.1f %14.1f\n", f64(a.at_us) / 1e6,
			per(f64(t.tx_bytes), secs * 1000), per(f64(t.rx_bytes), secs * 1000), per(f64(t.tx_packets), secs), per(f64(t.rx_packets), secs))
		a = s
	}
}
