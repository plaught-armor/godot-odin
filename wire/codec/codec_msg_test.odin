package codec

// The message codecs are generated from codec_msg_types_test.odin, from the repo root:
//   odin run tools/codecgen -- wire/codec --out wire/codec/codec_gen_msg_test.odin --package codec \
//       --wire ../ --prefix msg_ --message Test_Purchase --message Test_Chat --message Test_Bulk \
//       --seed 0x6d73
// codec_gen_msg_seed_test.odin is the same with --prefix msgseed_ --seed 0x6d74;
// codec_gen_msg_one_test.odin is --prefix one_ --message Test_Purchase --seed 0x6d73; and
// codec_gen_msg_plain_test.odin is --prefix plainmsg_ --message Test_Purchase --message Test_Chat
// --message Test_Wrap --no-shuffle. example/build.sh checks all four are current.

import "base:runtime"
import "core:math"
import "core:math/rand"
import "core:mem"
import "core:slice"
import "core:testing"
import "../bits"
import "../transport"

@(private = "file", thread_local)
msg_logs: int

@(private = "file")
count_msg_logs :: proc(level: transport.Log_Level, msg: string) { msg_logs += 1 }

@(private = "file")
Sink :: struct {
	batches: [dynamic][]u8,
	fail:    bool,
}

@(private = "file")
sink_send :: proc(user: rawptr, batch: []u8) -> bool {
	s := (^Sink)(user)
	if s.fail { return false }
	append(&s.batches, slice.clone(batch))
	return true
}

@(private = "file")
Rig :: struct {
	c:    Codec,
	lg:   Msg_Log,
	o:    Msg_Out,
	buf:  [MSG_BUF_BYTES]u8,
	big:  []u8,
	sink: Sink,
}

@(private = "file")
rig_make :: proc(c: Codec) -> ^Rig {
	r := new(Rig)
	r.c = c
	r.big = make([]u8, MSG_MAX_BYTES + 8)
	msg_out_init(&r.o, &r.c, r.buf[:], r.big, &r.lg, count_msg_logs, sink_send, &r.sink)
	return r
}

@(private = "file")
rig_free :: proc(r: ^Rig) {
	for b in r.sink.batches { delete(b) }
	delete(r.sink.batches)
	delete(r.big)
	free(r)
}

@(private = "file")
codec_of :: proc(t: ^testing.T, $P: proc(log: transport.Log_Proc = nil) -> (Codec, bool)) -> Codec {
	c, ok := P(count_msg_logs)
	testing.expect(t, ok)
	return c
}

// ---- Random valid messages ----

@(private = "file")
rand_str :: proc(g: rand.Generator, max_n: int) -> string {
	n := int(rand.uint32(g) % u32(max_n + 1))
	b := make([dynamic]u8, 0, n, context.temp_allocator)
	runes := [?]string{"a", "Z", "0", " ", "é", "€", "𝄞"}
	for {
		s := runes[rand.uint32(g) % len(runes)]
		if len(b) + len(s) > n { break }
		append(&b, s)
	}
	return string(b[:])
}

@(private = "file")
rand_item :: proc(g: rand.Generator) -> Test_Item {
	return {team = Test_Team(rand.uint32(g) % 3), amount = i32(rand.uint32(g) % 201) - 100}
}

@(private = "file")
rand_chat :: proc(g: rand.Generator) -> Test_Chat {
	return {text = rand_str(g, 200), team = Test_Team(rand.uint32(g) % 3)}
}

@(private = "file")
rand_payload :: proc(g: rand.Generator, nil_ok: bool) -> Test_Payload {
	switch rand.uint32(g) % (3 if nil_ok else 2) {
	case 0: return rand_item(g)
	case 1: return rand_chat(g)
	}
	return nil
}

@(private = "file")
rand_shape :: proc(g: rand.Generator) -> Test_Shape {
	if rand.uint32(g) & 1 == 0 { return rand_item(g) }
	return Test_Id{id = u16(rand.uint32(g) % 4096)}
}

@(private = "file")
rand_purchase :: proc(g: rand.Generator) -> Test_Purchase {
	return {item = u16(rand.uint32(g) % 1000), count = u8(1 + rand.uint32(g) % 99), price = f32(rand.uint32(g) % 1000001) * 0.01, sku = rand_str(g, 32)}
}

@(private = "file")
rand_bulk :: proc(g: rand.Generator) -> Test_Bulk {
	f :: proc(g: rand.Generator, lo, hi: f32) -> f32 { return lo + (hi - lo) * rand.float32(g) }
	b: Test_Bulk
	b.ids = make([]Test_Id, rand.uint32(g) % 65, context.temp_allocator)
	for &e in b.ids { e.id = u16(rand.uint32(g) % 4096) }
	nb := rand.uint32(g) % 3001 if rand.uint32(g) % 8 == 0 else rand.uint32(g) % 40
	b.blob = make([]u8, nb, context.temp_allocator)
	for &e in b.blob { e = u8(rand.uint32(g)) }
	for c in 0 ..< 3 { b.pos[c] = f(g, -28, 28) }
	q := [4]f32{f(g, -1, 1), f(g, -1, 1), f(g, -1, 1), f(g, -1, 1)}
	q /= math.sqrt(q.x * q.x + q.y * q.y + q.z * q.z + q.w * q.w)
	b.rot = transmute(quaternion128)q
	b.payload = rand_payload(g, true)
	b.need = rand_payload(g, false)
	b.shape = rand_shape(g)
	for &e in b.items { e = rand_item(g) }
	b.shapes = make([]Test_Shape, rand.uint32(g) % 9, context.temp_allocator)
	for &e in b.shapes { e = rand_shape(g) }
	b.flags = transmute(bit_set[Test_Flag; u8])u8(rand.uint32(g) & 0x1f)
	b.alive = rand.uint32(g) & 1 == 1
	b.heat = transmute(f32)rand.uint32(g)
	b.score = i32(rand.uint32(g))
	b.yaw = f(g, 0, 6.28)
	return b
}

@(private = "file")
rand_msg :: proc(g: rand.Generator) -> Msg_Msg {
	switch rand.uint32(g) % 3 {
	case 0: return rand_purchase(g)
	case 1: return rand_chat(g)
	}
	return rand_bulk(g)
}

// ---- Helpers ----

// Every batch the messages encode to.
@(private = "file")
encode :: proc(c: Codec, msgs: []Msg_Msg) -> (batches: [][]u8, ok: bool) {
	r := rig_make(c)
	defer rig_free(r)
	ok = true
	for m in msgs { ok &= msg_msg_put(&r.o, m) }
	ok &= msg_flush(&r.o)
	out := make([][]u8, len(r.sink.batches), context.temp_allocator)
	for b, i in r.sink.batches { out[i] = slice.clone(b, context.temp_allocator) }
	return out, ok
}

@(private = "file")
same_batches :: proc(a, b: [][]u8) -> bool {
	if len(a) != len(b) { return false }
	for x, i in a { if !slice.equal(x, b[i]) { return false } }
	return true
}

@(private = "file")
Arena_Rig :: struct {
	mem:   []u8,
	a:     Msg_Arena,
}

GUARD :: 64

@(private = "file")
arena_make :: proc(size: int) -> Arena_Rig {
	r: Arena_Rig
	r.mem = make([]u8, size + 2 * GUARD)
	slice.fill(r.mem, 0xa5)
	r.a.buf = r.mem[GUARD:][:size]
	return r
}

@(private = "file")
guards_ok :: proc(r: ^Arena_Rig) -> bool {
	for b in r.mem[:GUARD] { if b != 0xa5 { return false } }
	for b in r.mem[len(r.mem) - GUARD:] { if b != 0xa5 { return false } }
	return true
}

@(private = "file")
in_arena :: proc(r: ^Arena_Rig, p: rawptr, n: int) -> bool {
	if n == 0 { return true }
	lo := uintptr(raw_data(r.a.buf))
	at := uintptr(p)
	return at >= lo && at + uintptr(n) <= lo + uintptr(r.a.used)
}

@(private = "file")
payload_in :: proc(r: ^Arena_Rig, p: Test_Payload) -> bool {
	if c, is_chat := p.(Test_Chat); is_chat { return in_arena(r, raw_data(c.text), len(c.text)) }
	return true
}

// Every string and slice of a decoded message points into the arena's used part.
@(private = "file")
msg_in_arena :: proc(r: ^Arena_Rig, m: Msg_Msg) -> bool {
	switch v in m {
	case Test_Purchase: return in_arena(r, raw_data(v.sku), len(v.sku))
	case Test_Chat: return in_arena(r, raw_data(v.text), len(v.text))
	case Test_Bulk:
		ok := in_arena(r, raw_data(v.ids), len(v.ids) * size_of(Test_Id))
		ok &= in_arena(r, raw_data(v.blob), len(v.blob))
		ok &= in_arena(r, raw_data(v.shapes), len(v.shapes) * size_of(Test_Shape))
		ok &= payload_in(r, v.payload) && payload_in(r, v.need)
		return ok
	}
	return false
}

// Smallest-three is not byte-canonical: when two components are near equal, the one decode makes
// largest can differ from the one encode dropped, and the next encode drops the other. Two lists
// match if they encode alike with each quaternion set to 1, and each quaternion pair is within
// one quantization step.
@(private = "file")
same_but_quats :: proc(c: Codec, a, b: []Msg_Msg) -> bool {
	if len(a) != len(b) { return false }
	a2 := slice.clone(a, context.temp_allocator)
	b2 := slice.clone(b, context.temp_allocator)
	for i in 0 ..< len(a) {
		x, xb := &a2[i].(Test_Bulk)
		y, yb := &b2[i].(Test_Bulk)
		if xb != yb { return false }
		if !xb { continue }
		d := x.rot.w * y.rot.w + x.rot.x * y.rot.x + x.rot.y * y.rot.y + x.rot.z * y.rot.z
		if abs(d) < 1 - 1e-4 { return false }
		x.rot, y.rot = 1, 1
	}
	ea, _ := encode(c, a2)
	eb, _ := encode(c, b2)
	return same_batches(ea, eb)
}

@(private = "file")
zeroed :: proc(p: rawptr, n: int) -> bool {
	for b in ([^]u8)(p)[:n] { if b != 0 { return false } }
	return true
}

// ---- Tests ----

@(test)
msg_round_trip :: proc(t: ^testing.T) {
	c := codec_of(t, msg_codec)
	testing.expect_value(t, c.msgs.count, 3)
	testing.expect_value(t, c.msgs.id_bits, 2)
	testing.expect(t, c.kinds == nil)
	msg_logs = 0
	p := Test_Purchase{item = 417, count = 12, price = 99.99, sku = "BLADE-€-07"}
	ch := Test_Chat{text = "gg, rematch? 𝄞", team = .Green}
	b := Test_Bulk{ids = {{1}, {4095}, {77}}, blob = {1, 2, 3, 250}, pos = {3, -4, 12}, payload = nil, need = Test_Chat{text = "x", team = .Blue}, shape = Test_Id{9}, items = {{.Red, -100}, {.Blue, 0}, {.Green, 100}}, shapes = {Test_Item{.Blue, 5}, Test_Id{3}}, flags = {.Boost, .Stunned}, alive = true, heat = -2.5, score = -123456789, yaw = 1.5}
	b.rot = quaternion(w = 0.5, x = 0.5, y = -0.5, z = 0.5)
	batches, ok := encode(c, {p, ch, b})
	testing.expect(t, ok)
	testing.expect_value(t, len(batches), 1)
	out: [8]Msg_Msg
	ar := arena_make(MSG_MSG_ARENA)
	defer delete(ar.mem)
	st: Msg_Stats
	n, f := msg_msg_decode(&c, batches[0], out[:], &ar.a, &st)
	testing.expect_value(t, f, Fault.None)
	testing.expect_value(t, n, 3)
	testing.expect_value(t, st.messages, 3)
	dp := out[0].(Test_Purchase)
	testing.expect_value(t, dp.item, 417)
	testing.expect_value(t, dp.count, 12)
	testing.expect(t, abs(dp.price - 99.99) < 0.006)
	testing.expect_value(t, dp.sku, "BLADE-€-07")
	dc := out[1].(Test_Chat)
	testing.expect_value(t, dc.text, ch.text)
	testing.expect_value(t, dc.team, Test_Team.Green)
	db := out[2].(Test_Bulk)
	testing.expect(t, slice.equal(db.ids, b.ids))
	testing.expect(t, slice.equal(db.blob, b.blob))
	for k in 0 ..< 3 { testing.expect(t, abs(db.pos[k] - b.pos[k]) < 0.006) }
	testing.expect(t, abs(db.rot.w - 0.5) < 1e-3 && abs(db.rot.y + 0.5) < 1e-3)
	testing.expect(t, db.payload == nil)
	testing.expect_value(t, db.need.(Test_Chat).text, "x")
	testing.expect_value(t, db.shape.(Test_Id).id, 9)
	testing.expect(t, db.items == b.items)
	testing.expect_value(t, len(db.shapes), 2)
	testing.expect_value(t, db.shapes[0].(Test_Item).amount, 5)
	testing.expect_value(t, db.shapes[1].(Test_Id).id, 3)
	testing.expect(t, db.flags == b.flags && db.alive && db.heat == -2.5 && db.score == -123456789)
	testing.expect(t, abs(db.yaw - 1.5) < 0.001)
	testing.expect(t, guards_ok(&ar))
	testing.expect_value(t, msg_logs, 0)
	free_all(context.temp_allocator)
}

// Valid batches decode, and encode again to the same bytes.
@(test)
msg_byte_exact :: proc(t: ^testing.T) {
	c := codec_of(t, msg_codec)
	r := rand.create(11)
	g := rand.default_random_generator(&r)
	ar := arena_make(MSG_MSG_ARENA)
	defer delete(ar.mem)
	out: [MSG_BATCH_MAX]Msg_Msg
	for _ in 0 ..< 2000 {
		msgs := make([]Msg_Msg, 1 + rand.uint32(g) % 6, context.temp_allocator)
		for &m in msgs { m = rand_msg(g) }
		batches, ok := encode(c, msgs)
		testing.expect(t, ok)
		got: [dynamic]Msg_Msg
		got.allocator = context.temp_allocator
		ar.a.used = 0
		for bt in batches {
			st: Msg_Stats
			n, f := msg_msg_decode(&c, bt, out[:], &ar.a, &st)
			if !testing.expect_value(t, f, Fault.None) { return }
			for m in out[:n] { append(&got, m) }
		}
		testing.expect_value(t, len(got), len(msgs))
		again, _ := encode(c, got[:])
		if !testing.expect(t, same_batches(batches, again)) { return }
		free_all(context.temp_allocator)
	}
}

// A batch of MSG_BATCH_BYTES, packed with the messages that take the most arena per bit, decodes
// in MSG_ARENA: a valid peer never meets Space.
@(test)
msg_arena_bound :: proc(t: ^testing.T) {
	c := codec_of(t, msg_codec)
	fill :: proc(t: ^testing.T, c: Codec, m: Msg_Msg) {
		r := rig_make(c)
		defer rig_free(r)
		for r.o.count < MSG_BATCH_MAX && len(r.sink.batches) == 0 { testing.expect(t, msg_msg_put(&r.o, m)) }
		testing.expect(t, msg_flush(&r.o))
		cc := c
		ar := arena_make(MSG_MSG_ARENA)
		defer delete(ar.mem)
		out := make([]Msg_Msg, MSG_BATCH_MAX)
		defer delete(out)
		for bt in r.sink.batches {
			ar.a.used = 0
			st: Msg_Stats
			n, f := msg_msg_decode(&cc, bt, out, &ar.a, &st)
			testing.expect_value(t, f, Fault.None)
			testing.expect(t, n > 0)
			testing.expect(t, ar.a.used <= MSG_MSG_ARENA)
		}
	}
	fill(t, c, Test_Purchase{item = 1, count = 1, sku = "0123456789abcdef0123456789abcdef"})
	fill(t, c, Test_Chat{text = "a"})
	many := make([]Test_Id, 64)
	defer delete(many)
	shapes := [8]Test_Shape{Test_Id{}, Test_Id{}, Test_Id{}, Test_Id{}, Test_Id{}, Test_Id{}, Test_Id{}, Test_Id{}}
	fill(t, c, Test_Bulk{ids = many, shapes = shapes[:], need = Test_Item{}, shape = Test_Id{}, rot = 1})
	fill(t, c, Test_Bulk{ids = many[:1], shapes = shapes[:1], need = Test_Item{}, shape = Test_Id{}, rot = 1})
	// One message alone, at its largest.
	big := Test_Bulk{ids = many, blob = make([]u8, 3000), shapes = shapes[:], need = Test_Chat{text = string(make([]u8, 200))}, shape = Test_Id{}, rot = 1}
	defer delete(big.blob)
	defer delete(big.need.(Test_Chat).text)
	batches, ok := encode(c, {big})
	testing.expect(t, ok)
	testing.expect_value(t, len(batches), 1)
	testing.expect(t, len(batches[0]) > MSG_BATCH_BYTES)
	ar := arena_make(MSG_MSG_ARENA)
	defer delete(ar.mem)
	out: [4]Msg_Msg
	st: Msg_Stats
	n, f := msg_msg_decode(&c, batches[0], out[:], &ar.a, &st)
	testing.expect_value(t, f, Fault.None)
	testing.expect_value(t, n, 1)
	testing.expect(t, ar.a.used <= MSG_MSG_MAX_ARENA)
	free_all(context.temp_allocator)
}

// Many messages split into batches of at most MSG_BATCH_BYTES, in order; a message too large for a
// batch goes alone, after the batch before it.
@(test)
msg_batches :: proc(t: ^testing.T) {
	c := codec_of(t, msg_codec)
	r := rig_make(c)
	defer rig_free(r)
	for i in 0 ..< 300 { testing.expect(t, msg_msg_put(&r.o, Test_Purchase{item = u16(i), count = 1, sku = "abcdefgh"})) }
	big := make([]u8, 2500)
	defer delete(big)
	testing.expect(t, msg_msg_put(&r.o, Test_Bulk{blob = big, need = Test_Item{}, shape = Test_Id{}, rot = 1}))
	testing.expect(t, msg_msg_put(&r.o, Test_Purchase{item = 999, count = 1}))
	testing.expect(t, msg_flush(&r.o))
	testing.expect(t, msg_flush(&r.o)) // nothing open: no batch
	testing.expect(t, len(r.sink.batches) >= 4)
	ar := arena_make(MSG_MSG_ARENA)
	defer delete(ar.mem)
	out: [MSG_BATCH_MAX]Msg_Msg
	next := 0
	saw_big := false
	for bt, bi in r.sink.batches {
		if len(bt) > MSG_BATCH_BYTES { testing.expect_value(t, bi, len(r.sink.batches) - 2) }
		ar.a.used = 0
		st: Msg_Stats
		n, f := msg_msg_decode(&c, bt, out[:], &ar.a, &st)
		testing.expect_value(t, f, Fault.None)
		for m in out[:n] {
			switch v in m {
			case Test_Purchase:
				if next < 300 { testing.expect_value(t, int(v.item), next); next += 1 } else { testing.expect(t, saw_big && v.item == 999); next += 1 }
			case Test_Bulk:
				testing.expect_value(t, next, 300)
				testing.expect_value(t, len(v.blob), 2500)
				saw_big = true
			case Test_Chat:
				testing.fail(t)
			}
		}
	}
	testing.expect_value(t, next, 301)
	// A failed send is reported.
	r.sink.fail = true
	testing.expect(t, msg_msg_put(&r.o, Test_Purchase{count = 1}))
	testing.expect(t, !msg_flush(&r.o))
}

// A send that is refused loses nothing: the open batch stays, and the message that needed the send
// is not taken. Each message is queued again until it is, flushes refused in between: the batches
// are to the byte those of a sender that is never refused. Small messages, a batch full by count,
// and messages staged, that split a batch, or that go alone.
@(test)
msg_send_refused :: proc(t: ^testing.T) {
	c := codec_of(t, msg_codec)
	rs := rand.create(21)
	g := rand.default_random_generator(&rs)
	r := rig_make(c)
	defer rig_free(r)
	msgs := make([]Msg_Msg, 1400, context.temp_allocator)
	refused, lone := 0, 0
	for &m, i in msgs {
		switch {
		case i < 600: m = Test_Chat{team = Test_Team(i % 3)}
		case i % 50 < 2: m = Test_Bulk{blob = make([]u8, 2500 + i / 4, context.temp_allocator), need = Test_Item{}, shape = Test_Id{}, rot = 1}
		case: m = rand_msg(g)
		}
		taken := false
		for tries := 0; !taken; tries += 1 {
			if tries == 200 { testing.expectf(t, false, "message %d never taken", i); return }
			count, n, at := r.o.count, len(r.sink.batches), bits.written(&r.o.w)
			r.sink.fail = true
			testing.expect_value(t, msg_flush(&r.o), count == 0)
			r.sink.fail = rand.uint32(g) % 4 != 0
			taken = msg_msg_put(&r.o, m)
			if taken { continue }
			refused += 1
			testing.expect(t, r.sink.fail && len(r.sink.batches) == n)
			testing.expect(t, r.o.count == count && bits.written(&r.o.w) == at)
			lone += int(count == 0)
		}
	}
	r.sink.fail = false
	testing.expect(t, msg_flush(&r.o))
	want, ok := encode(c, msgs)
	testing.expect(t, ok)
	testing.expectf(t, same_batches(r.sink.batches[:], want), "%d batches, %d without a refusal", len(r.sink.batches), len(want))
	testing.expectf(t, refused > 100 && lone > 10, "%d refused, %d of them a message alone", refused, lone)
	free_all(context.temp_allocator)
}

// Small messages fill a batch by count before bytes: each batch stops at MSG_BATCH_MAX and decodes.
@(test)
msg_batch_count :: proc(t: ^testing.T) {
	c := codec_of(t, msg_codec)
	r := rig_make(c)
	defer rig_free(r)
	N :: 3 * MSG_BATCH_MAX + 1
	for i in 0 ..< N { testing.expect(t, msg_msg_put(&r.o, Test_Chat{team = Test_Team(i % 3)})) }
	testing.expect(t, msg_flush(&r.o))
	testing.expect_value(t, len(r.sink.batches), 4)
	ar := arena_make(MSG_MSG_ARENA)
	defer delete(ar.mem)
	out: [MSG_BATCH_MAX]Msg_Msg
	next := 0
	for bt in r.sink.batches {
		ar.a.used = 0
		st: Msg_Stats
		n, f := msg_msg_decode(&c, bt, out[:], &ar.a, &st)
		testing.expect_value(t, f, Fault.None)
		for m in out[:n] {
			v, is_chat := m.(Test_Chat)
			testing.expect(t, is_chat && v.team == Test_Team(next % 3) && v.text == "")
			next += 1
		}
	}
	testing.expect_value(t, next, N)
}

// Encode clamps out-of-range numbers (logged once per field) and refuses what decode would refuse.
@(test)
msg_encode_refuses :: proc(t: ^testing.T) {
	c := codec_of(t, msg_codec)
	r := rig_make(c)
	defer rig_free(r)
	msg_logs = 0
	testing.expect(t, msg_msg_put(&r.o, Test_Purchase{item = 5000, count = 0, price = -3}))
	testing.expect_value(t, r.lg.clamped, 3)
	testing.expect_value(t, msg_logs, 3)
	testing.expect(t, msg_msg_put(&r.o, Test_Purchase{item = 5000, count = 1}))
	testing.expect_value(t, r.lg.clamped, 4)
	testing.expect_value(t, msg_logs, 3)
	count := r.o.count
	at := bits.written(&r.o.w)
	bad := [?]Msg_Msg{
		Test_Purchase{count = 1, price = math.nan_f32()},
		Test_Purchase{count = 1, sku = "0123456789abcdef0123456789abcdef!"},
		Test_Chat{text = "\xff\xfe"},
		Test_Bulk{ids = make([]Test_Id, 65, context.temp_allocator), need = Test_Item{}, shape = Test_Id{}, rot = 1},
		Test_Bulk{need = nil, shape = Test_Id{}, rot = 1},
		Test_Bulk{need = Test_Item{}, shape = Test_Id{}, rot = 0},
		Test_Bulk{need = Test_Item{}, shape = Test_Id{}, rot = 1, pos = {math.inf_f32(1), 0, 0}},
	}
	for m, i in bad {
		testing.expectf(t, !msg_msg_put(&r.o, m), "bad message %d was queued", i)
	}
	testing.expect_value(t, r.lg.refused, len(bad))
	testing.expect_value(t, r.o.count, count)
	testing.expect_value(t, bits.written(&r.o.w), at)
	// A norm<= vector past its bound is scaled onto it.
	testing.expect(t, msg_msg_put(&r.o, Test_Bulk{need = Test_Item{}, shape = Test_Id{}, rot = 1, pos = {90, 90, 0}}))
	testing.expect(t, msg_flush(&r.o))
	ar := arena_make(MSG_MSG_ARENA)
	defer delete(ar.mem)
	out: [8]Msg_Msg
	st: Msg_Stats
	n, f := msg_msg_decode(&c, r.sink.batches[0], out[:], &ar.a, &st)
	testing.expect_value(t, f, Fault.None)
	testing.expect_value(t, n, 3)
	testing.expect_value(t, out[0].(Test_Purchase).item, 999)
	testing.expect_value(t, out[0].(Test_Purchase).count, 1)
	pos := out[2].(Test_Bulk).pos
	testing.expect(t, math.sqrt(pos.x * pos.x + pos.y * pos.y) <= 50.0001)
	free_all(context.temp_allocator)
}

// A vector past a norm<= limit is refused, the whole batch with it (norm_splice). {50, 0.08} is the
// shortest on this grid that f32 rounding cannot account for: {50, 0.07} is 0.98e-6 past 50.
@(test)
msg_norm_past_limit :: proc(t: ^testing.T) {
	c := codec_of(t, msg_codec)
	batch :: proc(t: ^testing.T, c: Codec, pos: [3]f32) -> []u8 {
		b, ok := encode(c, {Test_Bulk{need = Test_Item{}, shape = Test_Id{}, rot = 1, pos = pos}})
		testing.expect(t, ok && len(b) == 1)
		return b[0]
	}
	fault :: proc(c: ^Codec, pkt: []u8) -> Fault {
		mem := make([]u8, MSG_MSG_ARENA, context.temp_allocator)
		a := Msg_Arena{buf = mem}
		out: [8]Msg_Msg
		st: Msg_Stats
		_, f := msg_msg_decode(c, pkt, out[:], &a, &st)
		return f
	}
	ma, mb, mz := batch(t, c, {50, 0, 0}), batch(t, c, {49.99, 0, 0}), batch(t, c, {49.99, 0.08, 0})
	testing.expect_value(t, fault(&c, ma), Fault.None)
	testing.expect_value(t, fault(&c, mb), Fault.None)
	testing.expect_value(t, fault(&c, mz), Fault.None)
	testing.expect_value(t, fault(&c, norm_splice(t, ma, mb, mz)), Fault.Range)
	free_all(context.temp_allocator)
}

// Hand-built packets for the --no-shuffle codec: ids 2 bits (Purchase 0, Chat 1, Wrap 2); Purchase
// is item 10 bits, count - 1 7 bits, price 20 bits, sku length 6 bits and bytes; Chat is text length
// 8 bits and bytes, team 2 bits; Wrap is p's tag 2 bits (Item 0, Chat 1, nil 2) and s's 1 bit.
@(test)
msg_decode_faults :: proc(t: ^testing.T) {
	c := codec_of(t, plainmsg_codec)
	Pk :: struct { buf: [64]u8, w: bits.Writer }
	start :: proc(p: ^Pk) { p.w = bits.writer(p.buf[:]) }
	put :: proc(p: ^Pk, v: u32, n: uint) { bits.put(&p.w, v, n) }
	purchase :: proc(p: ^Pk, item, count: u32, sku: string) {
		put(p, 1, 1); put(p, 0, 2)
		put(p, item, 10); put(p, count, 7); put(p, 0, 20); put(p, u32(len(sku)), 6)
		for b in transmute([]u8)sku { put(p, u32(b), 8) }
	}
	end :: proc(p: ^Pk, extra: int = 0) -> []u8 {
		put(p, 0, 1)
		n, _ := bits.finish(&p.w)
		return p.buf[:n + extra]
	}
	out: [3]Plainmsg_Msg
	ar := arena_make(PLAINMSG_MSG_ARENA)
	defer delete(ar.mem)
	st: Msg_Stats
	check :: proc(t: ^testing.T, c: ^Codec, data: []u8, out: []Plainmsg_Msg, ar: ^Arena_Rig, st: ^Msg_Stats, want: Fault, loc := #caller_location) {
		ar.a.used = 3
		n, f := plainmsg_msg_decode(c, data, out, &ar.a, st)
		testing.expect_value(t, f, want, loc)
		if want != .None {
			testing.expect_value(t, n, 0, loc)
			testing.expect_value(t, ar.a.used, 3, loc)
			testing.expect(t, zeroed(raw_data(out), len(out) * size_of(Plainmsg_Msg)), loc = loc)
		}
	}
	p: Pk
	start(&p); purchase(&p, 5, 3, "ok")
	check(t, &c, end(&p), out[:], &ar, &st, .None)
	start(&p); purchase(&p, 5, 3, "ok"); purchase(&p, 1000, 3, "")
	check(t, &c, end(&p), out[:], &ar, &st, .Range)
	start(&p); purchase(&p, 5, 99, "")
	check(t, &c, end(&p), out[:], &ar, &st, .Range)
	start(&p); purchase(&p, 5, 1, "")
	put(&p, 1, 1); put(&p, 3, 2) // id 3
	check(t, &c, end(&p), out[:], &ar, &st, .Id)
	// sku length 33 of max 32.
	start(&p); put(&p, 1, 1); put(&p, 0, 2); put(&p, 0, 17); put(&p, 0, 20); put(&p, 33, 6)
	check(t, &c, end(&p), out[:], &ar, &st, .Length)
	start(&p); purchase(&p, 5, 3, "\xc3\x28")
	check(t, &c, end(&p), out[:], &ar, &st, .Utf8)
	// The packet ends inside the sku.
	start(&p); purchase(&p, 5, 3, "abcdefgh")
	d := end(&p)
	check(t, &c, d[:len(d) - 3], out[:], &ar, &st, .Truncated)
	check(t, &c, nil, out[:], &ar, &st, .Truncated)
	// A length that the rest of the packet cannot hold.
	start(&p); put(&p, 1, 1); put(&p, 0, 2); put(&p, 0, 17); put(&p, 0, 20); put(&p, 30, 6)
	check(t, &c, end(&p), out[:], &ar, &st, .Truncated)
	// Padding: one zero byte past the end, or a padding bit set.
	start(&p); purchase(&p, 5, 3, "")
	check(t, &c, end(&p, 1), out[:], &ar, &st, .Trailing)
	start(&p); purchase(&p, 5, 3, "")
	put(&p, 0, 1); put(&p, 1, 1)
	n, _ := bits.finish(&p.w)
	check(t, &c, p.buf[:n], out[:], &ar, &st, .Trailing)
	// Empty, and more messages than out holds.
	check(t, &c, []u8{0}, out[:], &ar, &st, .Length)
	start(&p); for _ in 0 ..< 4 { purchase(&p, 5, 3, "") }
	check(t, &c, end(&p), out[:], &ar, &st, .Length)
	// A union tag past the variants: p's tag 3.
	start(&p); put(&p, 1, 1); put(&p, 2, 2); put(&p, 3, 2); put(&p, 0, 1); put(&p, 0, 12)
	check(t, &c, end(&p), out[:], &ar, &st, .Tag)
	// Wrap{p = nil, s = Test_Id{7}}.
	start(&p); put(&p, 1, 1); put(&p, 2, 2); put(&p, 2, 2); put(&p, 1, 1); put(&p, 7, 12)
	check(t, &c, end(&p), out[:], &ar, &st, .None)
	testing.expect(t, out[0].(Test_Wrap).p == nil)
	testing.expect_value(t, out[0].(Test_Wrap).s.(Test_Id).id, 7)
	// An enum index past its values: team 3.
	start(&p); put(&p, 1, 1); put(&p, 1, 2); put(&p, 0, 8); put(&p, 3, 2)
	check(t, &c, end(&p), out[:], &ar, &st, .Range)
	// The arena runs out: a refused batch gives back what it took.
	small := arena_make(8)
	defer delete(small.mem)
	start(&p); purchase(&p, 5, 3, "four"); purchase(&p, 5, 3, "fives")
	check(t, &c, end(&p), out[:], &small, &st, .Space)
	testing.expect(t, guards_ok(&small))
	testing.expect_value(t, st.faults[.Space], 1)
	testing.expect_value(t, st.batches, 2)
}

// One message type: its id takes 0 bits.
@(test)
msg_one_type :: proc(t: ^testing.T) {
	c := codec_of(t, one_codec)
	testing.expect_value(t, c.msgs.id_bits, 0)
	testing.expect_value(t, ONE_MSG_ID_BITS, 0)
	r := rig_make(c)
	defer rig_free(r)
	testing.expect(t, one_msg_put(&r.o, Test_Purchase{item = 3, count = 4, price = 5, sku = "z"}))
	testing.expect(t, one_msg_put(&r.o, Test_Purchase{item = 6, count = 7}))
	msg_logs = 0
	testing.expect(t, !one_msg_put(&r.o, nil))
	testing.expect_value(t, msg_logs, 1)
	testing.expect(t, msg_flush(&r.o))
	ar := arena_make(ONE_MSG_ARENA)
	defer delete(ar.mem)
	out: [4]One_Msg
	st: Msg_Stats
	n, f := one_msg_decode(&c, r.sink.batches[0], out[:], &ar.a, &st)
	testing.expect_value(t, f, Fault.None)
	testing.expect_value(t, n, 2)
	testing.expect_value(t, out[0].(Test_Purchase).sku, "z")
	testing.expect_value(t, out[1].(Test_Purchase).count, 7)
}

// Another seed puts the same messages in other bytes, and the build hashes differ.
@(test)
msg_seeds_differ :: proc(t: ^testing.T) {
	a := codec_of(t, msg_codec)
	b := codec_of(t, msgseed_codec)
	testing.expect(t, MSG_BUILD_HASH != MSGSEED_BUILD_HASH)
	p := Test_Purchase{item = 417, count = 12, price = 99.99, sku = "BLADE"}
	ra, rb := rig_make(a), rig_make(b)
	defer rig_free(ra)
	defer rig_free(rb)
	testing.expect(t, msg_msg_put(&ra.o, p) && msg_flush(&ra.o))
	testing.expect(t, msgseed_msg_put(&rb.o, p) && msg_flush(&rb.o))
	testing.expect(t, !slice.equal(ra.sink.batches[0], rb.sink.batches[0]))
	ar := arena_make(MSGSEED_MSG_ARENA)
	defer delete(ar.mem)
	out: [4]Msgseed_Msg
	st: Msg_Stats
	n, f := msgseed_msg_decode(&b, rb.sink.batches[0], out[:], &ar.a, &st)
	testing.expect_value(t, f, Fault.None)
	testing.expect_value(t, n, 1)
	testing.expect_value(t, out[0].(Test_Purchase).sku, "BLADE")
}

// Random and mutated packets: decode never reads or writes outside the packet, out and the arena;
// a refused batch leaves out zeroed and the arena as it was; an accepted one is a fixed point
// (decode(encode(m)) encodes to the bytes encode(m) did).
@(test)
msg_fuzz :: proc(t: ^testing.T) {
	c := codec_of(t, msg_codec)
	r := rand.create(0x6d7a)
	g := rand.default_random_generator(&r)
	ar := arena_make(MSG_MSG_ARENA)
	defer delete(ar.mem)
	slots := make([]Msg_Msg, 10)
	defer delete(slots)
	out := slots[1:9]
	pkt := make([dynamic]u8)
	defer delete(pkt)
	accepted, refused := 0, 0
	for iter in 0 ..< 100_000 {
		clear(&pkt)
		switch rand.uint32(g) % 4 {
		case 0:
			for _ in 0 ..< rand.uint32(g) % 200 { append(&pkt, u8(rand.uint32(g))) }
		case:
			msgs := make([]Msg_Msg, 1 + rand.uint32(g) % 4, context.temp_allocator)
			for &m in msgs { m = rand_msg(g) }
			batches, _ := encode(c, msgs)
			append(&pkt, ..batches[rand.uint32(g) % u32(len(batches))])
			switch rand.uint32(g) % 4 {
			case 0:
			case 1:
				for _ in 0 ..< 1 + rand.uint32(g) % 4 {
					i := rand.uint32(g) % u32(len(pkt) * 8)
					pkt[i / 8] ~= u8(1) << (i % 8)
				}
			case 2:
				resize(&pkt, int(rand.uint32(g) % u32(len(pkt) + 1)))
			case 3:
				for _ in 0 ..< 1 + rand.uint32(g) % 3 { append(&pkt, u8(rand.uint32(g))) }
			}
		}
		data := exact_copy(pkt[:])
		defer delete(data, runtime.heap_allocator())
		ar.a.used = int(rand.uint32(g) % 8)
		mark := ar.a.used
		st: Msg_Stats
		n, f := msg_msg_decode(&c, data, out, &ar.a, &st)
		if !testing.expect(t, guards_ok(&ar)) { return }
		if !testing.expect(t, zeroed(&slots[0], size_of(Msg_Msg)) && zeroed(&slots[9], size_of(Msg_Msg))) { return }
		if !testing.expect(t, slice.equal(data, pkt[:])) { return }
		if f != .None {
			refused += 1
			if !testing.expectf(t, n == 0 && ar.a.used == mark && zeroed(raw_data(out), len(out) * size_of(Msg_Msg)), "iter %d: refused batch left state", iter) { return }
		} else {
			accepted += 1
			for m in out[:n] { if !testing.expect(t, msg_in_arena(&ar, m)) { return } }
			once, ok1 := encode(c, out[:n])
			testing.expect(t, ok1)
			got: [dynamic]Msg_Msg
			got.allocator = context.temp_allocator
			ar2 := arena_make(MSG_MSG_ARENA)
			for bt in once {
				st2: Msg_Stats
				o2 := make([]Msg_Msg, MSG_BATCH_MAX, context.temp_allocator)
				k, f2 := msg_msg_decode(&c, bt, o2, &ar2.a, &st2)
				if !testing.expectf(t, f2 == .None, "iter %d: re-encoded batch refused: %v", iter, f2) { delete(ar2.mem); return }
				for m in o2[:k] { append(&got, m) }
			}
			twice, _ := encode(c, got[:])
			fixed := same_batches(once, twice) || same_but_quats(c, out[:n], got[:])
			delete(ar2.mem)
			if !testing.expectf(t, fixed, "iter %d: not a fixed point", iter) { return }
			mem.zero(raw_data(out), len(out) * size_of(Msg_Msg))
		}
		free_all(context.temp_allocator)
	}
	testing.expect(t, accepted > 1000 && refused > 1000)
}

// The put fast path's lane forms match the field-by-field put: mq_f32 agrees with quant_f32 and
// flags exactly what it would clamp or refuse.
@(test)
msg_fast_lanes :: proc(t: ^testing.T) {
	r := rand.create(5)
	g := rand.default_random_generator(&r)
	xs := [?]f32{-4096, -4096.004, -4095.995, 4096, 4096.004, 4095.995, 0, -0.0, math.nan_f32(), math.inf_f32(1), math.inf_f32(-1), 1e30, -1e30}
	check :: proc(t: ^testing.T, x: f32) {
		k, bad := mq_f32(x, -4096.0, 100.0, 819201, 476215, false)
		q, clamped := quant_f32(x, -4096.0, 100.0, 819201, false)
		testing.expectf(t, bad == (clamped || !is_finite(x)), "%v: bad %v, clamped %v", x, bad, clamped)
		if !bad { testing.expectf(t, k == u64(abs_enc(q, 819201, 476215)), "%v: %d", x, k) }
	}
	for x in xs { check(t, x) }
	for _ in 0 ..< 100000 { check(t, (rand.float32(g) - 0.5) * 8300) }
	// An Item past its range takes the fast path's fallback: clamped and counted, then decoded.
	c := codec_of(t, msg_codec)
	rg := rig_make(c)
	defer rig_free(rg)
	testing.expect(t, msg_msg_put(&rg.o, Test_Bulk{need = Test_Item{.Blue, 500}, shape = Test_Id{}, rot = 1, items = {{.Red, -101}, {.Green, 7}, {}}}))
	testing.expect_value(t, rg.lg.clamped, 2)
	testing.expect(t, msg_flush(&rg.o))
	ar := arena_make(MSG_MSG_ARENA)
	defer delete(ar.mem)
	out: [1]Msg_Msg
	st: Msg_Stats
	n, f := msg_msg_decode(&c, rg.sink.batches[0], out[:], &ar.a, &st)
	testing.expect_value(t, f, Fault.None)
	testing.expect_value(t, n, 1)
	b := out[0].(Test_Bulk)
	testing.expect_value(t, b.need.(Test_Item), Test_Item{.Blue, 100})
	testing.expect_value(t, b.items[0], Test_Item{.Red, -100})
	testing.expect_value(t, b.items[1], Test_Item{.Green, 7})
}
