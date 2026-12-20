package wire_bench

// Layout rows (wbench layout): the per-client cost of server_encode and server_ack against the
// hold cap, to place codec's DENSE_MIN_PERCENT. LAYOUT_PEERS clients over LAYOUT_N entities, all
// present, LAYOUT_MOVING percent moving each tick. Each client's hold cap is a fraction of
// max_n and its relevant set half that, a random subset that swaps one id in a hundred each
// tick. Each client acks, LAYOUT_RTT ticks late, the newest packet it was sent by then. Build it
// once with -define:WIRE_CODEC_LAYOUT=sparse and once with =dense to compare the two layouts:
// the rows print medians over LAYOUT_RUNS runs of the per-run medians.

import "core:fmt"
import "base:intrinsics"
import "core:slice"
import "core:time"
import "../codec"
import "../crypto"
import "../endpoint"

LAYOUT :: #config(WIRE_CODEC_LAYOUT, "")
LAYOUT_N :: 100_000
LAYOUT_PEERS :: #config(WIRE_LAYOUT_PEERS, 256) // -define:WIRE_LAYOUT_PEERS=n for the crossover at more clients
LAYOUT_CAP :: 1200
LAYOUT_RATE :: 60
LAYOUT_MOVING :: 10
LAYOUT_RTT :: 3
LAYOUT_WARM :: 30
LAYOUT_TICKS :: 60
LAYOUT_RUNS :: 5

// only: one hold cap percent, for profiling; 0 for every row.
bench_layout :: proc(only := 0) {
	cd, ok := on_codec()
	if !ok {
		gate_fail("layout: the codec did not build")
		return
	}
	for pct in ([7]int{1, 2, 3, 5, 10, 25, 100}) {
		if only != 0 && pct != only { continue }
		enc, ack, mem: [LAYOUT_RUNS]f64
		for i in 0 ..< LAYOUT_RUNS {
			if !layout_run(&cd, pct, u32(i + 1), &enc[i], &ack[i], &mem[i]) {
				gate_fail("layout: run %d at %d%% failed", i, pct)
				return
			}
		}
		slice.sort(enc[:])
		slice.sort(ack[:])
		fmt.printfln(
			"layout %-6s %d clients, hold cap %3d%% of %d (relevant %d): server_encode %.2f us a client, server_ack %.2f us a client, %.0f KiB a client",
			LAYOUT if LAYOUT != "" else "auto", LAYOUT_PEERS, pct, LAYOUT_N, LAYOUT_N * pct / 200,
			enc[LAYOUT_RUNS / 2], ack[LAYOUT_RUNS / 2], mem[0] / 1024,
		)
	}
}

layout_run :: proc(cd: ^codec.Codec, pct: int, seed: u32, enc_out, ack_out, mem_out: ^f64) -> bool {
	units := make(#soa[]Bench_Unit, LAYOUT_N)
	defer delete(units)
	server: codec.Server
	max_n := []int{LAYOUT_N}
	if !codec.server_init(&server, cd, max_n, {&units}, context.allocator) { return false }
	defer codec.server_destroy(&server)
	rng := seed * 2654435761 + 1
	next :: proc(r: ^u32) -> u32 {
		r^ = r^ * 1664525 + 1013904223
		return r^ >> 8
	}
	for _ in 0 ..< LAYOUT_N {
		id, sok := codec.server_spawn(&server, 0)
		if !sok { return false }
		units[id] = {pos = {f32(next(&rng) % 4000) - 2000, 0, f32(next(&rng) % 4000) - 2000}, hp = 1000, alive = true}
	}
	held_cap := [1]int{LAYOUT_N * pct / 100}
	rel_n := held_cap[0] / 2
	words := (LAYOUT_N + 63) / 64
	member := make([]u64, LAYOUT_PEERS * words)
	defer delete(member)
	rel := make([]u32, LAYOUT_PEERS * rel_n)
	defer delete(rel)
	// Fills peer v's relevant list, ascending, from its member bits.
	fill :: proc(member: []u64, out: []u32) {
		n := 0
		for w, i in member {
			for b := w; b != 0; b &= b - 1 {
				out[n] = u32(i * 64 + int(intrinsics.count_trailing_zeros(b)))
				n += 1
			}
		}
		assert(n == len(out))
	}
	peers := make([]codec.Peer, LAYOUT_PEERS)
	defer delete(peers)
	sent := make([][LAYOUT_RTT + 1]u32, LAYOUT_PEERS)
	defer delete(sent)
	opened := 0
	defer for i in 0 ..< opened { codec.peer_destroy(&server, &peers[i]) }
	overhead := endpoint.LONG_HEADER + crypto.TAG_BYTES
	for v in 0 ..< LAYOUT_PEERS {
		if !codec.peer_init(&server, &peers[v], LAYOUT_CAP * LAYOUT_RATE, LAYOUT_RATE, overhead, max_held = held_cap[:]) { return false }
		opened += 1
		m := member[v * words:][:words]
		for got := 0; got < rel_n; {
			id := next(&rng) % LAYOUT_N
			if m[id >> 6] & (1 << (id & 63)) != 0 { continue }
			m[id >> 6] |= 1 << (id & 63)
			got += 1
		}
		r := rel[v * rel_n:][:rel_n]
		fill(m, r)
		peers[v].kinds[0].relevant = r
	}
	enc := make([]f64, LAYOUT_TICKS * LAYOUT_PEERS)
	defer delete(enc)
	ack := make([]f64, LAYOUT_TICKS * LAYOUT_PEERS)
	defer delete(ack)
	acks := 0
	swaps := max(1, rel_n / 100)
	for round in 0 ..< LAYOUT_WARM + LAYOUT_TICKS {
		mi := round - LAYOUT_WARM
		for id in 0 ..< LAYOUT_N {
			if next(&rng) % 100 >= LAYOUT_MOVING { continue }
			units[id].pos.x = clamp(units[id].pos.x + f32(next(&rng) % 7) - 3, -2000, 2000)
		}
		for v in 0 ..< LAYOUT_PEERS {
			if rel_n == 0 || rel_n == LAYOUT_N { break }
			m := member[v * words:][:words]
			r := rel[v * rel_n:][:rel_n]
			for _ in 0 ..< swaps {
				// r is last tick's list: an id swapped out already this tick is skipped.
				out := r[next(&rng) % u32(rel_n)]
				if m[out >> 6] & (1 << (out & 63)) == 0 { continue }
				m[out >> 6] &~= 1 << (out & 63)
				for {
					id := next(&rng) % LAYOUT_N
					if m[id >> 6] & (1 << (id & 63)) != 0 || id == out { continue }
					m[id >> 6] |= 1 << (id & 63)
					break
				}
			}
			fill(m, r)
		}
		codec.server_capture(&server) or_return
		now := server.tick
		for &p, v in peers {
			e0 := time.tick_now()
			pkt, _ := codec.server_encode(&server, &p)
			if mi >= 0 { enc[mi * LAYOUT_PEERS + v] = f64(time.duration_nanoseconds(time.tick_since(e0))) / 1e3 }
			s := &sent[v]
			s[now % (LAYOUT_RTT + 1)] = now if pkt != nil else 0
			if now > LAYOUT_RTT {
				at := now - LAYOUT_RTT
				if got := s[at % (LAYOUT_RTT + 1)]; got == at {
					a0 := time.tick_now()
					codec.server_ack(&server, &p, {got, ~u32(0)})
					if mi >= 0 {
						ack[acks] = f64(time.duration_nanoseconds(time.tick_since(a0))) / 1e3
						acks += 1
					}
				}
			}
		}
	}
	if acks == 0 { return false }
	enc_out^, _ = view_pct(enc)
	ack_out^, _ = view_pct(ack[:acks])
	mem_out^ = f64(codec.peer_memory(&peers[0]))
	return true
}
