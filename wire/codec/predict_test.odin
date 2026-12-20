package codec

import "core:math/rand"
import "core:testing"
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
	for &d in s.upq { delete(d.pkt) }
	for &d in s.downq { delete(d.pkt) }
	delete(s.upq)
	delete(s.downq)
	delete(s.owned)
	delete(s.ships)
	delete(s.units)
	delete(s.got)
	delete(s.got_units)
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
	// Client: predict tick g + lead and send its input with the ack.
	if input && rand.uint32(s.gen) % 4 == 0 {
		s.move.stick = {rand.float32(s.gen) * 1.4 - 0.7, rand.float32(s.gen) * 1.4 - 0.7}
		s.move.yaw = rand.float32(s.gen) * 6.28
	}
	if !testing.expect(t, predict_tick(&s.pred, u32(s.g + s.lead))) { return false }
	queue(s, &s.upq, input_client_encode(&s.icl, client_ack(&s.client)), s.up, s.loss_up)
	// Server: take the inputs due, step tick g, capture, send.
	for due(s, &s.upq, &buf) {
		ack, ok := input_server_take(&s.isrv, buf[:], s.server.tick)
		if ok { server_ack(&s.server, &s.peer, ack) }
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
	// Client: apply the snapshots due, reconcile each.
	for due(s, &s.downq, &buf) {
		if client_apply(&s.client, buf[:]) != .None { continue }
		for id in s.owned {
			if id_has(client_present(&s.client, 0), id) && !predict_has(&s.pred, 0, id) {
				testing.expect(t, predict_add(&s.pred, 0, id))
			}
		}
		predict_reconcile(&s.pred)
	}
	return true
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
	testing.expectf(t, st.checks + st.too_far + st.ahead == s.client.stats.applied, "%v, applied %d", st, s.client.stats.applied)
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
		testing.expectf(t, st.replayed == st.mispredicts * (s.lead + s.down), "storm %v: %v", storm, st)
		testing.expect_value(t, perrors, 0)
	}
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
	testing.expectf(t, st.too_far > 300 && st.checks == 0 && st.replayed == 0, "%v", st)
	testing.expect_value(t, s.isrv.stats.ahead, 0)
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
