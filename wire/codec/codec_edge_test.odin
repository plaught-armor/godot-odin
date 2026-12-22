package codec

import "core:math"
import "core:slice"
import "core:testing"

import "wire:transport"

// What a tag's edges let through, end to end in the edge codec (codec_edge_types_test.odin): each
// value in a whole snapshot, a whole input packet and a whole batch of messages.

@(private = "file")
edge_make :: proc(t: ^testing.T) -> Codec {
	c, ok := edge_codec()
	testing.expect(t, ok)
	return c
}

// A full snapshot with one row.
@(private = "file")
edge_snap :: proc(t: ^testing.T, c: ^Codec, row: Edge_Row) -> []u8 {
	src := make(#soa[]Edge_Row, 4, context.temp_allocator)
	s: Server
	p: Peer
	if !testing.expect(t, server_init(&s, c, {4}, {&src}, context.allocator)) { return nil }
	defer server_destroy(&s)
	if !testing.expect(t, peer_init(&s, &p)) { return nil }
	defer peer_destroy(&s, &p)
	id, _ := server_spawn(&s, 0)
	src[id] = row
	testing.expect(t, server_capture(&s))
	pkt, full := server_encode(&s, &p)
	testing.expect(t, full)
	return slice.clone(pkt, context.temp_allocator)
}

// What a new client makes of a snapshot of edge_snap.
@(private = "file")
edge_apply :: proc(t: ^testing.T, c: ^Codec, pkt: []u8) -> (row: Edge_Row, f: Fault) {
	dst := make(#soa[]Edge_Row, 4, context.temp_allocator)
	cl: Client
	if !testing.expect(t, client_init(&cl, c, {4}, {&dst}, context.allocator)) { return }
	defer client_destroy(&cl)
	if client_apply(&cl, pkt) != .None {
		for n, i in cl.stats.faults { if n > 0 { f = i } }
		testing.expect(t, f != .None)
		return
	}
	for id in 0 ..< u32(4) { if id_has(client_present(&cl, 0), id) { row = dst[id] } }
	return
}

@(private = "file")
edge_input :: proc(t: ^testing.T, c: ^Codec, m: Edge_Input) -> []u8 {
	m := m
	cl: Input_Client
	if !testing.expect(t, input_client_init(&cl, c, context.allocator)) { return nil }
	defer input_client_destroy(&cl)
	testing.expect(t, input_client_capture(&cl, 1, {&m}))
	return slice.clone(input_client_encode(&cl, {}), context.temp_allocator)
}

@(private = "file")
edge_take :: proc(t: ^testing.T, c: ^Codec, pkt: []u8) -> bool {
	sv: Input_Server
	if !testing.expect(t, input_server_init(&sv, c, context.allocator)) { return false }
	defer input_server_destroy(&sv)
	_, ok := input_server_take(&sv, pkt, 1)
	return ok
}

@(private = "file")
edge_batch :: proc(t: ^testing.T, c: ^Codec, m: Edge_Note) -> []u8 {
	send :: proc(user: rawptr, batch: []u8) -> bool {
		(^[]u8)(user)^ = slice.clone(batch, context.temp_allocator)
		return true
	}
	out: []u8
	o: Msg_Out
	lg: Msg_Log
	buf := make([]u8, MSG_BUF_BYTES, context.temp_allocator)
	big := make([]u8, MSG_MAX_BYTES + 8, context.temp_allocator)
	msg_out_init(&o, c, buf, big, &lg, proc(level: transport.Log_Level, msg: string) {}, send, &out)
	testing.expect(t, edge_msg_put(&o, m) && msg_flush(&o))
	return out
}

@(private = "file")
edge_open :: proc(c: ^Codec, batch: []u8) -> Fault {
	a: Msg_Arena
	out: [2]Edge_Msg
	st: Msg_Stats
	_, f := edge_msg_decode(c, batch, out[:], &a, &st)
	return f
}

// Three sent parts that square-sum past 1 are no unit quaternion: refused in a snapshot, an input
// and a message. Each packet is spliced from three honest ones, a turn about x, y and z, whose large
// part is step 7 of 0 to 7 and whose small ones are step 4: spliced, all three are 7. At 3 bits
// their squares sum to 1.5.
@(test)
edge_quat_past_one :: proc(t: ^testing.T) {
	c := edge_make(t)
	turns := [3]quaternion128{
		quaternion(x = 0.7, y = 0, z = 0, w = 0.714),
		quaternion(x = 0, y = 0.7, z = 0, w = 0.714),
		quaternion(x = 0, y = 0, z = 0.7, w = 0.714),
	}
	snap, input, batch: [3][]u8
	for q, i in turns {
		snap[i], input[i], batch[i] = edge_snap(t, &c, {rot = q}), edge_input(t, &c, {rot = q}), edge_batch(t, &c, {rot = q})
		_, f := edge_apply(t, &c, snap[i])
		testing.expect_value(t, f, Fault.None)
		testing.expect(t, edge_take(t, &c, input[i]))
		testing.expect_value(t, edge_open(&c, batch[i]), Fault.None)
	}
	row, f := edge_apply(t, &c, norm_splice(t, snap[0], snap[1], snap[2]))
	testing.expectf(t, f == .Quat, "a snapshot with it: %v, %v", f, row)
	testing.expect(t, !edge_take(t, &c, norm_splice(t, input[0], input[1], input[2])), "an input with it is taken")
	testing.expect_value(t, edge_open(&c, norm_splice(t, batch[0], batch[1], batch[2])), Fault.Quat)
	free_all(context.temp_allocator)
}

// row after a trip through a snapshot, an input and a message, each a new one.
@(private = "file")
edge_trips :: proc(t: ^testing.T, c: ^Codec, row: Edge_Row) -> (got: [3]Edge_Row) {
	f: Fault
	got[0], f = edge_apply(t, c, edge_snap(t, c, row))
	testing.expect_value(t, f, Fault.None)
	in_c: Input_Client
	sv: Input_Server
	if !testing.expect(t, input_client_init(&in_c, c, context.allocator)) { return }
	defer input_client_destroy(&in_c)
	if !testing.expect(t, input_server_init(&sv, c, context.allocator)) { return }
	defer input_server_destroy(&sv)
	m := Edge_Input(row)
	testing.expect(t, input_client_capture(&in_c, 1, {&m}))
	_, ok := input_server_take(&sv, input_client_encode(&in_c, {}), 1)
	testing.expect(t, ok)
	m = {}
	testing.expect(t, inputs_for(&sv, 1, {&m}))
	got[1] = Edge_Row(m)
	a: Msg_Arena
	out: [2]Edge_Msg
	st: Msg_Stats
	n: int
	n, f = edge_msg_decode(c, edge_batch(t, c, Edge_Note(row)), out[:], &a, &st)
	testing.expect_value(t, f, Fault.None)
	if testing.expect_value(t, n, 1) { got[2] = Edge_Row(out[0].(Edge_Note)) }
	return
}

// q does not divide turn's range: an angle still wraps at the range, not at the last whole step, so
// after 500 turns it is as near as after none.
@(test)
edge_wrap_turns :: proc(t: ^testing.T) {
	c := edge_make(t)
	RANGE :: 6.2831855
	for turns in ([?]f64{0, 1, 100, 500, -1, -500}) {
		for i in 0 ..< 40 {
			x := f32(turns * RANGE + f64(i) * RANGE / 40)
			for got, way in edge_trips(t, &c, {rot = 1, turn = x}) {
				off := math.remainder(f64(got.turn) - f64(x), RANGE)
				testing.expectf(t, abs(off) <= 0.005 + 1e-6 && got.turn >= 0 && got.turn < RANGE, "way %d: %v after %v turns comes back as %v, %v off", way, x, turns, got.turn, off)
			}
		}
		free_all(context.temp_allocator)
	}
}

// The top step of a range is max, never past it, not even by a rounding: neither where q does not
// divide the range (part, low) nor where it does (dip). No value comes back further off than half
// the q asked for.
@(test)
edge_top_step :: proc(t: ^testing.T) {
	c := edge_make(t)
	N :: 62
	for i in 0 ..= N {
		u := f32(i) / N
		part, low, dip := u, 3.1 * u - 3.1, 0.3 * u - 0.3
		for got, way in edge_trips(t, &c, {rot = 1, part = part, low = low, dip = dip}) {
			testing.expectf(t, abs(got.part - part) <= 0.300001 && got.part <= 1, "way %d: part %v comes back as %v", way, part, got.part)
			testing.expectf(t, abs(got.low - low) <= 0.300001 && got.low <= 0, "way %d: low %v comes back as %v", way, low, got.low)
			testing.expectf(t, abs(got.dip - dip) <= 0.050001 && got.dip <= 0, "way %d: dip %v comes back as %v", way, dip, got.dip)
			if i == N { testing.expectf(t, got.part == 1 && got.low > -1e-15 && got.dip > -1e-15, "way %d: max comes back as %v, %v, %v", way, got.part, got.low, got.dip) }
		}
	}
	free_all(context.temp_allocator)
}

// Every integer type takes a range as wide as itself, and a 64 bit one bounds up to 2^53 - 1: both
// ends come back as they were, and so does everything between.
@(test)
edge_int_limits :: proc(t: ^testing.T) {
	c := edge_make(t)
	BIG :: 1 << 53 - 1
	rows := [?]Edge_Row {
		{rot = 1, b = min(u8), sb = min(i8), h = min(u16), sh = min(i16), w = min(u32), sw = min(i32), d = 9007199254740000, sd = -BIG},
		{rot = 1, b = max(u8), sb = max(i8), h = max(u16), sh = max(i16), w = max(u32), sw = max(i32), d = BIG, sd = -9007199254740000},
		{rot = 1, b = 200, sb = -56, h = 40000, sh = -25536, w = 3e9, sw = -1294967296, d = BIG - 1, sd = 1 - BIG},
	}
	for row in rows {
		for got, way in edge_trips(t, &c, row) {
			g, w := got, row
			g.rot, w.rot = 0, 0
			g.turn, g.part, g.low, g.dip = 0, 0, 0, 0
			testing.expectf(t, g == w, "way %d: %v comes back as %v", way, w, g)
		}
	}
	free_all(context.temp_allocator)
}
