package interest

// Interest culling: which entities each view (one per client) may see this tick, as a bitset
// keyed by entity id, built from three shapes:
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
//   groups, always:               V x (groups in view + 1) x max_n/64 word ORs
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
	// sets
	groups:      []u64, // max_groups x words
	always:      []u64, // words
	log:         transport.Log_Proc,
	allocator:   mem.Allocator,
}

Config :: struct {
	max_n:      int,
	max_views:  int,
	max_groups: int,
	dims:       int, // 2 or 3
	radius:     f32, // view radius, also the grid cell size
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
	if !(cfg.radius > 0) || cfg.radius > 1e30 {
		transport.logf(log, .Error, "wire: interest.init: radius %v, not a positive finite number", cfg.radius)
		return false
	}
	it.max_n, it.max_views, it.max_groups, it.dims = cfg.max_n, cfg.max_views, cfg.max_groups, cfg.dims
	it.words = (cfg.max_n + 63) / 64
	it.gwords = (cfg.max_groups + 63) / 64
	it.cell, it.inv_cell, it.radius2 = cfg.radius, 1 / cfg.radius, cfg.radius * cfg.radius
	cells := cfg.max_n + cfg.max_views
	space := 1
	for space < 2 * cells { space <<= 1 }
	it.slot_mask = u64(space - 1)
	vw := (cfg.max_views + 63) / 64
	errs: [17]mem.Allocator_Error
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
	it.groups, errs[14] = make([]u64, cfg.max_groups * it.words, allocator)
	it.always, errs[15] = make([]u64, it.words, allocator)
	it.cell_key, errs[16] = make([]u64, cells, allocator)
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
	delete(it.view_cell, a); delete(it.view_groups, a); delete(it.groups, a); delete(it.always, a); delete(it.cell_key, a)
	it^ = {}
}

// The bytes it holds, fixed at init; the views' output sets are the caller's.
memory :: proc "contextless" (it: ^Interest) -> int {
	b := (len(it.slot_key) + len(it.cell_key) + len(it.view_live) + len(it.view_exact) + len(it.view_grid)) * 8
	b += (len(it.slot_cell) + len(it.cell_count) + len(it.cell_start) + len(it.built_by) + len(it.view_cell)) * 4
	b += (len(it.ent_cell) + len(it.ent_id) + len(it.order)) * 4 + len(it.view_pos) * 12
	return b + (len(it.view_groups) + len(it.groups) + len(it.always)) * 8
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
	clear_bit(it.view_exact, v)
	clear_bit(it.view_grid, v)
	mem.zero_slice(it.view_groups[v * it.gwords:][:it.gwords])
	return true
}

view_close :: proc(it: ^Interest, v: int) {
	if v < 0 || v >= it.max_views { return }
	clear_bit(it.view_live, v)
	clear_bit(it.view_grid, v)
}

// Turns the grid shape on at pos (the view's eye), exact or by cell neighbourhood.
view_set_grid :: proc(it: ^Interest, v: int, pos: [3]f32, exact := false) -> bool {
	if !view_ok(it, v, "view_set_grid") { return false }
	set_bit(it.view_grid, v)
	if exact { set_bit(it.view_exact, v) } else { clear_bit(it.view_exact, v) }
	it.view_pos[v] = pos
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
	set_bit(it.groups[group * it.words:][:it.words], int(id))
	return true
}

group_remove :: proc(it: ^Interest, group: int, id: u32) -> bool {
	if !group_ok(it, group, "group_remove") || !id_ok(it, id, "group_remove") { return false }
	clear_bit(it.groups[group * it.words:][:it.words], int(id))
	return true
}

set_always :: proc(it: ^Interest, id: u32, on: bool) -> bool {
	if !id_ok(it, id, "set_always") { return false }
	if on { set_bit(it.always, int(id)) } else { clear_bit(it.always, int(id)) }
	return true
}

// Builds every open view's set into out[v] (it.words words each; closed views are left alone).
// present is the id space's presence bitset; only present ids are bucketed by position.
update :: proc(it: ^Interest, present: []u64, out: [][]u64) -> bool {
	if len(present) < it.words || len(out) < it.max_views {
		transport.logf(it.log, .Error, "wire: interest.update: %d presence words, %d outputs; want %d and %d", len(present), len(out), it.words, it.max_views)
		return false
	}
	if it.pos2 == nil && it.pos3 == nil && words_any(it.view_grid) {
		transport.logf(it.log, .Error, "wire: interest.update: a view has the grid shape but no positions were set")
		return false
	}
	bucket(it, present)
	grid_build(it, out)
	for wi in 0 ..< len(it.view_live) {
		for m := it.view_live[wi]; m != 0; m &= m - 1 {
			v := wi << 6 + int(ctz(m))
			r := out[v][:it.words]
			if !has_bit(it.view_grid, v) { mem.zero_slice(r) }
			for w, i in it.always { r[i] |= w }
			vg := it.view_groups[v * it.gwords:][:it.gwords]
			for gw, gi in vg {
				for gm := gw; gm != 0; gm &= gm - 1 {
					g := it.groups[(gi << 6 + int(ctz(gm))) * it.words:][:it.words]
					for w, i in g { r[i] |= w }
				}
			}
		}
	}
	return true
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

@(private)
grid_build :: proc(it: ^Interest, out: [][]u64) {
	nz := 1 if it.dims == 2 else 3
	for wi in 0 ..< len(it.view_grid) {
		for m := it.view_grid[wi] & it.view_live[wi]; m != 0; m &= m - 1 {
			v := wi << 6 + int(ctz(m))
			r := out[v][:it.words]
			c := it.view_cell[v]
			if src := it.built_by[c]; src != NONE {
				copy(r, out[src][:it.words])
				continue
			}
			mem.zero_slice(r)
			k := it.cell_key[c]
			for dz in 0 ..< nz {
				for dy in 0 ..< 3 {
					for dx in 0 ..< 3 {
						nc := cell_find(it, key_add(k, dx - 1, dy - 1, (dz - 1) if nz == 3 else 0))
						if nc == NONE { continue }
						for id in it.order[it.cell_start[nc]:it.cell_start[nc + 1]] {
							r[id >> 6] |= u64(1) << (id & 63)
						}
					}
				}
			}
			it.built_by[c] = u32(v)
		}
	}
	// Exact views filter after every copy is taken, so a copy never sees a filtered set.
	for wi in 0 ..< len(it.view_grid) {
		for m := it.view_grid[wi] & it.view_live[wi] & it.view_exact[wi]; m != 0; m &= m - 1 {
			v := wi << 6 + int(ctz(m))
			r := out[v][:it.words]
			eye := it.view_pos[v]
			for w, i in r {
				for b := w; b != 0; b &= b - 1 {
					id := u32(i << 6) + ctz(b)
					p := pos_of(it, id)
					d := p - eye
					if d.x * d.x + d.y * d.y + d.z * d.z > it.radius2 {
						r[i] &~= u64(1) << (id & 63)
					}
				}
			}
		}
	}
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
