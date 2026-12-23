// Arrays and Dictionaries never assigned: each reads as empty, takes a write, and leaves for a
// script or an engine method as an empty container of its type.
package example

import "../../godot"

Blank :: struct {
	rows:   godot.Array,
	marks:  godot.Array `array:"int"`,
	names:  godot.Dictionary,
	held:   godot.Array `godot:"-"`,
	lookup: godot.Dictionary `godot:"-"`,
	// `emptied` signals this instance heard from itself.
	heard:  i64 `godot:"readonly"`,
}

// Emitted by `drop`: a signal without values.
emptied: godot.TypedSignal(proc())

// Values whose GDScript default is not all zeros, `Started` with a template that sets two of them.
Unstarted :: struct {
	turn:  godot.Transform3D,
	flat:  godot.Transform2D,
	basis: godot.Basis,
	spin:  godot.Quaternion,
	view:  godot.Projection,
	tint:  godot.Color,
	label: godot.String,
	at:    godot.Vector3,
}
Started :: distinct Unstarted

register_blank :: proc() {
	godot.fields(godot.class(Unstarted, "Unstarted", "RefCounted"))
	godot.fields(godot.class(Started, "Started", "RefCounted"), &Started{tint = {1, 0, 0, 0}, at = {1, 2, 3}, spin = {1, 0, 0, 0}})
	b := godot.class(Blank, "Blank", "RefCounted", nil, godot.Options(Blank){destroy = proc(self: ^Blank) {
		godot.array_destroy(&self.held)
		godot.dictionary_destroy(&self.lookup)
	}})
	godot.fields(b)
	emptied = godot.signal(b, "emptied", proc())
	godot.method(b, "listen", proc(self: ^Blank) -> i64 {
		return i64(godot.connect(self, emptied, self, proc(self: ^Blank) { self.heard += 1 }))
	})
	godot.method(b, "list", proc(self: ^Blank) -> godot.Array { return {} })
	godot.method(b, "table", proc(self: ^Blank) -> godot.Dictionary { return {} })
	godot.method(b, "ints", proc(self: ^Blank) -> godot.TypedArray(i64) { return {} })
	godot.method(b, "ages", proc(self: ^Blank) -> godot.TypedDictionary(godot.String, i64) { return {} })
	godot.method(b, "boxed", proc(self: ^Blank) -> godot.Variant {
		a: godot.Array
		return godot.variant(a)
	})
	godot.method(b, "drop", proc(self: ^Blank) {
		godot.array_destroy(&self.rows)
		godot.array_destroy(&self.marks)
		godot.dictionary_destroy(&self.names)
		godot.emit(self, emptied)
	})
	godot.method(b, "reads", blank_reads)
	godot.method(b, "writes", blank_writes)
	godot.method(b, "gives", blank_gives)
}

// How many reads of an unset container found something other than an empty one.
blank_reads :: proc(self: ^Blank) -> (wrong: i64) {
	a: godot.Array
	d: godot.Dictionary
	if godot.array_size(&a) != 0 || !godot.array_is_empty(&a) || godot.array_is_read_only(&a) { wrong += 1 }
	if len(godot.array_read(&a)) != 0 || len(godot.array_write(&a)) != 0 { wrong += 1 }
	if godot.array_has(&a, {}) || godot.array_hash(&a) == 0 { wrong += 1 }
	if godot.dictionary_size(&d) != 0 || !godot.dictionary_is_empty(&d) || godot.dictionary_has(&d, {}) { wrong += 1 }
	if _, found := godot.dict_get(&d, i64(1)); found { wrong += 1 }
	keys, values := godot.dict_items(&d)
	if godot.array_size(&keys) != 0 || godot.array_size(&values) != 0 { wrong += 1 }
	godot.array_destroy(&keys)
	godot.array_destroy(&values)
	// Reading makes nothing: both are still unset, and there is nothing to destroy.
	if a._opaque != {} || d._opaque != {} { wrong += 1 }
	return
}

// How many writes to an unset container were lost, or reached another one.
blank_writes :: proc(self: ^Blank) -> (wrong: i64) {
	godot.array_push_back(&self.held, godot.variant(i64(1)))
	if godot.array_size(&self.held) != 1 { wrong += 1 }
	if !godot.dict_set(&self.lookup, i64(1), i64(2)) || godot.dictionary_size(&self.lookup) != 1 { wrong += 1 }
	more: godot.Array
	godot.array_append_array(&more, self.held)
	godot.array_append_array(&more, {})
	if godot.array_size(&more) != 1 { wrong += 1 }
	godot.array_destroy(&more)
	copied := godot.array_new(godot.Array{})
	godot.array_push_back(&copied, godot.variant(i64(1)))
	if godot.array_size(&copied) != 1 { wrong += 1 }
	godot.array_destroy(&copied)
	merged: godot.Dictionary
	godot.dictionary_merge(&merged, self.lookup, false)
	godot.dictionary_merge(&merged, {}, false)
	if godot.dictionary_size(&merged) != 1 { wrong += 1 }
	godot.dictionary_destroy(&merged)
	return wrong + blank_reads(self)
}

// Hands an engine method that keeps its Array an unset one, and answers how many it then holds.
blank_gives :: proc(self: ^Blank) -> i64 {
	keys := godot.construct(godot.Shortcut)
	defer godot.release(keys)
	godot.shortcut_set_events(keys, {})
	events := godot.shortcut_get_events(keys)
	defer godot.array_destroy(&events)
	return godot.array_size(&events)
}
