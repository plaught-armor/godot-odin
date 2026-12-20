package wire_bench

// Culling and budget rows: VIEW_CLIENTS views over VIEW_N entities, each client capped at
// VIEW_CAP bytes a tick, VIEW_MOVING of the entities moving and VIEW_CHURN spawning and
// despawning each tick. No client decodes: each acks, VIEW_RTT ticks late, the newest packet it
// was sent by then, all applied, so the server's views run as on a lossless link. Each row runs
// VIEW_RUNS times, grid then exact; it prints the medians over the runs of the per-run medians
// and p99s of interest.update (once a tick, every view), server_encode (once a tick per client)
// and the whole tick (capture, update, every encode and ack), and the memory the views hold.
// The tick's p99 is reported against the 16.6 ms of a 60 Hz tick, not gated. "view-full" runs the
// rows with every id relevant (max_relevant = max_n, no hold cap): the most a view's set and a
// client's tracked ids cost.

import "core:fmt"
import "core:slice"
import "core:time"
import "../codec"
import "../crypto"
import "../endpoint"
import "../interest"

VIEW_N :: 100_000
VIEW_MAX_N :: VIEW_N + 4096 // ids a despawn holds back for SNAP_RING ticks, and for holders
VIEW_CLIENTS :: #config(WIRE_VIEW_CLIENTS, 4096) // -define:WIRE_VIEW_CLIENTS=n for fewer clients
VIEW_CAP :: 1200 // bytes a tick a client gets
VIEW_RATE :: 60
VIEW_FIELD :: 3200 // the world is VIEW_FIELD x VIEW_FIELD
VIEW_RADIUS :: 50
VIEW_GROUPS :: 64 // client v joins group v % VIEW_GROUPS, of VIEW_GROUP_SIZE entities
VIEW_GROUP_SIZE :: 32
VIEW_ALWAYS :: 8
VIEW_RELEVANT :: 1024 // ids a view's set holds; a client holds twice that
VIEW_MOVING :: 10 // percent
VIEW_CHURN :: 20 // spawns and despawns a tick
VIEW_RTT :: 3 // ticks
VIEW_WARM :: 60
VIEW_TICKS :: 120
VIEW_RUNS :: 5

View_Run :: struct {
	update_med, update_p99: f64, // ms
	encode_med, encode_p99: f64, // us per client
	tick_med, tick_p99:     f64, // ms
	capture_med, ack_med:   f64, // ms a tick: server_capture, and every client's server_ack
	replay_med:             f64, // ms a tick replaying the workers' logs (view-par only)
	bytes:                  f64, // snapshot bytes per client per tick
	over:                   int, // packets past the cap
	stale_max:              int, // the most stale ids any client held at the end
	held_mean:              f64, // ids a client held at the end
	peers, view, it:        int, // bytes: every peer, the server's view state, interest
	// Every client's, over the whole run: C and D+S ops sent, and of those, ops past a full
	// in-flight mask table and the ids sent a D+S for it.
	ops_c, ops_ds, unrecorded, forced_ds: int,
}

// once: one grid run only, for profiling. full: max_relevant = max_n and no hold cap.
bench_view :: proc(once := false, full := false) {
	rel := VIEW_MAX_N if full else VIEW_RELEVANT
	cd, ok := on_codec()
	if !ok {
		gate_fail("view: the codec did not build")
		return
	}
	for exact in ([2]bool{false, true}) {
		if once {
			r: View_Run
			run_ok := view_run(&cd, false, 1, rel, &r)
			fmt.printfln("view once: ok %v, update %.2f ms, encode %.1f us, tick %.1f ms, capture %.2f ms, acks %.2f ms", run_ok, r.update_med, r.encode_med, r.tick_med, r.capture_med, r.ack_med)
			return
		}
		runs: [VIEW_RUNS]View_Run
		for &r, i in runs {
			if !view_run(&cd, exact, u32(i + 1), rel, &r) {
				gate_fail("view: run %d (exact %v) failed", i, exact)
				return
			}
		}
		med :: proc(runs: []View_Run, f: proc(r: View_Run) -> f64) -> f64 {
			v: [VIEW_RUNS]f64
			for r, i in runs { v[i] = f(r) }
			slice.sort(v[:])
			return v[VIEW_RUNS / 2]
		}
		r := runs[:]
		last := runs[VIEW_RUNS - 1]
		fmt.printfln(
			"view %s%s %d clients x %d entities, %d B a tick, %d relevant: interest.update %.2f ms (p99 %.2f), server_encode %.1f us a client (p99 %.1f), tick %.1f ms (p99 %.1f, 60 Hz: 16.6; capture %.2f ms, acks %.2f ms), %.0f B a client a tick, %d over the cap, held %.0f, stale at most %d",
			"full " if full else "", "exact" if exact else "grid ", VIEW_CLIENTS, VIEW_N, VIEW_CAP, rel,
			med(r, proc(r: View_Run) -> f64 { return r.update_med }),
			med(r, proc(r: View_Run) -> f64 { return r.update_p99 }),
			med(r, proc(r: View_Run) -> f64 { return r.encode_med }),
			med(r, proc(r: View_Run) -> f64 { return r.encode_p99 }),
			med(r, proc(r: View_Run) -> f64 { return r.tick_med }),
			med(r, proc(r: View_Run) -> f64 { return r.tick_p99 }),
			med(r, proc(r: View_Run) -> f64 { return r.capture_med }),
			med(r, proc(r: View_Run) -> f64 { return r.ack_med }),
			med(r, proc(r: View_Run) -> f64 { return r.bytes }),
			last.over, last.held_mean, last.stale_max,
		)
		if exact { continue }
		mib :: proc(b: int) -> f64 { return f64(b) / (1 << 20) }
		fmt.printfln(
			"view %smemory: peers %d B (%.1f MiB, %d B a client), server view %d B (%.1f MiB), interest and its sets %d B (%.1f MiB); total %.1f MiB",
			"full " if full else "", last.peers, mib(last.peers), last.peers / VIEW_CLIENTS, last.view, mib(last.view), last.it, mib(last.it),
			mib(last.peers + last.view + last.it),
		)
		for rr in runs { if rr.over != 0 { gate_fail("view: %d packets past the %d B cap", rr.over, VIEW_CAP) } }
	}
}

// The p50 and p99 of samples; sorts them.
view_pct :: proc(s: []f64) -> (p50, p99: f64) {
	slice.sort(s)
	return s[len(s) / 2], s[min(len(s) - 1, len(s) * 99 / 100)]
}

// workers > 0 runs interest.update, the acks and the encodes on a pool of that many threads (view-par); then
// encode_med and encode_p99 are their wall time a tick, in ms, and ack_med is 0.
view_run :: proc(cd: ^codec.Codec, exact: bool, seed: u32, rel: int, out: ^View_Run, workers := 0) -> bool {
	units := make(#soa[]Bench_Unit, VIEW_MAX_N)
	defer delete(units)
	pos := make([][2]f32, VIEW_MAX_N)
	defer delete(pos)
	server: codec.Server
	max_n := []int{VIEW_MAX_N}
	if !codec.server_init(&server, cd, max_n, {&units}, context.allocator) { return false }
	defer codec.server_destroy(&server)
	rng := seed * 2654435761 + 1
	next :: proc(r: ^u32) -> u32 {
		r^ = r^ * 1664525 + 1013904223
		return r^ >> 8
	}
	place :: proc(units: #soa[]Bench_Unit, pos: [][2]f32, id: u32, r: ^u32) {
		x, z := f32(next(r) % VIEW_FIELD) - VIEW_FIELD / 2, f32(next(r) % VIEW_FIELD) - VIEW_FIELD / 2
		units[id] = {pos = {x, 0, z}, hp = 1000, alive = true}
		pos[id] = {x, z}
	}
	live := make([dynamic]u32, 0, VIEW_MAX_N)
	defer delete(live)
	for _ in 0 ..< VIEW_N {
		id, sok := codec.server_spawn(&server, 0)
		if !sok { return false }
		place(units, pos, id, &rng)
		append(&live, id)
	}
	it: interest.Interest
	if !interest.init(&it, {max_n = VIEW_MAX_N, max_views = VIEW_CLIENTS, max_groups = VIEW_GROUPS, dims = 2, radius = VIEW_RADIUS, max_relevant = rel}) { return false }
	defer interest.destroy(&it)
	if !interest.set_positions_2d(&it, pos) { return false }
	peers := make([]codec.Peer, VIEW_CLIENTS)
	defer delete(peers)
	sent := make([][VIEW_RTT + 1]u32, VIEW_CLIENTS)
	defer delete(sent)
	ptrs := make([]^codec.Peer, VIEW_CLIENTS)
	defer delete(ptrs)
	pacts := make([]codec.Ack, VIEW_CLIENTS)
	defer delete(pacts)
	opened := 0
	defer for i in 0 ..< opened { codec.peer_destroy(&server, &peers[i]) }
	for g in 0 ..< VIEW_GROUPS {
		for j in 0 ..< VIEW_GROUP_SIZE { interest.group_add(&it, g, live[(g * 7919 + j * 104729) % VIEW_N]) or_return }
	}
	for j in 0 ..< VIEW_ALWAYS { interest.set_always(&it, live[j * 12289], true) or_return }
	overhead := endpoint.LONG_HEADER + crypto.TAG_BYTES
	held_cap := [1]int{2 * rel} // past max_n: no cap
	for v in 0 ..< VIEW_CLIENTS {
		if !codec.peer_init(&server, &peers[v], VIEW_CAP * VIEW_RATE, VIEW_RATE, overhead, max_held = held_cap[:]) { return false }
		opened += 1
		interest.view_open(&it, v) or_return
		peers[v].kinds[0].relevant = interest.view_set(&it, v)
		ptrs[v] = &peers[v]
		eye := [3]f32{f32(next(&rng) % VIEW_FIELD) - VIEW_FIELD / 2, f32(next(&rng) % VIEW_FIELD) - VIEW_FIELD / 2, 0}
		interest.view_set_grid(&it, v, eye, exact) or_return
		interest.view_join(&it, v, v % VIEW_GROUPS) or_return
	}
	pool: View_Pool
	if workers > 0 {
		if !view_pool_init(&pool, &server, &it, ptrs, pacts, workers) {
			view_pool_destroy(&pool)
			return false
		}
	}
	defer if workers > 0 { view_pool_destroy(&pool) }
	repl := make([]f64, VIEW_TICKS)
	defer delete(repl)
	upd := make([]f64, VIEW_TICKS)
	defer delete(upd)
	capt := make([]f64, VIEW_TICKS)
	defer delete(capt)
	acks := make([]f64, VIEW_TICKS)
	defer delete(acks)
	tick := make([]f64, VIEW_TICKS)
	defer delete(tick)
	enc := make([]f64, VIEW_TICKS * VIEW_CLIENTS)
	defer delete(enc)
	bytes := 0
	for round in 0 ..< VIEW_WARM + VIEW_TICKS {
		m := round - VIEW_WARM
		for id in live {
			if next(&rng) % 100 >= VIEW_MOVING { continue }
			d := [2]f32{f32(next(&rng) % 7) - 3, f32(next(&rng) % 7) - 3}
			p := pos[id] + d
			if abs(p.x) >= VIEW_FIELD / 2 || abs(p.y) >= VIEW_FIELD / 2 { continue }
			pos[id] = p
			units[id].pos = {p.x, 0, p.y}
			units[id].hp = max(units[id].hp - 0.5, 0)
		}
		for _ in 0 ..< VIEW_CHURN {
			j := int(next(&rng)) % len(live)
			codec.server_despawn(&server, 0, live[j]) or_return
			units[live[j]] = {}
			id, sok := codec.server_spawn(&server, 0)
			if !sok { return false }
			place(units, pos, id, &rng)
			live[j] = id
		}
		t0 := time.tick_now()
		codec.server_capture(&server) or_return
		t1 := time.tick_now()
		if workers > 0 {
			view_pool_update(&pool, codec.server_present(&server, 0)) or_return
		} else {
			interest.update(&it, codec.server_present(&server, 0)) or_return
		}
		for &p, v in peers { p.kinds[0].relevant = interest.view_set(&it, v) }
		t2 := time.tick_now()
		now := server.tick
		ack_ns: f64
		if workers > 0 {
			// The acks a serial tick folds after a client's encode, folded just before it: each
			// encode has one more acked baseline, so the packets are smaller than the serial rows'.
			for v in 0 ..< VIEW_CLIENTS {
				pacts[v] = {}
				if now > VIEW_RTT {
					at := now - VIEW_RTT
					if got := sent[v][at % (VIEW_RTT + 1)]; got == at { pacts[v] = {got, ~u32(0)} }
				}
			}
			e0 := time.tick_now()
			sok, re := view_pool_run(&pool)
			if !sok { return false }
			if m >= 0 {
				enc[m] = f64(time.duration_nanoseconds(time.tick_since(e0))) / 1e6
				repl[m] = re / 1e6
			}
			for p, v in ptrs {
				sent[v][now % (VIEW_RTT + 1)] = now if p.pkt != nil else 0
				if p.pkt != nil {
					if m >= 0 { bytes += len(p.pkt) }
					if len(p.pkt) + overhead > VIEW_CAP { out.over += 1 }
				}
			}
		}
		for &p, v in peers {
			if workers > 0 { break }
			e0 := time.tick_now()
			pkt, _ := codec.server_encode(&server, &p)
			if m >= 0 { enc[m * VIEW_CLIENTS + v] = f64(time.duration_nanoseconds(time.tick_since(e0))) / 1e3 }
			s := &sent[v]
			s[now % (VIEW_RTT + 1)] = now if pkt != nil else 0
			if pkt != nil {
				if m >= 0 { bytes += len(pkt) }
				if len(pkt) + overhead > VIEW_CAP { out.over += 1 }
			}
			// The client acks the newest packet it got VIEW_RTT ticks ago or earlier.
			if now > VIEW_RTT {
				at := now - VIEW_RTT
				if got := s[at % (VIEW_RTT + 1)]; got == at {
					a0 := time.tick_now()
					codec.server_ack(&server, &p, {got, ~u32(0)})
					ack_ns += f64(time.duration_nanoseconds(time.tick_since(a0)))
				}
			}
		}
		if m >= 0 {
			upd[m] = f64(time.duration_nanoseconds(time.tick_diff(t1, t2))) / 1e6
			capt[m] = f64(time.duration_nanoseconds(time.tick_diff(t0, t1))) / 1e6
			acks[m] = ack_ns / 1e6
			tick[m] = f64(time.duration_nanoseconds(time.tick_since(t0))) / 1e6
		}
	}
	out.update_med, out.update_p99 = view_pct(upd)
	out.encode_med, out.encode_p99 = view_pct(enc[:VIEW_TICKS] if workers > 0 else enc)
	out.replay_med, _ = view_pct(repl)
	out.tick_med, out.tick_p99 = view_pct(tick)
	out.capture_med, _ = view_pct(capt)
	out.ack_med, _ = view_pct(acks)
	out.bytes = f64(bytes) / f64(VIEW_TICKS * VIEW_CLIENTS)
	held := 0
	for &p in peers {
		out.stale_max = max(out.stale_max, codec.peer_stale(&p, 0))
		held += codec.peer_held(&p, 0)
		out.peers += codec.peer_memory(&p)
		out.ops_c += p.stats.ops[.C]
		out.ops_ds += p.stats.ops[.DS]
		out.unrecorded += p.stats.unrecorded
		out.forced_ds += p.stats.forced_ds
	}
	out.held_mean = f64(held) / VIEW_CLIENTS
	out.view = codec.view_memory(&server)
	out.it = interest.memory(&it)
	return true
}

