package codec

// Inputs, client to server: one packet per client tick on an .Unreliable channel, which also
// carries the client's snapshot ack, so there is no ack packet of its own.
//
// The codec's input kind (codec.odin) is one row: every --input struct of the game, quantized as
// one slot. The client captures it once a tick (written back, so the client predicts with the
// values the server will see) and sends its last `redundancy` ticks in each packet, so a lost
// packet's inputs arrive in the next.
//
// A packet, a bit stream (bits.odin):
//   ack 32 bits (the newest snapshot tick applied, 0 for none), applied mask 32 bits (bit i: the
//   client applied snapshot tick ack - 1 - i), newest input tick 32 bits, count 3
//   bits; then count inputs, ticks newest - count + 1 to newest, oldest first. The oldest is
//   absolute: F mask bits (the fields not at their zero step), then the kind's put of a spawn.
//   Each later one is a delta against the one before it: 1 bit for "the same", else 0, its
//   nonzero F-bit mask, and the kind's put of a change. Zero bits up to the byte.
//   A spectator, which has no inputs, sends count 0 and newest 0 each tick, to carry its ack. A
//   codec with no input kind (codecgen run without --input) still makes and takes these packets;
//   only capture refuses, logged, and a packet with inputs is refused as .Range.
//
// The server checks a whole packet before it takes anything; a packet that fails a check is
// dropped whole, counted, never logged (the next packet carries its inputs again). It then files
// each input in a ring of INPUT_RING ticks: the first copy for a tick is taken, later copies are
// dup; a tick the game has already taken (inputs_for) is late; a tick more than INPUT_RING/2 past
// the server's tick is ahead and dropped.

import "core:mem"
import "../bits"
import "../transport"

INPUT_RING :: 128 // the lead may reach PRED_RING - 1 inside the ahead limit, INPUT_RING/2
INPUT_COPIES :: 7 // the most inputs one packet carries: a 3-bit count

Input_Stats :: struct {
	packets:   int, // packets taken
	inputs:    int, // inputs taken into the ring
	dup:       int, // inputs for a tick the ring already holds
	late:      int, // inputs for a tick inputs_for already gave
	ahead:     int, // inputs more than INPUT_RING/2 ticks past the server's tick
	missing:   int, // inputs_for calls with no input for the tick: the last one repeats
	malformed: int, // packets refused by a check, by reason in faults
	faults:    [Fault]int,
	bytes_in:  int,
}

Input_Client :: struct {
	codec:      ^Codec,
	redundancy: int,
	newest:     u32, // the newest captured tick, 0 for none
	have:       int, // consecutive captured ticks ending at newest, at most INPUT_COPIES
	blks:       []u8, // INPUT_COPIES rows, the row of tick t at t % INPUT_COPIES
	out:        []u8,
	capture:    Capture_Stats,
	log:        transport.Log_Proc,
	allocator:  mem.Allocator,
}

Input_Server :: struct {
	codec:     ^Codec,
	ticks:     [INPUT_RING]u32, // the tick each ring row holds, 0 for none
	seen:      [INPUT_RING]u32, // per ring row, the snapshot tick the client held (seen_last)
	blks:      []u8, // INPUT_RING rows
	decoded:   []u8, // INPUT_COPIES rows, a packet's inputs before they are filed
	last:      []u8, // the row inputs_for gave last
	store:     []u8, // blks, decoded and last
	given:     u32, // the newest tick inputs_for gave, 0 for none
	newest:    u32, // the newest input tick received, late or ahead ones too, 0 for none
	// The newest snapshot tick the client had applied when it made the input of last, 0 for none.
	// The client's own word, at most the server's tick when it came. When an input's own packet was
	// lost, the tick is that of the later packet that brought it, so a little newer.
	seen_last: u32,
	have_last: bool,
	stats:     Input_Stats,
	allocator: mem.Allocator,
}

// The most bytes an input packet of codec can take.
input_max_bytes :: proc "contextless" (codec: ^Codec) -> int {
	kd := &codec.input
	lanes := kd.lanes[0] + kd.lanes[1] + kd.lanes[2]
	return (99 + INPUT_COPIES * (1 + kd.fields + kd.full_bits + 7 * lanes) + 7) / 8
}

// redundancy is how many of the last ticks each packet carries, 1 to INPUT_COPIES.
input_client_init :: proc(c: ^Input_Client, codec: ^Codec, allocator: mem.Allocator, log: transport.Log_Proc = nil, redundancy := 3) -> bool {
	c^ = {codec = codec, log = log, allocator = allocator, redundancy = redundancy}
	if codec.gen_version != CODEC_GEN_VERSION {
		transport.logf(log, .Error, "wire: codec.input_client_init: codec made by tools/codecgen version %d, this wire needs %d: rerun tools/codecgen", codec.gen_version, CODEC_GEN_VERSION)
		return false
	}
	if redundancy < 1 || redundancy > INPUT_COPIES {
		transport.logf(log, .Error, "wire: codec.input_client_init: redundancy %d, not 1 to %d", redundancy, INPUT_COPIES)
		return false
	}
	err1, err2: mem.Allocator_Error
	c.blks, err1 = make([]u8, INPUT_COPIES * codec.input.row, allocator)
	c.out, err2 = make([]u8, input_max_bytes(codec), allocator)
	if err1 != nil || err2 != nil {
		transport.logf(log, .Error, "wire: codec.input_client_init: out of memory")
		input_client_destroy(c)
		return false
	}
	return true
}

input_client_destroy :: proc(c: ^Input_Client) {
	delete(c.blks, c.allocator)
	delete(c.out, c.allocator)
	c^ = {}
}

// For a new connection, whose server may count its ticks from 1 again: the next capture takes any
// tick, and no input from before goes out.
input_client_reset :: proc "contextless" (c: ^Input_Client) {
	c.newest, c.have = 0, 0
}

@(private)
input_row :: #force_inline proc "contextless" (blks: []u8, row: int, i: int) -> []u8 {
	return blks[i * row:][:row]
}

// Captures the game's input structs (src, one pointer per --input struct, in the order given to
// codecgen) as tick, writing the quantized values back. A tick not after the newest is refused,
// logged; one that skips ticks starts the redundant copies over. The last tick, max(u32), is taken
// and logs one error; whatever comes after it is refused without another.
input_client_capture :: proc(c: ^Input_Client, tick: u32, src: []rawptr) -> bool {
	if c.codec.input.fields == 0 {
		transport.logf(c.log, .Error, "wire: codec.input_client_capture: the codec has no input kind: run tools/codecgen with --input")
		return false
	}
	if c.newest == max(u32) { return false }
	if tick == 0 || tick <= c.newest {
		transport.logf(c.log, .Error, "wire: codec.input_client_capture: tick %d, not past the newest %d", tick, c.newest)
		return false
	}
	kd := &c.codec.input
	row := kd.row
	cur := input_row(c.blks, row, int(tick % INPUT_COPIES))
	prev := input_row(c.blks, row, int((tick - 1) % INPUT_COPIES))
	ids := [1]u32{0}
	masks := [1]u64{}
	// Capture works in place and keeps a field's old value on NaN or Inf: start from the
	// previous tick's row. old aliases cur; capture saves each slot before it writes it.
	copy(cur, prev)
	kd.capture(src, cur, masks[:], 1, ids[:], nil, true, &c.capture, c.log)
	c.have = min(c.have + 1, INPUT_COPIES) if tick == c.newest + 1 else 1
	c.newest = tick
	if tick == max(u32) {
		transport.logf(c.log, .Error, "wire: codec.input_client_capture: took tick %d, the last one: no input after it; start a new session", tick)
	}
	return true
}

// Writes one input: whole with prev nil, else against prev, the one before it.
input_row_put :: #force_inline proc(w: ^bits.Writer, kd: ^Kind, cur, prev: []u8) {
	ids := [1]u32{0}
	masks: [1]u64
	lane_ids: [64]u32 = --- // Lanes.ids of one id, at most 64 fields; lanes_split writes before it reads
	kd.diff(cur, prev, 1, ids[:], masks[:])
	l := Lanes{masks = masks[:], ids = lane_ids[:]}
	if prev == nil {
		l.s_ids = ids[:]
	} else {
		bits.put(w, u32(masks[0] == 0), 1)
		if masks[0] == 0 { return }
		l.c_ids = ids[:]
	}
	mask_put(w, masks[0], kd.fields)
	kd.put(w, cur, prev, 1, &l)
}

// Reads one input_row_put wrote into cur, which holds the one before it unless whole. On a fault cur
// is part written.
input_row_get :: #force_inline proc(r: ^bits.Reader, kd: ^Kind, cur: []u8, whole: bool) -> Fault {
	ids := [1]u32{0}
	masks: [1]u64
	lane_ids: [64]u32 = --- // Lanes.ids of one id, at most 64 fields; lanes_split writes before it reads
	l := Lanes{masks = masks[:], ids = lane_ids[:]}
	if whole {
		mem.zero_slice(cur)
		l.s_ids = ids[:]
	} else {
		if bits.get(r, 1) == 1 { return .None }
		l.c_ids = ids[:]
	}
	masks[0] = mask_get(r, kd.fields)
	if !whole && masks[0] == 0 { return .Truncated if r.bad else .Mask }
	return kd.get(r, cur, 1, &l)
}

// The packet for this tick: the last captured inputs and ack. Valid until the next encode.
input_client_encode :: proc(c: ^Input_Client, ack: Ack) -> []u8 {
	kd := &c.codec.input
	row := kd.row
	n := min(c.have, c.redundancy)
	w := bits.writer(c.out)
	bits.put(&w, ack.newest, 32)
	bits.put(&w, ack.mask, 32)
	bits.put(&w, c.newest if n > 0 else 0, 32)
	bits.put(&w, u32(n), 3)
	for i in 0 ..< n {
		t := c.newest - u32(n - 1 - i)
		cur := input_row(c.blks, row, int(t % INPUT_COPIES))
		input_row_put(&w, kd, cur, nil if i == 0 else input_row(c.blks, row, int((t - 1) % INPUT_COPIES)))
	}
	bytes, ok := bits.finish(&w)
	assert(ok, "wire: codec.input_client_encode: a packet past input_max_bytes")
	return c.out[:bytes]
}

input_server_init :: proc(s: ^Input_Server, codec: ^Codec, allocator: mem.Allocator, log: transport.Log_Proc = nil) -> bool {
	s^ = {codec = codec, allocator = allocator}
	if codec.gen_version != CODEC_GEN_VERSION {
		transport.logf(log, .Error, "wire: codec.input_server_init: codec made by tools/codecgen version %d, this wire needs %d: rerun tools/codecgen", codec.gen_version, CODEC_GEN_VERSION)
		return false
	}
	err: mem.Allocator_Error
	row := codec.input.row
	s.store, err = make([]u8, (INPUT_RING + INPUT_COPIES + 1) * row, allocator)
	if err != nil {
		transport.logf(log, .Error, "wire: codec.input_server_init: out of memory")
		s^ = {}
		return false
	}
	s.blks = s.store[:INPUT_RING * row]
	s.decoded = s.store[INPUT_RING * row:][:INPUT_COPIES * row]
	s.last = s.store[(INPUT_RING + INPUT_COPIES) * row:][:row]
	return true
}

// Forgets every input and the stats, for a new client on the same state: allocates nothing.
input_server_reset :: proc "contextless" (s: ^Input_Server) {
	s.ticks, s.newest, s.given, s.seen_last, s.have_last, s.stats = {}, 0, 0, 0, false, {}
}

input_server_destroy :: proc(s: ^Input_Server) {
	delete(s.store, s.allocator)
	s^ = {}
}

// Checks pkt and files its inputs; now is the server's tick. Returns the client's ack, for
// server_ack; ok false for a refused packet, which changes nothing.
input_server_take :: proc(s: ^Input_Server, pkt: []u8, now: u32) -> (ack: Ack, ok: bool) {
	s.stats.bytes_in += len(pkt)
	kd := &s.codec.input
	row := kd.row
	r := bits.reader(pkt)
	ack.newest = bits.get(&r, 32)
	ack.mask = bits.get(&r, 32)
	newest := bits.get(&r, 32)
	n := int(bits.get(&r, 3))
	fault := Fault.None
	if r.bad {
		fault = .Truncated
	} else if (n == 0) != (newest == 0) || u32(n) > newest || (n > 0 && kd.fields == 0) {
		fault = .Range
	}
	for i in 0 ..< n {
		if fault != .None { break }
		cur := input_row(s.decoded, row, i)
		if i > 0 { copy(cur, input_row(s.decoded, row, i - 1)) }
		fault = input_row_get(&r, kd, cur, i == 0)
	}
	if fault == .None {
		if r.bad {
			fault = .Truncated
		} else if left := bits.left(&r); left >= 8 || bits.get(&r, uint(left)) != 0 {
			fault = .Range
		}
	}
	if fault != .None {
		s.stats.malformed += 1
		s.stats.faults[fault] += 1
		return {}, false
	}
	when ODIN_TEST { size_check_input(s, pkt) }
	s.newest = max(s.newest, newest)
	for i in 0 ..< n {
		t := newest - u32(n - 1 - i)
		slot := int(t % INPUT_RING)
		switch {
		case t <= s.given: s.stats.late += 1
		case t > now && t - now > INPUT_RING / 2: s.stats.ahead += 1
		case s.ticks[slot] == t: s.stats.dup += 1
		case:
			s.ticks[slot] = t
			s.seen[slot] = min(ack.newest, now)
			copy(input_row(s.blks, row, slot), input_row(s.decoded, row, i))
			s.stats.inputs += 1
		}
	}
	s.stats.packets += 1
	return ack, true
}

// The input slack of server tick now for a snapshot header: the newest input tick received (late
// ones too, so a client too far behind sees it) minus now,
// clamped to -127..127 (SLACK_NONE before any input). Set it in the peer before server_encode.
input_slack :: proc "contextless" (s: ^Input_Server, now: u32) -> i8 {
	if s.newest == 0 { return SLACK_NONE }
	return i8(clamp(i64(s.newest) - i64(now), -127, 127))
}

// Writes the input for tick into the game's input structs (dst, as for capture). With none for
// tick, the last one given repeats and fresh is false (counted in missing); before the first, dst
// is left as it is.
inputs_for :: proc(s: ^Input_Server, tick: u32, dst: []rawptr) -> (fresh: bool) {
	row := s.codec.input.row
	slot := int(tick % INPUT_RING)
	if tick != 0 && s.ticks[slot] == tick {
		copy(s.last, input_row(s.blks, row, slot))
		s.seen_last = s.seen[slot]
		s.have_last = true
		fresh = true
	} else {
		s.stats.missing += 1
	}
	s.given = max(s.given, tick)
	if s.have_last && s.codec.input.fields > 0 {
		ids := [1]u32{0}
		s.codec.input.apply(dst, s.last, 1, &Lanes{s_ids = ids[:]})
	}
	return
}
