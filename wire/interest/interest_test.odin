package interest

import "core:math/rand"
import "core:slice"
import "core:testing"
import "core:thread"
import "../transport"

@(private = "file")
errors: int

@(private = "file")
count_log :: proc(level: transport.Log_Level, msg: string) {
	if level == .Error { errors += 1 }
}

// Every view's set against a brute-force reading of the rules: grid neighbourhood by cell
// coordinates (or radius for exact views), then groups and always.
@(private = "file")
// Whether id is in view v's set, checking the set is sorted and unique on the way.
in_set :: proc(t: ^testing.T, it: ^Interest, v: int, id: u32) -> bool {
	set := view_set(it, v)
	for i in 1 ..< len(set) {
		if set[i - 1] >= set[i] {
			testing.expectf(t, false, "view %d: set not sorted unique at %d", v, i)
			return false
		}
	}
	i := lower_bound(set, id)
	return i < len(set) && set[i] == id
}

list_has :: proc(ids: []u32, n: int, id: u32) -> bool {
	i := lower_bound(ids[:n], id)
	return i < n && ids[i] == id
}

check_random :: proc(t: ^testing.T, dims: int, seed: u64) {
	N :: 3000
	V :: 70
	G :: 9
	R :: f32(10)
	it: Interest
	testing.expect(t, init(&it, {max_n = N, max_views = V, max_groups = G, dims = dims, radius = R}))
	defer destroy(&it)
	g := rand.create(seed)
	ctx := rand.default_random_generator(&g)
	pos3 := make([][3]f32, N)
	defer delete(pos3)
	pos2 := make([][2]f32, N)
	defer delete(pos2)
	present := make([]u64, it.words)
	defer delete(present)
	for id in 0 ..< N {
		p := [3]f32{rand.float32_range(-60, 60, ctx), rand.float32_range(-60, 60, ctx), rand.float32_range(-60, 60, ctx)}
		if dims == 2 { p.z = 0 }
		pos3[id], pos2[id] = p, {p.x, p.y}
		if rand.float32(ctx) < 0.8 { set_bit(present, id) }
		if rand.float32(ctx) < 0.01 { testing.expect(t, set_always(&it, u32(id), true)) }
		if rand.float32(ctx) < 0.05 { testing.expect(t, group_add(&it, int(rand.int31_max(G, ctx)), u32(id))) }
	}
	if dims == 2 { testing.expect(t, set_positions_2d(&it, pos2)) } else { testing.expect(t, set_positions_3d(&it, pos3)) }
	exact := make([]bool, V)
	defer delete(exact)
	grid := make([]bool, V)
	defer delete(grid)
	for v in 0 ..< V {
		testing.expect(t, view_open(&it, v))
		// a third of the views stand on another view's spot, so cells are shared
		eye := [3]f32{rand.float32_range(-50, 50, ctx), rand.float32_range(-50, 50, ctx), rand.float32_range(-50, 50, ctx)}
		if v % 3 == 2 { eye = it.view_pos[v - 1] }
		if dims == 2 { eye.z = 0 }
		grid[v] = v % 7 != 0
		exact[v] = v % 2 == 0
		if grid[v] { testing.expect(t, view_set_grid(&it, v, eye, exact[v])) }
		for gi in 0 ..< G {
			if rand.float32(ctx) < 0.3 { testing.expect(t, view_join(&it, v, gi)) }
		}
	}
	testing.expect(t, update(&it, present))
	bad := 0
	for v in 0 ..< V {
		for id in 0 ..< N {
			want := list_has(it.always_ids, it.always_n, u32(id))
			for gi in 0 ..< G {
				if has_bit(it.view_groups[v * it.gwords:][:it.gwords], gi) && list_has(it.group_ids[gi * it.group_cap:], it.group_n[gi], u32(id)) { want = true }
			}
			if grid[v] && has_bit(present, id) {
				eye, p := it.view_pos[v], pos3[id]
				if exact[v] {
					d := p - eye
					if in_neighbourhood(&it, eye, p) && d.x * d.x + d.y * d.y + d.z * d.z <= R * R { want = true }
				} else if in_neighbourhood(&it, eye, p) {
					want = true
				}
			}
			if in_set(t, &it, v, u32(id)) != want { bad += 1 }
		}
	}
	testing.expectf(t, bad == 0, "dims %d: %d view/id pairs differ from the rules", dims, bad)
}

@(test)
test_interest_random_2d :: proc(t: ^testing.T) { check_random(t, 2, 0x1234) }

@(test)
test_interest_random_3d :: proc(t: ^testing.T) { check_random(t, 3, 0x5678) }

// Negative coordinates floor, so cell -1 is the cell left of 0, not the same cell.
@(test)
test_interest_floor :: proc(t: ^testing.T) {
	it: Interest
	testing.expect(t, init(&it, {max_n = 4, max_views = 1, max_groups = 0, dims = 2, radius = 1}))
	defer destroy(&it)
	testing.expect(t, in_neighbourhood(&it, {0.5, 0, 0}, {-0.5, 0, 0}))
	testing.expect(t, !in_neighbourhood(&it, {0.5, 0, 0}, {-1.5, 0, 0}))
	testing.expect(t, in_neighbourhood(&it, {-0.5, 0, 0}, {-1.5, 0, 0}))
	testing.expect(t, !in_neighbourhood(&it, {1.5, 0, 0}, {-0.5, 0, 0}))
}

// A NaN or huge position lands in a cell (clamped) and never breaks the table.
@(test)
test_interest_odd_positions :: proc(t: ^testing.T) {
	it: Interest
	testing.expect(t, init(&it, {max_n = 64, max_views = 2, max_groups = 0, dims = 3, radius = 1}))
	defer destroy(&it)
	pos := make([][3]f32, 64)
	defer delete(pos)
	nan := transmute(f32)u32(0x7fc0_0000)
	pos[0] = {nan, 0, 0}
	pos[1] = {1e30, -1e30, 0}
	pos[2] = {0, 0, 0}
	testing.expect(t, set_positions_3d(&it, pos))
	present := []u64{0b111}
	testing.expect(t, view_open(&it, 0))
	testing.expect(t, view_set_grid(&it, 0, {0, 0, 0}))
	testing.expect(t, update(&it, present))
	testing.expect(t, in_set(t, &it, 0, 2))
	testing.expect(t, !in_set(t, &it, 0, 1))
}

// All views in one cell, every entity in it: one build, the rest copies.
@(test)
test_interest_all_relevant :: proc(t: ^testing.T) {
	N :: 5000
	V :: 300
	it: Interest
	testing.expect(t, init(&it, {max_n = N, max_views = V, max_groups = 0, dims = 2, radius = 100}))
	defer destroy(&it)
	pos := make([][2]f32, N)
	defer delete(pos)
	present := make([]u64, it.words)
	defer delete(present)
	for id in 0 ..< N { set_bit(present, id) }
	testing.expect(t, set_positions_2d(&it, pos))
	for v in 0 ..< V {
		testing.expect(t, view_open(&it, v))
		testing.expect(t, view_set_grid(&it, v, {1, 1, 0}))
	}
	testing.expect(t, update(&it, present))
	for v in 0 ..< V {
		set := view_set(&it, v)
		testing.expect_value(t, len(set), N)
		for id, i in set { testing.expect(t, id == u32(i)) }
	}
}

// Bad calls are refused and logged, never silent.
@(test)
test_interest_refusals :: proc(t: ^testing.T) {
	errors = 0
	it: Interest
	testing.expect(t, !init(&it, {max_n = 0, max_views = 1, dims = 2, radius = 1}, log = count_log))
	testing.expect(t, !init(&it, {max_n = 1, max_views = 1, dims = 4, radius = 1}, log = count_log))
	testing.expect(t, !init(&it, {max_n = 1, max_views = 1, dims = 2, radius = 0}, log = count_log))
	testing.expect(t, init(&it, {max_n = 10, max_views = 2, max_groups = 1, dims = 2, radius = 1}, log = count_log))
	defer destroy(&it)
	testing.expect(t, !view_set_grid(&it, 0, {}))
	testing.expect(t, view_open(&it, 0))
	testing.expect(t, !view_open(&it, 0))
	testing.expect(t, !view_join(&it, 0, 1))
	testing.expect(t, !group_add(&it, 0, 10))
	testing.expect(t, !set_always(&it, 10, true))
	testing.expect(t, view_set_grid(&it, 0, {}))
	testing.expect(t, !update(&it, []u64{1})) // grid view, no positions
	testing.expect(t, !set_positions_3d(&it, make([][3]f32, 10, context.temp_allocator)))
	testing.expect_value(t, errors, 10)
}

// A set past max_relevant keeps a window from its lowest ids at first and the update logs one
// error; a full group refuses.
@(test)
test_interest_caps :: proc(t: ^testing.T) {
	cap_errors = 0
	N :: 20
	it: Interest
	testing.expect(t, init(&it, {max_n = N, max_views = 2, max_groups = 1, dims = 2, radius = 100, max_relevant = 8, group_cap = 4}, log = cap_log))
	defer destroy(&it)
	present := []u64{1 << N - 1}
	testing.expect(t, set_positions_2d(&it, make([][2]f32, N, context.temp_allocator)))
	for id in u32(0) ..< 4 { testing.expect(t, group_add(&it, 0, 19 - id)) }
	testing.expect(t, !group_add(&it, 0, 3))
	testing.expect(t, group_add(&it, 0, 19)) // already in: no room needed
	testing.expect(t, view_open(&it, 0))
	testing.expect(t, view_set_grid(&it, 0, {}))
	testing.expect(t, view_open(&it, 1))
	testing.expect(t, view_join(&it, 1, 0))
	testing.expect(t, update(&it, present))
	testing.expect_value(t, cap_errors, 2)
	a := view_set(&it, 0)
	testing.expect_value(t, len(a), 8)
	for id, i in a { testing.expect(t, id == u32(i)) }
	b := view_set(&it, 1)
	testing.expect_value(t, len(b), 4)
	for id, i in b { testing.expect(t, id == u32(16 + i)) }
	testing.expect(t, group_remove(&it, 0, 17))
	testing.expect(t, update(&it, present))
	testing.expect_value(t, len(view_set(&it, 1)), 3)
	testing.expect_value(t, cap_errors, 3)
}

// A cut set rotates: each update keeps a sorted window of max_relevant ids that moves a quarter
// window on, wrapping, so every id shows within ceil(L/step) updates and stays 4 updates a time.
@(test)
test_interest_rotate :: proc(t: ^testing.T) {
	rot_errors = 0
	L :: 40
	M :: 16
	STEP :: M / 4
	ROUNDS :: 3 * (L + STEP - 1) / STEP
	it: Interest
	testing.expect(t, init(&it, {max_n = L, max_views = 1, max_groups = 1, dims = 2, radius = 100, max_relevant = M, group_cap = L}, log = rot_log))
	defer destroy(&it)
	present := []u64{1 << L - 1}
	testing.expect(t, set_positions_2d(&it, make([][2]f32, L, context.temp_allocator)))
	for id in u32(0) ..< L { testing.expect(t, group_add(&it, 0, id)) }
	testing.expect(t, view_open(&it, 0))
	testing.expect(t, view_join(&it, 0, 0))
	first: [L]int
	run: [L]int
	for &f in first { f = -1 }
	for r in 0 ..< ROUNDS {
		testing.expect(t, update(&it, present))
		testing.expect_value(t, it.truncated, 1)
		testing.expect_value(t, rot_errors, r + 1)
		a := view_set(&it, 0)
		testing.expect_value(t, len(a), M)
		seen: [L]bool
		for id, i in a {
			if i > 0 { testing.expect(t, a[i - 1] < id) }
			seen[id] = true
		}
		for id in 0 ..< L {
			if seen[id] {
				if first[id] < 0 { first[id] = r }
				run[id] += 1
			} else {
				// A run that started at update 0 may have begun before the cursor reached it.
				if run[id] > 0 && first[id] != 0 { testing.expectf(t, run[id] >= 4, "id %d shown %d updates", id, run[id]) }
				if run[id] > 0 { first[id] = max(first[id], 1) }
				run[id] = 0
			}
		}
	}
	for id in 0 ..< L {
		testing.expectf(t, first[id] >= 0 && first[id] < (L + STEP - 1) / STEP, "id %d first shown at update %d", id, first[id])
	}
}

// Its own count: tests run on parallel threads.
cap_errors: int
rot_errors: int

rot_log :: proc(level: transport.Log_Level, msg: string) {
	if level == .Error { rot_errors += 1 }
}

cap_log :: proc(level: transport.Log_Level, msg: string) {
	if level == .Error { cap_errors += 1 }
}

par_errors: int

par_log :: proc(level: transport.Log_Level, msg: string) {
	if level == .Error { par_errors += 1 }
}

// One update split over n range workers, at random uneven cuts of the view words (some ranges
// empty), against the serial update on a twin: every set, cut, cursor and truncated count match,
// over rounds that move the ids so cuts and cursors change.
@(test)
test_interest_range_1_vs_n :: proc(t: ^testing.T) {
	for n in ([]int{2, 7, 16}) { range_twin(t, n, u64(n)) }
	range_twin(t, 3, 99)
}

@(private = "file")
Range_Job :: struct {
	it:     ^Interest,
	lo, hi: int,
	wk:     ^Worker,
	pass:   int,
}

@(private = "file")
range_pass :: proc(jobs: []Range_Job, pass: int) {
	threads := make([]^thread.Thread, len(jobs), context.temp_allocator)
	for &j, i in jobs {
		j.pass = pass
		threads[i] = thread.create_and_start_with_data(&j, proc(data: rawptr) {
			j := (^Range_Job)(data)
			switch j.pass {
			case 1: update_build_range(j.it, j.lo, j.hi, j.wk)
			case 2: update_copy_range(j.it, j.lo, j.hi)
			case 3: update_finish_range(j.it, j.lo, j.hi, j.wk)
			}
		})
	}
	for th in threads {
		thread.join(th)
		thread.destroy(th)
	}
}

@(private = "file")
range_twin :: proc(t: ^testing.T, workers: int, seed: u64) {
	N :: 6000
	V :: 1000
	G :: 7
	R :: f32(10)
	cfg := Config{max_n = N, max_views = V, max_groups = G, dims = 2, radius = R, max_relevant = 48, group_cap = 200}
	a, b: Interest
	testing.expect(t, init(&a, cfg, log = par_log))
	testing.expect(t, init(&b, cfg, log = par_log))
	defer destroy(&a)
	defer destroy(&b)
	g := rand.create(seed)
	ctx := rand.default_random_generator(&g)
	pos := make([][2]f32, N)
	defer delete(pos)
	present := make([]u64, a.words)
	defer delete(present)
	for id in 0 ..< N {
		pos[id] = {rand.float32_range(-200, 200, ctx), rand.float32_range(-200, 200, ctx)}
		if rand.float32(ctx) < 0.85 { set_bit(present, id) }
		on := rand.float32(ctx) < 0.005
		gi := int(rand.int31_max(G, ctx))
		in_group := rand.float32(ctx) < 0.03
		for it in ([]^Interest{&a, &b}) {
			if on { testing.expect(t, set_always(it, u32(id), true)) }
			if in_group { testing.expect(t, group_add(it, gi, u32(id))) }
		}
	}
	testing.expect(t, set_positions_2d(&a, pos))
	testing.expect(t, set_positions_2d(&b, pos))
	for v in 0 ..< V {
		if v % 11 == 5 { continue } // closed
		eye := [3]f32{rand.float32_range(-190, 190, ctx), rand.float32_range(-190, 190, ctx), 0}
		if v % 3 == 2 { eye = a.view_pos[v - 1] } // a shared cell, owner in the word before at times
		grid := v % 13 != 0
		exact := v % 2 == 0
		joins: [G]bool
		for &j in joins { j = rand.float32(ctx) < 0.2 }
		for it in ([]^Interest{&a, &b}) {
			testing.expect(t, view_open(it, v))
			if grid { testing.expect(t, view_set_grid(it, v, eye, exact)) }
			for j, gi in joins { if j { testing.expect(t, view_join(it, v, gi)) } }
		}
	}
	wks := make([]Worker, workers)
	defer delete(wks)
	for &wk in wks { testing.expect(t, worker_init(&a, &wk)) }
	defer for &wk in wks { worker_destroy(&wk) }
	nw := view_words(&a)
	cuts := make([]int, workers + 1)
	defer delete(cuts)
	jobs := make([]Range_Job, workers)
	defer delete(jobs)
	for round in 0 ..< 6 {
		for &p in pos { p += {rand.float32_range(-4, 4, ctx), rand.float32_range(-4, 4, ctx)} }
		for i in 1 ..< workers { cuts[i] = int(rand.int31_max(i32(nw + 1), ctx)) }
		cuts[workers] = nw
		slice.sort(cuts[1:workers])
		for &j, i in jobs { j = {it = &b, lo = cuts[i], hi = cuts[i + 1], wk = &wks[i]} }
		testing.expect(t, update(&a, present))
		testing.expect(t, update_begin(&b, present))
		for pass in 1 ..= 3 { range_pass(jobs, pass) }
		update_end(&b)
		testing.expectf(t, a.truncated == b.truncated, "workers %d round %d: truncated %d vs %d", workers, round, a.truncated, b.truncated)
		testing.expectf(t, a.truncated > 0, "workers %d round %d: no view was cut", workers, round)
		testing.expectf(t, slice.equal(a.cut, b.cut), "workers %d round %d: cut bits differ", workers, round)
		testing.expectf(t, slice.equal(a.cursor, b.cursor), "workers %d round %d: cursors differ", workers, round)
		bad := 0
		for v in 0 ..< V {
			if !slice.equal(view_set(&a, v), view_set(&b, v)) { bad += 1 }
		}
		testing.expectf(t, bad == 0, "workers %d round %d: %d view sets differ", workers, round, bad)
	}
}
