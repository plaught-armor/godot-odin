package godot

// Snapshot sync of SoA columns, server to clients, over raw ENet: the server captures its columns
// once a tick into a ring, encodes for each client a delta against the newest tick that client
// acked, and each client checks a whole packet before it changes anything, applies it, and acks.
//
// v1 is bit-exact: an element is sent when any of its bytes differ from the baseline's, and the
// client ends up with the server's bytes. Quantization waits for v2.
//
// Constants: a ring of NET_RING (32) ticks on both sides, and packets of at most NET_MAX_PACKET
// (64 KiB). net_server_capture refuses a tick whose full snapshot would not fit.
//
// Ticks: the first captured tick is 1; 0 means none. A u32 tick wraps after 2^32 ticks, about 2.2
// years at 60 Hz: net_server_capture refuses to go past the last one instead of wrapping, and
// every comparison is a plain u32 comparison, so a wrapped tick never compares as newer.
//
// Server to client, little-endian:
//   header, 24 bytes:  u16 magic "NS", u8 version (1), u8 flags (bit 0 full), u32 tick,
//                      u32 baseline tick (0 in a full snapshot), u32 schema hash, u32 entity
//                      count n, u16 column count, u16 zero
//   per column:        u16 column index, in increasing order; a delta then holds a changed mask
//                      of ceil(n / 8) bytes (bit i of byte i / 8 for element i, the bits past n
//                      zero) and the changed elements in order; a full snapshot holds all n
// A delta leaves out a column with no change. When n is past the baseline's count, every column
// is present and each element past the baseline's count is marked changed; when n is below it, the
// client drops the trailing elements.
//
// Client to server, 12 bytes: u16 magic "NA", u8 version (1), u8 zero, u32 the newest tick the
// client applied (0 for none), u32 schema hash.
//
// The server's baseline for a client is the tick of the ack it received last, not the newest one,
// when that tick is still in the ring: a bogus ack (a tick the client never got) then heals as
// soon as one of the client's real acks arrives, since the client drops what it cannot decode and
// keeps acking its own newest tick. An ack of a tick the ring does not hold is refused and counted.
// With no baseline the server sends a full snapshot, and deltas against that full snapshot until
// an ack arrives; once it leaves the ring unacked, another full snapshot.
//
// Transport: full snapshots go reliable, on channel NET_CHANNEL_FULL, so ENet fragments and
// retransmits them and a late joiner gets one at any loss rate; deltas go unreliable with
// FLAG_UNRELIABLE_FRAGMENT on channel NET_CHANNEL_DELTA, so a lost fragment loses that one delta and
// the next is still against an acked baseline. Acks go unreliable on NET_CHANNEL_DELTA. A host
// opens NET_CHANNELS channels. v1 uses an ENetConnection of its own: it does not share one with the
// MultiplayerAPI (ENetMultiplayerPeer) or its RPCs.
//
// A packet from the network that fails a check changes nothing and is counted in Net_Counts, with
// no engine error: malformed input is the network's, not a bug here. net_report formats the counts.

import "base:intrinsics"
import "base:runtime"
import "core:fmt"
import "core:hash"
import "core:mem"

NET_RING :: 32
NET_MAX_PACKET :: 64 * 1024
NET_VERSION :: u8(1)
NET_HEADER_BYTES :: 24
NET_ACK_BYTES :: 12
NET_CHANNEL_DELTA :: 0
NET_CHANNEL_FULL :: 1
NET_CHANNELS :: 2
// The most columns a schema holds: an index is a u16.
NET_MAX_COLUMNS :: 1024

@(private) NET_SNAP_MAGIC :: u16(0x534e) // "NS"
@(private) NET_ACK_MAGIC :: u16(0x414e) // "NA"
@(private) NET_FLAG_FULL :: u8(1)
// ENetPacketPeer's packet flags (modules/enet/enet_packet_peer.h), which the bindings do not
// generate.
@(private) ENET_FLAG_RELIABLE :: i64(1)
@(private) ENET_FLAG_UNRELIABLE_FRAGMENT :: i64(8)

// One synced column: a [dynamic] of plain data, the same on server and client. The server reads
// it at each capture; the client resizes it to the entity count and writes it at each apply.
Net_Column :: struct {
	name:   string,
	layout: string,
	size:   int,
	align:  int,
	target: ^runtime.Raw_Dynamic_Array,
}

net_column :: proc(name: string, target: ^[dynamic]$T, pod: Pod(T)) -> Net_Column {
	return {name = name, layout = pod.layout, size = size_of(T), align = align_of(T), target = (^runtime.Raw_Dynamic_Array)(target)}
}

// The columns both sides sync, in this order, with each one's element checks and its offset in a
// row of all of them. Make it with net_schema; free it with net_schema_destroy.
Net_Schema :: struct {
	cols:   []Net_Column,
	checks: [][]Pod_Check,
	offs:   []int,
	row:    int,
	hash:   u32,
}

Net_Counts :: struct {
	captured:    int, // server ticks captured
	fulls:       int, // full snapshots encoded
	deltas:      int, // deltas encoded
	bytes_out:   int, // snapshot or ack bytes encoded
	acks:        int, // acks taken
	bad_acks:    int, // acks refused: malformed, wrong schema, or a tick the ring lacks
	applied:     int, // packets applied
	stale:       int, // packets refused for a tick not past the newest applied
	no_baseline: int, // deltas refused for a baseline the client's ring lacks
	malformed:   int, // packets refused by a check: header, lengths, masks, element values
	bytes_in:    int, // bytes of packets offered to apply or ack
}

// One tick of every column, column-major: column c's n elements start at n * offs[c].
@(private)
Net_Snap :: struct {
	tick: u32,
	n:    int,
	data: [dynamic]u8,
}

Net_Server :: struct {
	schema: ^Net_Schema,
	tick:   u32,
	ring:   [NET_RING]Net_Snap,
	counts: Net_Counts,
}

// The server's state for one client.
Net_Peer :: struct {
	baseline:  u32, // tick of the last ack taken, 0 for none
	full_tick: u32, // tick of the last full snapshot sent
}

Net_Client :: struct {
	schema: ^Net_Schema,
	newest: u32,
	ring:   [NET_RING]Net_Snap,
	build:  Net_Snap,
	counts: Net_Counts,
}

// The schema of `cols`, checked: names unique and non-empty, layouts that parse with the element
// sizes they claim. Logs an engine error and returns false on a bad one.
net_schema :: proc(cols: []Net_Column, loc := #caller_location) -> (s: Net_Schema, ok: bool) {
	if len(cols) == 0 || len(cols) > NET_MAX_COLUMNS {
		error("odin: net_schema: %d columns, not 1 to %d", len(cols), NET_MAX_COLUMNS, loc = loc)
		return {}, false
	}
	s.cols = make([]Net_Column, len(cols))
	s.checks = make([][]Pod_Check, len(cols))
	s.offs = make([]int, len(cols))
	h := hash.fnv32a(transmute([]u8)string("netsync 1"))
	for c, i in cols {
		checks := make([dynamic]Pod_Check)
		size, parsed := pod_checks(c.layout, &checks)
		s.checks[i] = checks[:]
		if c.name == "" || !parsed || size != c.size || c.target == nil || net_find(cols[:i], c.name) >= 0 {
			error("odin: net_schema: column %d %q: empty or repeated name, no target, or layout %q not of size %d", i, c.name, c.layout, c.size, loc = loc)
			net_schema_destroy(&s)
			return {}, false
		}
		s.cols[i] = c
		s.offs[i] = s.row
		s.row += c.size
		size32 := u32(c.size)
		h = hash.fnv32a(transmute([]u8)c.name, h)
		h = hash.fnv32a([]u8{0}, h)
		h = hash.fnv32a(transmute([]u8)c.layout, h)
		h = hash.fnv32a(mem.ptr_to_bytes(&size32), h)
	}
	s.hash = h
	return s, true
}

net_schema_destroy :: proc(s: ^Net_Schema) {
	for ch in s.checks { delete(ch) }
	delete(s.checks)
	delete(s.cols)
	delete(s.offs)
	s^ = {}
}

@(private)
net_find :: proc(cols: []Net_Column, name: string) -> int {
	for c, i in cols { if c.name == name { return i } }
	return -1
}

net_server_destroy :: proc(s: ^Net_Server) {
	for &r in s.ring { delete(r.data) }
	s^ = {}
}

net_client_destroy :: proc(c: ^Net_Client) {
	for &r in c.ring { delete(r.data) }
	delete(c.build.data)
	c^ = {}
}

// The ring's snapshot of tick `t`, nil when the ring does not hold it.
@(private)
net_ring_find :: #force_inline proc "contextless" (ring: ^[NET_RING]Net_Snap, t: u32) -> ^Net_Snap {
	if t == 0 { return nil }
	r := &ring[t % NET_RING]
	return r if r.tick == t else nil
}

@(private)
net_full_bytes :: #force_inline proc "contextless" (s: ^Net_Schema, n: int) -> int {
	return NET_HEADER_BYTES + 2 * len(s.cols) + n * s.row
}

// The column bytes of `snap`.
@(private)
net_col :: #force_inline proc "contextless" (s: ^Net_Schema, snap: ^Net_Snap, c: int) -> []u8 {
	return snap.data[snap.n * s.offs[c]:][:snap.n * s.cols[c].size]
}

// Captures the columns as the next tick. Refuses, with an engine error, columns of different
// lengths, a full snapshot past NET_MAX_PACKET, or a tick past the last u32.
net_server_capture :: proc(s: ^Net_Server, loc := #caller_location) -> bool {
	sc := s.schema
	n := sc.cols[0].target.len
	for c in sc.cols {
		if c.target.len != n {
			error("odin: net_server_capture: column %q holds %d elements, %q %d", c.name, c.target.len, sc.cols[0].name, n, loc = loc)
			return false
		}
	}
	if net_full_bytes(sc, n) > NET_MAX_PACKET {
		error("odin: net_server_capture: %d entities of %d bytes do not fit a %d-byte packet", n, sc.row, NET_MAX_PACKET, loc = loc)
		return false
	}
	if s.tick == max(u32) {
		error("odin: net_server_capture: the tick would wrap past %d", max(u32), loc = loc)
		return false
	}
	s.tick += 1
	snap := &s.ring[s.tick % NET_RING]
	snap.tick = s.tick
	snap.n = n
	resize(&snap.data, n * sc.row)
	for c, i in sc.cols {
		mem.copy_non_overlapping(raw_data(net_col(sc, snap, i)), c.target.data, n * c.size)
	}
	s.counts.captured += 1
	return true
}

// Encodes the newest tick for `p` into `out`, which it replaces: a delta against `p`'s baseline,
// or a full snapshot when there is none or the delta would be larger. Returns whether it is full,
// which picks its channel (see net_send).
net_server_encode :: proc(s: ^Net_Server, p: ^Net_Peer, out: ^[dynamic]u8) -> (full: bool) {
	assert(s.tick != 0, "net_server_encode before the first capture")
	cur := &s.ring[s.tick % NET_RING]
	base := net_ring_find(&s.ring, p.baseline)
	if base == nil { base = net_ring_find(&s.ring, p.full_tick) }
	if base != nil && base.tick != cur.tick {
		net_encode_delta(s.schema, cur, base, out)
		if len(out) <= net_full_bytes(s.schema, cur.n) {
			s.counts.deltas += 1
			s.counts.bytes_out += len(out)
			return false
		}
	}
	net_encode_full(s.schema, cur, out)
	p.full_tick = cur.tick
	s.counts.fulls += 1
	s.counts.bytes_out += len(out)
	return true
}

@(private)
net_put_header :: proc(s: ^Net_Schema, out: ^[dynamic]u8, flags: u8, tick, baseline: u32, n: int) {
	resize(out, NET_HEADER_BYTES)
	b := out[:]
	put_u16(b, 0, NET_SNAP_MAGIC)
	b[2] = NET_VERSION
	b[3] = flags
	put_u32(b, 4, tick)
	put_u32(b, 8, baseline)
	put_u32(b, 12, s.hash)
	put_u32(b, 16, u32(n))
	put_u16(b, 20, 0)
	put_u16(b, 22, 0)
}

@(private)
net_append_u16 :: proc(out: ^[dynamic]u8, v: u16) {
	at := len(out)
	resize(out, at + 2)
	put_u16(out[:], at, v)
}

@(private)
net_encode_full :: proc(s: ^Net_Schema, cur: ^Net_Snap, out: ^[dynamic]u8) {
	net_put_header(s, out, NET_FLAG_FULL, cur.tick, 0, cur.n)
	for _, i in s.cols {
		net_append_u16(out, u16(i))
		append(out, ..net_col(s, cur, i))
	}
	put_u16(out[:], 20, u16(len(s.cols)))
}

@(private)
net_encode_delta :: proc(s: ^Net_Schema, cur, base: ^Net_Snap, out: ^[dynamic]u8) {
	net_put_header(s, out, 0, cur.tick, base.tick, cur.n)
	n, nb := cur.n, base.n
	mask_bytes := (n + 7) / 8
	shown := 0
	for c, i in s.cols {
		now, was := net_col(s, cur, i), net_col(s, base, i)
		start := len(out)
		net_append_u16(out, u16(i))
		mask_at := len(out)
		resize(out, mask_at + mask_bytes)
		mem.zero_slice(out[mask_at:])
		changed := 0
		for e in 0 ..< n {
			at := e * c.size
			if e < nb && mem.compare(now[at:][:c.size], was[at:][:c.size]) == 0 { continue }
			out[mask_at + e / 8] |= 1 << uint(e % 8)
			append(out, ..now[at:][:c.size])
			changed += 1
		}
		if changed == 0 && n <= nb {
			resize(out, start)
			continue
		}
		shown += 1
	}
	put_u16(out[:], 20, u16(shown))
}

// Takes an ack from the client `p` is for. Refused and counted when malformed, for another
// schema, or for a tick the ring does not hold; 0 is taken as no baseline.
net_server_ack :: proc(s: ^Net_Server, p: ^Net_Peer, pkt: []u8) -> bool {
	s.counts.bytes_in += len(pkt)
	if len(pkt) != NET_ACK_BYTES || get_u16(pkt, 0) != NET_ACK_MAGIC || pkt[2] != NET_VERSION || pkt[3] != 0 || get_u32(pkt, 8) != s.schema.hash {
		s.counts.bad_acks += 1
		return false
	}
	t := get_u32(pkt, 4)
	if t != 0 && (t > s.tick || net_ring_find(&s.ring, t) == nil) {
		s.counts.bad_acks += 1
		return false
	}
	p.baseline = t
	s.counts.acks += 1
	return true
}

// Writes the client's ack of its newest applied tick.
net_client_ack :: proc(c: ^Net_Client, out: ^[NET_ACK_BYTES]u8) {
	put_u16(out[:], 0, NET_ACK_MAGIC)
	out[2] = NET_VERSION
	out[3] = 0
	put_u32(out[:], 4, c.newest)
	put_u32(out[:], 8, c.schema.hash)
	c.counts.bytes_out += NET_ACK_BYTES
}

// Why net_client_apply refused a packet.
Net_Refusal :: enum u8 {
	None,
	Malformed,
	Stale,
	No_Baseline,
}

// Checks all of `pkt`, then applies it: the client's ring takes the new tick, and every column's
// target is resized to its entity count and holds its elements. A refused packet changes nothing.
net_client_apply :: proc(c: ^Net_Client, pkt: []u8) -> Net_Refusal {
	c.counts.bytes_in += len(pkt)
	base: ^Net_Snap
	why := net_check(c, pkt, &base)
	switch why {
	case .None:
	case .Malformed: c.counts.malformed += 1; return why
	case .Stale: c.counts.stale += 1; return why
	case .No_Baseline: c.counts.no_baseline += 1; return why
	}
	net_build(c, pkt, base)
	tick := c.build.tick
	slot := &c.ring[tick % NET_RING]
	slot^, c.build = c.build, slot^
	c.newest = tick
	s := c.schema
	for col, i in s.cols {
		ok := runtime.__dynamic_array_resize(col.target, col.size, col.align, slot.n)
		assert(ok, "net_client_apply: out of memory")
		mem.copy_non_overlapping(col.target.data, raw_data(net_col(s, slot, i)), slot.n * col.size)
	}
	c.counts.applied += 1
	return .None
}

// Checks every byte of `pkt` against the client's state, and finds the baseline a delta needs.
@(private)
net_check :: proc(c: ^Net_Client, pkt: []u8, base: ^^Net_Snap) -> Net_Refusal {
	s := c.schema
	if len(pkt) < NET_HEADER_BYTES || len(pkt) > NET_MAX_PACKET { return .Malformed }
	flags := pkt[3]
	tick, bt, n32, ncols := get_u32(pkt, 4), get_u32(pkt, 8), get_u32(pkt, 16), int(get_u16(pkt, 20))
	if get_u16(pkt, 0) != NET_SNAP_MAGIC || pkt[2] != NET_VERSION || flags &~ NET_FLAG_FULL != 0 || get_u32(pkt, 12) != s.hash || get_u16(pkt, 22) != 0 || tick == 0 || ncols > len(s.cols) {
		return .Malformed
	}
	full := flags == NET_FLAG_FULL
	if full != (bt == 0) || bt >= tick { return .Malformed }
	// A count past what the packet could hold is malformed before it sizes anything.
	if u64(n32) > u64(len(pkt)) * 8 { return .Malformed }
	n := int(n32)
	if full && (ncols != len(s.cols) || len(pkt) != net_full_bytes(s, n)) { return .Malformed }
	if tick <= c.newest { return .Stale }
	nb := 0
	if !full {
		base^ = net_ring_find(&c.ring, bt)
		if base^ == nil { return .No_Baseline }
		nb = base^.n
		if n > nb && ncols != len(s.cols) { return .Malformed }
	}
	at := NET_HEADER_BYTES
	prev := -1
	for _ in 0 ..< ncols {
		if at + 2 > len(pkt) { return .Malformed }
		ci := int(get_u16(pkt, at))
		at += 2
		if ci <= prev || ci >= len(s.cols) { return .Malformed }
		if full && ci != prev + 1 { return .Malformed }
		prev = ci
		size := s.cols[ci].size
		count := n
		if !full {
			mask_bytes := (n + 7) / 8
			if at + mask_bytes > len(pkt) { return .Malformed }
			mask := pkt[at:][:mask_bytes]
			at += mask_bytes
			count = net_mask_count(mask, n, nb) or_else -1
			if count < 0 { return .Malformed }
		}
		if count * size > len(pkt) - at { return .Malformed }
		if !net_elements_sound(s.checks[ci], size, pkt[at:][:count * size]) { return .Malformed }
		at += count * size
	}
	if at != len(pkt) { return .Malformed }
	return .None
}

// The number of bits set in the mask of `n` elements, refused when a bit past `n` is set or an
// element at or past the baseline's count `nb` is not.
@(private)
net_mask_count :: proc "contextless" (mask: []u8, n, nb: int) -> (count: int, ok: bool) {
	for b, i in mask {
		bits := b
		lo := i * 8
		if lo + 8 > n { if bits >> uint(n - lo) != 0 { return 0, false } }
		// The bits for elements lo + k at or past nb, within n, must all be set.
		if lo + 8 > nb {
			from := max(nb - lo, 0)
			to := min(n - lo, 8)
			need := u8(((u16(1) << uint(to)) - 1) &~ ((u16(1) << uint(from)) - 1))
			if bits & need != need { return 0, false }
		}
		count += int(intrinsics.count_ones(bits))
	}
	return count, true
}

@(private)
net_elements_sound :: proc(checks: []Pod_Check, size: int, data: []u8) -> bool {
	if len(checks) == 0 { return true }
	for e := 0; e + size <= len(data); e += size {
		for ch in checks {
			if !pod_check_ok(ch, data[e + ch.offset:][:ch.size]) { return false }
		}
	}
	return true
}

// Builds the checked packet's tick in c.build: a full snapshot's bytes, or the baseline's with the
// changed elements replaced, trailing ones dropped and new ones taken from the packet.
@(private)
net_build :: proc(c: ^Net_Client, pkt: []u8, base: ^Net_Snap) {
	s := c.schema
	b := &c.build
	b.tick = get_u32(pkt, 4)
	b.n = int(get_u32(pkt, 16))
	n := b.n
	resize(&b.data, n * s.row)
	full := pkt[3] == NET_FLAG_FULL
	if !full {
		keep := min(n, base.n)
		for col, i in s.cols {
			mem.copy_non_overlapping(raw_data(net_col(s, b, i)), raw_data(net_col(s, base, i)), keep * col.size)
		}
	}
	at := NET_HEADER_BYTES
	for _ in 0 ..< int(get_u16(pkt, 20)) {
		ci := int(get_u16(pkt, at))
		at += 2
		size := s.cols[ci].size
		dst := net_col(s, b, ci)
		if full {
			copy(dst, pkt[at:][:n * size])
			at += n * size
			continue
		}
		mask := pkt[at:][:(n + 7) / 8]
		at += len(mask)
		for e in 0 ..< n {
			if mask[e / 8] & (1 << uint(e % 8)) == 0 { continue }
			copy(dst[e * size:][:size], pkt[at:][:size])
			at += size
		}
	}
}

// The counts as one line, in the temp allocator.
net_report :: proc(k: Net_Counts) -> string {
	return fmt.tprintf("captured %d, fulls %d, deltas %d, bytes out %d, acks %d, bad acks %d, applied %d, stale %d, no baseline %d, malformed %d, bytes in %d",
		k.captured, k.fulls, k.deltas, k.bytes_out, k.acks, k.bad_acks, k.applied, k.stale, k.no_baseline, k.malformed, k.bytes_in)
}

// Sends `pkt` to `peer`: a full snapshot reliable on NET_CHANNEL_FULL, a delta or an ack
// unreliable, fragments allowed, on NET_CHANNEL_DELTA. The engine takes a PackedByteArray copy.
net_send :: proc(peer: ENetPacketPeer, pkt: []u8, full: bool) -> Error {
	pba := packed_byte_array_new()
	defer packed_byte_array_destroy(&pba)
	packed_byte_array_resize(&pba, i64(len(pkt)))
	copy(packed_write_byte(&pba), pkt)
	if full { return e_net_packet_peer_send(peer, NET_CHANNEL_FULL, pba, ENET_FLAG_RELIABLE) }
	return e_net_packet_peer_send(peer, NET_CHANNEL_DELTA, pba, ENET_FLAG_UNRELIABLE_FRAGMENT)
}
