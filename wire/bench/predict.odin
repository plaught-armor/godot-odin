package wire_bench

// The prediction rows: one client predicting n_pred owned ships against an in-process server,
// the snapshot of each server tick applied at once while the client runs D ticks ahead, so every
// reconcile compares the row D ticks back and, on a misprediction, replays D ticks. Clean: the
// ships coast the same on both sides, every reconcile compares equal. Mispredicting: the server
// nudges every owned ship each tick, every reconcile rolls back and replays D ticks (with the
// smoothing fold). Each row prints the median per call.

import "core:fmt"
import "core:slice"
import "core:time"
import "../codec"

@(private = "file")
PRED_DT :: f32(1.0 / 60)

@(private = "file")
Pred_Bench :: struct {
	cd:     codec.Codec,
	ships:  #soa[]Bench_Ship, // the server's
	got:    #soa[]Bench_Ship, // the client's
	move:   Bench_Move,
	server: codec.Server,
	peer:   codec.Peer,
	isrv:   codec.Input_Server,
	client: codec.Client,
	icl:    codec.Input_Client,
	pred:   codec.Predict,
	owned:  [dynamic]u32,
}

// Both sides coast the predicted ships.
@(private = "file")
pred_bench_step :: proc(user: rawptr, tick: u32, replay: bool) {
	b := (^Pred_Bench)(user)
	for id in b.owned {
		if codec.predict_has(&b.pred, 0, id) { b.got.pos[id] += b.got.vel[id] * PRED_DT }
	}
}

// One round of n_pred ships at depth D: warm-up, then ROUNDS ticks timed. nudge: the server moves
// every owned ship off its prediction each tick.
@(private = "file")
pred_bench_round :: proc(n_pred, depth: int, nudge: bool) -> (tick_ns, rec_ns: f64, st: codec.Predict_Stats, ok: bool) {
	WARM :: 100
	ROUNDS :: 600
	b := new(Pred_Bench)
	defer free(b)
	cok: bool
	b.cd, cok = pred_codec()
	if !cok { gate_fail("predict: pred_codec failed"); return }
	b.ships = make(#soa[]Bench_Ship, n_pred)
	defer delete(b.ships)
	b.got = make(#soa[]Bench_Ship, n_pred)
	defer delete(b.got)
	defer delete(b.owned)
	max_n := []int{n_pred}
	if !codec.server_init(&b.server, &b.cd, max_n, {&b.ships}, context.allocator) { gate_fail("predict: server_init"); return }
	defer codec.server_destroy(&b.server)
	if !codec.peer_init(&b.server, &b.peer) { gate_fail("predict: peer_init"); return }
	defer codec.peer_destroy(&b.server, &b.peer)
	if !codec.input_server_init(&b.isrv, &b.cd, context.allocator) { gate_fail("predict: input_server_init"); return }
	defer codec.input_server_destroy(&b.isrv)
	if !codec.client_init(&b.client, &b.cd, max_n, {&b.got}, context.allocator) { gate_fail("predict: client_init"); return }
	defer codec.client_destroy(&b.client)
	if !codec.input_client_init(&b.icl, &b.cd, context.allocator, nil, 3) { gate_fail("predict: input_client_init"); return }
	defer codec.input_client_destroy(&b.icl)
	if !codec.predict_init(&b.pred, &b.client, &b.icl, {&b.move}, {n_pred}, pred_bench_step, b, context.allocator) { gate_fail("predict: predict_init"); return }
	defer codec.predict_destroy(&b.pred)
	for i in 0 ..< n_pred {
		id, sok := codec.server_spawn(&b.server, 0)
		if !sok { gate_fail("predict: server_spawn"); return }
		b.ships[id] = Bench_Ship{pos = {f32(i) * 8, 0, 0}, rot = 1, vel = {1.5, -0.75, f32(i % 5) * 0.1}}
		append(&b.owned, id)
	}
	ticks := make([]f64, ROUNDS)
	defer delete(ticks)
	recs := make([]f64, ROUNDS)
	defer delete(recs)
	nt, nr := 0, 0
	for g in 1 ..= WARM + ROUNDS {
		timed := g > WARM
		if g == WARM + 1 { st = b.pred.stats }
		t0 := time.tick_now()
		if !codec.predict_tick(&b.pred, u32(g + depth)) { gate_fail("predict: predict_tick refused"); return }
		if timed && nt < ROUNDS {
			ticks[nt] = f64(time.duration_nanoseconds(time.tick_since(t0)))
			nt += 1
		}
		ack, aok := codec.input_server_take(&b.isrv, codec.input_client_encode(&b.icl, codec.client_ack(&b.client)), b.server.tick)
		if aok { codec.server_ack(&b.server, &b.peer, ack) }
		for id in b.owned {
			b.ships.pos[id] += b.ships.vel[id] * PRED_DT
			if nudge { b.ships.pos[id].x += 0.05 }
		}
		if !codec.server_capture(&b.server) { gate_fail("predict: server_capture"); return }
		pkt, _ := codec.server_encode(&b.server, &b.peer)
		if len(pkt) == 0 || codec.client_apply(&b.client, pkt) != .None { continue }
		for id in b.owned {
			if codec.id_has(codec.client_present(&b.client, 0), id) && !codec.predict_has(&b.pred, 0, id) {
				if !codec.predict_add(&b.pred, 0, id) { gate_fail("predict: predict_add"); return }
			}
		}
		t1 := time.tick_now()
		codec.predict_reconcile(&b.pred)
		if timed && nr < ROUNDS {
			recs[nr] = f64(time.duration_nanoseconds(time.tick_since(t1)))
			nr += 1
		}
	}
	e := b.pred.stats
	st = codec.Predict_Stats{checks = e.checks - st.checks, mispredicts = e.mispredicts - st.mispredicts, replayed = e.replayed - st.replayed, too_far = e.too_far - st.too_far, resets = e.resets - st.resets}
	if nt == 0 || nr == 0 { gate_fail("predict: nothing timed (%d ticks, %d reconciles)", nt, nr); return }
	slice.sort(ticks[:nt])
	slice.sort(recs[:nr])
	return ticks[nt / 2], recs[nr / 2], st, true
}

bench_predict :: proc() {
	fmt.println("predict: median µs per call; clean = every reconcile compares equal, mispredict = each replays D ticks")
	fmt.printfln("%6s %3s %10s %12s %16s", "n_pred", "D", "tick", "reconcile", "mispredict")
	for n in ([3]int{1, 8, 64}) {
		for d in ([3]int{4, 16, 62}) {
			tc, rc, sc, okc := pred_bench_round(n, d, false)
			tm, rm, sm, okm := pred_bench_round(n, d, true)
			if !okc || !okm { continue }
			// Every timed reconcile was the kind the row names.
			if sc.checks != 600 || sc.mispredicts != 0 || sc.too_far != 0 || sc.resets != 0 {
				gate_fail("predict n %d D %d clean: %v", n, d, sc)
			}
			if sm.mispredicts != 600 || sm.replayed != 600 * d || sm.too_far != 0 || sm.resets != 0 {
				gate_fail("predict n %d D %d mispredict: %v", n, d, sm)
			}
			fmt.printfln("%6d %3d %10.2f %12.2f %16.2f", n, d, (tc + tm) / 2000, rc / 1000, rm / 1000)
		}
	}
}
