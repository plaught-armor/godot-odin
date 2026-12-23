package codec

import "core:math"
import "core:slice"
import "core:strings"
import "core:testing"

import "../transport"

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
edge_snap :: proc(t: ^testing.T, c: ^Codec, row: Edge_Row, clamped: ^int = nil) -> []u8 {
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
	if clamped != nil { clamped^ = s.capture[0].clamped }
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
edge_batch :: proc(t: ^testing.T, c: ^Codec, m: Edge_Msg, clamped: ^int = nil) -> []u8 {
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
	if clamped != nil { clamped^ = lg.clamped }
	return out
}

@(private = "file")
edge_open :: proc(c: ^Codec, batch: []u8) -> Fault {
	a := Msg_Arena{buf = make([]u8, 256, context.temp_allocator)}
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
		snap[i], input[i], batch[i] = edge_snap(t, &c, {rot = q}), edge_input(t, &c, {rot = q}), edge_batch(t, &c, Edge_Note{rot = q})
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
	a := Msg_Arena{buf = make([]u8, 256, context.temp_allocator)}
	out: [2]Edge_Msg
	st: Msg_Stats
	n: int
	n, f = edge_msg_decode(c, edge_batch(t, c, Edge_Note(row)), out[:], &a, &st)
	testing.expect_value(t, f, Fault.None)
	if testing.expect_value(t, n, 1) { got[2] = Edge_Row(out[0].(Edge_Note)) }
	return
}

// How many fields of row are clamped on each of the three ways.
@(private = "file")
edge_clamps :: proc(t: ^testing.T, c: ^Codec, row: Edge_Row) -> (n: [3]int) {
	edge_snap(t, c, row, &n[0])
	in_c: Input_Client
	if !testing.expect(t, input_client_init(&in_c, c, context.allocator)) { return }
	defer input_client_destroy(&in_c)
	m := Edge_Input(row)
	testing.expect(t, input_client_capture(&in_c, 1, {&m}))
	n[1] = in_c.capture.clamped
	edge_batch(t, c, Edge_Note(row), &n[2])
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
// ends come back as they were, and so does everything between. So do the largest floats sent as their
// bits, and the smallest.
@(test)
edge_int_limits :: proc(t: ^testing.T) {
	c := edge_make(t)
	BIG :: 1 << 53 - 1
	rows := [?]Edge_Row {
		{rot = 1, raw = max(f32), b = min(u8), sb = min(i8), h = min(u16), sh = min(i16), w = min(u32), sw = min(i32), d = 9007199254740000, sd = -BIG, e = 0, se = 9007199254740000},
		{rot = 1, raw = -max(f32), b = max(u8), sb = max(i8), h = max(u16), sh = max(i16), w = max(u32), sw = max(i32), d = BIG, sd = -9007199254740000, e = 1000, se = BIG},
		{rot = 1, raw = transmute(f32)u32(1), b = 200, sb = -56, h = 40000, sh = -25536, w = 3e9, sw = -1294967296, d = BIG - 1, sd = 1 - BIG, e = 1, se = BIG - 1},
	}
	for row in rows {
		for got, way in edge_trips(t, &c, row) {
			g, w := got, row
			g.rot, w.rot = 0, 0
			g.turn, g.part, g.low, g.dip = 0, 0, 0, 0
			testing.expectf(t, g == w, "way %d: %v comes back as %v", way, w, g)
		}
		counts := edge_clamps(t, &c, row)
		testing.expectf(t, counts == 0, "%v: clamps %v", row, counts)
	}
	free_all(context.temp_allocator)
}

// A 64 bit integer as far out of its range as its type goes comes back as the nearer end of the range
// and counts one clamp, in state, an input and a message with and without a fast put.
@(test)
edge_int_far :: proc(t: ^testing.T) {
	c := edge_make(t)
	BIG :: 1 << 53 - 1
	LOW :: 9007199254740000
	in_range := Edge_Row{rot = 1, d = LOW + 1, sd = -LOW - 1, e = 1, se = LOW + 1}
	for i in 0 ..< 10 {
		row, want := in_range, in_range
		switch i {
		case 0: row.d, want.d = max(u64), BIG
		case 1: row.d, want.d = 1 << 63, BIG
		case 2: row.d, want.d = 0, LOW
		case 3: row.e, want.e = max(u64), 1000
		case 4: row.e, want.e = 1 << 63, 1000
		case 5: row.e, want.e = u64(max(i64)), 1000
		case 6: row.sd, want.sd = max(i64), -LOW
		case 7: row.sd, want.sd = min(i64), -BIG
		case 8: row.se, want.se = max(i64), BIG
		case 9: row.se, want.se = min(i64), LOW
		}
		clamped: int
		fast := edge_batch(t, &c, Edge_Far{row.d, row.sd, row.e, row.se}, &clamped)
		counts := edge_clamps(t, &c, row)
		testing.expectf(t, counts == 1 && clamped == 1, "case %d: clamps %v, %d with a fast put", i, counts, clamped)

		for got, way in edge_trips(t, &c, row) {
			g, w := [4]i64{i64(got.d), got.sd, i64(got.e), got.se}, [4]i64{i64(want.d), want.sd, i64(want.e), want.se}
			testing.expectf(t, g == w, "case %d way %d: %v, not %v", i, way, g, w)
		}
		a: Msg_Arena
		out: [2]Edge_Msg
		st: Msg_Stats
		_, f := edge_msg_decode(&c, fast, out[:], &a, &st)
		testing.expect_value(t, f, Fault.None)
		far, _ := out[0].(Edge_Far)
		testing.expectf(t, far == Edge_Far{want.d, want.sd, want.e, want.se}, "case %d in a message of fixed width: %v", i, far)
	}
	free_all(context.temp_allocator)
}

// What no honest end sends in a float that goes as its bits.
@(private = "file", rodata)
EDGE_BAD := [3]u32{0x7fd5_5555, 0x7f80_0000, 0xff80_0000} // a NaN, +Inf, -Inf

// Writes bad over the one raw float in row that is SENTINEL.
@(private = "file")
edge_poke :: proc(t: ^testing.T, row: []u8, bad: u32) {
	at := -1
	for i := 0; i + 4 <= len(row); i += 4 {
		if (^u32)(&row[i])^ == transmute(u32)f32(SENTINEL) { at = i }
	}
	if testing.expect(t, at >= 0) { (^u32)(&row[at])^ = bad }
}

@(private = "file")
SENTINEL :: 1234.5678

// A client that sends NaN or infinity in an input has the whole packet refused, whether the input is
// the packet's first or a changed later one, sent whole or as the bits that flipped.
@(test)
edge_input_nonfinite :: proc(t: ^testing.T) {
	c := edge_make(t)
	row := c.input.row
	for bad in EDGE_BAD {
		for before in ([?]f32{0, 1.5, -7.25e-20}) { // 0: only one input
			cl: Input_Client
			sv: Input_Server
			if !testing.expect(t, input_client_init(&cl, &c, context.allocator)) { return }
			defer input_client_destroy(&cl)
			if !testing.expect(t, input_server_init(&sv, &c, context.allocator)) { return }
			defer input_server_destroy(&sv)
			tick := u32(1)
			if before != 0 {
				testing.expect(t, input_client_capture(&cl, tick, {&Edge_Input{rot = 1, raw = before}}))
				tick += 1
			}
			testing.expect(t, input_client_capture(&cl, tick, {&Edge_Input{rot = 1, raw = SENTINEL}}))
			_, ok := input_server_take(&sv, input_client_encode(&cl, {}), 1)
			testing.expect(t, ok)
			input_server_reset(&sv)
			edge_poke(t, input_row(cl.blks, row, int(tick % INPUT_COPIES)), bad)
			_, ok = input_server_take(&sv, input_client_encode(&cl, {}), 1)
			testing.expectf(t, !ok && sv.stats.faults[.Range] == 1, "%x after %v is taken: %v", bad, before, sv.stats.faults)
			testing.expect_value(t, sv.newest, 0)
		}
	}
}

// The same in a message, through the fast get (pair, the first of many), the field-by-field get, and
// in a slice: refused with its batch.
@(test)
edge_msg_nonfinite :: proc(t: ^testing.T) {
	c := edge_make(t)
	// x ~ y ~ z of the three finite floats is bad.
	make_msg :: proc(place: int, x: f32) -> Edge_Msg {
		many := make([]Edge_Pair, 4, context.temp_allocator)
		for &p in many { p = {1, 2, 3} }
		rest := make([]Edge_Meters, 3, context.temp_allocator)
		for &m in rest { m = 5 }
		h := Edge_Heat{{1, 2, 3}, many, 4, rest}
		m := Edge_Meters(x)
		switch place {
		case 0: return Edge_Note{rot = 1, raw = x}
		case 1: return Edge_Pair{m, 2, 3}
		case 2: return Edge_Pair{1, 2, m}
		case 3: h.pair.a = m
		case 4: h.pair.b = m
		case 5: h.many[0].b = m
		case 6: h.many[3].a = m
		case 7: h.one = x
		case 8: h.rest[2] = m
		}
		return h
	}
	for bad in EDGE_BAD {
		for place in 0 ..< 9 {
			parts: [3][]u8
			for bits, i in ([3]u32{bad ~ 0x4000_0000, 0x7f00_0000, 0x3f00_0000}) {
				parts[i] = edge_batch(t, &c, make_msg(place, transmute(f32)bits))
				testing.expect_value(t, edge_open(&c, parts[i]), Fault.None)
			}
			f := edge_open(&c, norm_splice(t, parts[0], parts[1], parts[2]))
			testing.expectf(t, f == .Range, "%x at place %d: %v", bad, place, f)

			// And no honest end sends it: refused at the put, logged and counted, nothing queued.
			o: Msg_Out
			lg: Msg_Log
			buf := make([]u8, MSG_BUF_BYTES, context.temp_allocator)
			big := make([]u8, MSG_MAX_BYTES + 8, context.temp_allocator)
			edge_logs = 0
			msg_out_init(&o, &c, buf, big, &lg, edge_log_nan, proc(user: rawptr, batch: []u8) -> bool { return true }, nil)
			for _ in 0 ..< 2 { testing.expectf(t, !edge_msg_put(&o, make_msg(place, transmute(f32)bad)), "%x at place %d is sent", bad, place) }
			testing.expectf(t, lg.refused == 2 && edge_logs == 1 && o.count == 0, "%x at place %d: refused %d, logged %d, queued %d", bad, place, lg.refused, edge_logs, o.count)
		}
		free_all(context.temp_allocator)
	}
}

// Ranged floats and bytes of a distinct type come back, through both puts and both gets.
@(test)
edge_msg_distinct :: proc(t: ^testing.T) {
	c := edge_make(t)
	reach := Edge_Reach{at = 41.5, way = {-1, 0.25, 0.75}, n = 0xdead_beef}
	marks := [3]Edge_Byte{1, 0, 255}
	for m in ([2]Edge_Msg{reach, Edge_Trail{reach, marks[:]}}) {
		a := Msg_Arena{buf = make([]u8, 256, context.temp_allocator)}
		out: [2]Edge_Msg
		st: Msg_Stats
		n, f := edge_msg_decode(&c, edge_batch(t, &c, m), out[:], &a, &st)
		testing.expect_value(t, f, Fault.None)
		if !testing.expect_value(t, n, 1) { continue }
		#partial switch got in out[0] {
		case Edge_Reach:
			testing.expect_value(t, got, reach)
		case Edge_Trail:
			testing.expect_value(t, got.reach, reach)
			testing.expectf(t, slice.equal(got.marks, marks[:]), "%v", got.marks)
		case:
			testing.expectf(t, false, "%v", got)
		}
	}
	free_all(context.temp_allocator)
}

@(private = "file", thread_local)
edge_logs: int

@(private = "file")
edge_log_nan :: proc(level: transport.Log_Level, msg: string) {
	if strings.contains(msg, "is NaN or Inf") || strings.contains(msg, "sent its last value") { edge_logs += 1 }
}

// Game code that leaves NaN or infinity in a raw float: the input or the entity goes with the
// field's last value, zero when it had none, and game code gets that value back too.
@(test)
edge_capture_nonfinite :: proc(t: ^testing.T) {
	c := edge_make(t)
	for bad in EDGE_BAD {
		x := transmute(f32)bad
		edge_logs = 0
		cl: Input_Client
		sv: Input_Server
		if !testing.expect(t, input_client_init(&cl, &c, context.allocator, log = edge_log_nan)) { return }
		defer input_client_destroy(&cl)
		if !testing.expect(t, input_server_init(&sv, &c, context.allocator)) { return }
		defer input_server_destroy(&sv)
		for raw, i in ([?]f32{x, 2.5, x, x}) {
			want: f32 = 0 if i == 0 else 2.5
			tick := u32(i + 1)
			m := Edge_Input{rot = 1, raw = raw}
			testing.expect(t, input_client_capture(&cl, tick, {&m}))
			testing.expect_value(t, m.raw, want)
			_, ok := input_server_take(&sv, input_client_encode(&cl, {}), tick)
			testing.expect(t, ok)
			got: Edge_Input
			testing.expect(t, inputs_for(&sv, tick, {&got}))
			testing.expect_value(t, got.raw, want)
		}
		testing.expect_value(t, cl.capture.nonfinite, 3)
		testing.expect_value(t, edge_logs, 1)

		edge_logs = 0
		src, dst := make(#soa[]Edge_Row, 4, context.temp_allocator), make(#soa[]Edge_Row, 4, context.temp_allocator)
		s: Server
		p: Peer
		v: Client
		if !testing.expect(t, server_init(&s, &c, {4}, {&src}, context.allocator, log = edge_log_nan)) { return }
		defer server_destroy(&s)
		if !testing.expect(t, peer_init(&s, &p)) { return }
		defer peer_destroy(&s, &p)
		if !testing.expect(t, client_init(&v, &c, {4}, {&dst}, context.allocator)) { return }
		defer client_destroy(&v)
		id, _ := server_spawn(&s, 0)
		for raw, i in ([?]f32{x, 2.5, x, x}) {
			want: f32 = 0 if i == 0 else 2.5
			src[id] = {rot = 1, raw = raw}
			testing.expect(t, server_capture(&s))
			testing.expect_value(t, src[id].raw, want)
			pkt, _ := server_encode(&s, &p)
			testing.expect_value(t, client_apply(&v, pkt), Refusal.None)
			testing.expect(t, server_ack(&s, &p, client_ack(&v)))
			testing.expect_value(t, dst[id].raw, want)
		}
		testing.expect_value(t, s.capture[0].nonfinite, 3)
		testing.expect_value(t, edge_logs, 1)
		free_all(context.temp_allocator)
	}
}
