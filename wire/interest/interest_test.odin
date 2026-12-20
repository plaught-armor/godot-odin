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
	out := make([][]u64, V)
	defer {
		for o in out { delete(o) }
		delete(out)
	}
	for &o in out { o = make([]u64, it.words) }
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
	testing.expect(t, update(&it, present, out))
	bad := 0
	for v in 0 ..< V {
		for id in 0 ..< N {
			want := has_bit(it.always, id)
			for gi in 0 ..< G {
				if has_bit(it.view_groups[v * it.gwords:][:it.gwords], gi) && has_bit(it.groups[gi * it.words:][:it.words], id) { want = true }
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
			if has_bit(out[v], id) != want { bad += 1 }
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
	out := [][]u64{make([]u64, 1), make([]u64, 1)}
	defer { delete(out[0]); delete(out[1]) }
	testing.expect(t, view_open(&it, 0))
	testing.expect(t, view_set_grid(&it, 0, {0, 0, 0}))
	testing.expect(t, update(&it, present, out))
	testing.expect(t, has_bit(out[0], 2))
	testing.expect(t, !has_bit(out[0], 1))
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
	out := make([][]u64, V)
	defer {
		for o in out { delete(o) }
		delete(out)
	}
	for &o, v in out {
		o = make([]u64, it.words)
		testing.expect(t, view_open(&it, v))
		testing.expect(t, view_set_grid(&it, v, {1, 1, 0}))
	}
	testing.expect(t, update(&it, present, out))
	for o in out {
		for w, i in o {
			want := ~u64(0) if i < N / 64 else u64(1) << uint(N % 64) - 1
			testing.expect(t, w == want)
		}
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
	out := [][]u64{make([]u64, 1), make([]u64, 1)}
	defer { delete(out[0]); delete(out[1]) }
	testing.expect(t, !update(&it, []u64{1}, out)) // grid view, no positions
	testing.expect(t, !set_positions_3d(&it, make([][3]f32, 10, context.temp_allocator)))
	testing.expect_value(t, errors, 10)
}
