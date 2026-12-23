package codec

import "base:runtime"
import "core:math/rand"
import "core:testing"
import "../bits"
import "../transport"

@(private = "file")
rand_input :: proc(g: rand.Generator, m: ^Test_Move, a: ^Test_Aim) {
	m.stick = {rand.float32(g) * 1.4 - 0.7, rand.float32(g) * 1.4 - 0.7}
	m.yaw = rand.float32(g) * 6.28
	m.keys = transmute(bit_set[Test_Flag; u16])u16(rand.uint32(g) & 0x1f)
	a.target = u16(rand.uint32(g) % 4096)
	a.fire = rand.uint32(g) & 1 == 1
}

@(private = "file")
Pair :: struct {
	move: Test_Move,
	aim:  Test_Aim,
}

// Inputs over a link that drops every third packet: with 4 copies a packet, the server has every
// tick, exactly as the client captured (written back) it; held inputs cost 1 bit a copy.
@(test)
input_round_trip :: proc(t: ^testing.T) {
	c, _ := test_codec()
	cl: Input_Client
	sv: Input_Server
	testing.expect(t, input_client_init(&cl, &c, context.allocator))
	testing.expect(t, input_server_init(&sv, &c, context.allocator))
	defer input_client_destroy(&cl)
	defer input_server_destroy(&sv)
	r := rand.create(21)
	g := rand.default_random_generator(&r)
	sent: [200]Pair
	p: Pair
	got: Pair
	for tick in u32(1) ..= 200 {
		if tick % 5 != 0 { rand_input(g, &p.move, &p.aim) } // else held
		testing.expect(t, input_client_capture(&cl, tick, {&p.move, &p.aim}))
		sent[tick - 1] = p
		pkt := input_client_encode(&cl, {tick - 1, 0})
		if tick % 3 == 0 { continue }
		ack, ok := input_server_take(&sv, pkt, tick)
		testing.expect(t, ok)
		testing.expect_value(t, ack, Ack{tick - 1, 0})
		if tick < 3 { continue }
		testing.expect(t, inputs_for(&sv, tick - 2, {&got.move, &got.aim}))
		testing.expectf(t, got == sent[tick - 3], "tick %d: %v != %v", tick - 2, got, sent[tick - 3])
	}
	testing.expect_value(t, sv.stats.missing, 0)
	testing.expect_value(t, sv.stats.malformed, 0)
	testing.expect(t, sv.stats.dup > 0)
	testing.expect_value(t, cl.capture.clamped + cl.capture.nonfinite, 0)

	// Four copies of one held input: the oldest in full, then 1 bit each.
	for tick in u32(201) ..= 204 { input_client_capture(&cl, tick, {&p.move, &p.aim}) }
	held := len(input_client_encode(&cl, {0, 0}))
	cl.redundancy = 1
	one := len(input_client_encode(&cl, {0, 0}))
	testing.expectf(t, held <= one + 1, "4 held copies %d B, one %d B", held, one) // 3 bits more
}

// A spectator has no inputs and still sends a packet each tick, for its ack.
@(test)
input_spectator :: proc(t: ^testing.T) {
	c, _ := test_codec()
	cl: Input_Client
	sv: Input_Server
	testing.expect(t, input_client_init(&cl, &c, context.allocator))
	testing.expect(t, input_server_init(&sv, &c, context.allocator))
	defer input_client_destroy(&cl)
	defer input_server_destroy(&sv)
	pkt := input_client_encode(&cl, {77, 0})
	testing.expect_value(t, len(pkt), 13)
	ack, ok := input_server_take(&sv, pkt, 80)
	testing.expect(t, ok)
	testing.expect_value(t, ack, Ack{77, 0})
	testing.expect_value(t, sv.stats.inputs, 0)
	got := Pair{move = {yaw = 3}}
	testing.expect(t, !inputs_for(&sv, 80, {&got.move, &got.aim}))
	testing.expect_value(t, got.move.yaw, 3) // before the first input, left as it is
}

// Filing: late, ahead and dup are counted; a missing tick repeats the last input.
@(test)
input_filing :: proc(t: ^testing.T) {
	c, _ := test_codec()
	cl: Input_Client
	sv: Input_Server
	testing.expect(t, input_client_init(&cl, &c, context.allocator, nil, 1))
	testing.expect(t, input_server_init(&sv, &c, context.allocator))
	defer input_client_destroy(&cl)
	defer input_server_destroy(&sv)
	p := Pair{move = {yaw = 1}, aim = {target = 9}}
	got: Pair
	input_client_capture(&cl, 10, {&p.move, &p.aim})
	pkt := input_client_encode(&cl, {0, 0})
	_, ok := input_server_take(&sv, pkt, 10)
	testing.expect(t, ok)
	input_server_take(&sv, pkt, 10)
	testing.expect_value(t, sv.stats.dup, 1)
	testing.expect(t, inputs_for(&sv, 10, {&got.move, &got.aim}))
	testing.expect_value(t, got.aim.target, 9)
	input_server_take(&sv, pkt, 10)
	testing.expect_value(t, sv.stats.late, 1)
	testing.expect(t, !inputs_for(&sv, 11, {&got.move, &got.aim}))
	testing.expect_value(t, got.aim.target, 9)
	testing.expect_value(t, sv.stats.missing, 1)
	p.aim.target = 10
	input_client_capture(&cl, 10 + INPUT_RING / 2 + 12, {&p.move, &p.aim})
	input_server_take(&sv, input_client_encode(&cl, {0, 0}), 11)
	testing.expect_value(t, sv.stats.ahead, 1)
	testing.expect_value(t, sv.stats.inputs, 1)
}

// The seen tick of an input is its packet's ack, held to the server's tick: the first copy's, not a
// later one's; a lost packet's input takes the ack that came with it; a repeat keeps the last one;
// a reset forgets it.
@(test)
input_seen_tick :: proc(t: ^testing.T) {
	c, _ := test_codec()
	cl: Input_Client
	sv: Input_Server
	testing.expect(t, input_client_init(&cl, &c, context.allocator, nil, 2))
	testing.expect(t, input_server_init(&sv, &c, context.allocator))
	defer input_client_destroy(&cl)
	defer input_server_destroy(&sv)
	p, got: Pair
	dst := [?]rawptr{&got.move, &got.aim}
	testing.expect_value(t, sv.seen_last, 0)
	// Per client tick: the ack it sends, whether the packet arrives, the seen tick expected.
	rows := [?]struct { ack: u32, arrives: bool, seen: u32 }{
		{0, true, 0}, {17, true, 17}, {18, true, 18}, {18, true, 18}, {19, false, 21},
		{21, true, 21}, {500, true, 40}, {22, true, 22},
	}
	for row, i in rows {
		input_client_capture(&cl, u32(41 + i), {&p.move, &p.aim})
		pkt := input_client_encode(&cl, {row.ack, 0})
		if !row.arrives { continue }
		_, ok := input_server_take(&sv, pkt, 40)
		testing.expect(t, ok)
	}
	for row, i in rows {
		testing.expect(t, inputs_for(&sv, u32(41 + i), dst[:]))
		testing.expect_value(t, sv.seen_last, row.seen)
	}
	testing.expect(t, !inputs_for(&sv, 60, dst[:]))
	testing.expect_value(t, sv.seen_last, 22)
	input_server_reset(&sv)
	testing.expect_value(t, sv.seen_last, 0)
}

// A packet that fails a check changes nothing: cut short, trailing bytes, a count past the newest
// tick, a count of 0 with a tick, a delta with an empty mask.
@(test)
input_refusals :: proc(t: ^testing.T) {
	c, _ := test_codec()
	cl: Input_Client
	sv: Input_Server
	testing.expect(t, input_client_init(&cl, &c, context.allocator))
	testing.expect(t, input_server_init(&sv, &c, context.allocator))
	defer input_client_destroy(&cl)
	defer input_server_destroy(&sv)
	p := Pair{move = {stick = {0.5, 0}}}
	for tick in u32(1) ..= 2 { input_client_capture(&cl, tick, {&p.move, &p.aim}) }
	pkt := input_client_encode(&cl, {5, 0})
	buf := make([]u8, len(pkt) + 1)
	defer delete(buf)
	copy(buf, pkt)
	bad: [16]u8
	refuse :: proc(t: ^testing.T, sv: ^Input_Server, pkt: []u8, fault: Fault, loc := #caller_location) {
		before := sv.stats.faults[fault]
		_, ok := input_server_take(sv, pkt, 2)
		testing.expect(t, !ok, loc = loc)
		testing.expect_value(t, sv.stats.faults[fault], before + 1, loc = loc)
	}
	refuse(t, &sv, buf[:len(pkt) - 1], .Truncated)
	buf[len(pkt)] = 0
	refuse(t, &sv, buf, .Range)
	// ack 0, mask 0, newest 1, count 2: a tick 0.
	w := bits.writer(bad[:])
	bits.put(&w, 0, 32); bits.put(&w, 0, 32); bits.put(&w, 1, 32); bits.put(&w, 2, 3)
	refuse(t, &sv, bad[:13], .Range)
	w = bits.writer(bad[:])
	bits.put(&w, 0, 32); bits.put(&w, 0, 32); bits.put(&w, 1, 32); bits.put(&w, 0, 3)
	refuse(t, &sv, bad[:13], .Range)
	// newest 2, count 2: an all-zero oldest (an empty mask), then a delta with an empty mask.
	testing.expect_value(t, c.input.fields, 5)
	w = bits.writer(bad[:])
	bits.put(&w, 0, 32); bits.put(&w, 0, 32); bits.put(&w, 2, 32); bits.put(&w, 2, 3)
	bits.put(&w, 0, 5); bits.put(&w, 0, 1); bits.put(&w, 0, 5)
	n, _ := bits.finish(&w)
	refuse(t, &sv, bad[:n], .Mask)
	testing.expect_value(t, sv.stats.inputs, 0)
	testing.expect_value(t, sv.stats.packets, 0)
	_, ok := input_server_take(&sv, pkt, 2)
	testing.expect(t, ok)
	testing.expect_value(t, sv.stats.inputs, 2)
}

// Mutated input packets (bit flips, cuts, random tails) before each valid one: no crash, and
// every input the server files is in range, whatever packet it came from.
@(test)
input_fuzz :: proc(t: ^testing.T) {
	// 8000 ticks of seed 202 reach a stick longer than 1 by less than a step.
	for s in ([?][2]u64{{23, 300}, {202, 8000}, {1, 2000}, {2, 2000}, {3, 2000}, {4, 2000}}) {
		if !input_fuzz_seed(t, s[0], u32(s[1])) { return }
	}
}

@(private = "file")
input_fuzz_seed :: proc(t: ^testing.T, seed: u64, ticks: u32) -> bool {
	c, _ := test_codec()
	cl: Input_Client
	sv: Input_Server
	testing.expect(t, input_client_init(&cl, &c, context.allocator))
	testing.expect(t, input_server_init(&sv, &c, context.allocator))
	defer input_client_destroy(&cl)
	defer input_server_destroy(&sv)
	r := rand.create(seed)
	g := rand.default_random_generator(&r)
	buf := make([]u8, input_max_bytes(&c) + 16)
	defer delete(buf)
	in_range :: proc(p: Pair) -> bool {
		s := p.move.stick
		return f64(s.x) * f64(s.x) + f64(s.y) * f64(s.y) <= 1.000002 && p.move.yaw >= 0 && p.move.yaw <= 6.2832 &&
			transmute(u16)p.move.keys < 32 && p.aim.target <= 4095
	}
	p, got: Pair
	accepted, wrong := 0, 0
	for tick in u32(1) ..= ticks {
		rand_input(g, &p.move, &p.aim)
		testing.expect(t, input_client_capture(&cl, tick, {&p.move, &p.aim}))
		pkt := input_client_encode(&cl, {tick - 1, 0})
		for v in 0 ..< 8 {
			n := len(pkt)
			copy(buf, pkt)
			switch v {
			case 0, 1, 2, 3:
				for _ in 0 ..= v { b := rand.int_max(n * 8, g); buf[b / 8] ~= 1 << uint(b % 8) }
			case 4, 5:
				n = rand.int_max(n, g)
			case 6:
				// The ack, its mask and the newest tick, then random bytes.
				n = rand.int_max(len(buf) - 12, g) + 12
				for &b in buf[12:n] { b = u8(rand.uint32(g)) }
			case 7:
				for &b in buf[12:n] { b = u8(rand.uint32(g)) }
			}
			data := exact_copy(buf[:n])
			_, ok := input_server_take(&sv, data, tick)
			delete(data, runtime.heap_allocator())
			if !ok { continue }
			accepted += 1
			for k in tick - min(tick - 1, 8) ..= tick + 8 {
				if inputs_for(&sv, k, {&got.move, &got.aim}) && !in_range(got) { wrong += 1 }
			}
		}
		_, ok := input_server_take(&sv, pkt, tick)
		_ = ok
	}
	return testing.expectf(t, wrong == 0 && accepted > 0 && sv.stats.malformed > 0, "seed %d: %d wrong, accepted %d, %v", seed, wrong, accepted, sv.stats)
}

// A codec with no input kind (a game whose clients only watch) still carries the ack: the
// packet is the spectator's; capture refuses, logged, and a packet with inputs is refused.
@(test)
input_no_kind :: proc(t: ^testing.T) {
	c, _ := test_codec()
	full := c
	c.input = {}
	@(static) logged: int
	logged = 0
	cl: Input_Client
	sv: Input_Server
	testing.expect(t, input_client_init(&cl, &c, context.allocator, proc(level: transport.Log_Level, msg: string) { logged += 1 }))
	testing.expect(t, input_server_init(&sv, &c, context.allocator))
	defer input_client_destroy(&cl)
	defer input_server_destroy(&sv)
	p: Pair
	testing.expect(t, !input_client_capture(&cl, 1, {&p.move, &p.aim}))
	testing.expect_value(t, logged, 1)
	ack, ok := input_server_take(&sv, input_client_encode(&cl, {12, 0}), 3)
	testing.expect(t, ok)
	testing.expect_value(t, ack, Ack{12, 0})
	testing.expect(t, !inputs_for(&sv, 3, {&p.move, &p.aim}))
	// A packet with an input, from a client whose codec has the kind.
	fc: Input_Client
	testing.expect(t, input_client_init(&fc, &full, context.allocator))
	defer input_client_destroy(&fc)
	testing.expect(t, input_client_capture(&fc, 1, {&p.move, &p.aim}))
	_, ok = input_server_take(&sv, input_client_encode(&fc, {1, 0}), 3)
	testing.expect(t, !ok)
	testing.expect_value(t, sv.stats.faults[.Range], 1)
}

// A slot whose last client sent a huge tick, reset for the next one: nothing of that tick may be
// left in the slack the next client steers its clock by, or it stops sending inputs.
@(test)
input_reset_forgets_newest :: proc(t: ^testing.T) {
	c, _ := test_codec()
	for old_tick in ([?]u32{0, 1010, 5_000, 0xffff_fff0}) {
		sv: Input_Server
		testing.expect(t, input_server_init(&sv, &c, context.allocator))
		defer input_server_destroy(&sv)
		move: Test_Move
		aim: Test_Aim
		if old_tick != 0 {
			old: Input_Client
			testing.expect(t, input_client_init(&old, &c, context.allocator))
			defer input_client_destroy(&old)
			testing.expect(t, input_client_capture(&old, old_tick, {&move, &aim}))
			_, ok := input_server_take(&sv, input_client_encode(&old, {0, 0}), 1000)
			testing.expect(t, ok)
		}
		input_server_reset(&sv)
		testing.expect_value(t, input_slack(&sv, 1001), SLACK_NONE)

		next: Input_Client
		testing.expect(t, input_client_init(&next, &c, context.allocator))
		defer input_client_destroy(&next)
		cl: Clock
		testing.expect(t, clock_init(&cl, 60))
		seen: Client // only newest and slack are read
		ran, fresh := 0, 0
		for i in 0 ..< 600 {
			now := u32(1001 + i)
			seen.newest = now
			seen.slack = input_slack(&sv, now)
			n := client_clock(&cl, &seen, i64(i + 1) * cl.period)
			for k in 0 ..< n {
				input_client_capture(&next, cl.tick - u32(n - 1 - k), {&move, &aim})
				ran += 1
			}
			if n > 0 { input_server_take(&sv, input_client_encode(&next, {0, 0}), now) }
			if inputs_for(&sv, now + 1, {&move, &aim}) { fresh += 1 }
		}
		testing.expectf(t, ran >= 595 && fresh >= 595, "after tick %d: ran %d ticks, %d server ticks had an input, of 600", old_tick, ran, fresh)
	}
}
