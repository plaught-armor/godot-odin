#+private
package godot

import gde "../gdextension"

// The @GlobalScope function type_convert in house, and the Variant::booleanize it converts a bool
// with. `utility_type_convert` in godot/gen_utility.odin forwards to `variant_utility_type_convert`
// here (tools/odin_bindgen.py UTILITY_VARIANT_IN_HOUSE). It follows
// VariantUtilityFunctions::type_convert in core/variant/variant_utility.cpp of Godot 4.7-stable,
// which 4.8 keeps but for the wording of its error: `p_variant.operator <Type>()` of the target
// type, which core/variant/variant.cpp defines, wrapped in a new Variant.
//
// The engine answers four cases itself: VARIANT_MAX, for which it logs its error and returns the
// value unconverted; an RID from an Object, which calls the object's `get_rid`; and any conversion
// whose layouts are not proven at load, as the helpers each conversion uses report.

// The ptrcall reads `type_` as a Variant::Type, an enum of 32 bits, so only the low 32 bits count.
// A type out of range matches no case of the engine's switch, so the value comes back as it is.
variant_utility_type_convert :: proc "contextless" (variant: Variant, type_: i64) -> (out: Variant) {
	v := variant
	t := i32(type_)
	if t == i32(gde.VariantType.VARIANT_MAX) { return engine_type_convert(&v, type_) }
	if t < 0 || t > i32(gde.VariantType.VARIANT_MAX) { return stored_copy(&v) }
	to := gde.VariantType(t)
	// `operator T` of a T returns the T itself, so a Variant of that type is a copy, but for a freed
	// Object: Variant(Object *) reads the id that ~Object cleared, which makes a null OBJECT.
	if to == variant_tag(&v) && (to != .OBJECT || variant_utility_is_instance_valid(v)) { return stored_copy(&v) }
	if converted_into(&out, to, &v) { return }
	return engine_type_convert(&v, type_)
}

// type_convert through the engine.
@(cold)
engine_type_convert :: proc "contextless" (v: ^Variant, type_: i64) -> (out: Variant) {
	@(static) fn_word: gde.PtrUtilityFunction
	fn := utility_function_once(&fn_word, "type_convert", 2453062746)
	t := type_
	args := [2]gde.ConstTypePtr{v, &t}
	fn(&out, &args[0], 2)
	return
}

// Writes to `out` the `to` that `operator <to>()` converts `v`, a Variant of another type, to.
// False with nothing written where the engine converts.
converted_into :: proc "contextless" (out: ^Variant, to: gde.VariantType, v: ^Variant) -> bool {
	from := variant_tag(v)
	#partial switch to {
	case .NIL:
		out^ = {}
	case .BOOL:
		zero := variant_is_zero(v) or_return
		scalar_into(out, .BOOL, u8(0 if zero else 1))
	case .INT:
		scalar_into(out, .INT, variant_to_int(v))
	case .FLOAT:
		scalar_into(out, .FLOAT, variant_to_float(v))
	case .STRING:
		s := variant_text(v)
		moved_into(out, s)
	case .VECTOR2, .VECTOR2I, .VECTOR3, .VECTOR3I, .VECTOR4, .VECTOR4I:
		vector_into(out, to, v)
	case .RECT2, .RECT2I:
		w := (^[3]u64)(out)
		w^ = {u64(u32(to)), 0, 0}
		if from == .RECT2 || from == .RECT2I { components_into(&w[1], to == .RECT2, v, from == .RECT2, 4) }
	case .PLANE, .AABB:
		// Only from the same type, which a copy answers; Plane() and AABB() are all zero.
		if to == .PLANE { variant_into(out, Plane{}) } else { variant_into(out, AABB{}) }
	case .QUATERNION:
		q := Quaternion_IDENTITY
		if from == .BASIS { q = b_get_quaternion(variant_heap(Basis, v)) }
		if from == .TRANSFORM3D { q = b_get_quaternion(variant_heap(Transform3D, v).basis) }
		variant_into(out, q)
	case .BASIS:
		b := Basis_IDENTITY
		if from == .QUATERNION { b = b_from_quaternion(variant_value(Quaternion, v)) }
		if from == .TRANSFORM3D { b = variant_heap(Transform3D, v).basis }
		variant_into(out, b)
	case .TRANSFORM3D:
		variant_into(out, converted_transform3d(v))
	case .PROJECTION:
		// Every source but a Transform3D, which `converted_transform3d` already gives, goes through one.
		p := proj_of(PROJ_IDENTITY)
		if from == .BASIS || from == .QUATERNION || from == .TRANSFORM2D || from == .TRANSFORM3D {
			p = projection_new_from_transform3d(converted_transform3d(v))
		}
		variant_into(out, p)
	case .TRANSFORM2D:
		m := Transform2D_IDENTITY
		if from == .TRANSFORM3D {
			t := variant_heap(Transform3D, v)
			m = {{t.basis.x.x, t.basis.y.x}, {t.basis.x.y, t.basis.y.y}, t.origin.xy}
		}
		variant_into(out, m)
	case .COLOR:
		c := Color{0, 0, 0, 1}
		if from == .STRING { c = color_new_from_string(variant_value(String, v)) }
		// Color::hex of `operator int()`, the low 32 bits.
		if from == .INT { c = color_hex(variant_value(i64, v)) }
		variant_into(out, c)
	case .STRING_NAME:
		n: StringName
		if from == .STRING { n = string_name_new_from_string(variant_value(String, v)) }
		variant_into(out, n)
		destroy[.STRING_NAME](&n)
	case .NODE_PATH:
		p: NodePath
		if from == .STRING { p = node_path_new_from_string(variant_value(String, v)) }
		variant_into(out, p)
		destroy[.NODE_PATH](&p)
	case .RID:
		if from == .OBJECT { return false }
		variant_into(out, RID{})
	case .OBJECT:
		// Variant(Object *) of the null the conversion gives, or of a freed Object: an OBJECT with no
		// id and no pointer.
		scalar_into(out, .OBJECT, u64(0))
	case .CALLABLE:
		variant_into(out, Callable{})
	case .SIGNAL:
		variant_into(out, Signal{})
	case .DICTIONARY:
		d := dictionary_new_default()
		variant_into(out, d)
		destroy[.DICTIONARY](&d)
	case .ARRAY:
		a := converted_array(v)
		variant_into(out, a)
		destroy[.ARRAY](&a)
	case .PACKED_BYTE_ARRAY:    packed_into(out, v, packed_byte_array_new_from_array)
	case .PACKED_INT32_ARRAY:   packed_into(out, v, packed_int32_array_new_from_array)
	case .PACKED_INT64_ARRAY:   packed_into(out, v, packed_int64_array_new_from_array)
	case .PACKED_FLOAT32_ARRAY: packed_into(out, v, packed_float32_array_new_from_array)
	case .PACKED_FLOAT64_ARRAY: packed_into(out, v, packed_float64_array_new_from_array)
	case .PACKED_STRING_ARRAY:  packed_into(out, v, packed_string_array_new_from_array)
	case .PACKED_VECTOR2_ARRAY: packed_into(out, v, packed_vector2_array_new_from_array)
	case .PACKED_VECTOR3_ARRAY: packed_into(out, v, packed_vector3_array_new_from_array)
	case .PACKED_COLOR_ARRAY:   packed_into(out, v, packed_color_array_new_from_array)
	case .PACKED_VECTOR4_ARRAY: packed_into(out, v, packed_vector4_array_new_from_array)
	case:
		return false
	}
	return true
}

// The value of type `A` that the Variant at `v`, of a type kept on the heap, points to.
variant_heap :: #force_inline proc "contextless" ($A: typeid, v: ^Variant) -> A {
	return (^A)(uintptr(v._opaque[VARIANT_DATA_WORD]))^
}

// Writes to `out` a STRING Variant that takes over the reference of `s`.
moved_into :: #force_inline proc "contextless" (out: ^Variant, s: String) {
	s := s
	if string_layout_known {
		counted_into(out, .STRING, &s)
		return
	}
	variant_into(out, s)
	destroy[.STRING](&s)
}

// `operator int64_t()`: 0 or 1 from a bool, an int as it is, a float without its fraction as
// x86-64 truncates it (`truncated_i64`), String::to_int of a String, and 0 from any other type.
variant_to_int :: proc "contextless" (v: ^Variant) -> i64 {
	#partial switch variant_tag(v) {
	case .BOOL:   return 1 if variant_value(u8, v) != 0 else 0
	case .INT:    return variant_value(i64, v)
	case .FLOAT:  return truncated_i64(variant_value(f64, v))
	case .STRING: s := variant_value(String, v); return string_to_int(&s)
	}
	return 0
}

// `operator double()`: 0 or 1 from a bool, an int rounded to the nearest double, a float as it is,
// String::to_float of a String, and 0 from any other type.
variant_to_float :: proc "contextless" (v: ^Variant) -> f64 {
	#partial switch variant_tag(v) {
	case .BOOL:   return 1 if variant_value(u8, v) != 0 else 0
	case .INT:    return f64(variant_value(i64, v))
	case .FLOAT:  return variant_value(f64, v)
	case .STRING: s := variant_value(String, v); return string_to_float(&s)
	}
	return 0
}

// The component count of each vector type.
VECTOR_WIDTH := #partial [gde.VariantType]int {
	.VECTOR2 = 2, .VECTOR2I = 2, .VECTOR3 = 3, .VECTOR3I = 3, .VECTOR4 = 4, .VECTOR4I = 4,
}

// Writes to `out` the vector `to` that `operator <to>()` makes of `v`: from another vector, the
// components both have, each converted between float and int, and 0 for the rest; the zero vector
// from any other type.
vector_into :: proc "contextless" (out: ^Variant, to: gde.VariantType, v: ^Variant) {
	from := variant_tag(v)
	w := (^[3]u64)(out)
	w^ = {u64(u32(to)), 0, 0}
	n := min(VECTOR_WIDTH[to], VECTOR_WIDTH[from])
	if n == 0 { return }
	real_to := to == .VECTOR2 || to == .VECTOR3 || to == .VECTOR4
	real_from := from == .VECTOR2 || from == .VECTOR3 || from == .VECTOR4
	components_into(&w[1], real_to, v, real_from, n)
}

// Writes the first `n` components of the vector or Rect2 that Variant `v` holds inline to `at`, as
// 32-bit floats when `real_to` and 32-bit ints otherwise: an int to a float rounds to the nearest,
// a float to an int truncates as x86-64 does (`truncated_i32`), as the engine's C++ casts compile.
components_into :: #force_inline proc "contextless" (at: ^u64, real_to: bool, v: ^Variant, real_from: bool, n: int) {
	d := rawptr(&v._opaque[VARIANT_DATA_WORD])
	fs, is := ([^]f32)(at), ([^]i32)(at)
	for k in 0 ..< n {
		switch {
		case real_to && real_from:   fs[k] = ([^]f32)(d)[k]
		case real_to:                fs[k] = f32(([^]i32)(d)[k])
		case real_from:              is[k] = truncated_i32(([^]f32)(d)[k])
		case:                        is[k] = ([^]i32)(d)[k]
		}
	}
}

// `operator Transform3D()` of `v`: a Transform3D as it is, a Basis or Quaternion as the basis over
// a zero origin, a Transform2D as its 2D basis and origin in the upper left, a Projection's upper
// 3x4, and the identity from any other type.
converted_transform3d :: proc "contextless" (v: ^Variant) -> Transform3D {
	#partial switch variant_tag(v) {
	case .TRANSFORM3D: return variant_heap(Transform3D, v)
	case .BASIS:       return {variant_heap(Basis, v), {}}
	case .QUATERNION:  return {b_from_quaternion(variant_value(Quaternion, v)), {}}
	case .PROJECTION:  return transform3d_new_from_projection(variant_heap(Projection, v))
	case .TRANSFORM2D:
		t := variant_heap(Transform2D, v)
		return {{{t.x.x, t.y.x, 0}, {t.x.y, t.y.y, 0}, {0, 0, 1}}, {t.origin.x, t.origin.y, 0}}
	}
	return Transform3D_IDENTITY
}

// `operator Array()` of `v`, another type than an Array: a new Array of a packed array's elements,
// each as a Variant, and an empty Array from any other type.
converted_array :: proc "contextless" (v: ^Variant) -> Array {
	t := variant_tag(v)
	if t < .PACKED_BYTE_ARRAY || t >= .VARIANT_MAX { return array_new_default() }
	p := internal[t](v)
	#partial switch t {
	case .PACKED_BYTE_ARRAY:    return array_new_from_packed_byte_array((^PackedByteArray)(p)^)
	case .PACKED_INT32_ARRAY:   return array_new_from_packed_int32_array((^PackedInt32Array)(p)^)
	case .PACKED_INT64_ARRAY:   return array_new_from_packed_int64_array((^PackedInt64Array)(p)^)
	case .PACKED_FLOAT32_ARRAY: return array_new_from_packed_float32_array((^PackedFloat32Array)(p)^)
	case .PACKED_FLOAT64_ARRAY: return array_new_from_packed_float64_array((^PackedFloat64Array)(p)^)
	case .PACKED_STRING_ARRAY:  return array_new_from_packed_string_array((^PackedStringArray)(p)^)
	case .PACKED_VECTOR2_ARRAY: return array_new_from_packed_vector2_array((^PackedVector2Array)(p)^)
	case .PACKED_VECTOR3_ARRAY: return array_new_from_packed_vector3_array((^PackedVector3Array)(p)^)
	case .PACKED_COLOR_ARRAY:   return array_new_from_packed_color_array((^PackedColorArray)(p)^)
	case .PACKED_VECTOR4_ARRAY: return array_new_from_packed_vector4_array((^PackedVector4Array)(p)^)
	}
	return array_new_default()
}

// Writes to `out` the packed array `A` that `operator A()` makes of `v`, another type than an `A`:
// each element of an Array or another packed array converted as `operator` of the element type
// converts it, which `from_array`, A's constructor from an Array, does; an empty `A` from any other
// type. A packed array goes through an Array of its elements, as the engine's `_convert_array`
// makes a Variant of each.
packed_into :: proc "contextless" (out: ^Variant, v: ^Variant, from_array: proc "contextless" (Array) -> $A) {
	from := variant_tag(v)
	p: A
	if from == .ARRAY {
		p = from_array((^Array)(internal[.ARRAY](v))^)
	} else if from >= .PACKED_BYTE_ARRAY && from < .VARIANT_MAX {
		a := converted_array(v)
		p = from_array(a)
		destroy[.ARRAY](&a)
	}
	variant_into(out, p)
	destroy[variant_type(A)](&p)
}

// Variant::is_zero, whose negation Variant::booleanize is: whether `v` holds its type's default,
// as `==` compares it, an empty String or container, or no live object. False for `ok` where a
// layout it reads is not proven.
variant_is_zero :: proc "contextless" (v: ^Variant) -> (zero: bool, ok: bool) {
	d := rawptr(&v._opaque[VARIANT_DATA_WORD])
	t := variant_tag(v)
	#partial switch t {
	case .NIL:    return true, true
	case .BOOL:   return variant_value(u8, v) == 0, true
	case .INT:    return variant_value(i64, v) == 0, true
	case .FLOAT:  return variant_value(f64, v) == 0, true
	case .STRING:
		if !string_layout_known { return false, false }
		return len(string_chars(variant_value(String, v))) == 0, true
	case .VECTOR2:  return reals_equal(d, ZERO[:2]), true
	case .VECTOR3:  return reals_equal(d, ZERO[:3]), true
	case .RECT2, .VECTOR4, .PLANE: return reals_equal(d, ZERO[:4]), true
	case .VECTOR2I: return ints_zero(d, 2), true
	case .VECTOR3I: return ints_zero(d, 3), true
	case .RECT2I, .VECTOR4I: return ints_zero(d, 4), true
	case .QUATERNION, .COLOR: return reals_equal(d, W_ONE[:]), true
	case .AABB:        return reals_equal(rawptr(uintptr(v._opaque[VARIANT_DATA_WORD])), ZERO[:6]), true
	case .TRANSFORM2D: m := Transform2D_IDENTITY; return reals_equal(rawptr(uintptr(v._opaque[VARIANT_DATA_WORD])), (^[6]f32)(&m)[:]), true
	case .BASIS:       m := Basis_IDENTITY; return reals_equal(rawptr(uintptr(v._opaque[VARIANT_DATA_WORD])), (^[9]f32)(&m)[:]), true
	case .TRANSFORM3D: m := Transform3D_IDENTITY; return reals_equal(rawptr(uintptr(v._opaque[VARIANT_DATA_WORD])), (^[12]f32)(&m)[:]), true
	case .PROJECTION:  m := PROJ_IDENTITY; return reals_equal(rawptr(uintptr(v._opaque[VARIANT_DATA_WORD])), (^[16]f32)(&m)[:]), true
	case .RID:         return v._opaque[VARIANT_DATA_WORD] == 0, true
	case .OBJECT:      return !variant_utility_is_instance_valid(v^), true
	case .CALLABLE:
		if !callable_layout_known { return false, false }
		return callable_is_null((^Callable)(d)), true
	case .SIGNAL:
		if !callable_layout_known { return false, false }
		return signal_is_null((^Signal)(d)), true
	// An empty StringName and an empty NodePath hold no data.
	case .STRING_NAME:
		if !name_layout_known { return false, false }
		return v._opaque[VARIANT_DATA_WORD] == 0, true
	case .NODE_PATH:
		if !node_path_layout_known { return false, false }
		return v._opaque[VARIANT_DATA_WORD] == 0, true
	case .DICTIONARY:
		if !dict_layout_known { return false, false }
		return dict_stored_size((^Dictionary)(d)) == 0, true
	case .ARRAY:
		if !array_layout_known { return false, false }
		return array_stored_size((^Array)(d)) == 0, true
	}
	if t >= .PACKED_BYTE_ARRAY && t < .VARIANT_MAX && packed_layout_known {
		return packed_stored_size(internal[t](v)) == 0, true
	}
	return false, false
}

// Zeros, and the identity Quaternion and black Color, for `variant_is_zero` to compare against.
ZERO := [6]f32{}
W_ONE := [4]f32{0, 0, 0, 1}

// Whether the 32-bit floats at `p` equal `want` under `==`, so -0 equals 0 and a NaN equals
// nothing.
reals_equal :: #force_inline proc "contextless" (p: rawptr, want: []f32) -> bool {
	xs := ([^]f32)(p)
	for k in 0 ..< len(want) { if xs[k] != want[k] { return false } }
	return true
}

// Whether the `n` 32-bit ints at `p` are all 0.
ints_zero :: #force_inline proc "contextless" (p: rawptr, n: int) -> bool {
	xs := ([^]i32)(p)
	for k in 0 ..< n { if xs[k] != 0 { return false } }
	return true
}
