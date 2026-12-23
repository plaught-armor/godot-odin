// Save and load through godot/saveload.odin, for saveload_test.gd: a round trip of every builtin
// proof, a generated struct, a fixed array, a text column, a pool and a value; each schema case;
// bad data the checks refuse; a write that fails; and seeded damage to a good file. Every refusal
// logs one engine error, and saveload_test.gd counts them against the refusals counted here.
package example

import "base:runtime"
import "core:c/libc"
import "core:fmt"
import "core:hash"
import "core:mem"
import "core:os"
import "core:slice"
import "core:strings"
import "core:sys/linux"
import "core:time"
import "../../godot"
import "../../godot/DirAccess"
import "../../godot/ProjectSettings"
import "../../godot/FileAccess"

Save_Kind_Tag :: enum u8 {
	Ant,
	Bee = 4,
	Cat,
}

// pod
Save_Leaf :: struct {
	on:   b8,
	_:    [3]u8,
	kind: Save_Kind_Tag,
	_:    [3]u8,
}

// pod
Save_Unit :: struct {
	pos:    godot.Vector3,
	hp:     f32,
	kind:   Save_Kind_Tag,
	alive:  bool,
	_:      [2]u8,
	leaves: [2]Save_Leaf,
	_:      [4]u8,
	id:     u64,
}

// The unit as an older build saved it.
// pod
Save_Unit_V1 :: struct {
	pos: godot.Vector3,
	hp:  f32,
}

Save_World :: struct {
	u8s:      []u8,
	i8s:      []i8,
	u16s:     []u16,
	i16s:     []i16,
	u32s:     []u32,
	i32s:     []i32,
	u64s:     []u64,
	i64s:     []i64,
	f32s:     []f32,
	f64s:     []f64,
	bools:    []bool,
	b8s:      []b8,
	b32s:     []b32,
	v2:       []godot.Vector2,
	v3:       []godot.Vector3,
	v4:       []godot.Vector4,
	v2i:      []godot.Vector2i,
	v3i:      []godot.Vector3i,
	v4i:      []godot.Vector4i,
	colors:   []godot.Color,
	quats:    []godot.Quaternion,
	bases:    []godot.Basis,
	x2:       []godot.Transform2D,
	x3:       []godot.Transform3D,
	handles:  []godot.Handle,
	units:    []Save_Unit,
	slots:    [][4]u16,
	names:    godot.Text_Column,
	pool:     godot.Handle_Pool,
	settings: Save_Leaf,
}

SAVE_ROWS :: 64
SAVE_PATH :: "user://saveload_test.save"
SAVE_FUZZ_CASES :: 2000

save_world_table :: proc(w: ^Save_World) -> [30]godot.Save_Column {
	return {
		godot.save_column("u8", &w.u8s, godot.pod_u8),
		godot.save_column("i8", &w.i8s, godot.pod_i8),
		godot.save_column("u16", &w.u16s, godot.pod_u16),
		godot.save_column("i16", &w.i16s, godot.pod_i16),
		godot.save_column("u32", &w.u32s, godot.pod_u32),
		godot.save_column("i32", &w.i32s, godot.pod_i32),
		godot.save_column("u64", &w.u64s, godot.pod_u64),
		godot.save_column("i64", &w.i64s, godot.pod_i64),
		godot.save_column("f32", &w.f32s, godot.pod_f32),
		godot.save_column("f64", &w.f64s, godot.pod_f64),
		godot.save_column("bool", &w.bools, godot.pod_bool),
		godot.save_column("b8", &w.b8s, godot.pod_b8),
		godot.save_column("b32", &w.b32s, godot.pod_b32),
		godot.save_column("v2", &w.v2, godot.pod_vector2),
		godot.save_column("v3", &w.v3, godot.pod_vector3),
		godot.save_column("v4", &w.v4, godot.pod_vector4),
		godot.save_column("v2i", &w.v2i, godot.pod_vector2i),
		godot.save_column("v3i", &w.v3i, godot.pod_vector3i),
		godot.save_column("v4i", &w.v4i, godot.pod_vector4i),
		godot.save_column("color", &w.colors, godot.pod_color),
		godot.save_column("quat", &w.quats, godot.pod_quaternion),
		godot.save_column("basis", &w.bases, godot.pod_basis),
		godot.save_column("x2", &w.x2, godot.pod_transform2d),
		godot.save_column("x3", &w.x3, godot.pod_transform3d),
		godot.save_column("handle", &w.handles, godot.pod_handle),
		godot.save_column("unit", &w.units, save_unit_pod),
		godot.save_column("slots", &w.slots, godot.pod_array(godot.pod_u16, 4)),
		godot.save_text("names", &w.names),
		godot.save_pool("pool", &w.pool),
		godot.save_value("settings", &w.settings, save_leaf_pod),
	}
}

// A seeded xorshift64*, the same sequence on every run.
Save_Rng :: struct { s: u64 }

save_next :: proc(r: ^Save_Rng) -> u64 {
	r.s ~= r.s >> 12
	r.s ~= r.s << 25
	r.s ~= r.s >> 27
	return r.s * 0x2545F4914F6CDD1D
}

save_random :: proc(xs: ^[]$T, n: int, r: ^Save_Rng) {
	xs^ = make([]T, n)
	for &b in mem.slice_to_bytes(xs^) { b = u8(save_next(r)) }
}

save_leaf :: proc(r: ^Save_Rng) -> Save_Leaf {
	kinds := [3]Save_Kind_Tag{.Ant, .Bee, .Cat}
	return {on = b8(save_next(r) & 1), kind = kinds[save_next(r) % 3]}
}

// A world with every column full of seeded values the checks accept.
save_world_make :: proc(seed: u64) -> (w: Save_World) {
	r := Save_Rng{seed | 1}
	n := SAVE_ROWS
	save_random(&w.u8s, n, &r); save_random(&w.i8s, n, &r); save_random(&w.u16s, n, &r)
	save_random(&w.i16s, n, &r); save_random(&w.u32s, n, &r); save_random(&w.i32s, n, &r)
	save_random(&w.u64s, n, &r); save_random(&w.i64s, n, &r); save_random(&w.f32s, n, &r)
	save_random(&w.f64s, n, &r); save_random(&w.v2, n, &r); save_random(&w.v3, n, &r)
	save_random(&w.v4, n, &r); save_random(&w.v2i, n, &r); save_random(&w.v3i, n, &r)
	save_random(&w.v4i, n, &r); save_random(&w.colors, n, &r); save_random(&w.quats, n, &r)
	save_random(&w.bases, n, &r); save_random(&w.x2, n, &r); save_random(&w.x3, n, &r)
	save_random(&w.handles, n, &r); save_random(&w.slots, n, &r)
	w.bools = make([]bool, n)
	w.b8s = make([]b8, n)
	w.b32s = make([]b32, n)
	for i in 0 ..< n {
		w.bools[i] = save_next(&r) & 1 == 1
		w.b8s[i] = b8(save_next(&r) & 1)
		w.b32s[i] = b32(save_next(&r) & 1)
	}
	w.units = make([]Save_Unit, n)
	for &u in w.units {
		u = {pos = {f32(save_next(&r) % 100), 1, 2}, hp = f32(save_next(&r) % 50), kind = save_leaf(&r).kind, alive = save_next(&r) & 1 == 1, id = save_next(&r)}
		u.leaves = {save_leaf(&r), save_leaf(&r)}
	}
	save_text_make(&w.names, n, &r)
	w.pool = save_pool_churned(n, &r)
	w.settings = save_leaf(&r)
	return
}

// `n` strings of 0 to 7 runes, some of them 2- and 3-byte UTF-8.
save_text_make :: proc(t: ^godot.Text_Column, n: int, r: ^Save_Rng) {
	runes := [4]string{"a", "é", "語", "z"}
	bytes := make([dynamic]u8)
	t.offsets = make([]u32, n + 1)
	for i in 0 ..< n {
		for _ in 0 ..< save_next(r) % 8 { append(&bytes, runes[save_next(r) % 4]) }
		t.offsets[i + 1] = u32(len(bytes))
	}
	t.bytes = bytes[:]
}

// A pool of `cap` slots after adds and removes: some slots on their second generation, a free
// list out of slot order.
save_pool_churned :: proc(cap: int, r: ^Save_Rng) -> (p: godot.Handle_Pool) {
	p = godot.handle_pool_make(cap)
	handles := make([dynamic]godot.Handle, context.temp_allocator)
	for _ in 0 ..< cap * 3 {
		if len(handles) > 0 && save_next(r) % 3 == 0 {
			k := int(save_next(r) % u64(len(handles)))
			godot.handle_pool_remove(&p, handles[k])
			unordered_remove(&handles, k)
		} else if h, _, ok := godot.handle_pool_add(&p); ok {
			append(&handles, h)
		}
	}
	return
}

save_world_free :: proc(w: ^Save_World) {
	cols := save_world_table(w)
	for c in cols {
		switch c.kind {
		case .Slice: delete((^[]u8)(c.target)^)
		case .Text:
			delete((^godot.Text_Column)(c.target).offsets)
			delete((^godot.Text_Column)(c.target).bytes)
		case .Pool: godot.handle_pool_destroy((^godot.Handle_Pool)(c.target))
		case .Value:
		}
	}
	w^ = {}
}

// The bytes of each block of a table entry, in the order save_write writes them.
save_entry_parts :: proc(c: godot.Save_Column) -> (parts: [4][]u8, n: int) {
	bytes :: proc(target: rawptr, size: int) -> []u8 {
		raw := (^runtime.Raw_Slice)(target)^
		return ([^]u8)(raw.data)[:raw.len * size]
	}
	switch c.kind {
	case .Slice: return {bytes(c.target, c.elem_size), nil, nil, nil}, 1
	case .Value: return {([^]u8)(c.target)[:c.elem_size], nil, nil, nil}, 1
	case .Text:
		t := (^godot.Text_Column)(c.target)
		return {mem.slice_to_bytes(t.offsets), t.bytes, nil, nil}, 2
	case .Pool:
		p := (^godot.Handle_Pool)(c.target)
		head := new([2]int, context.temp_allocator)
		head^ = {int(p.free_head), p.count}
		return {mem.slice_to_bytes(p.gens), mem.slice_to_bytes(p.slot_dense), mem.slice_to_bytes(p.dense_slot), mem.ptr_to_bytes(head)}, 4
	}
	return
}

// The first entry whose data differs between two tables of the same shape, or "".
save_tables_differ :: proc(a, b: []godot.Save_Column) -> string {
	for i in 0 ..< len(a) {
		pa, n := save_entry_parts(a[i])
		pb, _ := save_entry_parts(b[i])
		for k in 0 ..< n {
			if len(pa[k]) != len(pb[k]) || mem.compare(pa[k], pb[k]) != 0 { return a[i].name }
		}
	}
	return ""
}

// A deep copy, for checking that a refused load left its targets alone.
save_world_clone :: proc(w: ^Save_World) -> (c: Save_World) {
	c = w^
	src := save_world_table(w)
	dst := save_world_table(&c)
	for i in 0 ..< len(src) {
		clone :: proc(dst: rawptr, size: int) {
			raw := (^runtime.Raw_Slice)(dst)
			bytes := ([^]u8)(raw.data)[:raw.len * size]
			copy_ := make([]u8, len(bytes))
			copy(copy_, bytes)
			raw.data = raw_data(copy_)
		}
		switch src[i].kind {
		case .Slice: clone(dst[i].target, dst[i].elem_size)
		case .Value:
		case .Text:
			t := (^godot.Text_Column)(dst[i].target)
			clone(&t.offsets, 4)
			clone(&t.bytes, 1)
		case .Pool:
			p := (^godot.Handle_Pool)(dst[i].target)
			clone(&p.gens, 4)
			clone(&p.slot_dense, 4)
			clone(&p.dense_slot, 4)
		}
	}
	return
}

// The test's state: refusals it caused, and the first failure.
Save_Run :: struct {
	refusals: int,
	fail:     string,
}

// Loads `cols` from `path`, which must refuse and leave every column of `w` as it was.
save_expect_refusal :: proc(run: ^Save_Run, what: string, path: string, w: ^Save_World, cols: []godot.Save_Column, max_bytes := godot.SAVE_DEFAULT_MAX_BYTES) {
	if run.fail != "" { return }
	before := save_world_clone(w)
	defer save_world_free(&before)
	_, ok := godot.save_load(path, cols, max_bytes)
	run.refusals += 1
	a, b := save_world_table(&before), save_world_table(w)
	if ok {
		run.fail = fmt.tprintf("FAIL: %s loaded", what)
	} else if bad := save_tables_differ(a[:], b[:]); bad != "" {
		run.fail = fmt.tprintf("FAIL: %s was refused but changed column %s", what, bad)
	}
}

// Writes `cols` to `path`; a failure fails the run.
save_expect_write :: proc(run: ^Save_Run, what: string, path: string, cols: []godot.Save_Column) {
	if run.fail != "" { return }
	if !godot.save_write(path, cols) { run.fail = fmt.tprintf("FAIL: %s: save_write refused", what) }
}

// Saves and loads the test world through godot.save_write and godot.save_load: round trips into
// an empty world and a full one, missing, optional and unknown columns, version migrates and
// refusals, damaged values, a blocked safe write, pool ranges, and 2000 fuzzed files. Each refusal
// logs one error on purpose: the errors golden holds them. Returns "PASS N" with N the refusals,
// or what failed.
bag_saveload_check :: proc(self: ^Bag) -> godot.String {
	run: Save_Run
	save_round_trip(&run)
	save_schema_cases(&run)
	save_bad_data(&run)
	save_safe_write(&run)
	save_full_disk(&run)
	save_failed_steps(&run)
	save_fuzz(&run)
	save_column_cap(&run)
	save_remove(SAVE_PATH)
	if run.fail != "" { return godot.string_of(run.fail) }
	return godot.string_of(fmt.tprintf("PASS %d", run.refusals))
}

// A file of `n` minimal blocks: each one byte wide, empty, named "cNNNN", at the first aligned
// offset after the directory, with a correct crc. Only the count and the cost of checking it vary.
save_minimal_file :: proc(n: int) -> []u8 {
	put :: proc(buf: []u8, at: int, v: u64, n: int) {
		for k in 0 ..< n { buf[at + k] = u8(v >> uint(8 * k)) }
	}
	entry := 2 + 5 + 2 + 2 + 4 + 4 + 8 + 8 + 8 // name "cNNNN", layout "u8"
	dir_end := 32 + n * entry
	size := (dir_end + 15) &~ 15
	buf := make([]u8, size)
	copy(buf, "ODSV")
	put(buf, 4, 1, 4)
	put(buf, 8, u64(n), 4)
	put(buf, 16, u64(size), 8)
	put(buf, 28, u64(n * entry), 4)
	at := 32
	for i in 0 ..< n {
		put(buf, at, 5, 2)
		copy(buf[at + 2:], fmt.tprintf("c%04d", i))
		put(buf, at + 7, 2, 2)
		copy(buf[at + 9:], "u8")
		put(buf, at + 11, 1, 4)           // version
		put(buf, at + 15, 1, 4)           // element size
		put(buf, at + 19, 0, 8)           // count
		put(buf, at + 27, u64(size), 8)   // offset
		put(buf, at + 35, 0, 8)           // bytes
		at += entry
	}
	put(buf, 24, u64(hash.crc32(buf[32:])), 4)
	return buf
}

// A directory past godot.SAVE_MAX_COLUMNS is refused, and one at it, of minimal blocks, is checked
// fast: the directory checks are not quadratic in its count.
save_column_cap :: proc(run: ^Save_Run) {
	if run.fail != "" { return }
	a := save_world_make(61)
	defer save_world_free(&a)
	ta := save_world_table(&a)
	for n in ([?]int{godot.SAVE_MAX_COLUMNS + 1, godot.SAVE_MAX_COLUMNS}) {
		file := save_minimal_file(n)
		ok := save_file_write(SAVE_PATH, file)
		delete(file)
		if !ok { run.fail = "FAIL: cannot write a minimal file"; return }
		start := time.tick_now()
		save_expect_refusal(run, fmt.tprintf("%d minimal blocks", n), SAVE_PATH, &a, ta[:])
		if took := time.tick_since(start); took > 250 * time.Millisecond {
			run.fail = fmt.tprintf("FAIL: %d minimal blocks took %v to check", n, took)
		}
	}
}

save_remove :: proc(path: string) {
	p := godot.string_of(path)
	defer godot.destroy[.STRING](&p)
	godot.dir_access_remove_absolute(p)
}

// Every column of a world, saved and loaded into an empty one, and into a full one, whose old
// memory the load frees.
save_round_trip :: proc(run: ^Save_Run) {
	a := save_world_make(7)
	defer save_world_free(&a)
	ta := save_world_table(&a)
	save_expect_write(run, "round trip", SAVE_PATH, ta[:])
	if run.fail != "" { return }
	for seed in ([2]u64{0, 9}) {
		b := save_world_make(seed) if seed != 0 else Save_World{}
		defer save_world_free(&b)
		tb := save_world_table(&b)
		report, ok := godot.save_load(SAVE_PATH, tb[:])
		switch {
		case !ok: run.fail = "FAIL: round trip refused"
		case len(report.skipped) + len(report.defaulted) + len(report.migrated) != 0: run.fail = fmt.tprintf("FAIL: round trip reported %v", report)
		case: if bad := save_tables_differ(ta[:], tb[:]); bad != "" { run.fail = fmt.tprintf("FAIL: round trip changed column %s", bad) }
		}
		if run.fail != "" { return }
	}
}

// Each schema case: a column missing, required or optional; one the table does not name; a layout
// changed with and without a migration; a version newer or older than the table's.
save_schema_cases :: proc(run: ^Save_Run) {
	a := save_world_make(11)
	defer save_world_free(&a)
	full := save_world_table(&a)
	b := save_world_make(12)
	defer save_world_free(&b)
	tb := save_world_table(&b)
	// The file lacks "f32": required, then optional.
	without := make([dynamic]godot.Save_Column, context.temp_allocator)
	for c in full { if c.name != "f32" { append(&without, c) } }
	save_expect_write(run, "missing column", SAVE_PATH, without[:])
	save_expect_refusal(run, "a missing required column", SAVE_PATH, &b, tb[:])
	if run.fail != "" { return }
	opt := tb
	opt[8].optional = true
	report, ok := godot.save_load(SAVE_PATH, opt[:])
	if !ok || len(report.defaulted) != 1 || report.defaulted[0] != "f32" || len(b.f32s) != godot.handle_pool_cap(&b.pool) {
		run.fail = fmt.tprintf("FAIL: a missing optional column loaded %v, %v with %d rows", ok, report, len(b.f32s))
		return
	}
	for x in b.f32s { if x != 0 { run.fail = "FAIL: a defaulted column is not zero"; return } }
	// The table lacks "extra", which the file has.
	extra := make([]u32, 3, context.temp_allocator)
	with := make([dynamic]godot.Save_Column, context.temp_allocator)
	append(&with, ..full[:])
	append(&with, godot.save_column("extra", &extra, godot.pod_u32))
	save_expect_write(run, "extra column", SAVE_PATH, with[:])
	report, ok = godot.save_load(SAVE_PATH, tb[:])
	if !ok || len(report.skipped) != 1 || report.skipped[0] != "extra" || save_tables_differ(full[:], tb[:]) != "" {
		run.fail = fmt.tprintf("FAIL: an unknown column loaded %v, %v", ok, report)
		return
	}
	save_versions(run, &a, &b)
}

// "unit" saved as Save_Unit_V1, loaded as Save_Unit without and with a migration, and at versions
// the table refuses.
save_versions :: proc(run: ^Save_Run, a, b: ^Save_World) {
	if run.fail != "" { return }
	// The same numbers under other names: the file's Ant would load as Bee.
	full := save_world_table(a)
	save_expect_write(run, "every column again", SAVE_PATH, full[:])
	swapped := save_world_table(b)
	swapped[25].layout, _ = strings.replace_all(swapped[25].layout, "Ant=0,Bee=4", "Bee=0,Ant=4", context.temp_allocator)
	save_expect_refusal(run, "an enum with two names swapped", SAVE_PATH, b, swapped[:])
	old := make([]Save_Unit_V1, SAVE_ROWS, context.temp_allocator)
	for &u, i in old { u = {pos = {f32(i), 0, 0}, hp = f32(i) * 2} }
	v1 := save_world_table(a)
	v1[25] = godot.save_column("unit", &old, save_unit_v1_pod)
	save_expect_write(run, "unit v1", SAVE_PATH, v1[:])
	tb := save_world_table(b)
	save_expect_refusal(run, "a changed layout at the same version", SAVE_PATH, b, tb[:])
	tb[25] = godot.save_column("unit", &b.units, save_unit_pod, version = 2, migrate = save_unit_migrate)
	report, ok := godot.save_load(SAVE_PATH, tb[:])
	if run.fail != "" { return }
	if !ok || len(report.migrated) != 1 || report.migrated[0] != "unit" {
		run.fail = fmt.tprintf("FAIL: a migration loaded %v, %v", ok, report)
		return
	}
	for u, i in b.units {
		if u.pos.x != f32(i) || u.hp != f32(i) * 2 || u.kind != .Bee || !u.alive {
			run.fail = fmt.tprintf("FAIL: migrated unit %d is %v", i, u)
			return
		}
	}
	// Saved at version 2: a version-1 table refuses it; a version-3 table migrates it.
	save_expect_write(run, "unit v2", SAVE_PATH, tb[:])
	t1 := save_world_table(b)
	save_expect_refusal(run, "a version newer than the table's", SAVE_PATH, b, t1[:])
	tb[25].version = 3
	report, ok = godot.save_load(SAVE_PATH, tb[:])
	if run.fail == "" && (!ok || len(report.migrated) != 1) { run.fail = fmt.tprintf("FAIL: an older version at the same layout loaded %v, %v", ok, report) }
	// A version other than 1 with no migrate proc is a table save_write refuses.
	bad := save_world_table(b)
	bad[0].version = 2
	if run.fail == "" && godot.save_write(SAVE_PATH, bad[:]) { run.fail = "FAIL: a version 2 column with no migrate proc saved" }
	run.refusals += 1
}

// Version 1, Save_Unit_V1 rows, to Save_Unit; version 2 rows copied as they are.
save_unit_migrate :: proc(from_version: u32, old: []u8, old_layout: string, out: []u8) -> bool {
	units := mem.slice_data_cast([]Save_Unit, out)
	switch from_version {
	case 1:
		if old_layout != save_unit_v1_pod.layout { return false }
		for u, i in mem.slice_data_cast([]Save_Unit_V1, old) { units[i] = {pos = u.pos, hp = u.hp, kind = .Bee, alive = true} }
		return true
	case 2:
		if old_layout != save_unit_pod.layout { return false }
		copy(out, old)
		return true
	}
	return false
}

// Each kind of bad data save_write stores as it is and save_load refuses: a bool, a b32, an enum at
// the top and nested, nonzero padding in a slice and in a value, a broken pool, bad text, a file
// over max_bytes, and a file that is not there.
save_bad_data :: proc(run: ^Save_Run) {
	a := save_world_make(31)
	defer save_world_free(&a)
	b := save_world_make(32)
	defer save_world_free(&b)
	ta, tb := save_world_table(&a), save_world_table(&b)
	Poke :: struct { what: string, at: ^u8, bad: u8 }
	pool_count := u8(a.pool.count)
	pokes := [?]Poke {
		{"a bool of 2", (^u8)(&a.bools[3]), 2},
		{"a b32 of 7", (^u8)(&a.b32s[5]), 7},
		{"an enum value outside the set", (^u8)(&a.units[5].kind), 2},
		{"a nested enum value outside the set", (^u8)(&a.units[1].leaves[1].kind), 9},
		{"nonzero padding in a slice", &([^]u8)(&a.units[2])[18], 1},
		{"nonzero padding in a value", &([^]u8)(&a.settings)[1], 1},
		{"a pool generation of 0", (^u8)(&a.pool.gens[0]), 0},
		{"a pool count over its live rows", (^u8)(&a.pool.count), pool_count + 1},
		{"invalid UTF-8 text", &a.names.bytes[0], 0xFF},
		{"text offsets past the bytes", (^u8)(&a.names.offsets[len(a.names.offsets) - 1]), 0xFF},
	}
	for k in pokes {
		was := k.at^
		k.at^ = k.bad
		save_expect_write(run, k.what, SAVE_PATH, ta[:])
		k.at^ = was
		save_expect_refusal(run, k.what, SAVE_PATH, &b, tb[:])
	}
	save_expect_write(run, "max_bytes", SAVE_PATH, ta[:])
	save_expect_refusal(run, "a file over max_bytes", SAVE_PATH, &b, tb[:], max_bytes = 64)
	save_expect_refusal(run, "a missing file", "user://saveload_none.save", &b, tb[:])
}

// A save that cannot write its temporary file fails and leaves the old file whole.
save_safe_write :: proc(run: ^Save_Run) {
	if run.fail != "" { return }
	a := save_world_make(41)
	defer save_world_free(&a)
	ta := save_world_table(&a)
	save_expect_write(run, "safe write", SAVE_PATH, ta[:])
	tmp := godot.string_of(SAVE_PATH + ".tmp")
	defer godot.destroy[.STRING](&tmp)
	if DirAccess.make_dir_absolute(tmp) != .OK { run.fail = "FAIL: cannot make the blocking directory"; return }
	defer DirAccess.remove_absolute(tmp)
	c := save_world_make(42)
	defer save_world_free(&c)
	tc := save_world_table(&c)
	if godot.save_write(SAVE_PATH, tc[:]) { run.fail = "FAIL: a save over a blocked temporary file succeeded"; return }
	run.refusals += 1
	if !DirAccess.dir_exists_absolute(tmp) { run.fail = "FAIL: a failed save removed a directory it did not make"; return }
	b: Save_World
	defer save_world_free(&b)
	tb := save_world_table(&b)
	if _, ok := godot.save_load(SAVE_PATH, tb[:]); !ok || save_tables_differ(ta[:], tb[:]) != "" {
		run.fail = "FAIL: a failed save damaged the old file"
	}
}

SIGXFSZ :: 25

// A disk that fills up part way, stood in for by a file size limit: a save under a page, whose
// bytes a buffered write would only lose at the flush, and one over a page both fail, each with
// one engine error, and leave the old file whole and no temporary file. The limit holds for the
// whole process, so the engine's log file loses the lines of these two errors; its output is a pipe.
save_full_disk :: proc(run: ^Save_Run) {
	if run.fail != "" { return }
	old: linux.RLimit
	if linux.getrlimit(.FSIZE, &old) != .NONE { run.fail = "FAIL: cannot read the file size limit"; return }
	for size in ([?]int{1000, 10000}) {
		good, bad, back: []u8
		defer { delete(good); delete(bad); delete(back) }
		good, bad = make([]u8, size), make([]u8, size)
		slice.fill(good, 1)
		slice.fill(bad, 2)
		save_expect_write(run, "full disk", SAVE_PATH, {godot.save_column("bytes", &good, godot.pod_u8)})
		if run.fail != "" { return }
		limit := linux.RLimit{cur = 512, max = old.max}
		handler := libc.signal(SIGXFSZ, transmute(proc "c" (sig: libc.int))libc.SIG_IGN)
		limited := linux.setrlimit(.FSIZE, &limit)
		saved := godot.save_write(SAVE_PATH, {godot.save_column("bytes", &bad, godot.pod_u8)})
		restored := linux.setrlimit(.FSIZE, &old)
		libc.signal(SIGXFSZ, handler)
		if limited != .NONE || restored != .NONE { run.fail = "FAIL: cannot set the file size limit"; return }
		if saved { run.fail = fmt.tprintf("FAIL: a save of %d bytes on a full disk succeeded", size); return }
		run.refusals += 1
		if _, ok := godot.save_load(SAVE_PATH, {godot.save_column("bytes", &back, godot.pod_u8)}); !ok || !slice.equal(good, back) {
			run.fail = fmt.tprintf("FAIL: a save of %d bytes on a full disk damaged the old file", size)
			return
		}
		if save_file_there(SAVE_PATH + ".tmp") { run.fail = "FAIL: a failed save left its temporary file"; return }
	}
}

// The steps after the write fail too: the sync, with a temporary file that is a link to a device
// that cannot be synced, and the rename, onto a directory. Each save fails with one engine error
// and leaves no temporary file.
save_failed_steps :: proc(run: ^Save_Run) {
	if run.fail != "" { return }
	STEPS :: "user://saveload_steps.save"
	path := godot.string_of(STEPS)
	defer godot.destroy[.STRING](&path)
	global := ProjectSettings.globalize_path(ProjectSettings.singleton(), path)
	defer godot.destroy[.STRING](&global)
	at := godot.utf8(global, context.temp_allocator)
	tmp := fmt.tprintf("%s.tmp", at)
	bytes := make([]u8, 100)
	defer delete(bytes)
	table := [?]godot.Save_Column{godot.save_column("bytes", &bytes, godot.pod_u8)}
	os.remove(at)
	os.remove(tmp)
	if err := os.symlink("/dev/null", tmp); err != nil { run.fail = "FAIL: cannot link the temporary file"; return }
	if godot.save_write(STEPS, table[:]) { run.fail = "FAIL: a save that cannot be synced succeeded"; return }
	run.refusals += 1
	if os.exists(at) || os.exists(tmp) { run.fail = "FAIL: a save that cannot be synced left a file"; return }
	if err := os.make_directory(at); err != nil { run.fail = "FAIL: cannot make the directory at the save's path"; return }
	defer os.remove(at)
	if godot.save_write(STEPS, table[:]) { run.fail = "FAIL: a save onto a directory succeeded"; return }
	run.refusals += 1
	if os.exists(tmp) { run.fail = "FAIL: a save onto a directory left its temporary file" }
}

// Whether a file is at `path`.
save_file_there :: proc(path: string) -> bool {
	gpath := godot.string_of(path)
	defer godot.destroy[.STRING](&gpath)
	return FileAccess.file_exists(gpath)
}

// The bytes of the file at `path`, in the context allocator; nil when it cannot be read.
save_file_read :: proc(path: string) -> []u8 {
	gpath := godot.string_of(path)
	defer godot.destroy[.STRING](&gpath)
	f := FileAccess.open(gpath, .READ)
	if f == nil { return nil }
	defer godot.release(f)
	pba := FileAccess.get_buffer(f, FileAccess.get_length(f))
	defer godot.destroy[.PACKED_BYTE_ARRAY](&pba)
	FileAccess.close(f)
	out := make([]u8, len(godot.packed_read_byte(&pba)))
	copy(out, godot.packed_read_byte(&pba))
	return out
}

// Stores `bytes` at `path` as they are; false when it cannot.
save_file_write :: proc(path: string, bytes: []u8) -> bool {
	gpath := godot.string_of(path)
	defer godot.destroy[.STRING](&gpath)
	pba := godot.packed_byte_array_new()
	defer godot.destroy[.PACKED_BYTE_ARRAY](&pba)
	godot.packed_byte_array_resize(&pba, i64(len(bytes)))
	copy(godot.packed_write_byte(&pba), bytes)
	f := FileAccess.open(gpath, .WRITE)
	if f == nil { return false }
	defer godot.release(f)
	ok := FileAccess.store_buffer(f, pba)
	FileAccess.close(f)
	return ok
}

// The byte ranges of the pool's blocks, found by walking the directory.
save_pool_ranges :: proc(file: []u8) -> (ranges: [4][2]int, n: int) {
	le :: proc(b: []u8, at, size: int) -> (v: int) {
		for i in 0 ..< size { v |= int(b[at + i]) << uint(8 * i) }
		return
	}
	at := 32
	for _ in 0 ..< le(file, 8, 4) {
		name_len := le(file, at, 2)
		name := string(file[at + 2:][:name_len])
		at += 2 + name_len
		at += 2 + le(file, at, 2) + 8
		offset, bytes := le(file, at + 8, 8), le(file, at + 16, 8)
		at += 24
		if len(name) > 5 && name[:5] == "pool." && n < len(ranges) {
			ranges[n] = {offset, bytes}
			n += 1
		}
	}
	return
}

// Seeded damage to a good file: truncations, bit flips with the crc left alone, bit flips with the
// crc recomputed, and recomputed flips inside the pool's blocks. Each damaged file either loads
// nothing and leaves its targets alone, or loads and then equals the source (the flip hit bytes
// the format ignores) or saves back to the damaged file byte for byte.
save_fuzz :: proc(run: ^Save_Run) {
	if run.fail != "" { return }
	a := save_world_make(51)
	defer save_world_free(&a)
	ta := save_world_table(&a)
	save_expect_write(run, "fuzz source", SAVE_PATH, ta[:])
	good := save_file_read(SAVE_PATH)
	defer delete(good)
	if len(good) == 0 { run.fail = "FAIL: cannot read the fuzz source"; return }
	pool, pools := save_pool_ranges(good)
	if pools != 4 { run.fail = fmt.tprintf("FAIL: the fuzz source has %d pool blocks", pools); return }
	bad := make([]u8, len(good))
	defer delete(bad)
	resaved_path :: "user://saveload_fuzz.save"
	defer save_remove(resaved_path)
	b := save_world_make(52)
	defer save_world_free(&b)
	r := Save_Rng{0x5EED_5A7E}
	for i in 0 ..< SAVE_FUZZ_CASES {
		copy(bad, good)
		damaged := bad
		switch i % 4 {
		case 0: damaged = bad[:int(save_next(&r) % u64(len(bad)))]
		case 1, 2:
			bit := int(save_next(&r) % u64(len(bad) * 8))
			bad[bit / 8] ~= 1 << uint(bit % 8)
		case 3:
			block := pool[save_next(&r) % 4]
			bit := int(save_next(&r) % u64(block[1] * 8))
			bad[block[0] + bit / 8] ~= 1 << uint(bit % 8)
		}
		if i % 4 >= 2 {
			crc := hash.crc32(bad[32:])
			for k in 0 ..< 4 { bad[24 + k] = u8(crc >> uint(8 * k)) }
		}
		if !save_file_write(SAVE_PATH, damaged) { run.fail = "FAIL: cannot write a fuzz case"; return }
		before := save_world_clone(&b)
		tb, tbefore := save_world_table(&b), save_world_table(&before)
		_, ok := godot.save_load(SAVE_PATH, tb[:])
		switch {
		case !ok:
			run.refusals += 1
			if bad_col := save_tables_differ(tbefore[:], tb[:]); bad_col != "" { run.fail = fmt.tprintf("FAIL: fuzz case %d was refused but changed column %s", i, bad_col) }
		case save_tables_differ(ta[:], tb[:]) == "":
		case:
			save_expect_write(run, "fuzz resave", resaved_path, tb[:])
			back := save_file_read(resaved_path)
			if len(back) != len(damaged) || mem.compare(back, damaged) != 0 { run.fail = fmt.tprintf("FAIL: fuzz case %d loaded something that saves back differently", i) }
			delete(back)
		}
		save_world_free(&before)
		if run.fail != "" { return }
	}
}
