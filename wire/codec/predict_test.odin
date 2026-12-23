package codec

import "core:math"
import "core:math/linalg"
import "core:math/rand"
import "core:testing"
import "core:time"
import "../transport"

// A server and a predicting client of the test codec over two delayed lossy queues, one global
// tick at a time: the client predicts tick g + lead, the server steps tick g.

@(private = "file")
PSHIPS :: 64

@(private = "file")
DT :: f32(1.0 / 60)

@(private = "file")
Delayed :: struct {
	at:  int,
	pkt: [dynamic]u8,
}

@(private = "file")
Sim :: struct {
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
	pred:       Predict,
	move:       Test_Move, // the client's input structs
	aim:        Test_Aim,
	smove:      Test_Move, // the server's
	saim:       Test_Aim,
	owned:      [dynamic]u32,
	remote:     u32,
	couple:     f32, // the distance under which an owned ship is pulled to the remote one
	storm:      f32, // the share of server ticks that kick every owned ship
	lead:       int,
	up, down:   int, // delays in ticks
	jitter:     int, // extra delay 0 to jitter, each packet
	loss_up:    f32,
	loss_down:  f32,
	upq, downq: [dynamic]Delayed,
	g:          int,
	draw:       #soa[]Test_Ship, // the drawn ships, with smooth: predict_draw around each reconcile
	smooth:     bool,
	paused:     bool, // the client runs no live tick (its process stalled)
	last:       u32, // no tick after it on either side, nor a packet for one; 0 for no end
	jump:       f32, // the most a drawn owned ship moved across one reconcile
	lag:        f32, // the most a drawn owned ship stood off the state just after a reconcile
	gen:        rand.Generator,
	rs:         rand.Default_Random_State,
}

@(private = "file", thread_local)
perrors: int

@(private = "file")
pcount :: proc(level: transport.Log_Level, msg: string) { perrors += int(level != .Info) }

@(private = "file")
sim_init :: proc(t: ^testing.T, s: ^Sim, seed: u64, owned := 4, lead := 4, up := 2, down := 3) -> bool {
	ok: bool
	s.codec, ok = test_codec()
	if !ok { return false }
	s.ships = make(#soa[]Test_Ship, PSHIPS)
	s.units = make(#soa[]Test_Unit, 8)
	s.got = make(#soa[]Test_Ship, PSHIPS)
	s.got_units = make(#soa[]Test_Unit, 8)
	s.rs = rand.create(seed)
	s.gen = rand.default_random_generator(&s.rs)
	s.lead, s.up, s.down = lead, up, down
	perrors = 0
	max_n := []int{PSHIPS, 8}
	if !server_init(&s.server, &s.codec, max_n, {&s.ships, &s.units}, context.allocator, pcount) { return false }
	if !peer_init(&s.server, &s.peer) { return false }
	if !input_server_init(&s.isrv, &s.codec, context.allocator, pcount) { return false }
	if !client_init(&s.client, &s.codec, max_n, {&s.got, &s.got_units}, context.allocator, pcount) { return false }
	if !input_client_init(&s.icl, &s.codec, context.allocator, pcount, 3) { return false }
	if !predict_init(&s.pred, &s.client, &s.icl, {&s.move, &s.aim}, {PSHIPS, 0}, client_step, s, context.allocator, pcount) { return false }
	for _ in 0 ..< owned {
		id, sok := server_spawn(&s.server, 0)
		if !testing.expect(t, sok) { return false }
		s.ships[id] = Test_Ship{pos = {f32(len(s.owned)) * 20, 0, 0}, rot = 1, hp = 100, alive = true}
		append(&s.owned, id)
	}
	id, sok := server_spawn(&s.server, 0)
	if !testing.expect(t, sok) { return false }
	s.remote = id
	s.ships[id] = Test_Ship{pos = {0, 30, 0}, rot = 1, alive = true}
	return true
}

@(private = "file")
sim_destroy :: proc(s: ^Sim) {
	predict_destroy(&s.pred)
	input_client_destroy(&s.icl)
	client_destroy(&s.client)
	input_server_destroy(&s.isrv)
	peer_destroy(&s.server, &s.peer)
	server_destroy(&s.server)
	drop_all(&s.upq)
	drop_all(&s.downq)
	delete(s.upq)
	delete(s.downq)
	delete(s.owned)
	delete(s.ships)
	delete(s.units)
	delete(s.got)
	delete(s.got_units)
	delete(s.draw)
}

// The game's step, the same on both sides: the owned ships from the input, sub-quantum each tick
// (a velocity step of 0.01 moves a 0.01-quantum position 1/6 of a step), pulled toward the remote
// ship when within couple.
@(private = "file")
ship_step :: proc(ships: #soa[]Test_Ship, ids: []u32, mv: Test_Move, remote: u32, couple: f32) {
	r := ships[remote].pos
	for id in ids {
		v := ships[id]
		gain := 1 + f32(id % 4) * 0.25
		v.vel.x = clamp(v.vel.x + mv.stick.x * gain * 3 * DT, -39, 39)
		v.vel.y = clamp(v.vel.y + mv.stick.y * gain * 3 * DT, -39, 39)
		d := r - v.pos
		if d.x * d.x + d.y * d.y + d.z * d.z < couple * couple { v.vel += d * 0.5 * DT }
		v.pos += v.vel * DT
		v.yaw = mv.yaw
		v.heat += abs(mv.stick.x) * DT
		ships[id] = v
	}
}

@(private = "file")
client_step :: proc(user: rawptr, tick: u32, replay: bool) {
	s := (^Sim)(user)
	ids: [PSHIPS]u32
	n := 0
	for id in s.owned {
		if predict_has(&s.pred, 0, id) {
			ids[n] = id
			n += 1
		}
	}
	ship_step(s.got, ids[:n], s.move, s.remote, s.couple)
}

@(private = "file")
queue :: proc(s: ^Sim, q: ^[dynamic]Delayed, pkt: []u8, delay: int, loss: f32) {
	if loss > 0 && rand.float32(s.gen) < loss { return }
	d := Delayed{at = s.g + delay + (int(rand.uint32(s.gen) % u32(s.jitter + 1)) if s.jitter > 0 else 0)}
	append(&d.pkt, ..pkt)
	append(q, d)
}

// Drops every queued packet, freeing each.
@(private = "file")
drop_all :: proc(q: ^[dynamic]Delayed) {
	for &d in q { delete(d.pkt) }
	clear(q)
}

// The next due packet of q, in the order queued; false when none is due.
@(private = "file")
due :: proc(s: ^Sim, q: ^[dynamic]Delayed, out: ^[dynamic]u8) -> bool {
	for i in 0 ..< len(q) {
		if q[i].at > s.g { continue }
		clear(out)
		append(out, ..q[i].pkt[:])
		delete(q[i].pkt)
		ordered_remove(q, i)
		return true
	}
	return false
}

// One global tick. input: the client's input for its tick, before it is captured.
@(private = "file")
sim_tick :: proc(t: ^testing.T, s: ^Sim, input := true) -> bool {
	s.g += 1
	buf: [dynamic]u8
	defer delete(buf)
	// Client: predict tick g + lead (none yet while that is before tick 1) and send its input with
	// the ack.
	if input && rand.uint32(s.gen) % 4 == 0 {
		s.move.stick = {rand.float32(s.gen) * 1.4 - 0.7, rand.float32(s.gen) * 1.4 - 0.7}
		s.move.yaw = rand.float32(s.gen) * 6.28
	}
	ended := s.last != 0 && s.g + s.lead > int(s.last)
	if !s.paused && !ended && s.g + s.lead >= 1 && !testing.expect(t, predict_tick(&s.pred, u32(s.g + s.lead))) { return false }
	if !ended { queue(s, &s.upq, input_client_encode(&s.icl, client_ack(&s.client)), s.up, s.loss_up) }
	if ended && s.last == MAX { testing.expect(t, !predict_tick(&s.pred, MAX)) }
	// Server: take the inputs due, step tick g, capture, send.
	for due(s, &s.upq, &buf) {
		ack, ok := input_server_take(&s.isrv, buf[:], s.server.tick)
		if ok { server_ack(&s.server, &s.peer, ack) }
	}
	if s.last != 0 && s.server.tick == s.last {
		if s.last == MAX { testing.expect(t, !server_capture(&s.server)) }
		return sim_apply(t, s)
	}
	inputs_for(&s.isrv, s.server.tick + 1, {&s.smove, &s.saim})
	ship_step(s.ships, s.owned[:], s.smove, s.remote, s.couple)
	if s.storm > 0 && rand.float32(s.gen) < s.storm {
		for id in s.owned { s.ships.vel[id].y = clamp(s.ships.vel[id].y + rand.float32(s.gen) * 2 - 1, -39, 39) }
	}
	s.ships.pos[s.remote].x += 0.37
	if s.ships.pos[s.remote].x > 60 { s.ships.pos[s.remote].x = -60 }
	if !testing.expect(t, server_capture(&s.server)) { return false }
	pkt, full := server_encode(&s.server, &s.peer)
	if len(pkt) > 0 { queue(s, &s.downq, pkt, s.down, 0 if full else s.loss_down) }
	return sim_apply(t, s)
}

// The client's end of a tick: applies the snapshots due, reconciling each.
@(private = "file")
sim_apply :: proc(t: ^testing.T, s: ^Sim) -> bool {
	buf: [dynamic]u8
	defer delete(buf)
	if s.smooth { predict_smooth(&s.pred, DT) }
	for due(s, &s.downq, &buf) {
		before: #soa[PSHIPS]Test_Ship
		was: [PSHIPS]bool
		if s.smooth {
			predict_draw(&s.pred, {&s.draw, nil})
			for id in s.owned { was[id], before[id] = predict_has(&s.pred, 0, id), s.draw[id] }
		}
		if client_apply(&s.client, buf[:]) != .None { continue }
		for id in s.owned {
			if id_has(client_present(&s.client, 0), id) && !predict_has(&s.pred, 0, id) {
				testing.expect(t, predict_add(&s.pred, 0, id))
			}
		}
		predict_reconcile(&s.pred)
		if s.smooth {
			predict_draw(&s.pred, {&s.draw, nil})
			for id in s.owned {
				if !was[id] { continue }
				s.jump = max(s.jump, ship_dist(before[id], s.draw[id]))
				s.lag = max(s.lag, ship_dist(s.got[id], s.draw[id]))
			}
		}
	}
	return true
}

// How far apart two ships draw: the largest of the position and velocity distances, the yaw's
// distance around the circle and the quaternions' component distance (the nearer of q and -q).
@(private = "file")
ship_dist :: proc(a, b: Test_Ship) -> f32 {
	qa, qb := transmute([4]f32)a.rot, transmute([4]f32)b.rot
	dq := min(linalg.length(qa - qb), linalg.length(qa + qb))
	dy := abs(a.yaw - b.yaw)
	dy = min(dy, abs(dy - 6.2832)) // yaw wraps: 0 and 6.2832 are one angle
	return max(linalg.length(a.pos - b.pos), linalg.length(a.vel - b.vel), dy, dq)
}

@(private = "file")
sim_run :: proc(t: ^testing.T, s: ^Sim, n: int, input := true) -> bool {
	for _ in 0 ..< n { if !sim_tick(t, s, input) { return false } }
	return true
}

// No loss, no surprise: with every step quantized as the server's is, the prediction is exact
// (the step is sub-quantum each tick, so one unquantized step would diverge).
@(test)
predict_exact :: proc(t: ^testing.T) {
	for seed in u64(1) ..= 4 {
		s: Sim
		defer sim_destroy(&s)
		if !sim_init(t, &s, seed) { return }
		// Warm-up: the server steps its first lead ticks before any input arrives, and the ids
		// are added at the first snapshot, predicted from its state at N, so it may mispredict once.
		if !sim_run(t, &s, 50) { return }
		testing.expectf(t, s.pred.stats.mispredicts <= 1, "seed %d warm-up: %v", seed, s.pred.stats)
		testing.expectf(t, s.isrv.stats.missing <= s.lead, "seed %d warm-up: missing %d", seed, s.isrv.stats.missing)
		base, missing := s.pred.stats, s.isrv.stats.missing
		if !sim_run(t, &s, 2000) { return }
		st := s.pred.stats
		testing.expectf(t, st.mispredicts == base.mispredicts, "seed %d: %v", seed, st)
		testing.expectf(t, st.checks - base.checks > 1990 && st.too_far == base.too_far, "seed %d: %v", seed, st)
		testing.expect_value(t, s.isrv.stats.missing, missing)
		testing.expect_value(t, perrors, 0)
	}
}

// Loss both ways: a misprediction only where the server lacked the client's input, and none once
// the loss stops.
@(test)
predict_loss :: proc(t: ^testing.T) {
	for loss, i in ([3]f32{0.1, 0.3, 0.5}) {
		s: Sim
		defer sim_destroy(&s)
		if !sim_init(t, &s, 10 + u64(i)) { return }
		s.loss_up, s.loss_down = loss, loss
		if !sim_run(t, &s, 2000) { return }
		lossy := s.pred.stats
		testing.expectf(t, lossy.mispredicts <= s.isrv.stats.missing, "loss %v: %v, server missing %d", loss, lossy, s.isrv.stats.missing)
		testing.expectf(t, loss < 0.3 || lossy.mispredicts > 0, "loss %v: %v", loss, lossy)
		s.loss_up, s.loss_down = 0, 0
		if !sim_run(t, &s, 100) { return }
		before := s.pred.stats.mispredicts
		if !sim_run(t, &s, 400) { return }
		testing.expectf(t, s.pred.stats.mispredicts == before, "loss %v: %d mispredicts after the loss stopped", loss, s.pred.stats.mispredicts - before)
		testing.expect_value(t, perrors, 0)
	}
}

// Reorder: jitter of up to 6 ticks each way. A snapshot older than the newest applied is stale
// and never replays; inputs that arrive late are the server's missing.
@(test)
predict_reorder :: proc(t: ^testing.T) {
	s: Sim
	defer sim_destroy(&s)
	if !sim_init(t, &s, 20, lead = 10) { return }
	s.jitter = 6
	if !sim_run(t, &s, 2000) { return }
	st := s.pred.stats
	testing.expectf(t, s.client.stats.stale > 0, "no reorder: %v", s.client.stats)
	testing.expectf(t, st.mispredicts <= s.isrv.stats.missing, "%v, server missing %d", st, s.isrv.stats.missing)
	testing.expectf(t, st.checks + st.too_far + st.forced + st.ahead == s.client.stats.applied, "%v, applied %d", st, s.client.stats.applied)
	testing.expect_value(t, perrors, 0)
}

// Snapshot loss bursts of BURST ticks (fulls excepted, inputs and acks still up), under FLY less the
// round trip (a longer one loses the fates in flight, so a full): the delta after each is from a
// base some 29 ticks back, which the server rebuilds from its history and the client from its ring. A misprediction only where the server lacked an input, and
// none from the rebuild: the run after each burst predicts as before it.
@(test)
predict_rebuild :: proc(t: ^testing.T) {
	BURST :: 24
	s: Sim
	defer sim_destroy(&s)
	if !sim_init(t, &s, 30) { return }
	if !sim_run(t, &s, 100) { return }
	for burst in 0 ..< 5 {
		s.loss_down = 1
		if !sim_run(t, &s, BURST) { return }
		s.loss_down = 0
		if !sim_run(t, &s, 20) { return }
		before := s.pred.stats.mispredicts
		if !sim_run(t, &s, 100) { return }
		testing.expectf(t, s.pred.stats.mispredicts == before, "burst %d: %d mispredicts after it", burst, s.pred.stats.mispredicts - before)
	}
	testing.expectf(t, s.pred.stats.mispredicts <= s.isrv.stats.missing, "%v, server missing %d", s.pred.stats, s.isrv.stats.missing)
	testing.expect_value(t, s.server.stats.too_old, 0)
	testing.expect_value(t, s.server.stats.fulls, 1)
	testing.expect_value(t, perrors, 0)
}

// Slots: an id removed and another added into its slot is never compared at ticks before it was
// added, so the slot reuse alone causes no misprediction.
@(test)
predict_slots :: proc(t: ^testing.T) {
	s: Sim
	defer sim_destroy(&s)
	if !sim_init(t, &s, 30) { return }
	if !sim_run(t, &s, 200) { return }
	before := s.pred.stats.mispredicts
	a := s.owned[1]
	b := s.owned[3]
	// a leaves the game's owned list and the prediction; b leaves the prediction and comes back at
	// once, into a's slot. Both sides keep stepping b, so only slot reuse could mispredict it.
	got_a, _ := pred_slot(&s.pred.kinds[0], a)
	testing.expect(t, predict_remove(&s.pred, 0, a))
	testing.expect(t, predict_remove(&s.pred, 0, b))
	ordered_remove(&s.owned, 1)
	testing.expect(t, predict_add(&s.pred, 0, b))
	got_b, _ := pred_slot(&s.pred.kinds[0], b)
	testing.expect_value(t, got_b, got_a)
	if !sim_run(t, &s, 600) { return }
	testing.expectf(t, s.pred.stats.mispredicts == before, "%v", s.pred.stats)
	testing.expect_value(t, perrors, 0)
	testing.expect(t, !predict_add(&s.pred, 0, b)) // twice: refused, logged
	testing.expect_value(t, perrors, 1)
}

// The step reads a remote ship that moves: far from it, no misprediction; pulled by it, the
// stale remote position mispredicts, and the snapshot corrects it.
@(test)
predict_remote :: proc(t: ^testing.T) {
	s: Sim
	defer sim_destroy(&s)
	if !sim_init(t, &s, 40, owned = 1) { return }
	s.couple = 1 // the remote ship stays 30 away
	if !sim_run(t, &s, 600, input = false) { return }
	testing.expectf(t, s.pred.stats.mispredicts == 0, "far: %v", s.pred.stats)
	s.couple = 200
	if !sim_run(t, &s, 600, input = false) { return }
	testing.expectf(t, s.pred.stats.mispredicts > 100, "near: %v", s.pred.stats)
	testing.expect_value(t, perrors, 0)
}

// A misprediction storm: the server kicks every owned ship on most ticks; each one rolls back every
// predicted id and replays to N.
@(test)
predict_storm :: proc(t: ^testing.T) {
	for storm in ([2]f32{1, 0.5}) {
		s: Sim
		defer sim_destroy(&s)
		if !sim_init(t, &s, 50, owned = PSHIPS - 1) { return }
		s.storm = storm
		if !sim_run(t, &s, 1000) { return }
		st := s.pred.stats
		testing.expectf(t, st.mispredicts * 10 > st.checks * int(storm * 9), "storm %v: %v", storm, st)
		testing.expectf(t, st.replayed == (st.mispredicts + st.forced) * (s.lead + s.down), "storm %v: %v", storm, st)
		testing.expect_value(t, perrors, 0)
	}
}

// The client's last tick: it predicts MAX, then only corrects. The snapshots still on their way
// replay up to MAX, and the last one leaves the state the server has at MAX.
@(test)
limit_replay :: proc(t: ^testing.T) {
	testing.set_fail_timeout(t, 20 * time.Second)
	s: Sim
	defer sim_destroy(&s)
	if !sim_init(t, &s, 51) { return }
	server_start_at(&s.server, MAX - 200)
	s.g = int(MAX - 200)
	s.storm = 1
	if !sim_run(t, &s, 200 - s.lead) { return }
	testing.expect_value(t, s.pred.newest, MAX)
	s.paused = true
	before := s.pred.stats
	if !sim_run(t, &s, 2, input = false) { return }
	s.storm = 0
	if !sim_run(t, &s, 2, input = false) { return }
	testing.expect_value(t, s.server.tick, MAX)
	// No tick after it, and trying one changes nothing the corrections below need.
	for tick in ([4]u32{MAX - 1, MAX, 0, 1}) { testing.expect(t, !predict_tick(&s.pred, tick)) }
	testing.expect_value(t, s.pred.stats.resets, before.resets)
	// The server is done: only its last snapshots arrive. Since the pause, those of the kicked ticks
	// MAX - 6 to MAX - 2 each correct; after the replay from MAX - 2 the last two agree with it.
	buf: [dynamic]u8
	defer delete(buf)
	for _ in 0 ..< s.down {
		s.g += 1
		for due(&s, &s.downq, &buf) {
			testing.expect_value(t, client_apply(&s.client, buf[:]), Refusal.None)
			predict_reconcile(&s.pred)
		}
	}
	testing.expect_value(t, s.client.newest, MAX)
	st := s.pred.stats
	testing.expectf(t, st.mispredicts == before.mispredicts + 5 && st.forced == before.forced, "%v, before %v", st, before)
	for id in s.owned { testing.expectf(t, ship_dist(s.got[id], s.ships[id]) < 0.05, "ship %d: %v, server %v", id, s.got[id], s.ships[id]) }
	testing.expect_value(t, perrors, 2) // each side took its last tick
}

// The last 200 ticks before MAX and 100 after, with loss, reorder and corrections, beside a twin
// that ends as many ticks after a low start: the same seed and the same place in every ring, so
// only a tick near MAX taken for something else could tell the two apart. Each side logs one error.
@(test)
limit_predict_twin :: proc(t: ^testing.T) {
	testing.set_fail_timeout(t, 60 * time.Second)
	at_end := 0
	for seed in u64(80) ..< 84 {
		hi, lo: Sim
		defer sim_destroy(&hi)
		defer sim_destroy(&lo)
		starts := [2]u32{MAX - 200, (MAX - 200) % (1 << 16)}
		for s, i in ([2]^Sim{&hi, &lo}) {
			if !sim_init(t, s, seed) { return }
			server_start_at(&s.server, starts[i])
			s.g = int(starts[i])
			s.last = starts[i] + 200
			s.loss_up, s.loss_down, s.jitter, s.storm = 0.2, 0.2, 2, 0.1
		}
		for i in 1 ..= 300 {
			if !sim_run(t, &hi, 1) || !sim_run(t, &lo, 1) { return }
			ok := hi.pred.stats == lo.pred.stats && hi.server.stats == lo.server.stats && hi.isrv.stats == lo.isrv.stats
			ok &&= hi.client.stats == lo.client.stats && hi.peer.stats == lo.peer.stats
			for id in 0 ..< PSHIPS { ok &&= hi.ships[id] == lo.ships[id] && hi.got[id] == lo.got[id] }
			if !testing.expectf(t, ok, "seed %d, %d ticks after the start: the twins differ: %v, %v", seed, i, hi.pred.stats, lo.pred.stats) { return }
		}
		testing.expect_value(t, hi.server.tick, MAX)
		testing.expect_value(t, hi.pred.newest, MAX)
		testing.expect(t, hi.pred.stats.mispredicts > 0)
		testing.expect_value(t, perrors, 2)
		if hi.client.newest != MAX { continue }
		at_end += 1
		for id in hi.owned { testing.expect(t, ship_dist(hi.got[id], hi.ships[id]) < 0.05) }
	}
	testing.expect(t, at_end > 0)
}

// A round trip past the ring: every snapshot is taken as it is, none replays.
@(test)
predict_too_far :: proc(t: ^testing.T) {
	s: Sim
	defer sim_destroy(&s)
	// N - T = lead + down = PRED_RING; the round trip up + down stays under FLY, so deltas flow.
	if !sim_init(t, &s, 60, lead = 40, up = 2, down = PRED_RING - 40) { return }
	if !sim_run(t, &s, 400) { return }
	st := s.pred.stats
	testing.expectf(t, st.too_far > 300 && st.checks == 0 && st.replayed == 0 && st.forced == 0, "%v", st)
	testing.expect_value(t, s.isrv.stats.ahead, 0)
	testing.expect_value(t, perrors, 0)
}

// A round trip past the ring marks every row stale; then the client stalls past the ring, and its
// next live tick starts the history over. The rows after the reset are not stale: the first
// snapshot onto one compares and catches the stalled state (the server stepped on without the
// client's inputs), the one misprediction; none is forced. The snapshots onto the ticks before the reset are
// lost (the round trip shortened to lead 40 + down 3), so none is taken too far.
@(test)
predict_reset_stale :: proc(t: ^testing.T) {
	s: Sim
	defer sim_destroy(&s)
	if !sim_init(t, &s, 63, lead = 40, up = 2, down = PRED_RING - 40) { return }
	if !sim_run(t, &s, 200) { return }
	b := s.pred.stats
	testing.expectf(t, b.too_far > 100 && b.checks == 0 && b.forced == 0 && b.resets == 0, "%v", b)
	s.down, s.paused = 3, true
	drop_all(&s.downq)
	for i in 0 ..< PRED_RING + 10 + 40 {
		if i == PRED_RING + 10 { s.paused = false }
		if !sim_tick(t, &s) { return }
		drop_all(&s.downq)
	}
	r := s.pred.stats
	testing.expectf(t, r.resets == 1 && r.too_far == b.too_far && r.checks == 0, "%v", r)
	if !sim_run(t, &s, 200) { return }
	st := s.pred.stats
	testing.expectf(t, st.forced == 0 && st.too_far == b.too_far && st.checks > 150 && st.mispredicts == 1 && st.resets == 1, "%v", st)
	testing.expect_value(t, perrors, 0)
}

// A round trip past the ring, then a short one: the first snapshot within reach lands on a stale
// row, taken and replayed up to N without a compare; from then on every snapshot compares exact.
// The drawn ships never move across a reconcile: each take pulls the state back by about the lead
// and the forced replay pushes it forward again, both folded into the offsets, which glide out to
// the state. With a snap distance under the pull-back, the takes draw at once (the ships jump).
@(test)
predict_too_far_recover :: proc(t: ^testing.T) {
	for snap in ([2]f32{0, 0.05}) {
		s: Sim
		defer sim_destroy(&s)
		if !sim_init(t, &s, 62, lead = 40, up = 2, down = PRED_RING - 40) { return }
		s.draw = make(#soa[]Test_Ship, PSHIPS)
		s.smooth = true
		predict_snap_dist(&s.pred, 0, snap)
		if !sim_run(t, &s, 200) { return }
		b := s.pred.stats
		testing.expectf(t, b.too_far > 100 && b.checks == 0 && b.forced == 0 && b.replayed == 0, "%v", b)
		// The snapshots still in flight arrive after the first fresh ones and are older: refused.
		s.down = 3
		if !sim_run(t, &s, 200) { return }
		st := s.pred.stats
		testing.expectf(t, st.forced == 1 && st.replayed - b.replayed == 40 + 3 && st.checks > 190 && st.mispredicts == 0 && st.wrong == 0 && st.resets == 0, "%v", st)
		// Too far again, then every snapshot lost for longer than the lead: the first one after lands
		// on a row a live tick stepped after the last take, stale too. (The server resends in full only
		// after the loss shows, so the snapshots resume some ticks later.)
		s.down = PRED_RING - 40
		if !sim_run(t, &s, 200) { return }
		b = s.pred.stats
		testing.expectf(t, b.too_far > st.too_far + 100 && b.checks < st.checks + 30 && b.forced == 1 && b.mispredicts == 0, "%v", b)
		s.down = 3
		drop_all(&s.downq)
		for _ in 0 ..< 45 {
			if !sim_tick(t, &s) { return }
			drop_all(&s.downq)
		}
		testing.expectf(t, s.pred.stats.too_far == b.too_far && s.pred.stats.checks == b.checks, "%v %v", b, s.pred.stats)
		b = s.pred.stats
		if !sim_run(t, &s, 200) { return }
		st = s.pred.stats
		testing.expectf(t, st.forced == 2 && st.too_far == b.too_far && st.replayed - b.replayed == 40 + 3 && st.checks - b.checks > 150 && st.mispredicts == 0 && st.wrong == 0 && st.resets == 0, "%v %v", b, st)
		testing.expect_value(t, s.isrv.stats.ahead, 0)
		testing.expect_value(t, perrors, 0)
		if snap == 0 {
			testing.expectf(t, s.jump < 1e-3, "snap %v: drawn ships moved %v across a reconcile", snap, s.jump)
		} else {
			testing.expectf(t, s.jump > 0.5, "snap %v: drawn ships moved only %v across the takes", snap, s.jump)
		}
		// 200 ticks since the last take, 33 half-lives: the offsets are gone.
		for id in s.owned { testing.expectf(t, ship_dist(s.draw[id], s.got[id]) < 1e-3, "snap %v id %d: drawn %v, state %v", snap, id, s.draw[id], s.got[id]) }
	}
}

// The client behind the server (lead -6): every snapshot is past its tick, taken as the newest;
// the live ticks up to it only capture their input, and the drawn ships move with the state.
// Then at lead -3 its ticks follow the snapshots one by one, stepped from each taken state, and
// every snapshot compares equal; then a jump to lead 4 fills the ticks between. The move stays
// zero on both sides (the inputs reach the server late until the jump); the ships coast on their
// velocities.
@(test)
predict_behind :: proc(t: ^testing.T) {
	s: Sim
	defer sim_destroy(&s)
	if !sim_init(t, &s, 61, lead = -6, up = 2, down = 3) { return }
	s.draw = make(#soa[]Test_Ship, PSHIPS)
	s.smooth = true
	s.move, s.smove = {}, {}
	for id in s.owned { s.ships.vel[id] = {1.5, -0.75, 0} }
	if !sim_run(t, &s, 20, input = false) { return }
	b := s.pred.stats
	if !sim_run(t, &s, 200, input = false) { return }
	st := s.pred.stats
	testing.expectf(t, st.ahead - b.ahead == 200 && st.behind - b.behind == 200 && st.ticks == b.ticks && st.checks == b.checks && st.resets == b.resets, "%v", st)
	testing.expect_value(t, s.pred.newest, s.client.newest)
	// Each take moves the state on a tick, no error: not folded, the drawn ships move with the
	// state (folded, they would lag it by the run of takes, about 9 ticks of motion).
	testing.expectf(t, s.lag < 1e-3, "drawn ships stood %v off the state across the takes", s.lag)
	testing.expectf(t, s.jump > 0.01, "drawn ships moved only %v across a take", s.jump)
	s.lead = -3
	if !sim_run(t, &s, 200, input = false) { return }
	d := s.pred.stats
	testing.expectf(t, d.ticks - st.ticks == 200 && d.checks - st.checks >= 199 && d.mispredicts == 0 && d.resets == 0 && d.too_far == 0, "%v", d)
	// The clock jumps 7 ahead: the ticks between are filled, and the history goes on unbroken.
	s.lead = 4
	if !sim_run(t, &s, 200, input = false) { return }
	f := s.pred.stats
	testing.expectf(t, f.filled - d.filled == 7 && f.ticks - d.ticks == 207 && f.checks - d.checks >= 199 && f.mispredicts == 0 && f.resets == 0 && f.too_far == 0, "%v", f)
	testing.expect_value(t, perrors, 0)
}

// A predicted id the server despawns is freed at the snapshot that lacks it.
@(test)
predict_gone :: proc(t: ^testing.T) {
	s: Sim
	defer sim_destroy(&s)
	if !sim_init(t, &s, 70) { return }
	if !sim_run(t, &s, 100) { return }
	id := pop(&s.owned)
	testing.expect(t, server_despawn(&s.server, 0, id))
	if !sim_run(t, &s, 100) { return }
	testing.expect_value(t, s.pred.stats.gone, 1)
	testing.expect(t, !predict_has(&s.pred, 0, id))
	testing.expectf(t, s.pred.stats.mispredicts == 0, "%v", s.pred.stats)
	testing.expect_value(t, perrors, 0)
}

// The server restarts under a predicting client, its ticks from 1 again: with the client, inputs
// and prediction reset, the ids the new server also has stay predicted, one it lacks is freed, and
// once the new run has settled the prediction is exact again and ends on the server's state.
@(test)
predict_restart :: proc(t: ^testing.T) {
	for n1, i in ([?]int{40, 64, 100, 700}) {
		s: Sim
		defer sim_destroy(&s)
		if !sim_init(t, &s, 90 + u64(i)) { return }
		if !sim_run(t, &s, n1) { return }
		peer_destroy(&s.server, &s.peer)
		server_destroy(&s.server)
		drop_all(&s.upq)
		drop_all(&s.downq)
		if !server_init(&s.server, &s.codec, {PSHIPS, 8}, {&s.ships, &s.units}, context.allocator, pcount) { return }
		if !peer_init(&s.server, &s.peer) { return }
		input_server_reset(&s.isrv)
		gone := pop(&s.owned) // not on the new server
		for j in 0 ..< 3 {
			id, ok := server_spawn(&s.server, 0)
			testing.expect(t, ok && id == s.owned[j])
			s.ships[id] = Test_Ship{pos = {f32(j) * 15, 5, 0}, rot = 1, hp = 50, alive = true}
		}
		s.remote = 5
		for {
			id, ok := server_spawn(&s.server, 0)
			testing.expect(t, ok)
			if id == s.remote { break }
			server_despawn(&s.server, 0, id)
		}
		s.ships[s.remote] = Test_Ship{pos = {0, 30, 0}, rot = 1, alive = true}

		client_reset(&s.client)
		input_client_reset(&s.icl)
		predict_reset(&s.pred)
		for id in s.owned { testing.expect(t, predict_has(&s.pred, 0, id)) }
		testing.expect(t, predict_has(&s.pred, 0, gone))
		s.g = 0
		was := s.pred.stats
		s.paused = true // as client_clock: no tick before a snapshot
		for s.client.newest == 0 { if !sim_tick(t, &s) { return } }
		s.paused = false
		testing.expect(t, !predict_has(&s.pred, 0, gone))
		// The state is taken as at the start, not as a snapshot too far behind.
		testing.expect_value(t, s.pred.stats.ahead, was.ahead + 1)
		testing.expect_value(t, s.pred.stats.too_far, was.too_far)
		if !sim_run(t, &s, 100) { return }
		base, missing := s.pred.stats, s.isrv.stats.missing
		if !sim_run(t, &s, 500) { return }
		st := s.pred.stats
		testing.expectf(t, st.mispredicts == base.mispredicts && st.too_far == base.too_far && st.checks - base.checks > 490, "%d ticks before: %v, at the start %v", n1, st, base)
		testing.expect_value(t, s.isrv.stats.missing, missing)
		testing.expect_value(t, s.client.stats.stale, 0)
		// The inputs stop, and the client with them: it ends where the server does.
		s.move.stick = 0
		s.paused = true
		if !sim_run(t, &s, 60, false) { return }
		for id in s.owned {
			testing.expectf(t, ship_dist(s.got[id], s.ships[id]) < 1, "ship %d: %v, the server has %v", id, s.got[id], s.ships[id])
		}
		testing.expect_value(t, perrors, 0)
	}
}

// predict_reset forgets the rows and the offsets: the next tick is recorded as the first of a new
// history (a NaN falls back to the field's lowest value, as with no row before it; the old rows'
// staleness does not carry over), and a ship drawn away from its state is drawn at it.
@(test)
predict_reset_rows :: proc(t: ^testing.T) {
	s: Sim
	defer sim_destroy(&s)
	if !sim_init(t, &s, 95) { return }
	s.draw = make(#soa[]Test_Ship, PSHIPS)
	s.smooth = true
	if !sim_run(t, &s, 60) { return }
	id := s.owned[0]
	s.ships.pos[id].x += 7
	for n := 0; n < 20 && ship_dist(s.draw[id], s.got[id]) < 1; n += 1 { if !sim_tick(t, &s) { return } }
	testing.expect(t, ship_dist(s.draw[id], s.got[id]) >= 1)
	newest := s.pred.newest
	s.pred.stale = true

	predict_reset(&s.pred)
	input_client_reset(&s.icl)
	predict_draw(&s.pred, {&s.draw, nil})
	testing.expectf(t, ship_dist(s.draw[id], s.got[id]) < 1e-5, "drawn %v, state %v", s.draw[id], s.got[id])
	s.got.pos[id].x = math.nan_f32()
	testing.expect(t, predict_tick(&s.pred, newest + 1))
	testing.expect_value(t, s.got.pos[id].x, -4096)
	testing.expect(t, !s.pred.stale[int((newest + 1) % PRED_RING)])
}

// Smoothing: the server moves and turns every owned ship twice, 3 ticks (50 ms) apart. The drawn
// ships do not move across any reconcile (the corrections, both stacked, go into the offsets),
// then draw where the state is once the offsets decay. With a snap distance under the jump, the
// position draws at the state at once (the drawn ships jump) while the turn is still smoothed.
@(test)
predict_smooth_jump :: proc(t: ^testing.T) {
	for snap in ([2]f32{0, 2}) {
		s: Sim
		defer sim_destroy(&s)
		if !sim_init(t, &s, 80) { return }
		s.draw = make(#soa[]Test_Ship, PSHIPS)
		s.smooth = true
		predict_snap_dist(&s.pred, 0, snap)
		// Turned about y from the start, so the offset (about z after the first turn) and the state
		// do not commute either: the offset's side of the product matters.
		for id in s.owned { s.ships.rot[id] = quaternion(w = math.cos(f32(0.5)), x = 0, y = math.sin(f32(0.5)), z = 0) }
		if !sim_run(t, &s, 60) { return }
		testing.expectf(t, s.pred.stats.mispredicts <= 1, "snap %v warm-up: %v", snap, s.pred.stats)
		base := s.pred.stats.mispredicts
		turn := quaternion(w = math.cos(f32(0.4)), x = 0, y = 0, z = math.sin(f32(0.4)))
		kick :: proc(s: ^Sim, turn: quaternion128) {
			for id in s.owned {
				s.ships.pos[id].x += 5
				s.ships.rot[id] = turn * s.ships.rot[id]
			}
		}
		kick(&s, turn)
		if !sim_run(t, &s, 3) { return }
		kick(&s, quaternion(w = math.cos(f32(0.3)), x = math.sin(f32(0.3)), y = 0, z = 0)) // another axis: the turns do not commute
		// Each kick reaches the client lead + down ticks on; look just after the second.
		if !sim_run(t, &s, s.lead + s.down + 1) { return }
		testing.expectf(t, s.pred.stats.mispredicts >= base + 2, "snap %v: %v", snap, s.pred.stats)
		if snap == 0 {
			testing.expectf(t, s.jump < 1e-3, "snap %v: drawn ships moved %v across a reconcile", snap, s.jump)
		} else {
			testing.expectf(t, s.jump > 4.9, "snap %v: drawn ships moved only %v across the snaps", snap, s.jump)
		}
		s.jump = 0
		for id in s.owned {
			d := linalg.length(s.draw.pos[id] - s.got.pos[id])
			if snap == 0 {
				// Both 5 unit corrections, 5 and 8 ticks decayed (2.8 and 2.0), still in the offset.
				testing.expectf(t, d > 4.5 && d < 6, "snap %v id %d: drawn %v from the state", snap, id, d)
			} else {
				testing.expectf(t, d < 1e-3, "snap %v id %d: drawn %v from the state", snap, id, d)
			}
			qd, qs := transmute([4]f32)s.draw.rot[id], transmute([4]f32)s.got.rot[id]
			testing.expectf(t, min(linalg.length(qd - qs), linalg.length(qd + qs)) > 0.2, "snap %v id %d: the turn is not smoothed", snap, id)
		}
		// 2 s: 20 half-lives.
		if !sim_run(t, &s, 120) { return }
		testing.expectf(t, s.jump < 1e-3, "snap %v: drawn ships moved %v across a reconcile", snap, s.jump)
		for id in s.owned {
			got := s.got[id]
			testing.expectf(t, ship_dist(s.draw[id], got) < 1e-3, "snap %v id %d: drawn %v, state %v", snap, id, s.draw[id], got)
		}
		testing.expect_value(t, perrors, 0)
	}
}

// The field helpers alone: a wrapped field's correction goes the short way round, and a quaternion
// offset past a half turn (w < 0) decays the short way to the identity.
@(test)
predict_smooth_fields :: proc(t: ^testing.T) {
	R :: f32(6.2832)
	ids, slots := []u32{0}, []u32{0}
	offs, save: [1]f32
	state := [1]f32{6.2}
	smooth_f32(.Reset, raw_data(state[:]), nil, ids, slots, offs[:], save[:], 1, 0, 1, R, 0, 1)
	smooth_f32(.Save, raw_data(state[:]), nil, ids, slots, offs[:], save[:], 1, 0, 1, R, 0, 1)
	state[0] = 0.1
	smooth_f32(.Fold, raw_data(state[:]), nil, ids, slots, offs[:], save[:], 1, 0, 1, R, 0, 1)
	testing.expectf(t, abs(offs[0] - (6.1 - R)) < 1e-5, "wrapped offset %v", offs[0])
	drawn: [1]f32
	smooth_f32(.Draw, raw_data(state[:]), raw_data(drawn[:]), ids, slots, offs[:], save[:], 1, 0, 1, R, 0, 1)
	testing.expectf(t, abs(drawn[0] - (6.2 - R)) < 1e-5, "drawn %v", drawn[0])
	// A turn of 1.9 pi as its offset: w < 0. Halving it must give 0.95 pi the other way, not 0.95 pi on.
	a := f32(0.95 * math.PI)
	q := [1][4]f32{{0, 0, math.sin(a), math.cos(a)}}
	smooth_quat(.Decay, nil, nil, nil, slots, ([^]f32)(&q)[:4], nil, 4, 0, 0.5)
	h := q[0]
	testing.expectf(t, h.w > 0.99 * math.cos(f32(0.025 * math.PI)) && h.z < 0, "decayed %v", h)
}
