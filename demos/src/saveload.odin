package demos

import "../../godot"

// Bulk save and load: entities as columns of a churned handle pool's dense rows, plus a text column
// of names, saved through godot.save_write and loaded back through godot.save_load, each column one
// block copy. `project/saveload/saveload_check.gd` saves the same data from GDScript twice, as an
// Array of Dictionaries and as a Dictionary of Packed arrays, and compares all three.
Saveload :: struct {
	pool:  godot.Handle_Pool `godot:"-"`,
	pos:   []godot.Vector3 `godot:"-"`,
	vel:   []godot.Vector3 `godot:"-"`,
	stats: []Saveload_Stats `godot:"-"`,
	names: godot.Text_Column `godot:"-"`,
}

Saveload_Kind :: enum u8 {
	Walker,
	Flyer,
	Swimmer,
	Burrower,
}

// pod
Saveload_Stats :: struct {
	hp:   f32,
	kind: Saveload_Kind,
	_:    [3]u8,
}

// The pool's slots, and the names in the text column.
SAVELOAD_CAP :: 131072
SAVELOAD_NAMES :: 64

register_saveload :: proc() {
	c := godot.class(Saveload, "SaveloadOdin", "RefCounted", saveload_notification)
	godot.method(c, "setup", saveload_setup, {"count", "seed"})
	godot.method(c, "clear", saveload_free)
	godot.method(c, "save", saveload_save, {"path"})
	godot.method(c, "load", saveload_load, {"path"})
	godot.method(c, "positions", saveload_positions)
	godot.method(c, "velocities", saveload_velocities)
	godot.method(c, "hps", saveload_hps)
	godot.method(c, "kinds", saveload_kinds)
	godot.method(c, "names", saveload_names)
	godot.method(c, "pool", saveload_pool)
}

saveload_notification :: proc(self: ^Saveload, what: i64) {
	if what == godot.Object_NOTIFICATION_PREDELETE { saveload_free(self) }
}

saveload_free :: proc(self: ^Saveload) {
	godot.handle_pool_destroy(&self.pool)
	delete(self.pos); delete(self.vel); delete(self.stats)
	delete(self.names.offsets); delete(self.names.bytes)
	self^ = {}
}

saveload_table :: proc(self: ^Saveload) -> [5]godot.Save_Column {
	return {
		godot.save_column("pos", &self.pos, godot.pod_vector3),
		godot.save_column("vel", &self.vel, godot.pod_vector3),
		godot.save_column("stats", &self.stats, saveload_stats_pod),
		godot.save_text("names", &self.names),
		godot.save_pool("pool", &self.pool),
	}
}

// `count` live entities in a pool of SAVELOAD_CAP slots: every slot filled, a third of them freed
// at random, and enough added back to reach `count`, so slots hold later generations and the free
// list runs out of order. Each row's values come from `seed`.
saveload_setup :: proc(self: ^Saveload, count: i64, seed: i64) {
	saveload_free(self)
	rng := u32(seed) | 1
	self.pool = godot.handle_pool_make(SAVELOAD_CAP)
	handles := make([]godot.Handle, SAVELOAD_CAP, context.temp_allocator)
	for &h in handles { h, _, _ = godot.handle_pool_add(&self.pool) }
	for _ in 0 ..< SAVELOAD_CAP / 3 {
		k := int(next_random(&rng) % SAVELOAD_CAP)
		godot.handle_pool_remove(&self.pool, handles[k])
	}
	for self.pool.count < int(count) { godot.handle_pool_add(&self.pool) }
	for self.pool.count > int(count) { godot.handle_pool_remove(&self.pool, godot.handle_pool_handle(&self.pool, self.pool.count - 1)) }
	n := self.pool.count
	self.pos = make([]godot.Vector3, n)
	self.vel = make([]godot.Vector3, n)
	self.stats = make([]Saveload_Stats, n)
	unit :: proc(rng: ^u32) -> f32 { return f32(next_random(rng) >> 8) / f32(1 << 24) }
	for i in 0 ..< n {
		self.pos[i] = {unit(&rng) * 1000, unit(&rng) * 100, unit(&rng) * 1000}
		self.vel[i] = {unit(&rng) * 2 - 1, unit(&rng) * 2 - 1, unit(&rng) * 2 - 1}
		self.stats[i] = {hp = unit(&rng) * 100, kind = Saveload_Kind(next_random(&rng) % len(Saveload_Kind))}
	}
	offsets := make([dynamic]u32, 0, SAVELOAD_NAMES + 1)
	bytes := make([dynamic]u8)
	append(&offsets, 0)
	syllables := [?]string{"ka", "ro", "mi", "tsu", "ve", "lo", "an", "ür", "ße", "ño"}
	for _ in 0 ..< SAVELOAD_NAMES {
		for _ in 0 ..< 2 + next_random(&rng) % 3 { append(&bytes, syllables[next_random(&rng) % len(syllables)]) }
		append(&offsets, u32(len(bytes)))
	}
	self.names = {offsets[:], bytes[:]}
}

saveload_save :: proc(self: ^Saveload, path: godot.String) -> bool {
	cols := saveload_table(self)
	return godot.save_write(godot.utf8_string(path, context.temp_allocator), cols[:])
}

// Replaces every column with the file's, or leaves them all as they were when it refuses the file.
saveload_load :: proc(self: ^Saveload, path: godot.String) -> bool {
	cols := saveload_table(self)
	_, ok := godot.save_load(godot.utf8_string(path, context.temp_allocator), cols[:])
	return ok
}

saveload_positions :: proc(self: ^Saveload) -> godot.PackedVector3Array { return godot.packed_of_vector3(self.pos) }
saveload_velocities :: proc(self: ^Saveload) -> godot.PackedVector3Array { return godot.packed_of_vector3(self.vel) }

saveload_hps :: proc(self: ^Saveload) -> godot.PackedFloat32Array {
	out := make([]f32, len(self.stats), context.temp_allocator)
	for s, i in self.stats { out[i] = s.hp }
	return godot.packed_of_float32(out)
}

saveload_kinds :: proc(self: ^Saveload) -> godot.PackedByteArray {
	out := make([]u8, len(self.stats), context.temp_allocator)
	for s, i in self.stats { out[i] = u8(s.kind) }
	return godot.packed_of_byte(out)
}

saveload_names :: proc(self: ^Saveload) -> godot.PackedStringArray {
	t := &self.names
	out := make([]godot.String, max(len(t.offsets) - 1, 0), context.temp_allocator)
	for &s, i in out { s = godot.string_of(string(t.bytes[t.offsets[i]:t.offsets[i + 1]])) }
	defer for &s in out { godot.destroy[.STRING](&s) }
	return godot.packed_of_string(out)
}

// The pool's state, each u32 as the i32 of its bits: its free head and count, then its gens,
// slot_dense and dense_slot.
saveload_pool :: proc(self: ^Saveload) -> godot.PackedInt32Array {
	p := &self.pool
	cap := len(p.gens)
	out := make([]i32, 2 + 3 * cap, context.temp_allocator)
	out[0], out[1] = i32(p.free_head), i32(p.count)
	for i in 0 ..< cap {
		out[2 + i] = i32(p.gens[i])
		out[2 + cap + i] = i32(p.slot_dense[i])
		out[2 + 2 * cap + i] = i32(p.dense_slot[i])
	}
	return godot.packed_of_int32(out)
}
