#+private
package godot

import "base:runtime"
import "core:slice"
import gde "../gdextension"

// `var_to_str` in house: VariantWriter::write_to_string of core/variant/variant_parser.cpp, with no
// pretty printing and no compatibility words, which Godot 4.7-stable and 4.8 write alike for every
// value but an Object. A real goes through rtos_fix: 0 for either zero, else String::num_scientific
// of the float when the value is one (each component of a math type, and a float that a 32-bit
// float holds exactly), of the double otherwise. A float gets ".0" when its text has no point, no
// exponent and is not "inf", "-inf" or "nan". A Dictionary's keys are sorted under
// StringLikeVariantOrder: a String and a StringName by their characters, any other pair by type and
// then by value.
//
// Left to the engine, for the whole value: an Object that is alive, whose text is a resource path
// or its stored properties; a container typed with a script; a Dictionary key that is not nil, a
// bool, an int, a float other than NaN, a String or a StringName, or two keys the order calls
// equal, whose order the engine's sort decides; Arrays, Dictionaries and Objects nested past
// MAX_RECURSION, where the engine logs its error; and any container whose layout is unproven.

// VariantWriter's MAX_RECURSION (core/typedefs.h).
VAR_TEXT_MOST_DEPTH :: 100

// How many Dictionary entries `var_text_dictionary` sorts on the stack before it moves to the heap.
VAR_TEXT_STACK_KEYS :: 32

// `var_to_str(variable)`, which the caller destroys.
variant_utility_var_to_str :: proc "contextless" (variable: Variant) -> String {
	v := variable
	mark := enter()
	context = call_context(mark)
	t: Text = ---
	t.at, t.cap, t.heap = 0, TEXT_STACK, nil
	if var_text(&t, &v, 0) { return text_string(&t) }
	if t.heap != nil { runtime.heap_free(t.heap) }
	return engine_var_to_str(&v)
}

// var_to_str through the engine.
@(cold)
engine_var_to_str :: proc "contextless" (v: ^Variant) -> (out: String) {
	@(static) fn_word: gde.PtrUtilityFunction
	fn := utility_function_once(&fn_word, "var_to_str", 866625479)
	args := [1]gde.ConstTypePtr{v}
	fn(&out, &args[0], 1)
	return
}

// rtos_fix of `x`; `single` when the value is a 32-bit float.
var_text_real :: proc "contextless" (t: ^Text, x: f64, single: bool) {
	if x == 0 {
		text_ascii(t, "0")
		return
	}
	if x < -max(f64) {
		text_ascii(t, "inf_neg")
		return
	}
	buf: [32]byte = ---
	text_bytes(t, buf[:scientific_text(&buf, x, single || f64(f32(x)) == x)])
}

// rtos_fix of each of `xs`, with ", " between.
var_text_reals :: proc "contextless" (t: ^Text, xs: []f32) {
	for x, k in xs {
		if k > 0 { text_ascii(t, ", ") }
		var_text_real(t, f64(x), true)
	}
}

// itos of each of `xs`, with ", " between.
var_text_ints :: proc "contextless" (t: ^Text, xs: []i32) {
	for x, k in xs {
		if k > 0 { text_ascii(t, ", ") }
		text_int(t, i64(x))
	}
}

// `chars` quoted, after c_escape_multiline: only a backslash and a quote get a backslash.
var_text_multiline :: proc "contextless" (t: ^Text, chars: []rune) {
	text_ascii(t, "\"")
	from := 0
	for c, k in chars {
		if c != '\\' && c != '"' { continue }
		text_runes(t, chars[from:k])
		text_ascii(t, "\\")
		from = k
	}
	text_runes(t, chars[from:])
	text_ascii(t, "\"")
}

// The text of `v`, `depth` containers down, appended to `t`: VariantWriter::write. False when the
// engine must write the whole value.
var_text :: proc(t: ^Text, v: ^Variant, depth: int) -> bool {
	type := variant_tag(v)
	#partial switch type {
	case .NIL: text_ascii(t, "null")
	case .BOOL: text_ascii(t, "true" if variant_value(u8, v) != 0 else "false")
	case .INT: text_int(t, variant_value(i64, v))
	case .FLOAT:
		x := variant_value(f64, v)
		from := t.at
		var_text_real(t, x, false)
		chars := (t.heap if t.heap != nil else ([^]rune)(&t.stack))[from:t.at]
		if !slice.contains(chars, '.') && !slice.contains(chars, 'e') && chars[len(chars) - 1] != 'n' && chars[len(chars) - 1] != 'f' {
			text_ascii(t, ".0")
		}
	case .STRING: var_text_multiline(t, string_read((^String)(&v._opaque[VARIANT_DATA_WORD])))
	case .STRING_NAME: text_quoted(t, "&", string_read(name_text((^StringName)(&v._opaque[VARIANT_DATA_WORD]))))
	case .NODE_PATH:
		s := string_new_from_node_path((^NodePath)(internal[.NODE_PATH](v))^)
		text_ascii(t, "NodePath(")
		text_quoted(t, "", string_read(&s))
		text_ascii(t, ")")
		destroy[.STRING](&s)
	case .RID:
		id := v._opaque[VARIANT_DATA_WORD]
		text_ascii(t, "RID(")
		if id != 0 { text_int(t, i64(id)) }
		text_ascii(t, ")")
	case .SIGNAL: text_ascii(t, "Signal()")
	case .CALLABLE: text_ascii(t, "Callable()")
	case .OBJECT:
		// A Variant whose object was freed or never set writes null; a live one is the engine's.
		if variant_utility_is_instance_valid(v^) { return false }
		text_ascii(t, "null")
	case .ARRAY:
		if depth > VAR_TEXT_MOST_DEPTH || !array_layout_known { return false }
		return var_text_array(t, (^Array)(&v._opaque[VARIANT_DATA_WORD]), depth)
	case .DICTIONARY:
		if depth > VAR_TEXT_MOST_DEPTH || !dict_layout_known { return false }
		return var_text_dictionary(t, (^Dictionary)(&v._opaque[VARIANT_DATA_WORD]), depth)
	case:
		text_ascii(t, TYPE_NAMES[type])
		text_ascii(t, "(")
		if !var_text_math(t, v, type) && !var_text_packed(t, v, type) { return false }
		text_ascii(t, ")")
	}
	return true
}

// The components of a math type, in the order each keeps them: a Transform2D's and a Projection's
// columns, a Basis's rows, a Transform3D's basis rows and then its origin. False for any other type.
var_text_math :: proc "contextless" (t: ^Text, v: ^Variant, type: gde.VariantType) -> bool {
	#partial switch type {
	case .VECTOR2: var_text_reals(t, variant_reals(2, v, false))
	case .VECTOR3: var_text_reals(t, variant_reals(3, v, false))
	case .VECTOR4, .RECT2, .PLANE, .QUATERNION, .COLOR: var_text_reals(t, variant_reals(4, v, false))
	case .VECTOR2I: var_text_ints(t, (^[2]i32)(&v._opaque[VARIANT_DATA_WORD])[:])
	case .VECTOR3I: var_text_ints(t, (^[3]i32)(&v._opaque[VARIANT_DATA_WORD])[:])
	case .VECTOR4I, .RECT2I: var_text_ints(t, (^[4]i32)(&v._opaque[VARIANT_DATA_WORD])[:])
	case .TRANSFORM2D, .AABB: var_text_reals(t, variant_reals(6, v, true))
	case .BASIS: var_text_reals(t, variant_reals(9, v, true))
	case .TRANSFORM3D: var_text_reals(t, variant_reals(12, v, true))
	case .PROJECTION: var_text_reals(t, variant_reals(16, v, true))
	case: return false
	}
	return true
}

// A packed array's elements: bytes and ints by itos, floats and vector
// components by rtos_fix, Strings quoted after c_escape. False for any other type.
var_text_packed :: proc "contextless" (t: ^Text, v: ^Variant, type: gde.VariantType) -> bool {
	p := internal[type](v)
	#partial switch type {
	case .PACKED_BYTE_ARRAY:
		for x, k in packed_read_byte((^PackedByteArray)(p)) {
			if k > 0 { text_ascii(t, ", ") }
			text_int(t, i64(x))
		}
	case .PACKED_INT32_ARRAY: var_text_ints(t, packed_read_int32((^PackedInt32Array)(p)))
	case .PACKED_INT64_ARRAY: for x, k in packed_read_int64((^PackedInt64Array)(p)) { if k > 0 { text_ascii(t, ", ") }; text_int(t, x) }
	case .PACKED_FLOAT32_ARRAY: var_text_reals(t, packed_read_float32((^PackedFloat32Array)(p)))
	case .PACKED_FLOAT64_ARRAY: for x, k in packed_read_float64((^PackedFloat64Array)(p)) { if k > 0 { text_ascii(t, ", ") }; var_text_real(t, x, false) }
	case .PACKED_STRING_ARRAY: for &x, k in packed_read_string((^PackedStringArray)(p)) { if k > 0 { text_ascii(t, ", ") }; text_quoted(t, "", string_read(&x)) }
	case .PACKED_VECTOR2_ARRAY: xs := packed_read_vector2((^PackedVector2Array)(p)); var_text_reals(t, ([^]f32)(raw_data(xs))[:2 * len(xs)])
	case .PACKED_VECTOR3_ARRAY: xs := packed_read_vector3((^PackedVector3Array)(p)); var_text_reals(t, ([^]f32)(raw_data(xs))[:3 * len(xs)])
	case .PACKED_VECTOR4_ARRAY: xs := packed_read_vector4((^PackedVector4Array)(p)); var_text_reals(t, ([^]f32)(raw_data(xs))[:4 * len(xs)])
	case .PACKED_COLOR_ARRAY: xs := packed_read_color((^PackedColorArray)(p)); var_text_reals(t, ([^]f32)(raw_data(xs))[:4 * len(xs)])
	case: return false
	}
	return true
}

// The name write_container_type gives the ContainerType at `at`: its class name, else "Variant" for
// NIL, else its type's name. False when it has a script, or when `script_known` has not proven
// where the script lies, or the class name cannot be read.
var_text_container_type :: proc "contextless" (t: ^Text, at: uintptr, script_known: bool) -> bool {
	if !script_known || !name_layout_known || (^rawptr)(at + 16)^ != nil { return false }
	if name := (^StringName)(at + 8); (^rawptr)(name)^ != nil {
		text_runes(t, string_read(name_text(name)))
		return true
	}
	type := gde.VariantType((^i32)(at)^)
	text_ascii(t, "Variant" if type == .NIL else TYPE_NAMES[type])
	return true
}

// "[" + each element, ", " between, + "]", inside "Array[type](" and ")" when typed.
var_text_array :: proc(t: ^Text, a: ^Array, depth: int) -> bool {
	typed := array_stored_type(a) != .NIL
	if typed {
		text_ascii(t, "Array[")
		if !var_text_container_type(t, uintptr((^rawptr)(a)^) + ARRAY_TYPED_OFFSET, array_same_typed_known) { return false }
		text_ascii(t, "](")
	}
	text_ascii(t, "[")
	for &x, k in array_read(a) {
		if k > 0 { text_ascii(t, ", ") }
		if !var_text(t, &x, depth + 1) { return false }
	}
	text_ascii(t, "]")
	if typed { text_ascii(t, ")") }
	return true
}

// A Dictionary entry, to be sorted by its key.
Var_Text_Entry :: struct {
	key, value: ^Variant,
}

// The rank StringLikeVariantOrder sorts a key's type by: its type, but a StringName among the
// Strings, which no other sortable type lies between. -1 for a key the engine must sort.
var_text_key_rank :: proc "contextless" (k: ^Variant) -> int {
	type := variant_tag(k)
	#partial switch type {
	case .NIL, .BOOL, .INT, .STRING: return int(type)
	case .STRING_NAME: return int(gde.VariantType.STRING)
	case .FLOAT: return -1 if variant_value(f64, k) != variant_value(f64, k) else int(type)
	}
	return -1
}

// The characters of a String or StringName key.
var_text_key_chars :: #force_inline proc "contextless" (k: ^Variant) -> []rune {
	if variant_tag(k) == .STRING { return string_read((^String)(&k._opaque[VARIANT_DATA_WORD])) }
	return string_read(name_text((^StringName)(&k._opaque[VARIANT_DATA_WORD])))
}

// Whether key `x` sorts before key `y` under StringLikeVariantOrder, both of a rank not -1:
// by rank, then a bool, an int or a float by value, a String or StringName as str_compare reads
// them, character by character up to the first that differs or is NUL.
var_text_key_less :: proc "contextless" (x, y: ^Variant) -> bool {
	rx, ry := var_text_key_rank(x), var_text_key_rank(y)
	if rx != ry { return rx < ry }
	#partial switch gde.VariantType(rx) {
	case .BOOL: return variant_value(u8, x) == 0 && variant_value(u8, y) != 0
	case .INT: return variant_value(i64, x) < variant_value(i64, y)
	case .FLOAT: return variant_value(f64, x) < variant_value(f64, y)
	case .STRING:
		a, b := var_text_key_chars(x), var_text_key_chars(y)
		for k in 0 ..= min(len(a), len(b)) {
			l := u32(a[k]) if k < len(a) else 0
			r := u32(b[k]) if k < len(b) else 0
			if l == 0 || l != r { return l < r }
		}
	}
	return false
}

// "{}" when empty, else "{\n" + each "key: value" sorted by key, ",\n" between, + "\n}", inside
// "Dictionary[key type, value type](" and ")" when typed.
var_text_dictionary :: proc(t: ^Text, d: ^Dictionary, depth: int) -> bool {
	typed := dict_key_type(d) != .NIL || dict_value_type(d) != .NIL
	if typed {
		storage := uintptr((^rawptr)(d)^)
		text_ascii(t, "Dictionary[")
		if !var_text_container_type(t, storage + DICT_KEY_TYPE_OFFSET, dict_same_typed_known) { return false }
		text_ascii(t, ", ")
		if !var_text_container_type(t, storage + dict_value_type_offset, dict_same_typed_known) { return false }
		text_ascii(t, "](")
	}
	m := dict_map(d)
	n := int(m.size)
	if n == 0 {
		text_ascii(t, "{}")
	} else {
		stack: [VAR_TEXT_STACK_KEYS]Var_Text_Entry = ---
		entries := stack[:n] if n <= VAR_TEXT_STACK_KEYS else make([]Var_Text_Entry, n)
		defer if n > VAR_TEXT_STACK_KEYS { delete(entries) }
		if !var_text_sorted(m, entries) { return false }
		text_ascii(t, "{\n")
		for &e, k in entries {
			if !var_text(t, e.key, depth + 1) { return false }
			text_ascii(t, ": ")
			if !var_text(t, e.value, depth + 1) { return false }
			text_ascii(t, ",\n" if k + 1 < n else "\n")
		}
		text_ascii(t, "}")
	}
	if typed { text_ascii(t, ")") }
	return true
}

// The entries of `m` in `entries`, sorted by key. False when a key has rank -1 or two keys are
// equal under the order, which leaves their order to the engine's sort.
var_text_sorted :: proc(m: ^Dict_Map, entries: []Var_Text_Entry) -> bool {
	e := m.head
	for &slot in entries {
		if e == nil || var_text_key_rank(&e.key) < 0 { return false }
		slot = {&e.key, &e.value}
		e = e.next
	}
	slice.sort_by(entries, proc(x, y: Var_Text_Entry) -> bool { return var_text_key_less(x.key, y.key) })
	for k in 1 ..< len(entries) {
		if !var_text_key_less(entries[k - 1].key, entries[k].key) { return false }
	}
	return true
}
