package interest

// Interest culling: which entities each view (one per client) may see this tick, as a sorted list
// of entity ids (view_set), built from three shapes:
//   grid:   entities in the view's grid cell and its neighbours (3x3 in 2D, 3x3x3 in 3D);
//           cell size = view radius. A view with `exact` set also drops the grid entities
//           past its radius (distance test over its neighbourhood only).
//   groups: explicit entity sets; a view sees every group it is in.
//   always: one set every view sees.
// The output is "may see": the codec ANDs it with the entities present this tick.
//
// Cost per tick, E present entities with positions, V views:
//   bucket entities by cell:      O(E) plus clearing the cell table, O(E + V)
//   grid sets:                    each distinct view cell is built once, so set bits <= 27 E
//                                 in all; every other view in that cell copies words
//   exact:                        each exact view's neighbourhood size
//   groups, always:               a merge per view and group it is in, and one for always: the
//                                 view's set plus the group's ids
// So the work per view follows its set's size, not max_n. A view's set holds at most
// max_relevant ids: past that it keeps every always id, and the others take turns in the places
// left, a window that moves on by a quarter of itself an update, and update logs an error (raise
// the cap). With max_relevant always ids or more there is no place left: they alone take turns.
// Memory is fixed at init; nothing allocates per tick.

import "base:intrinsics"
import "core:mem"
import "../transport"

NONE :: ~u32(0)

// Interest over one id space of max_n entities, for max_views views and max_groups groups.
Interest :: struct {
	max_n:       int,
	words:       int, // u64 words per entity set
	max_views:   int,
	max_groups:  int,
	gwords:      int, // u64 words per view's group set
	dims:        int, // 2 or 3
	cell:        f32,
	inv_cell:    f32,
	radius2:     f32,
	// positions, set by set_positions_2d / _3d; id-indexed, read for present ids only
	pos2:        [][2]f32,
	pos3:        [][3]f32,
	// cell table, rebuilt each tick: open addressing, key -> dense cell index
	slot_key:    []u64,
	slot_cell:   []u32, // dense index + 1, 0 for empty
	slot_mask:   u64,
	ncells:      int,
	cell_key:    []u64, // per dense cell, its key
	cell_count:  []u32, // per dense cell, entities in it; then the start in order
	cell_start:  []u32, // len cells + 1
	built_by:    []u32, // per dense cell, the view that built its grid set, NONE for none
	ent_cell:    []u32, // per bucketed entity (by order of the present scan), its dense cell
	ent_id:      []u32,
	order:       []u32, // present ids with positions, sorted by cell
	nent:        int,
	// views
	view_live:   []u64, // bitset over views
	view_exact:  []u64, // bitset over views
	view_grid:   []u64, // bitset over views: grid shape on
	view_pos:    [][3]f32,
	view_cell:   []u32, // per view, dense cell this tick
	view_groups: []u64, // max_views x gwords
	// sets: each group's ids and always's, sorted, at most group_cap each
	group_cap:   int,
	group_ids:   []u32, // max_groups x group_cap
	group_n:     []int,
	always_ids:  []u32, // group_cap
	always_n:    int,
	// output: each view's set, sorted, at most max_relevant each
	max_relevant: int,
	sets:        []u32, // max_views x max_relevant
	set_n:       []int,
	truncated:   int, // views whose set was cut to max_relevant, at the last update
	// A cut set keeps always's ids and, in the places left, the window of the others from the first
	// at or past cursor[v], wrapping; the cursor moves a quarter window at the end of each update
	// that cut it. Views that share a cut grid set share its owner's cursor too, and it moves only
	// as far as the slowest of them, so no id is passed over that one of them has yet to show.
	cursor:      []u32, // per view
	next_cursor: []u32, // per view, set by the cuts of this update
	cut:         []u64, // bitset over views: cut this update
	cut_copy:    []u64, // bitset over views: copied a cut set this update, merged into cut by update_end
	scr_a:       []u32, // merge scratch, max_n each
	scr_b:       []u32,
	log:         transport.Log_Proc,
	allocator:   mem.Allocator,
}

Config :: struct {
	max_n:      int,
	max_views:  int,
	max_groups: int,
	dims:       int, // 2 or 3
	radius:     f32, // view radius, also the grid cell size
	max_relevant: int, // ids a view's set holds; 0 for max_n
	group_cap:  int, // ids a group, or always, holds; 0 for max_n
}

MAX_COORD :: f32(1 << 20) // cell coordinates are 21-bit signed: |pos / radius| below this

init :: proc(it: ^Interest, cfg: Config, allocator := context.allocator, log: transport.Log_Proc = nil) -> bool {
	it^ = {log = log, allocator = allocator}
	if cfg.max_n < 1 || cfg.max_n > 1 << 24 || cfg.max_views < 1 || cfg.max_views > 1 << 16 || cfg.max_groups < 0 || cfg.max_groups > 1 << 20 {
		transport.logf(log, .Error, "wire: interest.init: max_n %d, max_views %d, max_groups %d: not 1 to %d, 1 to %d, 0 to %d", cfg.max_n, cfg.max_views, cfg.max_groups, 1 << 24, 1 << 16, 1 << 20)
		return false
	}
	if cfg.dims != 2 && cfg.dims != 3 {
		transport.logf(log, .Error, "wire: interest.init: dims %d, not 2 or 3", cfg.dims)
		return false
	}
	if cfg.max_relevant < 0 || cfg.group_cap < 0 {
		transport.logf(log, .Error, "wire: interest.init: max_relevant %d, group_cap %d: negative", cfg.max_relevant, cfg.group_cap)
		return false
	}
	if !(cfg.radius > 0) || cfg.radius > 1e30 {
		transport.logf(log, .Error, "wire: interest.init: radius %v, not a positive finite number", cfg.radius)
		return false
	}
	it.max_n, it.max_views, it.max_groups, it.dims = cfg.max_n, cfg.max_views, cfg.max_groups, cfg.dims
	it.words = (cfg.max_n + 63) / 64
	it.max_relevant = min(cfg.max_relevant, cfg.max_n) if cfg.max_relevant > 0 else cfg.max_n
	it.group_cap = min(cfg.group_cap, cfg.max_n) if cfg.group_cap > 0 else cfg.max_n
	it.gwords = (cfg.max_groups + 63) / 64
	it.cell, it.inv_cell, it.radius2 = cfg.radius, 1 / cfg.radius, cfg.radius * cfg.radius
	cells := cfg.max_n + cfg.max_views
	space := 1
	for space < 2 * cells { space <<= 1 }
	it.slot_mask = u64(space - 1)
	vw := (cfg.max_views + 63) / 64
	errs: [26]mem.Allocator_Error
	it.slot_key, errs[0] = make([]u64, space, allocator)
	it.slot_cell, errs[1] = make([]u32, space, allocator)
	it.cell_count, errs[2] = make([]u32, cells, allocator)
	it.cell_start, errs[3] = make([]u32, cells + 1, allocator)
	it.built_by, errs[4] = make([]u32, cells, allocator)
	it.ent_cell, errs[5] = make([]u32, cfg.max_n, allocator)
	it.ent_id, errs[6] = make([]u32, cfg.max_n, allocator)
	it.order, errs[7] = make([]u32, cfg.max_n, allocator)
	it.view_live, errs[8] = make([]u64, vw, allocator)
	it.view_exact, errs[9] = make([]u64, vw, allocator)
	it.view_grid, errs[10] = make([]u64, vw, allocator)
	it.view_pos, errs[11] = make([][3]f32, cfg.max_views, allocator)
	it.view_cell, errs[12] = make([]u32, cfg.max_views, allocator)
	it.view_groups, errs[13] = make([]u64, cfg.max_views * it.gwords, allocator)
	it.group_ids, errs[14] = make([]u32, cfg.max_groups * it.group_cap, allocator)
	it.always_ids, errs[15] = make([]u32, it.group_cap, allocator)
	it.cell_key, errs[16] = make([]u64, cells, allocator)
	it.group_n, errs[17] = make([]int, cfg.max_groups, allocator)
	it.sets, errs[18] = make([]u32, cfg.max_views * it.max_relevant, allocator)
	it.set_n, errs[19] = make([]int, cfg.max_views, allocator)
	it.cursor, errs[22] = make([]u32, cfg.max_views, allocator)
	it.next_cursor, errs[23] = make([]u32, cfg.max_views, allocator)
	it.cut, errs[24] = make([]u64, (cfg.max_views + 63) / 64, allocator)
	it.cut_copy, errs[25] = make([]u64, (cfg.max_views + 63) / 64, allocator)
	it.scr_a, errs[20] = make([]u32, cfg.max_n, allocator)
	it.scr_b, errs[21] = make([]u32, cfg.max_n, allocator)
	for e in errs {
		if e != nil {
			transport.logf(log, .Error, "wire: interest.init: out of memory (max_n %d, max_views %d, max_groups %d)", cfg.max_n, cfg.max_views, cfg.max_groups)
			destroy(it)
			return false
		}
	}
	return true
}

destroy :: proc(it: ^Interest) {
	a := it.allocator
	delete(it.slot_key, a); delete(it.slot_cell, a); delete(it.cell_count, a); delete(it.cell_start, a)
	delete(it.built_by, a); delete(it.ent_cell, a); delete(it.ent_id, a); delete(it.order, a)
	delete(it.view_live, a); delete(it.view_exact, a); delete(it.view_grid, a); delete(it.view_pos, a)
	delete(it.view_cell, a); delete(it.view_groups, a); delete(it.group_ids, a); delete(it.always_ids, a); delete(it.cell_key, a)
	delete(it.group_n, a); delete(it.sets, a); delete(it.set_n, a); delete(it.scr_a, a); delete(it.scr_b, a)
	delete(it.cursor, a); delete(it.next_cursor, a); delete(it.cut, a); delete(it.cut_copy, a)
	it^ = {}
}

// The bytes it holds, fixed at init, the views' sets included.
memory :: proc "contextless" (it: ^Interest) -> int {
	b := (len(it.slot_key) + len(it.cell_key) + len(it.view_live) + len(it.view_exact) + len(it.view_grid)) * 8
	b += (len(it.slot_cell) + len(it.cell_count) + len(it.cell_start) + len(it.built_by) + len(it.view_cell)) * 4
	b += (len(it.ent_cell) + len(it.ent_id) + len(it.order)) * 4 + len(it.view_pos) * 12
	b += (len(it.group_ids) + len(it.always_ids) + len(it.sets) + len(it.scr_a) + len(it.scr_b)) * 4
	b += (len(it.cursor) + len(it.next_cursor)) * 4 + (len(it.cut) + len(it.cut_copy)) * 8
	return b + len(it.view_groups) * 8 + (len(it.group_n) + len(it.set_n)) * size_of(int)
}

// View v's set from the last update: sorted ids, valid until the next update.
view_set :: proc "contextless" (it: ^Interest, v: int) -> []u32 {
	return it.sets[v * it.max_relevant:][:it.set_n[v]]
}

// The game's id-indexed positions, read each update for present ids. One of the two is used.
set_positions_2d :: proc(it: ^Interest, pos: [][2]f32) -> bool {
	if it.dims != 2 || len(pos) < it.max_n {
		transport.logf(it.log, .Error, "wire: interest.set_positions_2d: dims %d, %d positions for max_n %d", it.dims, len(pos), it.max_n)
		return false
	}
	it.pos2, it.pos3 = pos, nil
	return true
}

set_positions_3d :: proc(it: ^Interest, pos: [][3]f32) -> bool {
	if it.dims != 3 || len(pos) < it.max_n {
		transport.logf(it.log, .Error, "wire: interest.set_positions_3d: dims %d, %d positions for max_n %d", it.dims, len(pos), it.max_n)
		return false
	}
	it.pos3, it.pos2 = pos, nil
	return true
}

// Opens view v (a client): no shapes until set; closes it with view_close.
view_open :: proc(it: ^Interest, v: int) -> bool {
	if v < 0 || v >= it.max_views || has_bit(it.view_live, v) {
		transport.logf(it.log, .Error, "wire: interest.view_open: view %d out of range or open (max_views %d)", v, it.max_views)
		return false
	}
	set_bit(it.view_live, v)
	it.set_n[v] = 0
	it.cursor[v] = 0
	clear_bit(it.view_exact, v)
	clear_bit(it.view_grid, v)
	mem.zero_slice(it.view_groups[v * it.gwords:][:it.gwords])
	return true
}

view_close :: proc(it: ^Interest, v: int) {
	if v < 0 || v >= it.max_views { return }
	it.set_n[v] = 0
	clear_bit(it.view_live, v)
	clear_bit(it.view_grid, v)
}

// Turns the grid shape on at pos (the view's eye), exact or by cell neighbourhood.
view_set_grid :: proc(it: ^Interest, v: int, pos: [3]f32, exact := false) -> bool {
	if !view_ok(it, v, "view_set_grid") { return false }
	set_bit(it.view_grid, v)
	if exact { set_bit(it.view_exact, v) } else { clear_bit(it.view_exact, v) }
	it.view_pos[v] = pos if it.dims == 3 else {pos.x, pos.y, 0} // the exact range adds z's square
	return true
}

view_clear_grid :: proc(it: ^Interest, v: int) {
	if v >= 0 && v < it.max_views { clear_bit(it.view_grid, v) }
}

view_join :: proc(it: ^Interest, v, group: int) -> bool {
	if !view_ok(it, v, "view_join") || !group_ok(it, group, "view_join") { return false }
	set_bit(it.view_groups[v * it.gwords:][:it.gwords], group)
	return true
}

view_leave :: proc(it: ^Interest, v, group: int) -> bool {
	if !view_ok(it, v, "view_leave") || !group_ok(it, group, "view_leave") { return false }
	clear_bit(it.view_groups[v * it.gwords:][:it.gwords], group)
	return true
}

group_add :: proc(it: ^Interest, group: int, id: u32) -> bool {
	if !group_ok(it, group, "group_add") || !id_ok(it, id, "group_add") { return false }
	if !list_insert(it.group_ids[group * it.group_cap:][:it.group_cap], &it.group_n[group], id) {
		transport.logf(it.log, .Error, "wire: interest.group_add: group %d holds group_cap %d ids", group, it.group_cap)
		return false
	}
	return true
}

group_remove :: proc(it: ^Interest, group: int, id: u32) -> bool {
	if !group_ok(it, group, "group_remove") || !id_ok(it, id, "group_remove") { return false }
	list_remove(it.group_ids[group * it.group_cap:][:it.group_cap], &it.group_n[group], id)
	return true
}

set_always :: proc(it: ^Interest, id: u32, on: bool) -> bool {
	if !id_ok(it, id, "set_always") { return false }
	if !on {
		list_remove(it.always_ids, &it.always_n, id)
		return true
	}
	if !list_insert(it.always_ids, &it.always_n, id) {
		transport.logf(it.log, .Error, "wire: interest.set_always: always holds group_cap %d ids", it.group_cap)
		return false
	}
	return true
}

// Builds every open view's set (view_set). present is the id space's presence bitset; only present
// ids are bucketed by position. It is update_begin, the three range passes over every view word,
// then update_end, on the main thread with the Interest's own scratch.
update :: proc(it: ^Interest, present: []u64) -> bool {
	update_begin(it, present) or_return
	wk := Worker{it.scr_a, it.scr_b}
	nw := view_words(it)
	update_build_range(it, 0, nw, &wk)
	update_copy_range(it, 0, nw)
	update_finish_range(it, 0, nw, &wk)
	update_end(it)
	return true
}

// A parallel update runs update_begin on one thread, then each range pass over disjoint word
// ranges [lo, hi) of view_words, all ranges of one pass finished before the next starts, then
// update_end. Each range pass writes only the sets, cut words and cursors of its own views, and
// reads shared state the passes before it finished, so the sets match update's at any split.
// Each concurrent range needs its own Worker.
Worker :: struct {
	scr_a: []u32, // merge scratch, max_n each
	scr_b: []u32,
}

worker_init :: proc(it: ^Interest, wk: ^Worker, allocator := context.allocator) -> bool {
	err_a, err_b: mem.Allocator_Error
	wk.scr_a, err_a = make([]u32, it.max_n, allocator)
	wk.scr_b, err_b = make([]u32, it.max_n, allocator)
	if err_a != nil || err_b != nil {
		transport.logf(it.log, .Error, "wire: interest.worker_init: out of memory (max_n %d)", it.max_n)
		worker_destroy(wk, allocator)
		return false
	}
	return true
}

worker_destroy :: proc(wk: ^Worker, allocator := context.allocator) {
	delete(wk.scr_a, allocator)
	delete(wk.scr_b, allocator)
	wk^ = {}
}

// The u64 words of the view bitsets, the unit of the range passes: word w holds views w*64 ..< w*64 + 64.
view_words :: #force_inline proc "contextless" (it: ^Interest) -> int { return len(it.view_live) }

// Checks the input, buckets the present ids by cell and picks each cell's owner: the first open
// grid view in it, which builds the cell's set for the views after it.
update_begin :: proc(it: ^Interest, present: []u64) -> bool {
	if len(present) < it.words {
		transport.logf(it.log, .Error, "wire: interest.update: %d presence words; want %d", len(present), it.words)
		return false
	}
	if it.pos2 == nil && it.pos3 == nil && words_any(it.view_grid) {
		transport.logf(it.log, .Error, "wire: interest.update: a view has the grid shape but no positions were set")
		return false
	}
	mem.zero_slice(it.cut)
	mem.zero_slice(it.cut_copy)
	bucket(it, present)
	for wi in 0 ..< len(it.view_grid) {
		for m := it.view_grid[wi] & it.view_live[wi]; m != 0; m &= m - 1 {
			v := wi << 6 + int(ctz(m))
			c := it.view_cell[v]
			if it.built_by[c] == NONE { it.built_by[c] = u32(v) }
		}
	}
	return true
}

// Pass 1: each cell owner among views lo*64 ..< hi*64 merges its neighbourhood's cells into its set.
update_build_range :: proc(it: ^Interest, lo, hi: int, wk: ^Worker) {
	nz := 1 if it.dims == 2 else 3
	for wi in lo ..< hi {
		for m := it.view_grid[wi] & it.view_live[wi]; m != 0; m &= m - 1 {
			v := wi << 6 + int(ctz(m))
			c := it.view_cell[v]
			if it.built_by[c] != u32(v) { continue }
			// Each cell's ids are ascending (bucket's sort is stable over an ascending scan): merge
			// the neighbourhood's cells in.
			k := it.cell_key[c]
			acc, other := wk.scr_a, wk.scr_b
			n := 0
			for dz in 0 ..< nz {
				for dy in 0 ..< 3 {
					for dx in 0 ..< 3 {
						nc := cell_find(it, key_add(k, dx - 1, dy - 1, (dz - 1) if nz == 3 else 0))
						if nc == NONE { continue }
						n = union_into(other, acc[:n], it.order[it.cell_start[nc]:it.cell_start[nc + 1]])
						acc, other = other, acc
					}
				}
			}
			set_put(it, v, acc[:n])
		}
	}
}

// Pass 2: each other grid view among views lo*64 ..< hi*64 copies its cell owner's set. A copy
// takes the owner's window, and its cut and cursor with it. The cut goes in cut_copy: cut words
// are read here, and only pass 1 wrote them.
update_copy_range :: proc(it: ^Interest, lo, hi: int) {
	for wi in lo ..< hi {
		for m := it.view_grid[wi] & it.view_live[wi]; m != 0; m &= m - 1 {
			v := wi << 6 + int(ctz(m))
			src := int(it.built_by[it.view_cell[v]])
			if src == v { continue }
			set_put(it, v, view_set(it, src))
			if has_bit(it.cut, src) {
				set_bit(it.cut_copy, v)
				it.next_cursor[v] = it.next_cursor[src]
			}
		}
	}
}

// Pass 3: views lo*64 ..< hi*64 filter exact, after every copy is taken so a copy never sees a
// filtered set, then add always's ids and their groups'.
update_finish_range :: proc(it: ^Interest, lo, hi: int, wk: ^Worker) {
	always := it.always_ids[:it.always_n]
	for wi in lo ..< hi {
		for m := it.view_live[wi]; m != 0; m &= m - 1 {
			v := wi << 6 + int(ctz(m))
			if !has_bit(it.view_grid, v) {
				it.set_n[v] = 0
			} else if has_bit(it.view_exact, v) {
				r := view_set(it, v)
				eye := it.view_pos[v]
				n := 0
				#no_bounds_check for id in r {
					d := pos_of(it, id) - eye
					r[n] = id
					n += int(d.x * d.x + d.y * d.y + d.z * d.z <= it.radius2)
				}
				it.set_n[v] = n
			}
			vg := it.view_groups[v * it.gwords:][:it.gwords]
			if len(always) == 0 && !words_any(vg) { continue }
			n := union_into(wk.scr_a, view_set(it, v), always)
			acc, other := wk.scr_a, wk.scr_b
			for gw, gi in vg {
				for gm := gw; gm != 0; gm &= gm - 1 {
					g := gi << 6 + int(ctz(gm))
					n = union_into(other, acc[:n], it.group_ids[g * it.group_cap:][:it.group_n[g]])
					acc, other = other, acc
				}
			}
			set_put_all(it, v, acc[:n], other)
		}
	}
}

// Moves the cut views' cursors and counts them, logging when any was cut.
update_end :: proc(it: ^Interest) {
	it.truncated = 0
	for wi in 0 ..< len(it.cut_copy) {
		for m := it.cut_copy[wi] & it.view_live[wi]; m != 0; m &= m - 1 {
			v := wi << 6 + int(ctz(m))
			src := cut_source(it, v)
			it.next_cursor[src] = first_from(it.cursor[src], it.next_cursor[src], it.next_cursor[v])
		}
	}
	for wi in 0 ..< len(it.cut) {
		it.cut[wi] |= it.cut_copy[wi]
		m := it.cut[wi] & it.view_live[wi]
		it.truncated += int(intrinsics.count_ones(m))
		for ; m != 0; m &= m - 1 {
			v := wi << 6 + int(ctz(m))
			it.cursor[v] = it.next_cursor[cut_source(it, v)]
		}
	}
	if it.truncated > 0 && it.always_n >= it.max_relevant {
		transport.logf(it.log, .Error, "wire: interest.update: %d always ids leave no place in max_relevant %d: %d views hold a window of the always ids and no other id", it.always_n, it.max_relevant, it.truncated)
	} else if it.truncated > 0 {
		transport.logf(it.log, .Error, "wire: interest.update: %d views past max_relevant %d ids, cut to a rotating window", it.truncated, it.max_relevant)
	}
}

// Writes ids, sorted, as view v's set, cut past max_relevant to the window from v's cursor.
@(private)
set_put :: proc(it: ^Interest, v: int, ids: []u32) {
	m, l := it.max_relevant, len(ids)
	dst := it.sets[v * m:][:m]
	it.set_n[v] = min(l, m)
	if l <= m {
		copy(dst, ids)
		return
	}
	it.next_cursor[v] = window_put(dst, ids, it.cursor[v])
	set_bit(it.cut, v)
}

// set_put for the whole set, always's ids among ids. A cut keeps those and gives the others the
// places left. When the grid set in ids was cut before, the window starts at the cursor of that
// cut, and the owner's next one is no further on than that cut's: past it, ids it left out are not
// in ids (update_end holds the copies to the owner's). Both ids and tmp are scratch.
@(private)
set_put_all :: proc(it: ^Interest, v: int, ids, tmp: []u32) {
	m := it.max_relevant
	if len(ids) <= m {
		set_put(it, v, ids)
		return
	}
	dst := it.sets[v * m:][:m]
	always := it.always_ids[:it.always_n]
	c := it.cursor[cut_source(it, v)]
	if len(always) >= m {
		it.next_cursor[v] = window_put(dst, always, c)
	} else {
		others := tmp[:diff_into(tmp, ids, always)]
		win := ids[:m - len(always)]
		next := window_put(win, others, c)
		union_into(dst, win, always)
		if has_bit(it.cut, v) { next = first_from(c, next, it.next_cursor[v]) }
		it.next_cursor[v] = next
	}
	it.set_n[v] = m
	set_bit(it.cut, v)
}

// The view whose cursor v's window starts at: its cell's owner if v copied a cut set, else v.
@(private)
cut_source :: #force_inline proc "contextless" (it: ^Interest, v: int) -> int {
	return int(it.built_by[it.view_cell[v]]) if has_bit(it.cut_copy, v) else v
}

// Of ids a and b, the one a scan up from c, wrapping, meets first.
@(private)
first_from :: #force_inline proc "contextless" (c, a, b: u32) -> u32 { return a if a - c <= b - c else b } // wraps: the distance up from c

// Fills dst with the window of ids, sorted and at least as many, from the first at or past cursor,
// wrapping, still sorted: the wrapped head, then the tail. Returns the id a quarter window on.
@(private)
window_put :: proc(dst, ids: []u32, cursor: u32) -> u32 {
	m, l := len(dst), len(ids)
	s := lower_bound(ids, cursor)
	if s == l { s = 0 }
	head := max(s + m - l, 0)
	copy(dst[:head], ids[:head])
	copy(dst[head:], ids[s:])
	return ids[(s + max(m / 4, 1)) % l]
}

// a without b's ids, both sorted and unique, into dst; returns how many.
@(private)
diff_into :: proc "contextless" (dst, a, b: []u32) -> int #no_bounds_check {
	j, n := 0, 0
	for id in a {
		for j < len(b) && b[j] < id { j += 1 }
		dst[n] = id
		n += int(j == len(b) || b[j] != id)
	}
	return n
}

// a | b, both sorted and unique, into dst; returns how many.
@(private)
union_into :: proc "contextless" (dst, a, b: []u32) -> int #no_bounds_check {
	i, j, n := 0, 0, 0
	for i < len(a) && j < len(b) {
		x, y := a[i], b[j]
		dst[n] = min(x, y)
		n += 1
		i += int(x <= y)
		j += int(y <= x)
	}
	for ; i < len(a); i += 1 { dst[n] = a[i]; n += 1 }
	for ; j < len(b); j += 1 { dst[n] = b[j]; n += 1 }
	return n
}

// Takes every id that present (max_n bits) lacks out of the groups and the always-relevant set, so
// the next entity that gets a gone entity's id does not come into its marks.
sweep_marks :: proc "contextless" (it: ^Interest, present: []u64) {
	for &n, g in it.group_n { list_sweep(it.group_ids[g * it.group_cap:][:it.group_cap], &n, present) }
	list_sweep(it.always_ids, &it.always_n, present)
}

// Drops the ids that present lacks from the list ids[:n^].
@(private)
list_sweep :: proc "contextless" (ids: []u32, n: ^int, present: []u64) {
	kept := 0
	for id in ids[:n^] {
		if present[id >> 6] & (u64(1) << (id & 63)) == 0 { continue }
		ids[kept] = id
		kept += 1
	}
	n^ = kept
}

// Adds id to the sorted list ids[:n^]; false when it is full.
@(private)
list_insert :: proc "contextless" (ids: []u32, n: ^int, id: u32) -> bool {
	i := lower_bound(ids[:n^], id)
	if i < n^ && ids[i] == id { return true }
	if n^ == len(ids) { return false }
	copy(ids[i + 1:n^ + 1], ids[i:n^])
	ids[i] = id
	n^ += 1
	return true
}

@(private)
list_remove :: proc "contextless" (ids: []u32, n: ^int, id: u32) {
	i := lower_bound(ids[:n^], id)
	if i == n^ || ids[i] != id { return }
	copy(ids[i:n^ - 1], ids[i + 1:n^])
	n^ -= 1
}

@(private)
lower_bound :: proc "contextless" (a: []u32, id: u32) -> int #no_bounds_check {
	lo, hi := 0, len(a)
	for lo < hi {
		mid := int(uint(lo + hi) >> 1)
		if a[mid] < id { lo = mid + 1 } else { hi = mid }
	}
	return lo
}

@(private)
bucket :: proc(it: ^Interest, present: []u64) {
	mem.zero_slice(it.slot_cell)
	it.ncells, it.nent = 0, 0
	if it.pos2 == nil && it.pos3 == nil { return }
	for wi in 0 ..< it.words {
		for m := present[wi]; m != 0; m &= m - 1 {
			id := u32(wi << 6) + ctz(m)
			if int(id) >= it.max_n { break }
			c := cell_insert(it, key_of(it, pos_of(it, id)))
			it.ent_cell[it.nent] = c
			it.ent_id[it.nent] = id
			it.nent += 1
		}
	}
	for wi in 0 ..< len(it.view_grid) {
		for m := it.view_grid[wi] & it.view_live[wi]; m != 0; m &= m - 1 {
			v := wi << 6 + int(ctz(m))
			it.view_cell[v] = cell_insert(it, key_of(it, it.view_pos[v]))
		}
	}
	// counting sort of the bucketed entities by dense cell
	counts := it.cell_count[:it.ncells]
	mem.zero_slice(counts)
	for c in it.ent_cell[:it.nent] { counts[c] += 1 }
	sum: u32
	for c in 0 ..< it.ncells {
		it.cell_start[c] = sum
		sum += counts[c]
		counts[c] = it.cell_start[c] // now the fill cursor
	}
	it.cell_start[it.ncells] = sum
	for i in 0 ..< it.nent {
		c := it.ent_cell[i]
		it.order[counts[c]] = it.ent_id[i]
		counts[c] += 1
	}
	for &b in it.built_by[:it.ncells] { b = NONE }
}

// Whether grid cell keys put id in view v's neighbourhood, by the same rule as update; for tests.
in_neighbourhood :: proc(it: ^Interest, eye, p: [3]f32) -> bool {
	a, b := cell_coords(it, eye), cell_coords(it, p)
	for i in 0 ..< it.dims {
		if abs(a[i] - b[i]) > 1 { return false }
	}
	return true
}

@(private)
pos_of :: #force_inline proc "contextless" (it: ^Interest, id: u32) -> [3]f32 {
	if it.pos3 != nil { return it.pos3[id] }
	p := it.pos2[id]
	return {p.x, p.y, 0}
}

@(private)
cell_coords :: #force_inline proc "contextless" (it: ^Interest, p: [3]f32) -> [3]i32 {
	c: [3]i32
	for i in 0 ..< 3 {
		f := p[i] * it.inv_cell
		f = clamp(f, -MAX_COORD, MAX_COORD - 1) // NaN fails both compares and stays NaN
		if f != f { f = 0 }
		ci := i32(f)
		if f < 0 && f32(ci) != f { ci -= 1 } // floor
		c[i] = ci
	}
	if it.dims == 2 { c[2] = 0 }
	return c
}

@(private)
key_of :: #force_inline proc "contextless" (it: ^Interest, p: [3]f32) -> u64 {
	c := cell_coords(it, p)
	return pack(c)
}

@(private)
pack :: #force_inline proc "contextless" (c: [3]i32) -> u64 {
	return u64(u32(c.x) & 0x1F_FFFF) | u64(u32(c.y) & 0x1F_FFFF) << 21 | u64(u32(c.z) & 0x1F_FFFF) << 42
}

@(private)
key_add :: #force_inline proc "contextless" (k: u64, dx, dy, dz: int) -> u64 {
	c := [3]i32{sext(k), sext(k >> 21), sext(k >> 42)}
	return pack({c.x + i32(dx), c.y + i32(dy), c.z + i32(dz)})
}

@(private)
sext :: #force_inline proc "contextless" (v: u64) -> i32 {
	return i32(u32(v & 0x1F_FFFF) << 11) >> 11
}

@(private)
hash :: #force_inline proc "contextless" (k: u64) -> u64 {
	h := k * 0x9E37_79B9_7F4A_7C15
	return h ~ (h >> 29)
}

// Dense index of key k, inserting it. The table holds at most max_n + max_views keys in
// 2x that many slots, so a probe always ends.
@(private)
cell_insert :: proc "contextless" (it: ^Interest, k: u64) -> u32 {
	s := hash(k) & it.slot_mask
	for _ in 0 ..= it.slot_mask {
		if it.slot_cell[s] == 0 {
			it.slot_key[s] = k
			it.cell_key[it.ncells] = k
			it.ncells += 1
			it.slot_cell[s] = u32(it.ncells)
			return u32(it.ncells - 1)
		}
		if it.slot_key[s] == k { return it.slot_cell[s] - 1 }
		s = (s + 1) & it.slot_mask
	}
	return NONE // unreachable: the table is never full
}

@(private)
cell_find :: proc "contextless" (it: ^Interest, k: u64) -> u32 {
	s := hash(k) & it.slot_mask
	for _ in 0 ..= it.slot_mask {
		if it.slot_cell[s] == 0 { return NONE }
		if it.slot_key[s] == k { return it.slot_cell[s] - 1 }
		s = (s + 1) & it.slot_mask
	}
	return NONE
}

@(private)
view_ok :: proc(it: ^Interest, v: int, who: string) -> bool {
	if v < 0 || v >= it.max_views || !has_bit(it.view_live, v) {
		transport.logf(it.log, .Error, "wire: interest.%s: view %d not open", who, v)
		return false
	}
	return true
}

@(private)
group_ok :: proc(it: ^Interest, g: int, who: string) -> bool {
	if g < 0 || g >= it.max_groups {
		transport.logf(it.log, .Error, "wire: interest.%s: group %d, not 0 to %d", who, g, it.max_groups - 1)
		return false
	}
	return true
}

@(private)
id_ok :: proc(it: ^Interest, id: u32, who: string) -> bool {
	if int(id) >= it.max_n {
		transport.logf(it.log, .Error, "wire: interest.%s: id %d, not below max_n %d", who, id, it.max_n)
		return false
	}
	return true
}

@(private)
ctz :: #force_inline proc "contextless" (m: u64) -> u32 {
	return u32(intrinsics.count_trailing_zeros(m))
}

has_bit :: #force_inline proc "contextless" (s: []u64, i: int) -> bool { return s[i >> 6] & (u64(1) << uint(i & 63)) != 0 }
set_bit :: #force_inline proc "contextless" (s: []u64, i: int) { s[i >> 6] |= u64(1) << uint(i & 63) }
clear_bit :: #force_inline proc "contextless" (s: []u64, i: int) { s[i >> 6] &~= u64(1) << uint(i & 63) }

@(private)
words_any :: proc "contextless" (s: []u64) -> bool {
	for w in s { if w != 0 { return true } }
	return false
}
