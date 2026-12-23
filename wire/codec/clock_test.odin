package codec

import "core:math/rand"
import "core:testing"
import "core:time"
import "../transport"

// A server ticking at 60 Hz and a client whose frames run at their own pace, over two delayed
// queues with jitter, in host time (1 ms steps). The client runs the ticks its clock gives and
// sends one input packet per tick; the server files them and sets each snapshot's slack.

@(private = "file")
CRATE :: 60

@(private = "file")
MS :: i64(1_000_000)

@(private = "file")
Packet :: struct {
	at:  i64,
	pkt: [dynamic]u8,
}

@(private = "file")
Clock_Sim :: struct {
	codec:      Codec,
	ships:      #soa[]Test_Ship,
	units:      #soa[]Test_Unit,
	got:        #soa[]Test_Ship,
	got_units:  #soa[]Test_Unit,
	server:     Server,
	peer:       Peer,
	isrv:       Input_Server,
	client:     Client,
	icl:        Input_Client,
	clock:      Clock,
	move:       Test_Move,
	aim:        Test_Aim,
	smove:      Test_Move,
	saim:       Test_Aim,
	up, down:   i64, // one-way delays, ns
	jitter:     i64, // extra delay 0 to jitter, each packet, ns
	lost:       i64, // host time the server lost to stalls
	stall_to:   i64, // the server stands still until this host time
	frame:      i64, // the client's frame, ns
	hitch:      i64, // the client's next frame instead, when not 0
	now:        i64,
	next_frame: i64,
	upq, downq: [dynamic]Packet,
	missing:    int, // the server's missing inputs since the last mark
	loss:       f32, // the share of input packets and delta snapshots lost
	last:       u32, // no tick after it on either side; 0 for no end
	over:       int, // server ticks due since the last one
	gen:        rand.Generator,
	rs:         rand.Default_Random_State,
}

@(private = "file", thread_local)
cerrors: int

@(private = "file")
ccount :: proc(level: transport.Log_Level, msg: string) { cerrors += int(level != .Info) }

@(private = "file")
csim_init :: proc(t: ^testing.T, s: ^Clock_Sim, seed: u64, up, down: i64, jitter: i64 = 0, frame: i64 = 0) -> bool {
	ok: bool
	s.codec, ok = test_codec()
	if !ok { return false }
	s.ships = make(#soa[]Test_Ship, 4)
	s.units = make(#soa[]Test_Unit, 4)
	s.got = make(#soa[]Test_Ship, 4)
	s.got_units = make(#soa[]Test_Unit, 4)
	s.rs = rand.create(seed)
	s.gen = rand.default_random_generator(&s.rs)
	s.up, s.down, s.jitter = up, down, jitter
	s.frame = frame if frame > 0 else 1_000_000_000 / 144
	cerrors = 0
	max_n := []int{4, 4}
	if !server_init(&s.server, &s.codec, max_n, {&s.ships, &s.units}, context.allocator, ccount) { return false }
	if !peer_init(&s.server, &s.peer) { return false }
	if !input_server_init(&s.isrv, &s.codec, context.allocator, ccount) { return false }
	if !client_init(&s.client, &s.codec, max_n, {&s.got, &s.got_units}, context.allocator, ccount) { return false }
	if !input_client_init(&s.icl, &s.codec, context.allocator, ccount, 3) { return false }
	if !testing.expect(t, clock_init(&s.clock, CRATE)) { return false }
	id, sok := server_spawn(&s.server, 0)
	if !testing.expect(t, sok) { return false }
	s.ships[id] = Test_Ship{rot = 1, alive = true}
	return true
}

@(private = "file")
csim_destroy :: proc(s: ^Clock_Sim) {
	input_client_destroy(&s.icl)
	client_destroy(&s.client)
	input_server_destroy(&s.isrv)
	peer_destroy(&s.server, &s.peer)
	server_destroy(&s.server)
	for &d in s.upq { delete(d.pkt) }
	for &d in s.downq { delete(d.pkt) }
	delete(s.upq)
	delete(s.downq)
	delete(s.ships)
	delete(s.units)
	delete(s.got)
	delete(s.got_units)
}

@(private = "file")
send :: proc(s: ^Clock_Sim, q: ^[dynamic]Packet, pkt: []u8, delay: i64) {
	if s.loss > 0 && rand.float32(s.gen) < s.loss { return }
	d := Packet{at = s.now + delay + (i64(rand.uint64(s.gen) % u64(s.jitter + 1)) if s.jitter > 0 else 0)}
	append(&d.pkt, ..pkt)
	append(q, d)
}

@(private = "file")
recv :: proc(s: ^Clock_Sim, q: ^[dynamic]Packet, out: ^[dynamic]u8) -> bool {
	for i in 0 ..< len(q) {
		if q[i].at > s.now { continue }
		clear(out)
		append(out, ..q[i].pkt[:])
		delete(q[i].pkt)
		ordered_remove(q, i)
		return true
	}
	return false
}

// Runs ms milliseconds of host time.
@(private = "file")
csim_run :: proc(t: ^testing.T, s: ^Clock_Sim, ms: int) -> bool {
	buf: [dynamic]u8
	defer delete(buf)
	for _ in 0 ..< ms {
		s.now += MS
		// Server: tick k at k periods.
		if s.now < s.stall_to { s.lost += MS }
		for (i64(s.server.tick) + i64(s.over) + 1) * s.clock.period <= s.now - s.lost {
			for recv(s, &s.upq, &buf) {
				ack, ok := input_server_take(&s.isrv, buf[:], s.server.tick)
				if ok { server_ack(&s.server, &s.peer, ack) }
			}
			if s.last != 0 && s.server.tick == s.last {
				s.over += 1
				if s.last == MAX { testing.expect(t, !server_capture(&s.server)) }
				continue
			}
			if !inputs_for(&s.isrv, s.server.tick + 1, {&s.smove, &s.saim}) { s.missing += 1 }
			s.ships.pos[0].x += 0.1
			if !testing.expect(t, server_capture(&s.server)) { return false }
			s.peer.slack = input_slack(&s.isrv, s.server.tick)
			pkt, full := server_encode(&s.server, &s.peer)
			loss := s.loss
			if full { s.loss = 0 }
			if len(pkt) > 0 { send(s, &s.downq, pkt, s.down) }
			s.loss = loss
		}
		// Client: a frame.
		if s.now < s.next_frame { continue }
		s.next_frame = s.now + (s.hitch if s.hitch > 0 else s.frame)
		s.hitch = 0
		for recv(s, &s.downq, &buf) { client_apply(&s.client, buf[:]) }
		n := 0
		if s.last == 0 || s.last == MAX || s.clock.tick < s.last { n = client_clock(&s.clock, &s.client, s.now) }
		// A low last tick is no end to the clock: cut here as it cuts at MAX.
		if s.last != 0 && s.clock.tick > s.last {
			n = max(0, n - int(s.clock.tick - s.last))
			s.clock.tick = s.last
		}
		for i in 0 ..< n {
			tick := s.clock.tick - u32(n - 1 - i)
			if !testing.expect(t, input_client_capture(&s.icl, tick, {&s.move, &s.aim})) { return false }
			send(s, &s.upq, input_client_encode(&s.icl, client_ack(&s.client)), s.up)
		}
	}
	return true
}

// Runs until the slack holds within 1 of its target for hold_ms; the ms that took, or -1 past max_ms.
@(private = "file")
settle :: proc(t: ^testing.T, s: ^Clock_Sim, hold_ms, max_ms: int) -> int {
	good := 0
	for ms in 1 ..= max_ms {
		if !csim_run(t, s, 1) { return -1 }
		on := s.client.slack != SLACK_NONE && abs(int(s.client.slack) - s.clock.target) <= 1
		good = good + 1 if on else 0
		if good >= hold_ms { return ms - hold_ms }
	}
	return -1
}

// After a change of the snapshot route, the arrival spread reads the step as jitter while the
// samples from before it remain: runs until the target has risen and is back at most to where it
// was, within max_ms (the ms that took), or -1.
@(private = "file")
target_back :: proc(t: ^testing.T, s: ^Clock_Sim, max_ms: int) -> int {
	base := s.clock.target
	rose := false
	for ms in 1 ..= max_ms {
		if !csim_run(t, s, 1) { return -1 }
		rose |= s.clock.target > base
		if rose && s.clock.target <= base { return ms }
	}
	return -1
}

// From a join: the slack reaches its target within 2 s at round trips of 10 ms to 400 ms, and
// once there no input is missing.
@(test)
clock_converge :: proc(t: ^testing.T) {
	for one_way in ([4]i64{5, 50, 120, 200}) {
		s: Clock_Sim
		defer csim_destroy(&s)
		if !csim_init(t, &s, u64(one_way), one_way * MS, one_way * MS) { return }
		took := settle(t, &s, 500, 4000)
		testing.expectf(t, took >= 0 && took < 2000 + int(2 * one_way), "one way %d ms: settled after %d ms, %v", one_way, took, s.clock.stats)
		s.missing = 0
		if !csim_run(t, &s, 3000) { return }
		testing.expectf(t, s.missing == 0, "one way %d ms: %d missing, %v", one_way, s.missing, s.clock)
		testing.expectf(t, s.clock.target <= 2, "one way %d ms: target %d", one_way, s.clock.target)
		testing.expect_value(t, s.isrv.stats.ahead, 0)
		testing.expect_value(t, cerrors, 0)
	}
}

// Jitter: the target grows with the arrival spread, and the extra lead keeps inputs on time.
@(test)
clock_jitter :: proc(t: ^testing.T) {
	s: Clock_Sim
	defer csim_destroy(&s)
	if !csim_init(t, &s, 7, 40 * MS, 40 * MS, jitter = 50 * MS) { return }
	if !csim_run(t, &s, 3000) { return }
	testing.expectf(t, s.clock.jitter >= 2 && s.clock.jitter <= 4, "%v", s.clock)
	s.missing = 0
	if !csim_run(t, &s, 5000) { return }
	testing.expectf(t, s.missing <= 3, "%d missing of 300 ticks, %v", s.missing, s.clock)
	testing.expect_value(t, s.isrv.stats.ahead, 0)
	testing.expect_value(t, cerrors, 0)
}

// Recovery: a route change that adds 300 ms one way, and one that takes it away again, each
// settle within 2 s through jumps. The same steps on the snapshot route read as jitter until the
// window's samples from before them are gone: the target comes back down within CLOCK_SAMPLES
// ticks of the step's first arrival, and the slack then settles within 2 s. A host hitch of 2 s
// drops its time and recovers as fast.
@(test)
clock_recovery :: proc(t: ^testing.T) {
	s: Clock_Sim
	defer csim_destroy(&s)
	if !csim_init(t, &s, 9, 30 * MS, 30 * MS) { return }
	if !testing.expect(t, settle(t, &s, 500, 4000) >= 0) { return }
	jumps := s.clock.stats.jumps
	s.up += 300 * MS
	took := settle(t, &s, 500, 4000)
	testing.expectf(t, took >= 0 && took < 2000, "slower route: %d ms, %v", took, s.clock.stats)
	testing.expect(t, s.clock.stats.jumps > jumps && s.clock.stats.skipped > 0)
	s.up -= 300 * MS
	took = settle(t, &s, 500, 4000)
	testing.expectf(t, took >= 0 && took < 2000, "faster route: %d ms, %v", took, s.clock.stats)
	testing.expect(t, s.clock.stats.stalled > 0)
	for d in ([2]i64{300, -300}) {
		s.down += d * MS
		back := target_back(t, &s, int(s.down / MS) + (CLOCK_SAMPLES + 3) * 1000 / CRATE)
		testing.expectf(t, back >= 0, "route down %+d ms: target %d, still high, %v", d, s.clock.target, s.clock)
		took = settle(t, &s, 500, 4000)
		testing.expectf(t, took >= 0 && took < 2000, "route down %+d ms: target back after %d ms, settled %d ms later, %v", d, back, took, s.clock.stats)
	}
	s.hitch = 2000 * MS
	if !csim_run(t, &s, 2020) { return }
	testing.expect(t, s.clock.stats.lagged > 0)
	took = settle(t, &s, 500, 4000)
	testing.expectf(t, took >= 0 && took < 2000, "hitch: %d ms, %v", took, s.clock.stats)
	testing.expect_value(t, s.isrv.stats.ahead, 0)
	testing.expect_value(t, cerrors, 0)
}

// The server stands still for up to a minute: the client stops PRED_RING - 1 ticks after the last
// snapshot, and once the server goes on the clock settles, in a time that depends on the round trip
// and not on the stall. The server repeats the input of only the ticks the client ran further ahead
// than it takes them.
@(test)
clock_server_stall :: proc(t: ^testing.T) {
	Case :: struct { rtt: i64, settle, missing: int }
	for c in ([4]Case{{60, 1600, 4}, {200, 2400, 14}, {300, 3800, 20}, {500, 5000, 32}}) {
		for stall in ([4]int{2000, 8000, 20_000, 60_000}) {
			s: Clock_Sim
			defer csim_destroy(&s)
			if !csim_init(t, &s, 9, c.rtt / 2 * MS, c.rtt / 2 * MS) { return }
			if !testing.expect(t, settle(t, &s, 500, 8000) >= 0) { return }
			before := s.clock.stats
			s.missing = 0
			s.stall_to = s.now + i64(stall) * MS
			if !csim_run(t, &s, stall) { return }
			testing.expect_value(t, s.clock.tick, s.clock.fresh + PRED_RING - 1)
			ran, dropped := s.clock.stats.ticks - before.ticks, s.clock.stats.lagged - before.lagged
			testing.expectf(t, abs(ran + dropped - stall * CRATE / 1000) <= 2, "round trip %d ms, stall %d ms: %d ticks run, %d dropped", c.rtt, stall, ran, dropped)
			took := settle(t, &s, 500, 20_000)
			testing.expectf(t, took >= 0 && took < c.settle, "round trip %d ms, stall %d ms: settled after %d ms, %v", c.rtt, stall, took, s.clock.stats)
			testing.expectf(t, s.missing <= c.missing, "round trip %d ms, stall %d ms: %d missing", c.rtt, stall, s.missing)
			testing.expect_value(t, cerrors, 0)
		}
	}
}

// While snapshots arrive the limit leaves the clock alone: no time is dropped and no input missing,
// also past the round trip of 31 ticks where the snapshots the client holds trail far behind.
@(test)
clock_limit_unused :: proc(t: ^testing.T) {
	for ticks in ([6]int{18, 28, 30, 32, 40, 50}) {
		for jitter in ([2]i64{0, 50}) {
			s: Clock_Sim
			defer csim_destroy(&s)
			half := i64(ticks) * 1_000_000_000 / CRATE / 2
			if !csim_init(t, &s, 9, half, half, jitter = jitter * MS) { return }
			if !csim_run(t, &s, 8000) { return }
			s.missing = 0
			if !csim_run(t, &s, 20_000) { return }
			testing.expectf(t, s.missing == 0 && s.clock.stats.lagged == 0, "round trip %d ticks, jitter %d ms: %d missing, %v", ticks, jitter, s.missing, s.clock.stats)
			testing.expect_value(t, cerrors, 0)
		}
	}
}

// The limit by hand: the clock stops PRED_RING - 1 ticks after the snapshot's arrival, counts what
// it dropped and keeps none of it; the next snapshot gives as many ticks again. Just below
// the last tick too (at it: limit_clock).
@(test)
clock_limit :: proc(t: ^testing.T) {
	for start in ([2]u32{100, max(u32) - PRED_RING}) {
		cl: Clock
		testing.expect(t, clock_init(&cl, CRATE))
		c := Client{newest = 90, slack = SLACK_NONE}
		cl.tick, cl.last, cl.seen, cl.fresh = start + PRED_RING - 4, 1, 90, start
		testing.expect_value(t, client_clock(&cl, &c, 1 + 10 * cl.period), 3)
		testing.expect_value(t, cl.tick, start + PRED_RING - 1)
		testing.expect_value(t, cl.stats.lagged, 7)
		testing.expect_value(t, cl.stats.ticks, 3)
		testing.expect_value(t, client_clock(&cl, &c, 1 + 12 * cl.period), 0)
		testing.expect_value(t, cl.stats.lagged, 9)
		testing.expect_value(t, client_clock(&cl, &c, 1 + 12 * cl.period), 0)
		c.newest += 1
		testing.expect_value(t, client_clock(&cl, &c, 1 + 13 * cl.period), 1)
		testing.expect_value(t, cl.fresh, start + PRED_RING - 1)
		testing.expect_value(t, cl.stats.lagged, 9)
	}
}

// The clock, the inputs and the acks over the last 200 ticks before MAX and 100 after, with loss
// and jitter, beside a twin that ends as many ticks after a low start (limit_predict_twin).
@(test)
limit_clock_twin :: proc(t: ^testing.T) {
	testing.set_fail_timeout(t, 60 * time.Second)
	for seed in u64(90) ..< 93 {
		hi, lo: Clock_Sim
		defer csim_destroy(&hi)
		defer csim_destroy(&lo)
		starts := [2]u32{MAX - 200, (MAX - 200) % (1 << 16)}
		for s, i in ([2]^Clock_Sim{&hi, &lo}) {
			if !csim_init(t, s, seed, 40 * MS, 30 * MS, 20 * MS) { return }
			server_start_at(&s.server, starts[i])
			s.last = starts[i] + 200
			s.loss = 0.2
			s.now = i64(starts[i]) * s.clock.period
			s.next_frame = s.now
		}
		for ms in 1 ..= 5000 {
			if !csim_run(t, &hi, 1) || !csim_run(t, &lo, 1) { return }
			ok := MAX - hi.clock.tick == lo.last - lo.clock.tick || hi.client.newest == 0
			ok &&= MAX - hi.server.tick == lo.last - lo.server.tick && hi.over == lo.over
			ok &&= hi.server.stats == lo.server.stats && hi.isrv.stats == lo.isrv.stats && hi.client.stats == lo.client.stats
			ok &&= hi.missing == lo.missing && hi.got[0] == lo.got[0]
			if hi.clock.tick < MAX { ok &&= hi.clock.stats == lo.clock.stats }
			if !testing.expectf(t, ok, "seed %d, ms %d: the twins differ at ticks %d and %d", seed, ms, hi.clock.tick, lo.clock.tick) { return }
		}
		testing.expect_value(t, hi.server.tick, MAX)
		testing.expect_value(t, hi.icl.newest, MAX)
		testing.expect(t, hi.over >= 99)
		testing.expect(t, hi.client.newest > MAX - 8)
		testing.expect_value(t, cerrors, 2)
	}
}

// The slack is the newest input tick received less the server's tick, clamped to ±127 and
// SLACK_NONE before any input.
@(test)
clock_slack :: proc(t: ^testing.T) {
	c, _ := test_codec()
	cl: Input_Client
	sv: Input_Server
	testing.expect(t, input_client_init(&cl, &c, context.allocator))
	testing.expect(t, input_server_init(&sv, &c, context.allocator))
	defer input_client_destroy(&cl)
	defer input_server_destroy(&sv)
	testing.expect_value(t, input_slack(&sv, 10), SLACK_NONE)
	move: Test_Move
	aim: Test_Aim
	for tick in u32(1) ..= 20 { testing.expect(t, input_client_capture(&cl, tick, {&move, &aim})) }
	input_server_take(&sv, input_client_encode(&cl, {0, 0}), 15)
	testing.expect_value(t, input_slack(&sv, 15), i8(5))
	testing.expect_value(t, input_slack(&sv, 23), i8(-3))
	testing.expect_value(t, input_slack(&sv, 500), i8(-127)) // far behind, late inputs still count
	for tick in u32(21) ..= 400 { testing.expect(t, input_client_capture(&cl, tick, {&move, &aim})) }
	input_server_take(&sv, input_client_encode(&cl, {0, 0}), 16)
	testing.expect_value(t, input_slack(&sv, 16), i8(127)) // far ahead

}
