package interest

import "core:math/rand"
import "core:testing"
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
