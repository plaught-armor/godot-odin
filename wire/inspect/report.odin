package inspect

// Reads a recording and sums up what took its bandwidth.

import "core:encoding/endian"
import "core:mem"
import "core:slice"
import "../codec"
import "../endpoint"

Read_Fault :: enum u8 {
	None,
	Not_A_Recording,
	Bad_Header,
	Bad_Record, // one that no Recorder writes; the report holds what came before it
	No_Memory,
}

BIG_MAX :: 32 // the largest messages kept, each way

Filter :: struct {
	from, to: f64, // seconds into the recording; to 0 for its end
	conn:     int, // a connection's index, or -1 for all
}

Channel_Sum :: struct {
	messages, bytes, largest: int,
}

Message_Sum :: struct {
	count, bits: int,
}

Big :: struct {
	bytes:   int,
	at_us:   i64,
	conn:    u32,
	channel: int,
}

// One direction's messages. A reliable one counts once here, however often it was resent.
Way :: struct {
	bytes:    int,
	channels: [endpoint.MAX_CHANNELS]Channel_Sum,
	snaps:    codec.Sizes,
	inputs:   codec.Sizes,
	messages: []Message_Sum, // by id; one more, the last, for those that did not decode
	unread:   int, // snapshots and inputs that are none of this codec
	big:      [BIG_MAX]Big, // largest first
	nbig:     int,
}

Sample :: struct {
	at_us: i64,
	total: Total,
}

// One connection, from its Link records.
Conn_Sum :: struct {
	conn:                    u32,
	first_us, last_us:       i64,
	first, last:             endpoint.Link,
	rtt_min, rtt_max, rtt_n: i64,
	rtt_sum:                 f64,
	worst_in, worst_out:     f32, // the most lost in one interval of LINKS_NS
}

Report :: struct {
	head:          Header,
	filter:        Filter,
	first_us:      i64, // the part summed up, from the file's start
	last_us:       i64,
	received:      Way,
	sent:          Way,
	samples:       [dynamic]Sample,
	conns:         [dynamic]Conn_Sum,
	index:         map[u32]int, // conn -> its place in conns
	stop:          Maybe(Stop_Reason), // nil: the file was cut
	fault:         Read_Fault, // .Bad_Record, or .None
}

// Sums up a whole file. The report points into file, and allocates from allocator, best an arena
// that ends with it: there is no report_destroy.
report_make :: proc(file: []u8, filter: Filter, allocator: mem.Allocator) -> (rep: ^Report, fault: Read_Fault) {
	head, at := header_get(file, allocator) or_return
	err: mem.Allocator_Error
	rep, err = new(Report, allocator)
	if err != nil { return nil, .No_Memory }
	rep.head, rep.filter = head, filter
	rep.samples, rep.conns, rep.index = make([dynamic]Sample, allocator), make([dynamic]Conn_Sum, allocator), make(map[u32]int, allocator)
	for w in ([2]^Way{&rep.received, &rep.sent}) {
		w.messages, err = make([]Message_Sum, len(head.codec.msgs.names) + 1, allocator)
		if err != nil { return nil, .No_Memory }
	}
	sizes: ^codec.Sizes // of one packet: too large for the stack of a small thread
	sizes, err = new(codec.Sizes, allocator)
	if err != nil { return nil, .No_Memory }
	from_us := i64(filter.from * 1e6)
	to_us := i64(filter.to * 1e6) if filter.to > 0 else max(i64)
	now: i64
	rep.first_us = -1
	for len(file) - at >= HEAD_BYTES {
		b := file[at:]
		n := int(endian.unchecked_get_u32le(b[8:]))
		if len(b) - HEAD_BYTES < n { break }
		at += HEAD_BYTES + n
		now += i64(endian.unchecked_get_u32le(b))
		if b[12] != u8(Record_Type.Stop) {
			if now < from_us { continue }
			if now > to_us { break }
			if rep.first_us < 0 { rep.first_us = now }
			rep.last_us = now
		}
		if !record_add(rep, now, b[:HEAD_BYTES], b[HEAD_BYTES:][:n], sizes) { rep.fault = .Bad_Record; break }
	}
	rep.first_us = max(rep.first_us, 0)
	return rep, .None
}

@(private)
record_add :: proc(rep: ^Report, now: i64, head, body: []u8, sizes: ^codec.Sizes) -> bool {
	conn := endian.unchecked_get_u32le(head[4:])
	channel := int(head[14])
	if head[12] > u8(max(Record_Type)) || head[13] > 1 || channel >= endpoint.MAX_CHANNELS { return false }
	other := rep.filter.conn >= 0 && int(conn & 0xFFFF) != rep.filter.conn
	switch Record_Type(head[12]) {
	case .Message:
		if other { return true }
		return message_add(rep, &rep.sent if head[13] == 1 else &rep.received, now, conn, channel, body, sizes)
	case .Totals:
		s := Sample{at_us = now}
		if len(body) != size_of(s.total) { return false }
		mem.copy(&s.total, raw_data(body), size_of(s.total))
		counts_ok(transmute([size_of(s.total) / 8]i64)s.total) or_return
		append(&rep.samples, s)
	case .Link:
		l: endpoint.Link
		if len(body) != size_of(l) { return false }
		mem.copy(&l, raw_data(body), size_of(l))
		counts_ok(transmute([size_of(l) / 8]i64)l) or_return
		if !other { link_add(rep, now, conn, l) }
	case .Stop:
		if len(body) != 1 || body[0] > u8(max(Stop_Reason)) { return false }
		rep.stop = Stop_Reason(body[0])
	}
	return true
}

// Counts that a real endpoint can reach, so that no sum or difference of them overflows.
@(private)
counts_ok :: proc "contextless" (v: [$N]i64) -> bool {
	for x in v { if x < 0 || x > 1 << 56 { return false } }
	return true
}

@(private)
message_add :: proc(rep: ^Report, w: ^Way, now: i64, conn: u32, channel: int, body: []u8, sizes: ^codec.Sizes) -> bool {
	content := rep.head.channels[channel].content if channel < len(rep.head.channels) else .Size
	bytes := len(body)
	switch content {
	case .Snapshot:
		if codec.size_snapshot(sizes, &rep.head.codec, rep.head.max_n, body) { codec.sizes_add(&w.snaps, sizes) } else { w.unread += 1 }
	case .Input:
		if codec.size_input(sizes, &rep.head.codec, body) { codec.sizes_add(&w.inputs, sizes) } else { w.unread += 1 }
	case .Size, .Messages:
		if len(body) < 4 || (len(body) - 4) % 6 != 0 { return false }
		bytes = int(endian.unchecked_get_u32le(body))
		for at := 4; at < len(body); at += 6 {
			id := int(endian.unchecked_get_u16le(body[at:]))
			m := &w.messages[min(id, len(w.messages) - 1)]
			m.count += 1
			m.bits += int(endian.unchecked_get_u32le(body[at + 2:]))
		}
	}
	c := &w.channels[channel]
	c.messages += 1
	c.bytes += bytes
	c.largest = max(c.largest, bytes)
	w.bytes += bytes
	big_add(w, {bytes, now, conn, channel})
	return true
}

// Keeps the BIG_MAX largest, the first of equal ones ahead.
@(private)
big_add :: proc "contextless" (w: ^Way, b: Big) {
	if w.nbig == BIG_MAX && b.bytes <= w.big[BIG_MAX - 1].bytes { return }
	w.nbig = min(w.nbig + 1, BIG_MAX)
	i := w.nbig - 1
	for ; i > 0 && w.big[i - 1].bytes < b.bytes; i -= 1 { w.big[i] = w.big[i - 1] }
	w.big[i] = b
}

@(private)
link_add :: proc(rep: ^Report, now: i64, conn: u32, l: endpoint.Link) {
	i, have := rep.index[conn]
	if !have {
		i = len(rep.conns)
		append(&rep.conns, Conn_Sum{conn = conn, first_us = now, first = l, last = l, rtt_min = max(i64)})
		rep.index[conn] = i
	}
	c := &rep.conns[i]
	into, out := endpoint.link_loss(c.last, l)
	c.worst_in, c.worst_out = max(c.worst_in, into), max(c.worst_out, out)
	c.last, c.last_us = l, now
	c.rtt_min, c.rtt_max = min(c.rtt_min, l.rtt_ns), max(c.rtt_max, l.rtt_ns)
	c.rtt_sum += f64(l.rtt_ns)
	c.rtt_n += 1
}

// What the network carried over the part summed up; false for a part without two Totals in it.
report_total :: proc "contextless" (rep: ^Report) -> (t: Total, seconds: f64, ok: bool) {
	if len(rep.samples) < 2 { return }
	a, b := rep.samples[0], rep.samples[len(rep.samples) - 1]
	return total_sub(b.total, a.total), f64(b.at_us - a.at_us) / 1e6, b.at_us > a.at_us
}

@(private)
total_sub :: proc "contextless" (b, a: Total) -> Total {
	return {
		b.rx_packets - a.rx_packets, b.rx_bytes - a.rx_bytes, b.tx_packets - a.tx_packets, b.tx_bytes - a.tx_bytes,
		b.tx_full - a.tx_full, b.resent_frags - a.resent_frags, b.resent_bytes - a.resent_bytes,
	}
}

// ---- Largest first ----

@(private)
Rank :: struct {
	weight, index: int,
}

@(private)
rank :: proc(r: []Rank) {
	slice.sort_by(r, proc(a, b: Rank) -> bool { return a.weight > b.weight || (a.weight == b.weight && a.index < b.index) })
}
