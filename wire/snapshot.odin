package wire

// Snapshot sync of SoA columns, server to clients: the server captures its columns once a tick
// into a ring, encodes for each client a delta against the newest tick that client acked, and each
// client checks a whole packet before it changes anything, applies it, and acks.
//
// Stage 1 is bit-exact: an element is sent when any of its bytes differ from the baseline's, and
// the client ends up with the server's bytes. The column codec (col_encode, col_check, col_decode)
// is the one place that knows how a column's elements are laid out in a packet; the stage 2 codec
// (quantization, bit packing) replaces those three procs and nothing else.
//
// Memory is fixed at init: SNAP_RING snapshots of max_entities rows on both sides, and one
// MAX_MESSAGE packet buffer on the server. Init refuses a schema whose full snapshot of
// max_entities would not fit MAX_MESSAGE, naming the numbers. The client resizes each column's
// [dynamic] target to the entity count with the target's own allocator, which only allocates when
// the count grows past what the target held.
//
// Ticks: the first captured tick is 1; 0 means none. A u32 tick wraps after 2^32 ticks, about 2.2
// years at 60 Hz: capture refuses to go past the last one instead of wrapping, and every
// comparison is a plain u32 comparison, so a wrapped tick never compares as newer.
//
// Server to client, little-endian:
//   header, 24 bytes:  u16 magic "NS", u8 version (1), u8 flags (bit 0 full), u32 tick,
//                      u32 baseline tick (0 in a full snapshot), u32 schema hash, u32 entity
//                      count n, u16 column count, u16 zero
//   per column:        u16 column index, in increasing order, then the column codec's bytes.
//                      Stage 1: a delta holds a changed mask of ceil(n / 8) bytes (bit i of byte
//                      i / 8 for element i, the bits past n zero) and the changed elements in
//                      order; a full snapshot holds all n elements.
// A delta leaves out a column with no change. When n is past the baseline's count, every column
// is present and each element past the baseline's count is marked changed; when n is below it, the
// client drops the trailing elements.
//
// Client to server, 12 bytes: u16 magic "NA", u8 version (1), u8 zero, u32 the newest tick the
// client applied (0 for none), u32 schema hash.
//
// The server's baseline for a client is the tick of the ack it received last, not the newest one:
// a bogus ack (a tick the client never got) then heals as soon as one of the client's real acks
// arrives, since the client drops what it cannot decode and keeps acking its own newest tick. An
// ack of a tick older than the ring holds sets no baseline (the client is that far behind); an ack
// of a future tick, or of one inside the ring's span that the ring lacks, is refused and counted.
// With no baseline the server sends a full snapshot, and deltas against that full snapshot until
// an ack arrives; once it leaves the ring unacked, another full snapshot.
//
// Over an Endpoint: full snapshots go on a .Reliable channel, so a late joiner gets one at any
// loss rate; deltas and acks on a .Sequenced one, so a lost fragment loses that one delta and the
// next is still against an acked baseline.
//
// A packet from the network that fails a check changes nothing and is counted in Snap_Stats; it
// is never logged. Bad calls from the game (columns of different lengths, too many entities) are.

import "base:intrinsics"
import "base:runtime"
import "core:encoding/endian"
import "core:hash"
import "core:mem"

SNAP_RING :: 32
SNAP_VERSION :: u8(1)
SNAP_HEADER :: 24
SNAP_ACK_BYTES :: 12
SNAP_MAX_COLUMNS :: 1024 // a column index is a u16

@(private) SNAP_MAGIC :: u16(0x534e) // "NS"
@(private) SNAP_ACK_MAGIC :: u16(0x414e) // "NA"
@(private) SNAP_FLAG_FULL :: u8(1)

// A byte range of every element that the client checks before it applies a packet.
Elem_Check :: struct {
	offset, size: int,
	kind:         enum u8 {
		Bool, // byte 0 is 0 or 1, the rest 0
		Zero, // padding: all 0
		Enum, // a little-endian integer of size 1, 2, 4 or 8 that is one of values
	},
	signed:       bool,
	values:       []i64,
}

// One synced column: a [dynamic] of plain data, the same on server and client. The server reads
// it at each capture; the client resizes it to the entity count and writes it at each apply.
// layout names the element's type for the schema hash; checks hold what a received element must
// satisfy, and must outlive the schema.
Column :: struct {
	name:   string,
	layout: string,
	size:   int,
	align:  int,
	checks: []Elem_Check,
	target: ^runtime.Raw_Dynamic_Array,
}

column :: proc(name, layout: string, target: ^[dynamic]$T, checks: []Elem_Check = nil) -> Column {
	return {name = name, layout = layout, size = size_of(T), align = align_of(T), checks = checks, target = (^runtime.Raw_Dynamic_Array)(target)}
}

Schema :: struct {
	cols:      []Column,
	offs:      []int, // column c's offset in a row of all columns
	row:       int,
	hash:      u32,
	allocator: mem.Allocator,
}

Snap_Stats :: struct {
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
Snap :: struct {
	tick: u32,
	n:    int,
	data: []u8, // max_entities rows
}

Snap_Server :: struct {
	schema:    ^Schema,
	max_n:     int,
	tick:      u32,
	ring:      [SNAP_RING]Snap,
	out:       []u8, // MAX_MESSAGE
	block:     []u8,
	log:       Log_Proc,
	allocator: mem.Allocator,
	stats:     Snap_Stats,
}

// The server's state for one client.
Snap_Peer :: struct {
	baseline:  u32, // tick of the last ack taken, 0 for none
	full_tick: u32, // tick of the last full snapshot sent
}

Snap_Client :: struct {
	schema:    ^Schema,
	max_n:     int,
	newest:    u32,
	ring:      [SNAP_RING]Snap,
	build:     Snap,
	block:     []u8,
	log:       Log_Proc,
	allocator: mem.Allocator,
	stats:     Snap_Stats,
}

Snap_Refusal :: enum u8 {
	None,
	Malformed,
	Stale,
	No_Baseline,
}

// The schema of cols, checked: names unique and non-empty, sizes positive, checks inside the
// element. Logs an error and returns false on a bad one.
schema_init :: proc(s: ^Schema, cols: []Column, allocator: mem.Allocator, log: Log_Proc = nil) -> bool {
	s^ = {}
	if len(cols) == 0 || len(cols) > SNAP_MAX_COLUMNS {
		logf(log, .Error, "wire: schema_init: %d columns, not 1 to %d", len(cols), SNAP_MAX_COLUMNS)
		return false
	}
	for c, i in cols {
		bad := c.name == "" || c.size <= 0 || c.target == nil
		for j in 0 ..< i { if cols[j].name == c.name { bad = true } }
		for ch in c.checks {
			if ch.offset < 0 || ch.size < 1 || ch.offset + ch.size > c.size { bad = true }
			if ch.kind == .Enum && ch.size != 1 && ch.size != 2 && ch.size != 4 && ch.size != 8 { bad = true }
		}
		if bad {
			logf(log, .Error, "wire: schema_init: column %d %q: empty or repeated name, no target, size %d, or a check outside the element", i, c.name, c.size)
			return false
		}
	}
	err1, err2: mem.Allocator_Error
	s.cols, err1 = make([]Column, len(cols), allocator)
	s.offs, err2 = make([]int, len(cols), allocator)
	s.allocator = allocator
	if err1 != nil || err2 != nil {
		schema_destroy(s)
		logf(log, .Error, "wire: schema_init: out of memory")
		return false
	}
	copy(s.cols, cols)
	h := hash.fnv32a(transmute([]u8)string("wire snapshot 1"))
	for c, i in cols {
		s.offs[i] = s.row
		s.row += c.size
		size32 := u32(c.size)
		h = hash.fnv32a(transmute([]u8)c.name, h)
		h = hash.fnv32a([]u8{0}, h)
		h = hash.fnv32a(transmute([]u8)c.layout, h)
		h = hash.fnv32a(mem.ptr_to_bytes(&size32), h)
	}
	s.hash = h
	return true
}

schema_destroy :: proc(s: ^Schema) {
	delete(s.cols, s.allocator)
	delete(s.offs, s.allocator)
	s^ = {}
}

// Bytes of a full snapshot of n entities.
snap_full_bytes :: #force_inline proc "contextless" (s: ^Schema, n: int) -> int {
	return SNAP_HEADER + 2 * len(s.cols) + n * s.row
}

@(private)
snap_alloc :: proc(ring: ^[SNAP_RING]Snap, extra: ^Snap, s: ^Schema, max_n: int, out_bytes: int, allocator: mem.Allocator, log: Log_Proc, who: string) -> (block, out: []u8, ok: bool) {
	if max_n < 1 || snap_full_bytes(s, max_n) > MAX_MESSAGE {
		logf(log, .Error, "wire: %s: %d entities of %d bytes make a %d-byte full snapshot, past the %d-byte message limit (at most %d entities)",
			who, max_n, s.row, snap_full_bytes(s, max_n), MAX_MESSAGE, (MAX_MESSAGE - snap_full_bytes(s, 0)) / s.row)
		return nil, nil, false
	}
	per := max_n * s.row
	nsnap := SNAP_RING + (1 if extra != nil else 0)
	err: mem.Allocator_Error
	block, err = make([]u8, nsnap * per + out_bytes, allocator)
	if err != nil {
		logf(log, .Error, "wire: %s: out of memory for %d bytes", who, nsnap * per + out_bytes)
		return nil, nil, false
	}
	for &r, i in ring { r = {data = block[i * per:][:per]} }
	if extra != nil { extra^ = {data = block[SNAP_RING * per:][:per]} }
	out = block[nsnap * per:]
	return block, out, true
}

snap_server_init :: proc(s: ^Snap_Server, schema: ^Schema, max_entities: int, allocator: mem.Allocator, log: Log_Proc = nil) -> bool {
	s^ = {schema = schema, max_n = max_entities, log = log, allocator = allocator}
	ok: bool
	s.block, s.out, ok = snap_alloc(&s.ring, nil, schema, max_entities, MAX_MESSAGE, allocator, log, "snap_server_init")
	return ok
}

snap_server_destroy :: proc(s: ^Snap_Server) {
	delete(s.block, s.allocator)
	s^ = {}
}

snap_client_init :: proc(c: ^Snap_Client, schema: ^Schema, max_entities: int, allocator: mem.Allocator, log: Log_Proc = nil) -> bool {
	c^ = {schema = schema, max_n = max_entities, log = log, allocator = allocator}
	ok: bool
	c.block, _, ok = snap_alloc(&c.ring, &c.build, schema, max_entities, 0, allocator, log, "snap_client_init")
	return ok
}

snap_client_destroy :: proc(c: ^Snap_Client) {
	delete(c.block, c.allocator)
	c^ = {}
}

@(private)
ring_find :: #force_inline proc "contextless" (ring: ^[SNAP_RING]Snap, t: u32) -> ^Snap {
	if t == 0 { return nil }
	r := &ring[t % SNAP_RING]
	return r if r.tick == t else nil
}

// The column bytes of snap.
@(private)
snap_col :: #force_inline proc "contextless" (s: ^Schema, snap: ^Snap, c: int) -> []u8 {
	return snap.data[snap.n * s.offs[c]:][:snap.n * s.cols[c].size]
}

// Captures the columns as the next tick. Refuses, with a logged error, columns of different
// lengths, more than max_entities, or a tick past the last u32.
snap_server_capture :: proc(s: ^Snap_Server) -> bool {
	sc := s.schema
	n := sc.cols[0].target.len
	for c in sc.cols {
		if c.target.len != n {
			logf(s.log, .Error, "wire: snap_server_capture: column %q holds %d elements, %q %d", c.name, c.target.len, sc.cols[0].name, n)
			return false
		}
	}
	if n > s.max_n {
		logf(s.log, .Error, "wire: snap_server_capture: %d entities, past the %d given to snap_server_init", n, s.max_n)
		return false
	}
	if s.tick == max(u32) {
		logf(s.log, .Error, "wire: snap_server_capture: the tick would wrap past %d", max(u32))
		return false
	}
	s.tick += 1
	snap := &s.ring[s.tick % SNAP_RING]
	snap.tick, snap.n = s.tick, n
	for c, i in sc.cols {
		mem.copy_non_overlapping(raw_data(snap_col(sc, snap, i)), c.target.data, n * c.size)
	}
	s.stats.captured += 1
	return true
}

// Encodes the newest tick for p: a delta against p's baseline, or a full snapshot when there is
// none or the delta would be larger. The packet is valid until the next encode; full picks its
// channel.
snap_server_encode :: proc(s: ^Snap_Server, p: ^Snap_Peer) -> (pkt: []u8, full: bool) {
	assert(s.tick != 0, "snap_server_encode before the first capture")
	cur := &s.ring[s.tick % SNAP_RING]
	base := ring_find(&s.ring, p.baseline)
	if base == nil { base = ring_find(&s.ring, p.full_tick) }
	limit := snap_full_bytes(s.schema, cur.n)
	if base != nil && base.tick != cur.tick {
		w := Writer{buf = s.out[:limit]}
		if snap_encode(s.schema, cur, base, &w) {
			s.stats.deltas += 1
			s.stats.bytes_out += w.at
			return s.out[:w.at], false
		}
	}
	w := Writer{buf = s.out[:limit]}
	snap_encode(s.schema, cur, nil, &w)
	p.full_tick = cur.tick
	s.stats.fulls += 1
	s.stats.bytes_out += w.at
	return s.out[:w.at], true
}

// Takes an ack from the client p is for. Refused and counted when malformed, for another
// schema, or for a tick the ring does not hold; 0 is taken as no baseline.
snap_server_ack :: proc(s: ^Snap_Server, p: ^Snap_Peer, pkt: []u8) -> bool {
	s.stats.bytes_in += len(pkt)
	if len(pkt) != SNAP_ACK_BYTES || endian.unchecked_get_u16le(pkt) != SNAP_ACK_MAGIC || pkt[2] != SNAP_VERSION || pkt[3] != 0 || endian.unchecked_get_u32le(pkt[8:]) != s.schema.hash {
		s.stats.bad_acks += 1
		return false
	}
	t := endian.unchecked_get_u32le(pkt[4:])
	if t > s.tick || (t != 0 && ring_find(&s.ring, t) == nil && s.tick - t < SNAP_RING) {
		s.stats.bad_acks += 1
		return false
	}
	// A tick the ring held but has dropped: the client is that far behind and needs a full.
	p.baseline = t if ring_find(&s.ring, t) != nil else 0
	s.stats.acks += 1
	return true
}

// Writes the client's ack of its newest applied tick.
snap_client_ack :: proc(c: ^Snap_Client, out: ^[SNAP_ACK_BYTES]u8) {
	endian.unchecked_put_u16le(out[:], SNAP_ACK_MAGIC)
	out[2], out[3] = SNAP_VERSION, 0
	endian.unchecked_put_u32le(out[4:], c.newest)
	endian.unchecked_put_u32le(out[8:], c.schema.hash)
	c.stats.bytes_out += SNAP_ACK_BYTES
}

// Checks all of pkt, then applies it: the client's ring takes the new tick, and every column's
// target is resized to its entity count and holds its elements. A refused packet changes nothing.
snap_client_apply :: proc(c: ^Snap_Client, pkt: []u8) -> Snap_Refusal {
	c.stats.bytes_in += len(pkt)
	base: ^Snap
	why := snap_check(c, pkt, &base)
	switch why {
	case .None:
	case .Malformed: c.stats.malformed += 1; return why
	case .Stale: c.stats.stale += 1; return why
	case .No_Baseline: c.stats.no_baseline += 1; return why
	}
	snap_build(c, pkt, base)
	tick := c.build.tick
	slot := &c.ring[tick % SNAP_RING]
	slot^, c.build = c.build, slot^
	c.newest = tick
	s := c.schema
	for col, i in s.cols {
		if !runtime.__dynamic_array_resize(col.target, col.size, col.align, slot.n) {
			// The packet is applied to the ring; the game's column could not grow.
			logf(c.log, .Error, "wire: snap_client_apply: out of memory growing column %q to %d elements", col.name, slot.n)
			continue
		}
		mem.copy_non_overlapping(col.target.data, raw_data(snap_col(s, slot, i)), slot.n * col.size)
	}
	c.stats.applied += 1
	return .None
}

// Checks every byte of pkt against the client's state, and finds the baseline a delta needs.
@(private)
snap_check :: proc(c: ^Snap_Client, pkt: []u8, base: ^^Snap) -> Snap_Refusal {
	s := c.schema
	if len(pkt) < SNAP_HEADER || len(pkt) > MAX_MESSAGE { return .Malformed }
	flags := pkt[3]
	tick, bt := endian.unchecked_get_u32le(pkt[4:]), endian.unchecked_get_u32le(pkt[8:])
	n32, ncols := endian.unchecked_get_u32le(pkt[16:]), int(endian.unchecked_get_u16le(pkt[20:]))
	if endian.unchecked_get_u16le(pkt) != SNAP_MAGIC || pkt[2] != SNAP_VERSION || flags &~ SNAP_FLAG_FULL != 0 ||
	   endian.unchecked_get_u32le(pkt[12:]) != s.hash || endian.unchecked_get_u16le(pkt[22:]) != 0 || tick == 0 || ncols > len(s.cols) {
		return .Malformed
	}
	full := flags == SNAP_FLAG_FULL
	if full != (bt == 0) || bt >= tick { return .Malformed }
	if u64(n32) > u64(c.max_n) { return .Malformed }
	n := int(n32)
	if full && (ncols != len(s.cols) || len(pkt) != snap_full_bytes(s, n)) { return .Malformed }
	if tick <= c.newest { return .Stale }
	nb := 0
	if !full {
		base^ = ring_find(&c.ring, bt)
		if base^ == nil { return .No_Baseline }
		nb = base^.n
		if n > nb && ncols != len(s.cols) { return .Malformed }
	}
	r := Reader{buf = pkt, at = SNAP_HEADER}
	prev := -1
	for _ in 0 ..< ncols {
		ci := int(read_u16(&r) or_else 0xffff)
		if ci <= prev || ci >= len(s.cols) { return .Malformed }
		if full && ci != prev + 1 { return .Malformed }
		prev = ci
		if !col_check(s, ci, n, nb, full, &r) { return .Malformed }
	}
	if r.at != len(pkt) { return .Malformed }
	return .None
}

// Builds the checked packet's tick in c.build: a full snapshot's bytes, or the baseline's with the
// changed elements replaced, trailing ones dropped and new ones taken from the packet.
@(private)
snap_build :: proc(c: ^Snap_Client, pkt: []u8, base: ^Snap) {
	s := c.schema
	b := &c.build
	b.tick = endian.unchecked_get_u32le(pkt[4:])
	b.n = int(endian.unchecked_get_u32le(pkt[16:]))
	full := pkt[3] == SNAP_FLAG_FULL
	if !full {
		keep := min(b.n, base.n)
		for col, i in s.cols {
			mem.copy_non_overlapping(raw_data(snap_col(s, b, i)), raw_data(snap_col(s, base, i)), keep * col.size)
		}
	}
	r := Reader{buf = pkt, at = SNAP_HEADER}
	for _ in 0 ..< int(endian.unchecked_get_u16le(pkt[20:])) {
		ci := int(read_u16(&r) or_else 0)
		col_decode(s, ci, snap_col(s, b, ci), b.n, full, &r)
	}
}

// Encodes cur against base (nil: a full snapshot). False when a delta does not fit w, which is
// sized to the full snapshot: the full snapshot is then the smaller.
@(private)
snap_encode :: proc(s: ^Schema, cur, base: ^Snap, w: ^Writer) -> bool {
	b := w.buf
	if len(b) < SNAP_HEADER { return false }
	endian.unchecked_put_u16le(b, SNAP_MAGIC)
	b[2] = SNAP_VERSION
	b[3] = SNAP_FLAG_FULL if base == nil else 0
	endian.unchecked_put_u32le(b[4:], cur.tick)
	endian.unchecked_put_u32le(b[8:], 0 if base == nil else base.tick)
	endian.unchecked_put_u32le(b[12:], s.hash)
	endian.unchecked_put_u32le(b[16:], u32(cur.n))
	endian.unchecked_put_u32le(b[20:], 0)
	w.at = SNAP_HEADER
	shown := 0
	for _, i in s.cols {
		start := w.at
		if !write_u16(w, u16(i)) { return false }
		present, ok := col_encode(s, i, cur, base, w)
		if !ok { return false }
		if !present { w.at = start; continue }
		shown += 1
	}
	endian.unchecked_put_u16le(b[20:], u16(shown))
	return true
}

// Column codec ---------------------------------------------------------------------------------
// The stage 2 codec replaces these three procs; nothing outside them knows a column's encoding.

// Writes column ci of cur against base (nil: all n elements). present is false when a delta has
// nothing to say for the column, which is then left out; ok is false when w is full.
@(private)
col_encode :: proc(s: ^Schema, ci: int, cur, base: ^Snap, w: ^Writer) -> (present, ok: bool) {
	size := s.cols[ci].size
	now := snap_col(s, cur, ci)
	if base == nil { return true, write_bytes(w, now) }
	n, nb := cur.n, base.n
	was := snap_col(s, base, ci)
	mask_bytes := (n + 7) / 8
	if w.at + mask_bytes > len(w.buf) { return false, false }
	mask := w.buf[w.at:][:mask_bytes]
	mem.zero_slice(mask)
	w.at += mask_bytes
	changed := 0
	for e in 0 ..< n {
		at := e * size
		if e < nb && mem.compare(now[at:][:size], was[at:][:size]) == 0 { continue }
		mask[e / 8] |= 1 << uint(e % 8)
		if !write_bytes(w, now[at:][:size]) { return false, false }
		changed += 1
	}
	return changed > 0 || n > nb, true
}

// Checks column ci's bytes at r for n elements (nb in the baseline) and moves r past them.
@(private)
col_check :: proc(s: ^Schema, ci, n, nb: int, full: bool, r: ^Reader) -> bool {
	size := s.cols[ci].size
	count := n
	if !full {
		mask_bytes := (n + 7) / 8
		mask := read_bytes(r, mask_bytes) or_return
		count = mask_count(mask, n, nb) or_return
	}
	if count > (len(r.buf) - r.at) / size { return false }
	data := read_bytes(r, count * size) or_return
	return elements_sound(s.cols[ci].checks, size, data)
}

// Writes column ci's elements from r (checked by col_check) into dst, the built snapshot's column,
// which already holds the baseline's elements.
@(private)
col_decode :: proc(s: ^Schema, ci: int, dst: []u8, n: int, full: bool, r: ^Reader) {
	size := s.cols[ci].size
	if full {
		copy(dst, read_bytes(r, n * size) or_else nil)
		return
	}
	mask := read_bytes(r, (n + 7) / 8) or_else nil
	for e in 0 ..< n {
		if mask[e / 8] & (1 << uint(e % 8)) == 0 { continue }
		copy(dst[e * size:][:size], read_bytes(r, size) or_else nil)
	}
}

// The number of bits set in the mask of n elements, refused when a bit past n is set or an
// element at or past the baseline's count nb is not.
@(private)
mask_count :: proc "contextless" (mask: []u8, n, nb: int) -> (count: int, ok: bool) {
	for b, i in mask {
		bits := b
		lo := i * 8
		if lo + 8 > n { if bits >> uint(n - lo) != 0 { return 0, false } }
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
elements_sound :: proc(checks: []Elem_Check, size: int, data: []u8) -> bool {
	if len(checks) == 0 { return true }
	for e := 0; e + size <= len(data); e += size {
		for ch in checks {
			if !elem_check_ok(ch, data[e + ch.offset:][:ch.size]) { return false }
		}
	}
	return true
}

elem_check_ok :: proc(ch: Elem_Check, b: []u8) -> bool {
	switch ch.kind {
	case .Zero:
		for x in b { if x != 0 { return false } }
		return true
	case .Bool:
		for x in b[1:] { if x != 0 { return false } }
		return b[0] <= 1
	case .Enum:
		v: i64
		switch ch.size {
		case 1: v = i64(i8(b[0])) if ch.signed else i64(b[0])
		case 2: v = i64(i16(endian.unchecked_get_u16le(b))) if ch.signed else i64(endian.unchecked_get_u16le(b))
		case 4: v = i64(i32(endian.unchecked_get_u32le(b))) if ch.signed else i64(endian.unchecked_get_u32le(b))
		case:   v = i64(endian.unchecked_get_u64le(b))
		}
		for x in ch.values { if x == v { return true } }
		return false
	}
	return false
}

// Byte writer and reader over fixed buffers; every call checks room.

Writer :: struct {
	buf: []u8,
	at:  int,
}

Reader :: struct {
	buf: []u8,
	at:  int,
}

@(private)
write_u16 :: #force_inline proc "contextless" (w: ^Writer, v: u16) -> bool {
	if w.at + 2 > len(w.buf) { return false }
	endian.unchecked_put_u16le(w.buf[w.at:], v)
	w.at += 2
	return true
}

@(private)
write_bytes :: #force_inline proc "contextless" (w: ^Writer, b: []u8) -> bool {
	if len(b) > len(w.buf) - w.at { return false }
	copy(w.buf[w.at:], b)
	w.at += len(b)
	return true
}

@(private)
read_u16 :: #force_inline proc "contextless" (r: ^Reader) -> (u16, bool) {
	if r.at + 2 > len(r.buf) { return 0, false }
	v := endian.unchecked_get_u16le(r.buf[r.at:])
	r.at += 2
	return v, true
}

@(private)
read_bytes :: #force_inline proc "contextless" (r: ^Reader, n: int) -> ([]u8, bool) {
	if n < 0 || n > len(r.buf) - r.at { return nil, false }
	b := r.buf[r.at:][:n]
	r.at += n
	return b, true
}
