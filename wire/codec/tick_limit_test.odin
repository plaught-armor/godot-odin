package codec

import "core:mem"
import "core:testing"
import "core:time"
import "../transport"

// Ticks run to the last u32 and stop there: MAX is captured, sent, acked, predicted and replayed
// like any other tick. A loop over ticks that ends at MAX must not wait for a tick past it, so the
// tests here fail after some seconds, not never.

@(private)
MAX :: max(u32)

// Tests only: a server that captured nothing yet goes on from tick, as if it had run that long.
@(private)
server_start_at :: proc(s: ^Server, tick: u32) {
	assert(s.tick == 0, "server_start_at: the server runs already")
	s.tick = tick
	s.ring[tick % SNAP_RING].tick = tick
}

// Inputs filed while the server's tick plus the ring passes MAX: every one up to MAX is held and
// given, none counts as ahead. At a low tick, tick MAX is as far ahead as any other.
@(test)
limit_input_take :: proc(t: ^testing.T) {
	c, _ := test_codec()
	cl: Input_Client
	sv: Input_Server
	testing.expect(t, input_client_init(&cl, &c, context.allocator, nil, 1))
	testing.expect(t, input_server_init(&sv, &c, context.allocator))
	defer input_client_destroy(&cl)
	defer input_server_destroy(&sv)
	move, got: Test_Move
	aim, got_aim: Test_Aim
	LEAD :: 5
	for tick in u32(MAX - 70) ..= MAX {
		aim.target = u16(tick % 4096)
		testing.expect(t, input_client_capture(&cl, tick, {&move, &aim}))
		_, ok := input_server_take(&sv, input_client_encode(&cl, {0, 0}), tick - LEAD)
		testing.expect(t, ok)
	}
	testing.expect_value(t, sv.stats.ahead, 0)
	testing.expect_value(t, sv.stats.inputs, 71)
	for tick in u32(MAX - 31) ..= MAX {
		testing.expect(t, inputs_for(&sv, tick, {&got, &got_aim}))
		testing.expect_value(t, got_aim.target, u16(tick % 4096))
	}
	// Exactly half a ring ahead is held, one more is not, and MAX at a low tick is not.
	for now, i in ([3]u32{MAX - INPUT_RING / 2, MAX - INPUT_RING / 2 - 1, 7}) {
		input_server_reset(&sv)
		_, ok := input_server_take(&sv, input_client_encode(&cl, {0, 0}), now)
		testing.expect(t, ok)
		testing.expect_value(t, sv.stats.inputs, int(i == 0))
		testing.expect_value(t, sv.stats.ahead, int(i != 0))
	}
}

// Every snapshot up to MAX acked, by a client of either layout: a hold cap far below the ids there
// are tracks them one by one, no cap holds them as bits.
@(test)
limit_ack :: proc(t: ^testing.T) {
	testing.set_fail_timeout(t, 20 * time.Second)
	for dense in ([2]bool{true, false}) { ack_to_max(t, dense) }
}

@(private = "file")
ack_to_max :: proc(t: ^testing.T, dense: bool) {
	N :: 256
	w: Filter_World
	if !world_make(t, &w, N, 8, false) { return }
	defer world_free(&w)
	p: Peer
	held := [2]int{0 if dense else 8, 0}
	if !testing.expect(t, peer_init(&w.s, &p, 0, 60, 0, held[:])) { return }
	defer peer_destroy(&w.s, &p)
	when FORCE_LAYOUT == "" { testing.expect_value(t, p.kinds[0].dense, dense) }
	for i in 0 ..< 8 {
		id, ok := server_spawn(&w.s, 0)
		if !testing.expect(t, ok) { return }
		ship_set(&w, id, f32(i))
	}
	server_start_at(&w.s, MAX - 8)
	for i in 0 ..< 8 {
		ship_set(&w, 3, f32(i) * 2 + 1)
		if !testing.expect(t, server_capture(&w.s)) { return }
		pkt, full := server_encode(&w.s, &p)
		testing.expect(t, len(pkt) > 0)
		testing.expect_value(t, full, i == 0)
		testing.expect(t, server_ack(&w.s, &p, {w.s.tick, 0}))
		testing.expect_value(t, p.acked, w.s.tick)
	}
	testing.expect_value(t, w.s.tick, MAX)
}

// The rows at an older tick, rebuilt at tick MAX, for ids that did not change since: no record up
// to MAX holds them, so the walk runs to its end.
@(test)
limit_gather :: proc(t: ^testing.T) {
	testing.set_fail_timeout(t, 20 * time.Second)
	N :: 256
	w: Filter_World
	if !world_make(t, &w, N, 8, false) { return }
	defer world_free(&w)
	for i in 0 ..< N {
		id, ok := server_spawn(&w.s, 0)
		if !testing.expect(t, ok) { return }
		ship_set(&w, id, f32(i) * 0.25)
	}
	server_start_at(&w.s, MAX - 6)
	refs: [6][]u8
	for &r, i in refs {
		r = server_block_make(&w.s, 0)
		ship_set(&w, 7, f32(i) * 3.5)
		if !testing.expect(t, server_capture(&w.s)) { return }
		copy(r, w.s.hist[0].cur)
	}
	defer for r in refs { delete(r) }
	testing.expect_value(t, w.s.tick, MAX)
	got := server_block_make(&w.s, 0)
	defer delete(got)
	for r, i in refs {
		testing.expect(t, server_block(&w.s, 0, MAX - 5 + u32(i), got))
		testing.expectf(t, mem.compare(got, r) == 0, "the block of tick MAX - %d differs", 5 - i)
	}
}

// The client's form of the same, at a newest tick MAX: rows as they were at an older tick, among
// them one that no record since holds.
@(test)
limit_gather_lists :: proc(t: ^testing.T) {
	testing.set_fail_timeout(t, 20 * time.Second)
	N :: 256
	w: Filter_World
	if !world_make(t, &w, N, 8, false) { return }
	defer world_free(&w)
	ships := make(#soa[]Test_Ship, N)
	defer delete(ships)
	units := make(#soa[]Test_Unit, 8)
	defer delete(units)
	c: Client
	if !testing.expect(t, client_init(&c, &w.codec, {N, 8}, {&ships, &units}, context.allocator)) { return }
	defer client_destroy(&c)
	p: Peer
	if !testing.expect(t, peer_init(&w.s, &p)) { return }
	defer peer_destroy(&w.s, &p)
	for i in 0 ..< N {
		id, ok := server_spawn(&w.s, 0)
		if !testing.expect(t, ok) { return }
		ship_set(&w, id, f32(i) * 0.25)
	}
	server_start_at(&w.s, MAX - 6)
	h := &c.hist[0]
	refs: [6][]u8
	defer for r in refs { delete(r) }
	for &r, i in refs {
		ship_set(&w, 7, f32(i) * 3.5)
		if !testing.expect(t, server_capture(&w.s)) { return }
		pkt, _ := server_encode(&w.s, &p)
		if !testing.expect_value(t, client_apply(&c, pkt), Refusal.None) { return }
		testing.expect(t, server_ack(&w.s, &p, client_ack(&c)))
		r = make([]u8, len(h.cur))
		copy(r, h.cur)
	}
	testing.expect_value(t, c.newest, MAX)
	set := make([]u64, N / 64)
	defer delete(set)
	for back in 1 ..= 5 {
		set[0] = 1 << 3 | 1 << 7
		history_gather_lists(h, &w.codec.kinds[0], N, {3, 7}, set, MAX - u32(back), MAX)
		testing.expectf(t, mem.compare(h.cur, refs[5 - back]) == 0, "the rows of tick MAX - %d differ", back)
		testing.expect_value(t, set[0], 0)
	}
}

@(private = "file", thread_local)
limit_errors: int

@(private = "file")
limit_count :: proc(level: transport.Log_Level, msg: string) { limit_errors += int(level != .Info) }

// The clock runs the ticks up to MAX and none after it, whatever time passes and however far
// behind the server says it is. It keeps the host's time, by which the caller smooths.
@(test)
limit_clock :: proc(t: ^testing.T) {
	cl: Clock
	testing.expect(t, clock_init(&cl, 60))
	c := Client{newest = MAX - 9, slack = SLACK_NONE}
	cl.tick, cl.last, cl.seen, cl.fresh = MAX - 3, 1, MAX - 9, MAX - 3
	now := 1 + 2 * cl.period
	testing.expect_value(t, client_clock(&cl, &c, now), 2)
	testing.expect_value(t, cl.tick, MAX - 1)
	now += 10 * cl.period
	testing.expect_value(t, client_clock(&cl, &c, now), 1)
	testing.expect_value(t, cl.tick, MAX)
	testing.expect_value(t, cl.stats.ticks, 3)
	st := cl.stats
	c.slack = -100
	for i in 0 ..< 200 {
		c.newest = min(c.newest, MAX - 1) + 1
		now += i64(i % 20) * cl.period
		testing.expect_value(t, client_clock(&cl, &c, now), 0)
		testing.expect_value(t, cl.tick, MAX)
		testing.expect_value(t, cl.last, now)
	}
	st.frames += 200
	testing.expect_value(t, cl.stats, st)
}

// A first snapshot in the last ticks: the clock starts at its target past it, or at MAX.
@(test)
limit_clock_start :: proc(t: ^testing.T) {
	for back in u32(0) ..< 6 {
		cl: Clock
		testing.expect(t, clock_init(&cl, 60))
		cl.target = 3
		c := Client{newest = MAX - back, slack = SLACK_NONE}
		testing.expect_value(t, client_clock(&cl, &c, 1), 0)
		testing.expect_value(t, cl.tick, MAX - max(back, 3) + 3)
		left := int(MAX - cl.tick)
		testing.expect_value(t, client_clock(&cl, &c, 1 + 9 * cl.period), left)
		testing.expect_value(t, cl.tick, MAX)
	}
}

// Input tick MAX is taken with one error, the last one: what comes after is refused without one.
@(test)
limit_input_capture :: proc(t: ^testing.T) {
	limit_errors = 0
	c, _ := test_codec()
	cl: Input_Client
	testing.expect(t, input_client_init(&cl, &c, context.allocator, limit_count))
	defer input_client_destroy(&cl)
	move: Test_Move
	aim: Test_Aim
	testing.expect(t, input_client_capture(&cl, MAX - 1, {&move, &aim}))
	testing.expect_value(t, limit_errors, 0)
	testing.expect(t, !input_client_capture(&cl, MAX - 1, {&move, &aim}))
	testing.expect_value(t, limit_errors, 1)
	testing.expect(t, input_client_capture(&cl, MAX, {&move, &aim}))
	testing.expect_value(t, limit_errors, 2)
	for tick in ([4]u32{MAX, 0, 1, MAX - 1}) { testing.expect(t, !input_client_capture(&cl, tick, {&move, &aim})) }
	testing.expect_value(t, limit_errors, 2)
	testing.expect_value(t, cl.newest, MAX)
}

// The server takes tick MAX with one error, the last one: later captures are refused without one,
// and leave the state MAX was captured in.
@(test)
limit_capture :: proc(t: ^testing.T) {
	limit_errors = 0
	w: Filter_World
	if !world_make(t, &w, 64, 8, false) { return }
	defer world_free(&w)
	w.s.log = limit_count
	id, ok := server_spawn(&w.s, 0)
	if !testing.expect(t, ok) { return }
	server_start_at(&w.s, MAX - 3)
	for i in 0 ..< 3 {
		testing.expect_value(t, limit_errors, 0)
		ship_set(&w, id, f32(i) + 1)
		testing.expect(t, server_capture(&w.s))
	}
	testing.expect_value(t, w.s.tick, MAX)
	testing.expect_value(t, limit_errors, 1)
	st := w.s.stats
	for _ in 0 ..< 100 { testing.expect(t, !server_capture(&w.s)) }
	testing.expect_value(t, limit_errors, 1)
	testing.expect_value(t, w.s.tick, MAX)
	testing.expect_value(t, w.s.stats, st)
}

// A client whose first snapshot is one of the last eight ticks, or that comes after them all: it
// holds what the server sent, runs the ticks that are left, if any, and logs its error only if it
// took tick MAX.
@(test)
limit_join :: proc(t: ^testing.T) {
	testing.set_fail_timeout(t, 20 * time.Second)
	for left in u32(0) ..= 8 {
		limit_errors = 0
		w: Filter_World
		if !world_make(t, &w, 64, 8, false) { return }
		defer world_free(&w)
		w.s.log = limit_count
		id, sok := server_spawn(&w.s, 0)
		if !testing.expect(t, sok) { return }
		server_start_at(&w.s, MAX - 40)
		for w.s.tick != MAX - left {
			ship_set(&w, id, f32(w.s.tick % 64))
			if !testing.expect(t, server_capture(&w.s)) { return }
		}
		p: Peer
		if !testing.expect(t, peer_init(&w.s, &p)) { return }
		defer peer_destroy(&w.s, &p)
		got := make(#soa[]Test_Ship, 64)
		got_units := make(#soa[]Test_Unit, 8)
		defer delete(got)
		defer delete(got_units)
		c: Client
		icl: Input_Client
		sv: Input_Server
		cl: Clock
		testing.expect(t, client_init(&c, &w.codec, {64, 8}, {&got, &got_units}, context.allocator, limit_count))
		defer client_destroy(&c)
		testing.expect(t, input_client_init(&icl, &w.codec, context.allocator, limit_count))
		defer input_client_destroy(&icl)
		testing.expect(t, input_server_init(&sv, &w.codec, context.allocator, limit_count))
		defer input_server_destroy(&sv)
		testing.expect(t, clock_init(&cl, 60))
		move: Test_Move
		aim: Test_Aim
		now := i64(1)
		ran := 0
		for _ in 0 ..< 100 {
			now += cl.period
			if w.s.tick != MAX {
				ship_set(&w, id, f32(w.s.tick % 64))
				testing.expect(t, server_capture(&w.s))
				p.slack = input_slack(&sv, w.s.tick)
				pkt, _ := server_encode(&w.s, &p)
				if len(pkt) > 0 { testing.expect_value(t, client_apply(&c, pkt), Refusal.None) }
				testing.expect(t, abs(got[id].pos.x - w.ships[id].pos.x) < 0.02 || c.newest != w.s.tick)
			} else {
				testing.expect(t, !server_capture(&w.s))
			}
			n := client_clock(&cl, &c, now)
			ran += n
			for i in 0 ..< n {
				testing.expect(t, input_client_capture(&icl, cl.tick - u32(n - 1 - i), {&move, &aim}))
				ack, ok := input_server_take(&sv, input_client_encode(&icl, client_ack(&c)), w.s.tick)
				testing.expect(t, ok)
				testing.expect(t, server_ack(&w.s, &p, ack))
			}
		}
		first := MAX - left + 1 // the client's first snapshot, 0 for none
		testing.expect_value(t, ran, max(0, int(left) - 2))
		testing.expect_value(t, icl.newest, MAX if ran > 0 else 0)
		testing.expect_value(t, limit_errors, 1 + int(ran > 0))
		testing.expectf(t, c.newest == MAX || (ran == 0 && c.newest == first), "left %d: newest %d", left, c.newest)
		testing.expect_value(t, sv.stats.ahead, 0)
	}
}

// Ticks no honest server or client of a young session sends. A first snapshot at tick MAX - 5 or MAX
// leaves the client's clock at MAX, and the lower ticks after it are stale. Input packets of tick
// MAX and MAX - 63 are not held, and one with inputs for tick 0 is malformed; the true ones after
// them still are taken.
@(test)
limit_hostile :: proc(t: ^testing.T) {
	testing.set_fail_timeout(t, 20 * time.Second)
	for back in ([2]u32{5, 0}) {
		w, young: Filter_World
		if !world_make(t, &w, 64, 8, false) { return }
		defer world_free(&w)
		if !world_make(t, &young, 64, 8, false) { return }
		defer world_free(&young)
		pw, py: Peer
		testing.expect(t, peer_init(&w.s, &pw))
		defer peer_destroy(&w.s, &pw)
		testing.expect(t, peer_init(&young.s, &py))
		defer peer_destroy(&young.s, &py)
		server_start_at(&w.s, MAX - back - 1)
		testing.expect(t, server_capture(&w.s))
		testing.expect(t, server_capture(&young.s))
		got := make(#soa[]Test_Ship, 64)
		got_units := make(#soa[]Test_Unit, 8)
		defer delete(got)
		defer delete(got_units)
		c: Client
		testing.expect(t, client_init(&c, &w.codec, {64, 8}, {&got, &got_units}, context.allocator))
		defer client_destroy(&c)
		cl: Clock
		testing.expect(t, clock_init(&cl, 60))
		pkt, full := server_encode(&w.s, &pw)
		testing.expect(t, full)
		testing.expect_value(t, client_apply(&c, pkt), Refusal.None)
		ran := 0
		for i in 1 ..= 100 { ran += client_clock(&cl, &c, i64(i) * cl.period) }
		testing.expect_value(t, ran, max(0, int(back) - 1))
		testing.expect_value(t, cl.tick, MAX)
		pkt, full = server_encode(&young.s, &py)
		testing.expect(t, full)
		testing.expect_value(t, client_apply(&c, pkt), Refusal.Stale)
		testing.expect_value(t, c.newest, MAX - back)
	}
	c, _ := test_codec()
	cl: Input_Client
	sv: Input_Server
	testing.expect(t, input_client_init(&cl, &c, context.allocator))
	defer input_client_destroy(&cl)
	testing.expect(t, input_server_init(&sv, &c, context.allocator))
	defer input_server_destroy(&sv)
	move, got: Test_Move
	aim, got_aim: Test_Aim
	NOW :: 100
	for tick in ([2]u32{MAX - 63, MAX}) {
		testing.expect(t, input_client_capture(&cl, tick, {&move, &aim}))
		pkt := input_client_encode(&cl, {0, 0})
		_, ok := input_server_take(&sv, pkt, NOW)
		testing.expect(t, ok)
		// Bits 64 to 95: the newest input's tick.
		pkt[8], pkt[9], pkt[10], pkt[11] = 0, 0, 0, 0
		_, ok = input_server_take(&sv, pkt, NOW)
		testing.expect(t, !ok)
	}
	testing.expect_value(t, sv.stats.ahead, 2)
	testing.expect_value(t, sv.stats.inputs, 0)
	testing.expect_value(t, sv.stats.faults[.Range], 2)
	testing.expect_value(t, input_slack(&sv, NOW), 127)
	input_client_reset(&cl)
	aim.target = 77
	testing.expect(t, input_client_capture(&cl, NOW + 3, {&move, &aim}))
	_, ok := input_server_take(&sv, input_client_encode(&cl, {0, 0}), NOW)
	testing.expect(t, ok)
	testing.expect(t, inputs_for(&sv, NOW + 3, {&got, &got_aim}))
	testing.expect_value(t, got_aim.target, 77)
}
