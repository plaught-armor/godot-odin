package wire_bench

// The view rows with the clients split across a fixed pool of worker threads: each tick, one
// range of clients per thread folds each client's ack and then encodes it
// (codec.server_step_range), then the main thread replays the workers' logs in range order. interest.update stays on the main thread. "view-par [n ...]" runs the
// grid and exact rows for each worker count (default 1 2 4 8 16) and prints the tick, the update,
// each phase's wall time and the replays, medians and p99s over the runs as in the view rows.

import "core:fmt"
import "core:slice"
import "core:sync"
import "core:thread"
import "core:time"
import "../codec"

// One range of clients and the worker that runs it.
View_Job :: struct {
	peers: []^codec.Peer,
	acks:  []codec.Ack,
	wk:    codec.Worker,
	ok:    bool,
}

// n - 1 threads plus the main thread, made once per server and joined at its end. Each tick the
// main thread passes start; every thread runs its job, then meets at done.
View_Pool :: struct {
	server:      ^codec.Server,
	threads:     []^thread.Thread,
	jobs:        []View_Job,
	start, done: sync.Barrier,
	quit:        bool,
}

view_pool_init :: proc(pool: ^View_Pool, s: ^codec.Server, peers: []^codec.Peer, acks: []codec.Ack, n: int) -> bool {
	pool^ = {server = s, jobs = make([]View_Job, n), threads = make([]^thread.Thread, n - 1)}
	for &j, i in pool.jobs {
		lo, hi := i * len(peers) / n, (i + 1) * len(peers) / n
		j.peers, j.acks = peers[lo:hi], acks[lo:hi]
		if !codec.worker_init(s, &j.wk) { return false }
	}
	sync.barrier_init(&pool.start, n)
	sync.barrier_init(&pool.done, n)
	for &th, i in pool.threads {
		th = thread.create_and_start_with_poly_data2(pool, i + 1, proc(pool: ^View_Pool, i: int) {
			for {
				sync.barrier_wait(&pool.start)
				if pool.quit { return }
				view_job(pool, &pool.jobs[i])
				sync.barrier_wait(&pool.done)
			}
		})
	}
	return true
}

view_job :: proc(pool: ^View_Pool, j: ^View_Job) {
	j.ok = codec.server_step_range(pool.server, j.peers, j.acks, &j.wk)
}

// Runs one step on every thread, then replays the workers in range order. False when a range
// failed.
view_pool_run :: proc(pool: ^View_Pool) -> (ok: bool, replay_ns: f64) {
	sync.barrier_wait(&pool.start)
	view_job(pool, &pool.jobs[0])
	sync.barrier_wait(&pool.done)
	t0 := time.tick_now()
	ok = true
	for &j in pool.jobs {
		ok &&= j.ok
		codec.worker_replay(pool.server, &j.wk)
	}
	return ok, f64(time.duration_nanoseconds(time.tick_since(t0)))
}

view_pool_destroy :: proc(pool: ^View_Pool) {
	pool.quit = true
	if len(pool.threads) > 0 { sync.barrier_wait(&pool.start) }
	for th in pool.threads {
		thread.join(th)
		thread.destroy(th)
	}
	for &j in pool.jobs { codec.worker_destroy(&j.wk) }
	delete(pool.jobs)
	delete(pool.threads)
}

bench_view_par :: proc(counts: []int) {
	cd, ok := on_codec()
	if !ok {
		gate_fail("view-par: the codec did not build")
		return
	}
	for n in counts {
		for exact in ([2]bool{false, true}) {
			runs: [VIEW_RUNS]View_Run
			for &r, i in runs {
				if !view_run(&cd, exact, u32(i + 1), VIEW_RELEVANT, &r, n) {
					gate_fail("view-par: run %d (%d workers, exact %v) failed", i, n, exact)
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
			fmt.printfln(
				"view-par %s %d workers, %d clients x %d entities: tick %.2f ms (p99 %.2f), interest.update %.2f ms, acks and encodes %.2f ms (p99 %.2f), replays %.3f ms, %.0f B a client a tick",
				"exact" if exact else "grid", n, VIEW_CLIENTS, VIEW_N,
				med(r, proc(r: View_Run) -> f64 { return r.tick_med }),
				med(r, proc(r: View_Run) -> f64 { return r.tick_p99 }),
				med(r, proc(r: View_Run) -> f64 { return r.update_med }),
				med(r, proc(r: View_Run) -> f64 { return r.encode_med }),
				med(r, proc(r: View_Run) -> f64 { return r.encode_p99 }),
				med(r, proc(r: View_Run) -> f64 { return r.replay_med }),
				med(r, proc(r: View_Run) -> f64 { return r.bytes }),
			)
		}
	}
}
