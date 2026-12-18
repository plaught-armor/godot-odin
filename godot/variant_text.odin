#+private
package godot

import "base:intrinsics"
import "base:runtime"
import "core:c/libc"
import "core:math"
import gde "../gdextension"

// `str` in house: the text Variant::stringify gives a Variant, as core/variant/variant.cpp of Godot
// 4.7-stable writes it, which 4.8 keeps but for the name of its depth parameter. Each type follows
// its own `operator String` in core/math: a real through String::num_real of a float (Vector2,
// Vector3, Vector4, Plane, Quaternion and the types built of them) or of a double (a float, and
// each element of a packed float array), a Color's components through String::num with 4 places.
// A String, a StringName or a NodePath inside a container is quoted and C-escaped, as
// stringify_variant_clean writes it.
//
// Left to the engine, one value at a time: an Object, whose text is its `to_string`, which a
// script may override; a Callable and a Signal; a Dictionary when `dict_layout_known` is not
// proven; and a NodePath when `node_path_text` cannot read it.

// Variant::stringify's MAX_RECURSION (core/typedefs.h): how many Arrays or Dictionaries deep the
// text goes before the engine stops with an error.
STRINGIFY_MOST_DEPTH :: 100

// How many characters a Text holds before it moves to the heap.
TEXT_STACK :: 256

// The characters `str` writes, kept on the stack until they outgrow it.
Text :: struct {
	at, cap: int,
	heap:    [^]rune,
	stack:   [TEXT_STACK]rune,
}

// Room in `t` for `n` more characters, at its end. Grows `t` onto the heap when needed.
text_room :: proc "contextless" (t: ^Text, n: int) -> [^]rune {
	if t.at + n <= t.cap { return (t.heap if t.heap != nil else ([^]rune)(&t.stack))[t.at:] }
	grown := max(2 * t.cap, t.at + n)
	p: rawptr
	if t.heap == nil {
		p = runtime.heap_alloc(grown * size_of(rune), false)
		if p != nil { intrinsics.mem_copy_non_overlapping(p, &t.stack, t.at * size_of(rune)) }
	} else {
		p = runtime.heap_resize(t.heap, grown * size_of(rune))
	}
	if p == nil { fail("godot_odin: out of memory writing a Variant's text", "str") }
	t.heap, t.cap = ([^]rune)(p), grown
	return t.heap[t.at:]
}

text_ascii :: #force_inline proc "contextless" (t: ^Text, s: string) {
	w := text_room(t, len(s))
	for k in 0 ..< len(s) { w[k] = rune(s[k]) }
	t.at += len(s)
}

text_bytes :: #force_inline proc "contextless" (t: ^Text, s: []byte) { text_ascii(t, string(s)) }

text_runes :: #force_inline proc "contextless" (t: ^Text, chars: []rune) {
	if len(chars) == 0 { return }
	w := text_room(t, len(chars))
	intrinsics.mem_copy_non_overlapping(w, raw_data(chars), len(chars) * size_of(rune))
	t.at += len(chars)
}

// The String `t` holds, which the caller destroys. Frees the heap `t` grew onto.
text_string :: proc "contextless" (t: ^Text) -> (out: String) {
	if t.at > 0 {
		w := string_storage(&out, t.at + 1)
		chars := t.heap if t.heap != nil else ([^]rune)(&t.stack)
		intrinsics.mem_copy_non_overlapping(w, chars, t.at * size_of(rune))
		w[t.at] = 0
	}
	if t.heap != nil { runtime.heap_free(t.heap) }
	return
}

// `x` as itos writes it.
text_int :: proc "contextless" (t: ^Text, x: i64) {
	buf: [65]rune = ---
	m := u64(x)
	if x < 0 { m = 0 - m }
	at := digits_text(&buf, m, 10, false)
	if x < 0 {
		at -= 1
		buf[at] = '-'
	}
	text_runes(t, buf[at:])
}

// `x` as String::num_real of a double writes it, which `string_of_real` follows.
text_double :: proc(t: ^Text, x: f64, trailing: bool) {
	if whole := i64(x); !math.is_nan(x) && !math.is_inf(x) && x == f64(whole) {
		text_int(t, whole)
		if trailing { text_ascii(t, ".0") }
		return
	}
	buf: [400]byte = ---
	text_bytes(t, float_text(buf[:], x, -1))
}

// `x` as String::num_real of a float writes it: a whole number as the double's, any other with 6
// places less the float's power of ten when it is past 10, worked in floats with the C library's
// log10f as the engine's std::log10 of a float. A place count below zero is String::num's default.
text_real :: proc(t: ^Text, x: f32, trailing: bool) {
	buf: [400]byte = ---
	if math.is_nan(x) || math.is_inf(x) {
		text_bytes(t, float_text(buf[:], f64(x), 0))
		return
	}
	if whole := i64(x); x == f32(whole) {
		text_int(t, whole)
		if trailing { text_ascii(t, ".0") }
		return
	}
	places := i64(6)
	if a := abs(x); a > 10 { places -= i64(math.floor(libc.log10(a))) }
	text_bytes(t, float_text(buf[:], f64(x), places))
}

// "(" then each real of `xs` as `text_real`, joined by ", ", then ")".
text_reals :: proc(t: ^Text, xs: []f32, trailing: bool) {
	text_ascii(t, "(")
	for x, k in xs {
		if k > 0 { text_ascii(t, ", ") }
		text_real(t, x, trailing)
	}
	text_ascii(t, ")")
}

// "(" then each int of `xs`, joined by ", ", then ")".
text_ints :: proc "contextless" (t: ^Text, xs: []i32) {
	text_ascii(t, "(")
	for x, k in xs {
		if k > 0 { text_ascii(t, ", ") }
		text_int(t, i64(x))
	}
	text_ascii(t, ")")
}

// A Color as its `operator String` writes it: each component through String::num with 4 places.
text_color :: proc(t: ^Text, c: [4]f32) {
	buf: [400]byte = ---
	text_ascii(t, "(")
	for k in 0 ..< 4 {
		if k > 0 { text_ascii(t, ", ") }
		text_bytes(t, float_text(buf[:], f64(c[k]), 4))
	}
	text_ascii(t, ")")
}

// `chars` C-escaped and quoted after `lead`, as stringify_variant_clean writes a String ("") a
// StringName ("&") or a NodePath ("^").
text_quoted :: proc "contextless" (t: ^Text, lead: string, chars: []rune) {
	text_ascii(t, lead)
	text_ascii(t, "\"")
	for c in chars {
		if e := escape_text(c, .C, false); e != "" { text_ascii(t, e) } else { text_runes(t, {c}) }
	}
	text_ascii(t, "\"")
}

// The engine's text of `v`, appended: for the types left to it.
text_engine :: proc "contextless" (t: ^Text, v: ^Variant) {
	s: String
	gde.variant_stringify(v, &s)
	text_runes(t, string_read(&s))
	destroy[.STRING](&s)
}

// The labelled parts "[" + `labels[0]` + the first group, ", " + each next label and group, "]",
// each group being `n` reals of `xs` taken every `stride` from its start `k * step`.
text_labelled :: proc(t: ^Text, labels: []string, xs: []f32, n, step, stride: int) {
	group: [4]f32
	text_ascii(t, "[")
	for label, k in labels {
		if k > 0 { text_ascii(t, ", ") }
		text_ascii(t, label)
		for i in 0 ..< n { group[i] = xs[k * step + i * stride] }
		text_reals(t, group[:n], true)
	}
	text_ascii(t, "]")
}

// The reals of the Variant at `v`, inline or on the heap as its type keeps them.
variant_reals :: #force_inline proc "contextless" ($N: int, v: ^Variant, heap: bool) -> []f32 {
	if heap { return (^[N]f32)(uintptr(v._opaque[VARIANT_DATA_WORD]))[:] }
	return (^[N]f32)(&v._opaque[VARIANT_DATA_WORD])[:]
}

// The text of a math type: a vector, rectangle, transform, plane, quaternion, AABB, basis,
// projection or color. False for any other type.
text_math :: proc(t: ^Text, v: ^Variant, type: gde.VariantType) -> bool {
	#partial switch type {
	case .VECTOR2: text_reals(t, variant_reals(2, v, false), true)
	case .VECTOR3: text_reals(t, variant_reals(3, v, false), true)
	case .VECTOR4: text_reals(t, variant_reals(4, v, false), true)
	case .VECTOR2I: text_ints(t, (^[2]i32)(&v._opaque[VARIANT_DATA_WORD])[:])
	case .VECTOR3I: text_ints(t, (^[3]i32)(&v._opaque[VARIANT_DATA_WORD])[:])
	case .VECTOR4I: text_ints(t, (^[4]i32)(&v._opaque[VARIANT_DATA_WORD])[:])
	case .RECT2: text_labelled(t, {"P: ", "S: "}, variant_reals(4, v, false), 2, 2, 1)
	case .RECT2I:
		r := (^[4]i32)(&v._opaque[VARIANT_DATA_WORD])
		text_ascii(t, "[P: ")
		text_ints(t, r[0:2])
		text_ascii(t, ", S: ")
		text_ints(t, r[2:4])
		text_ascii(t, "]")
	case .TRANSFORM2D: text_labelled(t, {"X: ", "Y: ", "O: "}, variant_reals(6, v, true), 2, 2, 1)
	case .AABB: text_labelled(t, {"P: ", "S: "}, variant_reals(6, v, true), 3, 3, 1)
	case .PROJECTION: text_labelled(t, {"X: ", "Y: ", "Z: ", "W: "}, variant_reals(16, v, true), 4, 4, 1)
	// A Basis keeps rows; its text is its columns.
	case .BASIS: text_labelled(t, {"X: ", "Y: ", "Z: "}, variant_reals(9, v, true), 3, 1, 3)
	case .TRANSFORM3D:
		xs := variant_reals(12, v, true)
		text_labelled(t, {"X: ", "Y: ", "Z: "}, xs, 3, 1, 3)
		t.at -= 1 // the "]", which the origin follows.
		text_ascii(t, ", O: ")
		text_reals(t, xs[9:12], true)
		text_ascii(t, "]")
	case .PLANE:
		p := variant_reals(4, v, false)
		text_ascii(t, "[N: ")
		text_reals(t, p[0:3], true)
		text_ascii(t, ", D: ")
		text_real(t, p[3], false)
		text_ascii(t, "]")
	case .QUATERNION: text_reals(t, variant_reals(4, v, false), false)
	case .COLOR: text_color(t, (^[4]f32)(&v._opaque[VARIANT_DATA_WORD])^)
	case: return false
	}
	return true
}

// The text of `v` inside a container, as stringify_variant_clean writes it: a String, StringName
// or NodePath quoted, any other value as `text_variant`.
text_element :: proc(t: ^Text, v: ^Variant, depth: int) {
	#partial switch variant_tag(v) {
	case .STRING: text_quoted(t, "", string_read((^String)(&v._opaque[VARIANT_DATA_WORD])))
	case .STRING_NAME: text_quoted(t, "&", string_read(name_text((^StringName)(&v._opaque[VARIANT_DATA_WORD]))))
	case .NODE_PATH:
		s := string_new_from_node_path((^NodePath)(internal[.NODE_PATH](v))^)
		text_quoted(t, "^", string_read(&s))
		destroy[.STRING](&s)
	case: text_variant(t, v, depth)
	}
}

// The error ERR_FAIL_COND_V_MSG logs when Variant::stringify passes MAX_RECURSION, where 4.7 and
// 4.8 each have it.
@(cold)
stringify_depth_error :: proc "contextless" (dictionary: bool) {
	desc: cstring
	if dictionary {
		desc = "Condition \"p_recursion_count > MAX_RECURSION\" is true. Returning: \"{ ... }\"" if dict_48 else "Condition \"recursion_count > MAX_RECURSION\" is true. Returning: \"{ ... }\""
	} else {
		desc = "Condition \"p_recursion_count > MAX_RECURSION\" is true. Returning: \"[...]\"" if dict_48 else "Condition \"recursion_count > MAX_RECURSION\" is true. Returning: \"[...]\""
	}
	msg: cstring = "Maximum dictionary recursion reached!" if dictionary else "Maximum array recursion reached!"
	line: i32
	if dictionary { line = 1678 if dict_48 else 1646 } else { line = 1739 if dict_48 else 1707 }
	gde.print_error_with_message(desc, msg, "stringify", "core/variant/variant.cpp", line, 1)
}

// An Array's elements, re-read each step as the engine reads `p_vec[i]`, so an element's text that
// resizes the Array (an Object's `to_string`) is seen as the engine sees it.
text_array :: proc(t: ^Text, a: ^Array, depth: int) {
	text_ascii(t, "[")
	for i := 0; i < len(array_read(a)); i += 1 {
		if i > 0 { text_ascii(t, ", ") }
		text_element(t, &array_read(a)[i], depth)
	}
	text_ascii(t, "]")
}

// A Dictionary's "key: value" pairs in insertion order. Only when `dict_layout_known`.
text_dictionary :: proc(t: ^Text, d: ^Dictionary, depth: int) {
	m := dict_map(d)
	text_ascii(t, "{ ")
	e := m.head
	for k in 0 ..< m.size {
		if e == nil { break }
		if k > 0 { text_ascii(t, ", ") }
		text_element(t, &e.key, depth)
		text_ascii(t, ": ")
		text_element(t, &e.value, depth)
		e = e.next
	}
	text_ascii(t, " }")
}

// A packed array's elements as `stringify_vector` writes them, each as the Variant it reads back
// as: bytes and ints as ints, floats of either width as a double, Strings quoted.
text_packed :: proc(t: ^Text, v: ^Variant, type: gde.VariantType) -> bool {
	p := internal[type](v)
	text_ascii(t, "[")
	#partial switch type {
	case .PACKED_BYTE_ARRAY: for x, k in packed_read_byte((^PackedByteArray)(p)) { if k > 0 { text_ascii(t, ", ") }; text_int(t, i64(x)) }
	case .PACKED_INT32_ARRAY: for x, k in packed_read_int32((^PackedInt32Array)(p)) { if k > 0 { text_ascii(t, ", ") }; text_int(t, i64(x)) }
	case .PACKED_INT64_ARRAY: for x, k in packed_read_int64((^PackedInt64Array)(p)) { if k > 0 { text_ascii(t, ", ") }; text_int(t, x) }
	case .PACKED_FLOAT32_ARRAY: for x, k in packed_read_float32((^PackedFloat32Array)(p)) { if k > 0 { text_ascii(t, ", ") }; text_double(t, f64(x), true) }
	case .PACKED_FLOAT64_ARRAY: for x, k in packed_read_float64((^PackedFloat64Array)(p)) { if k > 0 { text_ascii(t, ", ") }; text_double(t, x, true) }
	case .PACKED_STRING_ARRAY: for &x, k in packed_read_string((^PackedStringArray)(p)) { if k > 0 { text_ascii(t, ", ") }; text_quoted(t, "", string_read(&x)) }
	case .PACKED_VECTOR2_ARRAY: for &x, k in packed_read_vector2((^PackedVector2Array)(p)) { if k > 0 { text_ascii(t, ", ") }; text_reals(t, (^[2]f32)(&x)[:], true) }
	case .PACKED_VECTOR3_ARRAY: for &x, k in packed_read_vector3((^PackedVector3Array)(p)) { if k > 0 { text_ascii(t, ", ") }; text_reals(t, (^[3]f32)(&x)[:], true) }
	case .PACKED_VECTOR4_ARRAY: for &x, k in packed_read_vector4((^PackedVector4Array)(p)) { if k > 0 { text_ascii(t, ", ") }; text_reals(t, (^[4]f32)(&x)[:], true) }
	case .PACKED_COLOR_ARRAY: for x, k in packed_read_color((^PackedColorArray)(p)) { if k > 0 { text_ascii(t, ", ") }; text_color(t, ([4]f32)(x)) }
	case:
		t.at -= 1
		return false
	}
	text_ascii(t, "]")
	return true
}

// The text of `v`, `depth` Arrays and Dictionaries down, appended to `t`: Variant::stringify.
text_variant :: proc(t: ^Text, v: ^Variant, depth: int) {
	type := variant_tag(v)
	#partial switch type {
	case .NIL: text_ascii(t, "<null>")
	case .BOOL: text_ascii(t, "true" if variant_value(u8, v) != 0 else "false")
	case .INT: text_int(t, variant_value(i64, v))
	case .FLOAT: text_double(t, variant_value(f64, v), true)
	case .STRING: text_runes(t, string_read((^String)(&v._opaque[VARIANT_DATA_WORD])))
	case .STRING_NAME: text_runes(t, string_read(name_text((^StringName)(&v._opaque[VARIANT_DATA_WORD]))))
	case .NODE_PATH:
		s := string_new_from_node_path((^NodePath)(internal[.NODE_PATH](v))^)
		text_runes(t, string_read(&s))
		destroy[.STRING](&s)
	case .RID:
		text_ascii(t, "RID(")
		text_int(t, i64(v._opaque[VARIANT_DATA_WORD]))
		text_ascii(t, ")")
	case .ARRAY:
		if depth > STRINGIFY_MOST_DEPTH {
			stringify_depth_error(false)
			text_ascii(t, "[...]")
			return
		}
		text_array(t, (^Array)(&v._opaque[VARIANT_DATA_WORD]), depth + 1)
	case .DICTIONARY:
		if !dict_layout_known { text_engine(t, v); return }
		if depth > STRINGIFY_MOST_DEPTH {
			stringify_depth_error(true)
			text_ascii(t, "{ ... }")
			return
		}
		text_dictionary(t, (^Dictionary)(&v._opaque[VARIANT_DATA_WORD]), depth + 1)
	case .OBJECT, .CALLABLE, .SIGNAL: text_engine(t, v)
	case:
		if text_math(t, v, type) || text_packed(t, v, type) { return }
		text_engine(t, v)
	}
}

// `str(v)`, which the caller destroys. A String or StringName is shared, not copied. The engine's
// String(NodePath) conversion, `string_new_from_node_path`, writes a NodePath's text.
variant_text :: proc "contextless" (v: ^Variant) -> String {
	#partial switch variant_tag(v) {
	case .STRING: return string_copy((^String)(&v._opaque[VARIANT_DATA_WORD]))
	case .STRING_NAME: return string_copy(name_text((^StringName)(&v._opaque[VARIANT_DATA_WORD])))
	case .OBJECT, .CALLABLE, .SIGNAL:
		out: String
		gde.variant_stringify(v, &out)
		return out
	}
	mark := enter()
	context = call_context(mark)
	t: Text = ---
	t.at, t.cap, t.heap = 0, TEXT_STACK, nil
	text_variant(&t, v, 0)
	return text_string(&t)
}

// `str(arg1, ...)`: the text of each argument, joined with nothing between.
variant_utility_str :: proc "contextless" (arg1: Variant, rest: ..Variant) -> String {
	first := arg1
	if len(rest) == 0 { return variant_text(&first) }
	mark := enter()
	context = call_context(mark)
	t: Text = ---
	t.at, t.cap, t.heap = 0, TEXT_STACK, nil
	text_variant(&t, &first, 0)
	for &x in rest { text_variant(&t, &x, 0) }
	return text_string(&t)
}
