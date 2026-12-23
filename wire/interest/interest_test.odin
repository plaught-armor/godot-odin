package interest

import "core:math/rand"
import "core:mem"
import "core:slice"
import "core:strings"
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

@(private = "file")
always_errors: int
@(private = "file")
always_log :: proc(level: transport.Log_Level, msg: string) { if level == .Error { always_errors += 1 } }

// Always ids stay in every set, and every other id a view may see still comes round, when a set is
// past max_relevant: views that share a cut grid set, with their own groups on top, a view with a
// radius filter, one with groups only, and the first of a cell leaving it. The even ids are in the
// grid, the odd ones only in groups, so a view's groups fall between the ids of the shared set.
@(test)
test_interest_always_cut :: proc(t: ^testing.T) {
	always_errors = 0
	N :: 256
	M :: 16
	V :: 5
	OFF :: 62 // the views stand on both sides of a word of the view bitsets
	ALWAYS := [?]u32{0, 6, 41, 130, 255} // two in the grid
	it: Interest
	testing.expect(t, init(&it, {max_n = N, max_views = OFF + V, max_groups = 2, dims = 2, radius = 100, max_relevant = M}, log = always_log))
	defer destroy(&it)
	pos := make([][2]f32, N, context.temp_allocator)
	present := make([]u64, it.words, context.temp_allocator)
	for id in 0 ..< 80 {
		if id % 2 == 0 {
			set_bit(present, id)
			if id % 8 == 4 { pos[id] = {120, 0} } // in the cells around the views, past the radius
		} else if id < 60 {
			testing.expect(t, group_add(&it, 0, u32(id)))
		}
	}
	for id in u32(200) ..< 230 { testing.expect(t, group_add(&it, 1, id)) }
	for id in ALWAYS { testing.expect(t, set_always(&it, id, true)) }
	testing.expect(t, set_positions_2d(&it, pos))
	for v in 0 ..< V {
		testing.expect(t, view_open(&it, OFF + v))
		if v < 4 { testing.expect(t, view_set_grid(&it, OFF + v, {1, 1, 0}, v == 3)) }
	}
	testing.expect(t, view_join(&it, OFF + 1, 0))
	testing.expect(t, view_join(&it, OFF + 2, 1))
	testing.expect(t, view_join(&it, OFF + 3, 0))
	testing.expect(t, view_join(&it, OFF + 4, 0))
	// A round takes the ids of every view of the cell over the step: 40 + 30 + 30 over (16 - 5) / 4.
	ROUND :: 50
	last: [V][N]int
	for r in 1 ..= 6 * ROUND {
		first := 0 if r <= 3 * ROUND else 1 // then the view that built the cell's set is gone
		if r == 3 * ROUND + 1 { view_close(&it, OFF) }
		testing.expect(t, update(&it, present))
		testing.expect_value(t, always_errors, r)
		testing.expect_value(t, it.truncated, V - first)
		for v in first ..< V {
			testing.expect_value(t, len(view_set(&it, OFF + v)), M)
			for id in ALWAYS { testing.expectf(t, in_set(t, &it, OFF + v, id), "update %d view %d: always id %d is out", r, v, id) }
			for id in view_set(&it, OFF + v) { last[v][id] = r }
			for id in 0 ..< N {
				may := v < 4 && id < 80 && id % 2 == 0 && (v != 3 || pos[id].x == 0)
				may |= (v == 1 || v == 3 || v == 4) && id < 60 && id % 2 == 1
				may |= v == 2 && id >= 200 && id < 230
				may |= slice.contains(ALWAYS[:], u32(id))
				if !may { testing.expectf(t, last[v][id] == 0, "update %d view %d: id %d is in", r, v, id) }
				if may && r - last[v][id] >= ROUND {
					testing.expectf(t, false, "update %d view %d: id %d not shown since update %d", r, v, id, last[v][id])
					return
				}
			}
		}
	}
}

// The same over random caps, id sets, groups and filters, for views of one cell and one with groups
// only: from any cursors, no id goes unseen for longer than one round takes, also while the
// views of the cell close one by one.
@(test)
test_interest_always_random :: proc(t: ^testing.T) {
	N :: 192
	V :: 6
	G :: 3
	g := rand.create(0x9abc)
	ctx := rand.default_random_generator(&g)
	pick :: proc(ctx: rand.Generator, n: int) -> int { return int(rand.int31_max(i32(n), ctx)) }
	fars := [3]f32{0, 0.3, 0.95}
	pos: [N][2]f32
	cuts := 0
	for trial in 0 ..< 300 {
		m := 1 + pick(ctx, 24)
		it: Interest
		if !testing.expect(t, init(&it, {max_n = N, max_views = V, max_groups = G, dims = 2, radius = 100, max_relevant = m})) { return }
		defer destroy(&it)
		present: [N / 64]u64
		fill := rand.float32(ctx)
		far := fars[pick(ctx, 3)]
		in_group: [G][N]bool
		always: [N]bool
		for id in 0 ..< N {
			pos[id] = {120, 0} if rand.float32(ctx) < far else {} // past the radius, in the next cell
			if rand.float32(ctx) < fill { set_bit(present[:], id) }
		}
		for gi in 0 ..< G {
			lo, n := pick(ctx, N), pick(ctx, 60)
			for id in lo ..< min(lo + n, N) {
				if rand.float32(ctx) < 0.7 { in_group[gi][id] = group_add(&it, gi, u32(id)) }
			}
		}
		for _ in 0 ..< pick(ctx, m) {
			id := pick(ctx, N)
			always[id] = set_always(&it, u32(id), true)
		}
		testing.expect(t, set_positions_2d(&it, pos[:]))
		may: [V][N]bool
		either: [N]bool
		for v in 0 ..< V {
			testing.expect(t, view_open(&it, v))
			exact := rand.float32(ctx) < 0.4
			if v < V - 1 { testing.expect(t, view_set_grid(&it, v, {1, 1, 0}, exact)) }
			joins: [G]bool
			for &j, gi in joins {
				j = rand.float32(ctx) < 0.4
				if j { testing.expect(t, view_join(&it, v, gi)) }
			}
			it.cursor[v] = u32(pick(ctx, N))
			for id in 0 ..< N {
				near := v < V - 1 && has_bit(present[:], id)
				see := near && (!exact || pos[id].x == 0)
				for j, gi in joins { see |= j && in_group[gi][id] }
				may[v][id] = see || always[id]
				either[id] |= see || near // the grid set is cut before the filter, always ids among it
			}
		}
		step := max((m - it.always_n) / 4, 1)
		round := (slice.count(either[:], true) + step - 1) / step
		last: [V][N]int
		for r in 1 ..= V * (round + 3) {
			gone := r / (round + 3)
			if gone > 0 { view_close(&it, gone - 1) }
			if !testing.expect(t, update(&it, present[:])) { return }
			cuts += it.truncated
			for v in gone ..< V {
				want := min(slice.count(may[v][:], true), m)
				got := len(view_set(&it, v))
				testing.expectf(t, got == want || (got < want && has_bit(it.view_exact, v)), "trial %d update %d view %d: %d ids, not %d", trial, r, v, got, want)
				for id in view_set(&it, v) {
					last[v][id] = r
					testing.expectf(t, may[v][id], "trial %d update %d view %d: id %d is in", trial, r, v, id)
				}
				for id in 0 ..< N {
					limit := 1 if always[id] else max(round, 1)
					if may[v][id] && r - last[v][id] >= limit {
						testing.expectf(t, false, "trial %d update %d view %d: id %d not shown since %d, a round takes %d (always %v, max_relevant %d)", trial, r, v, id, last[v][id], round, always[id], m)
						return
					}
				}
			}
		}
	}
	testing.expect(t, cuts > 10_000)
}

@(private = "file")
over_errors: int
@(private = "file")
over_named: int
@(private = "file")
over_log :: proc(level: transport.Log_Level, msg: string) {
	if level != .Error { return }
	over_errors += 1
	if strings.contains(msg, "20 always ids") && strings.contains(msg, "max_relevant 8") { over_named += 1 }
	if strings.contains(msg, " 8 always ids") && strings.contains(msg, "max_relevant 8") { over_named += 1 }
}

// As many always ids as places, or more, leave none for the others: the always ids alone rotate,
// and the error says so with both counts.
@(test)
test_interest_always_over :: proc(t: ^testing.T) {
	over_errors, over_named = 0, 0
	N :: 64
	M :: 8
	A :: 20
	it: Interest
	testing.expect(t, init(&it, {max_n = N, max_views = 3, max_groups = 1, dims = 2, radius = 100, max_relevant = M}, log = over_log))
	defer destroy(&it)
	present := []u64{~u64(0)}
	testing.expect(t, set_positions_2d(&it, make([][2]f32, N, context.temp_allocator)))
	for i in u32(0) ..< A { testing.expect(t, set_always(&it, 3 * i, true)) }
	for v in 0 ..< 3 { testing.expect(t, view_open(&it, v)) }
	testing.expect(t, view_set_grid(&it, 0, {}))
	testing.expect(t, view_set_grid(&it, 1, {}))
	last: [3][A]int
	for r in 1 ..= 40 {
		testing.expect(t, update(&it, present))
		testing.expect_value(t, over_errors, r)
		testing.expect_value(t, over_named, r)
		testing.expect_value(t, it.truncated, 3)
		for v in 0 ..< 3 {
			testing.expect_value(t, len(view_set(&it, v)), M)
			for i in 0 ..< A {
				if in_set(t, &it, v, u32(3 * i)) { last[v][i] = r }
				testing.expectf(t, r - last[v][i] < A / (M / 4), "update %d view %d: always id %d last shown at %d", r, v, 3 * i, last[v][i])
			}
			for id in view_set(&it, v) { testing.expectf(t, id % 3 == 0 && id < 3 * A, "update %d view %d: id %d is not an always id", r, v, id) }
		}
	}
	// Exactly max_relevant of them: all stay, an error only where another id has no place.
	for i in u32(M) ..< A { testing.expect(t, set_always(&it, 3 * i, false)) }
	for _ in 0 ..< 10 {
		testing.expect(t, update(&it, present))
		testing.expect_value(t, it.truncated, 2)
		for v in 0 ..< 3 {
			testing.expect_value(t, len(view_set(&it, v)), M)
			for i in 0 ..< M { testing.expect(t, in_set(t, &it, v, u32(3 * i))) }
		}
	}
	testing.expect_value(t, over_errors, 50)
	testing.expect_value(t, over_named, 50)
	// One place left: the others take it in turns.
	testing.expect(t, set_always(&it, 21, false))
	shown: [N]bool
	for _ in 0 ..< N {
		testing.expect(t, update(&it, present))
		for id in view_set(&it, 1) { shown[id] = true }
	}
	testing.expect(t, !slice.contains(shown[:], false))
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
		bad, out := 0, 0
		for v in 0 ..< V {
			if !slice.equal(view_set(&a, v), view_set(&b, v)) { bad += 1 }
			if !has_bit(a.view_live, v) { continue }
			for id in a.always_ids[:a.always_n] { out += int(!in_set(t, &a, v, id)) }
		}
		testing.expectf(t, bad == 0, "workers %d round %d: %d view sets differ", workers, round, bad)
		testing.expectf(t, out == 0, "workers %d round %d: %d always ids out of a set", workers, round, out)
	}
}

// sweep_marks takes the ids present lacks out of every group and the always set, and leaves the
// rest sorted, so that a list that was full takes ids again.
@(test)
test_sweep_marks :: proc(t: ^testing.T) {
	N :: 200
	it: Interest
	testing.expect(t, init(&it, {max_n = N, max_views = 1, max_groups = 3, dims = 2, radius = 10}))
	defer destroy(&it)
	present := make([]u64, it.words)
	defer delete(present)
	for id in 0 ..< u32(N) {
		if id % 3 != 0 { set_bit(present, int(id)) }
		testing.expect(t, set_always(&it, id, true))
		testing.expect(t, group_add(&it, int(id % 2), id))
	}
	testing.expect_value(t, it.always_n, N)
	sweep_marks(&it, present)
	for id in 0 ..< u32(N) {
		testing.expect_value(t, list_has(it.always_ids, it.always_n, id), id % 3 != 0)
		for g in 0 ..< u32(3) {
			ids := it.group_ids[int(g) * it.group_cap:][:it.group_cap]
			testing.expect_value(t, list_has(ids, it.group_n[g], id), id % 3 != 0 && id % 2 == g)
		}
	}
	testing.expect_value(t, it.always_n, 133)
	testing.expect_value(t, it.group_n[0] + it.group_n[1], 133)
	testing.expect_value(t, it.group_n[2], 0)
}

// An exact view of a 2D kind ignores the eye's z, as the docs say: a camera 500 above still sees
// what is within the radius, and nothing past it.
@(test)
test_interest_exact_2d_height :: proc(t: ^testing.T) {
	it: Interest
	testing.expect(t, init(&it, {max_n = 3, max_views = 1, dims = 2, radius = 100}))
	defer destroy(&it)
	testing.expect(t, set_positions_2d(&it, {{0, 0}, {99, 0}, {101, 0}}))
	testing.expect(t, view_open(&it, 0))
	testing.expect(t, view_set_grid(&it, 0, {0, 0, 500}, true))
	testing.expect(t, update(&it, {0b111}))
	testing.expectf(t, slice.equal(view_set(&it, 0), []u32{0, 1}), "the set is %v", view_set(&it, 0))
}

// view_leave drops the group's ids, group_remove of an id the group lacks changes nothing, a closed
// view has an empty set and no shape, and the next view in its slot starts without its groups.
@(test)
test_interest_view_slot :: proc(t: ^testing.T) {
	it: Interest
	testing.expect(t, init(&it, {max_n = 64, max_views = 1, max_groups = 2, dims = 2, radius = 100}))
	defer destroy(&it)
	pos := make([][2]f32, 64, context.temp_allocator)
	present := []u64{max(u64)}
	testing.expect(t, set_positions_2d(&it, pos))
	for id in ([]u32{3, 5, 9}) { testing.expect(t, group_add(&it, 0, id)) }
	testing.expect(t, group_add(&it, 1, 20))
	shows :: proc(t: ^testing.T, it: ^Interest, present: []u64, want: []u32, loc := #caller_location) {
		testing.expect(t, update(it, present), loc = loc)
		testing.expectf(t, slice.equal(view_set(it, 0), want), "the set is %v, not %v", view_set(it, 0), want, loc = loc)
	}
	testing.expect(t, view_open(&it, 0))
	testing.expect(t, view_join(&it, 0, 0) && view_join(&it, 0, 1))
	shows(t, &it, present, {3, 5, 9, 20})
	for id in ([]u32{4, 63}) { testing.expect(t, group_remove(&it, 0, id)) } // between two and past the last
	shows(t, &it, present, {3, 5, 9, 20})
	testing.expect(t, view_leave(&it, 0, 0))
	shows(t, &it, present, {20})
	testing.expect(t, view_set_grid(&it, 0, {}))
	shows(t, &it, {0b111}, {0, 1, 2, 20}) // presence bounds the grid only
	view_close(&it, 0)
	testing.expect_value(t, len(view_set(&it, 0)), 0)
	shows(t, &it, present, {})
	testing.expect(t, view_open(&it, 0))
	shows(t, &it, present, {})
	testing.expect(t, view_join(&it, 0, 0))
	shows(t, &it, present, {3, 5, 9})
}

// init takes each limit itself and refuses one past it.
@(test)
test_interest_config_limits :: proc(t: ^testing.T) {
	OK :: Config{max_n = 1, max_views = 1, dims = 2, radius = 1}
	good, bad := [6]Config{0 ..< 6 = OK}, [12]Config{0 ..< 12 = OK}
	good[1].max_views, good[2].max_groups, good[3].dims = 1 << 16, 1 << 20, 3
	good[4].radius, good[5].max_n = 1e30, 1 << 24
	good[2].group_cap = 1
	bad[0].max_n, bad[1].max_n, bad[2].max_views, bad[3].max_views = 0, 1 << 24 + 1, 0, 1 << 16 + 1
	bad[4].max_groups, bad[5].max_groups, bad[6].dims, bad[7].dims = -1, 1 << 20 + 1, 1, 4
	bad[8].max_relevant, bad[9].group_cap, bad[10].radius, bad[11].radius = -1, -1, 0, 2e30
	for cfg, i in good {
		it: Interest
		testing.expectf(t, init(&it, cfg), "good %d refused", i)
		destroy(&it)
	}
	for cfg, i in bad {
		it: Interest
		testing.expectf(t, !init(&it, cfg), "bad %d taken", i)
		destroy(&it)
	}
}

// memory counts every byte init allocated.
@(test)
test_interest_memory :: proc(t: ^testing.T) {
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	defer mem.tracking_allocator_destroy(&track)
	it: Interest
	testing.expect(t, init(&it, {max_n = 1000, max_views = 70, max_groups = 65, dims = 3, radius = 1, max_relevant = 100, group_cap = 10}, mem.tracking_allocator(&track)))
	testing.expect_value(t, memory(&it), int(track.current_memory_allocated))
	destroy(&it)
	testing.expect_value(t, track.current_memory_allocated, 0)
}
