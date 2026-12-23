// The bindings held against the running engine's own API, for example/project/api_test.gd. The
// tables are in gen_api_check.odin, which tools/api_check_gen.py writes from the API dump.
package example

import "core:fmt"
import "core:mem"

import "../../godot"
import gde "../../gdextension"

Api_Check :: struct {}

Class_Constant :: struct {
	class: string,
	name:  string,
	value: i64,
}

// What `api_builtin_constants` found: the rows equal to the engine's by their bytes, the rows the
// engine does not have, and one line of text for each row that differs.
Constants_Found :: struct {
	same:    i64,
	missing: godot.PackedStringArray,
	wrong:   godot.PackedStringArray,
}

// Argument `index` of an engine method has a default value: row `value` of `api_default_values`, or -1
// when the bindings leave the argument required.
Default_Argument :: struct {
	class:  string,
	method: string,
	index:  i64,
	value:  i64,
}

register_api_check :: proc() {
	c := godot.class(Api_Check, "ApiCheck", "RefCounted")
	godot.method(c, "version", proc(self: ^Api_Check) -> godot.Vector2i {
		return {i32(API_VERSION[0]), i32(API_VERSION[1])}
	})
	// "Class.NAME" to value, for every class constant.
	godot.method(c, "class_constants", proc(self: ^Api_Check) -> (all: godot.Dictionary) {
		all = godot.dictionary_new()
		for row in api_class_constants {
			godot.dict_set(&all, fmt.tprintf("%s.%s", row.class, row.name), row.value)
		}
		return
	})
	// {same, missing, wrong}, as Constants_Found holds them.
	godot.method(c, "builtin_constants", proc(self: ^Api_Check) -> (all: godot.Dictionary) {
		found := Constants_Found{missing = godot.packed_string_array_new(), wrong = godot.packed_string_array_new()}
		defer godot.packed_string_array_destroy(&found.missing)
		defer godot.packed_string_array_destroy(&found.wrong)
		api_builtin_constants(&found)
		all = godot.dictionary_new()
		godot.dict_set(&all, "same", found.same)
		godot.dict_set(&all, "missing", found.missing)
		godot.dict_set(&all, "wrong", found.wrong)
		return
	})
	// value, text, value, text: each distinct default value of the bindings and the API dump's text.
	godot.method(c, "default_values", proc(self: ^Api_Check) -> (all: godot.Array) {
		all = godot.array_new()
		api_default_values(&all)
		return
	})
	// "Class.method/index" to the row of default_values(), for every default argument.
	godot.method(c, "defaults", proc(self: ^Api_Check) -> (all: godot.Dictionary) {
		all = godot.dictionary_new()
		for row in api_defaults {
			godot.dict_set(&all, fmt.tprintf("%s.%s/%d", row.class, row.method, row.index), row.value)
		}
		return
	})
	// What `api_default_calls` gives, by name: [with the argument left out, with it passed].
	godot.method(c, "default_calls", proc(self: ^Api_Check) -> (all: godot.Dictionary) {
		all = godot.dictionary_new()
		api_default_calls(&all)
		return
	})
}

// Counts `value`, the bindings' constant `name` of builtin T, into `found`. Compared byte for byte,
// so an infinity or a rounded colour must be the engine's own bits.
api_builtin_constant :: proc(found: ^Constants_Found, name: string, value: $T) {
	value := value
	key := godot.name_of(name)
	defer godot.string_name_destroy(&key)
	engine: godot.Variant
	gde.variant_get_constant_value(godot.variant_type(T), &key, &engine)
	defer gde.variant_destroy(&engine)
	if godot.variant_tag(&engine) != godot.variant_type(T) {
		packed_note(&found.missing, fmt.tprintf("%v.%s", typeid_of(T), name))
		return
	}
	theirs := godot.from_variant(T, &engine)
	if mem.compare_ptrs(&theirs, &value, size_of(T)) != 0 {
		packed_note(&found.wrong, fmt.tprintf("%v.%s is %v, the engine's %v", typeid_of(T), name, value, theirs))
		return
	}
	found.same += 1
}

@(private = "file")
packed_note :: proc(list: ^godot.PackedStringArray, text: string) {
	line := godot.string_of(text)
	defer godot.string_destroy(&line)
	godot.packed_string_array_append(list, line)
}

// Appends `value`, a default of the bindings of parameter type T, then the API dump's `text` of it.
api_default_value :: proc(all: ^godot.Array, $T: typeid, value: T, text: string) {
	api_append(all, value)
	api_append(all, text)
}

@(private = "file")
api_append :: proc(all: ^godot.Array, value: $T) {
	held := godot.variant(value)
	defer gde.variant_destroy(&held)
	godot.array_append(all, held)
}
