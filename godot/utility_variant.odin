#+private
package godot

import gde "../gdextension"

// The Variant-typed @GlobalScope math functions, in house: each `utility_<name>` in
// godot/gen_utility.odin forwards to `variant_utility_<name>` here (tools/odin_bindgen.py
// UTILITY_VARIANT_IN_HOUSE) instead of calling the engine's utility function. Each follows
// VariantUtilityFunctions in core/variant/variant_utility.cpp of Godot 4.7-stable, which 4.8 keeps,
// as the engine runs it through a ptrcall: the same dispatch on the argument types, the scalar
// ports of godot/utility.odin and the builtin methods of vector.odin, vectori.odin, color.odin,
// quaternion.odin, basis.odin and transform.odin.
//
// A ptrcall drops the call error, so an argument of a type a function does not take gets what the
// engine's function returns with its error: for abs, sign, floor, ceil, round and snapped's `x`,
// and lerp's `from`, the String the engine words the error with, and otherwise NIL. Both are
// answered here the same way.
//
// Two engine behaviours are written out where they surprise:
//
// - wrap of three ints reads each through Variant::operator int, which is 32 bits, so an int past
//   that range wraps to its low 32 bits first.
// - lerp's weight is a Variant read through Variant::operator double: an int or bool as its
//   value, a String parsed as a float, any other type 0.

X_TYPES_ERROR :: `Argument "x" must be "int", "float", "Vector2", "Vector2i", "Vector3", "Vector3i", "Vector4", or "Vector4i".`
STEP_TYPES_ERROR :: `Argument "step" must be "int" or "float".`
FROM_TYPES_ERROR :: `Argument "from" must be "int", "float", "Vector2", "Vector3", "Vector4", "Color", "Quaternion", "Basis", "Transform2D", or "Transform3D".`

// The types abs, sign, floor, ceil, round and snapped take for `x`.
X_TYPES :: bit_set[gde.VariantType]{.INT, .FLOAT, .VECTOR2, .VECTOR2I, .VECTOR3, .VECTOR3I, .VECTOR4, .VECTOR4I}

// The types lerp takes for `from`.
FROM_TYPES :: bit_set[gde.VariantType]{.INT, .FLOAT, .VECTOR2, .VECTOR3, .VECTOR4, .QUATERNION, .BASIS, .COLOR, .TRANSFORM2D, .TRANSFORM3D}

NUMBER_TYPES :: bit_set[gde.VariantType]{.INT, .FLOAT}

// The engine's error for an argument of the wrong type, as its String.
@(cold)
type_error :: proc "contextless" (message: string) -> Variant {
	return variant(message)
}

Unary :: enum u8 {
	ABS,
	SIGN,
	FLOOR,
	CEIL,
	ROUND,
}

// abs, sign, floor, ceil or round of `x`, by `OP`. Every value it answers is inline, holding nothing
// counted.
variant_unary :: #force_inline proc "contextless" (x: Variant, $OP: Unary) -> (out: Variant) {
	x := x
	#partial switch variant_tag(&x) {
	case .INT:
		n := variant_value(i64, &x)
		when OP == .ABS { n = scalar_absi(n) } else when OP == .SIGN { n = scalar_signi(n) }
		scalar_into(&out, .INT, n)
	case .FLOAT:
		f := variant_value(f64, &x)
		when OP == .ABS { f = scalar_absf(f) }
		else when OP == .SIGN { f = scalar_signf(f) }
		else when OP == .FLOOR { f = scalar_floorf(f) }
		else when OP == .CEIL { f = scalar_ceilf(f) }
		else { f = scalar_roundf(f) }
		scalar_into(&out, .FLOAT, f)
	case .VECTOR2: out = real_unary(&x, Vector2, .VECTOR2, OP)
	case .VECTOR3: out = real_unary(&x, Vector3, .VECTOR3, OP)
	case .VECTOR4: out = real_unary(&x, Vector4, .VECTOR4, OP)
	case .VECTOR2I: out = int_unary(&x, Vector2i, .VECTOR2I, OP)
	case .VECTOR3I: out = int_unary(&x, Vector3i, .VECTOR3I, OP)
	case .VECTOR4I: out = int_unary(&x, Vector4i, .VECTOR4I, OP)
	case: return type_error(X_TYPES_ERROR)
	}
	return
}

real_unary :: #force_inline proc "contextless" (x: ^Variant, $V: typeid, $T: gde.VariantType, $OP: Unary) -> Variant {
	v := variant_value(V, x)
	when OP == .ABS { v = v_map(v, m_abs) }
	else when OP == .SIGN { v = v_map(v, m_sign) }
	else when OP == .FLOOR { v = v_map(v, m_floor) }
	else when OP == .CEIL { v = v_map(v, m_ceil) }
	else { v = v_map(v, m_round) }
	return borrowed(T, &v)
}

// An int vector's floor, ceil and round are the vector itself.
int_unary :: #force_inline proc "contextless" (x: ^Variant, $V: typeid, $T: gde.VariantType, $OP: Unary) -> Variant {
	v := variant_value(V, x)
	when OP == .ABS { v = vi_map(v, i_abs) } else when OP == .SIGN { v = vi_map(v, i_sign) }
	return borrowed(T, &v)
}

variant_utility_abs :: proc "contextless" (x: Variant) -> Variant { return variant_unary(x, .ABS) }
variant_utility_sign :: proc "contextless" (x: Variant) -> Variant { return variant_unary(x, .SIGN) }
variant_utility_floor :: proc "contextless" (x: Variant) -> Variant { return variant_unary(x, .FLOOR) }
variant_utility_ceil :: proc "contextless" (x: Variant) -> Variant { return variant_unary(x, .CEIL) }
variant_utility_round :: proc "contextless" (x: Variant) -> Variant { return variant_unary(x, .ROUND) }

// snapped dispatches on the type of `step`: an int step gives snappedi of `x` as a float, a float
// step snappedf, a vector step the vector's own snapped.
variant_utility_snapped :: proc "contextless" (x, step: Variant) -> (out: Variant) {
	x, step := x, step
	tx, ts := variant_tag(&x), variant_tag(&step)
	if tx not_in X_TYPES { return type_error(X_TYPES_ERROR) }
	if tx != ts {
		if tx not_in NUMBER_TYPES { return }
		if ts not_in NUMBER_TYPES { return type_error(STEP_TYPES_ERROR) }
	}
	#partial switch ts {
	case .INT: scalar_into(&out, .INT, scalar_snappedi(variant_float(&x), variant_value(i64, &step)))
	case .FLOAT: scalar_into(&out, .FLOAT, scalar_snappedf(variant_float(&x), variant_value(f64, &step)))
	case .VECTOR2: out = real_snapped(&x, &step, Vector2, .VECTOR2)
	case .VECTOR3: out = real_snapped(&x, &step, Vector3, .VECTOR3)
	case .VECTOR4: out = real_snapped(&x, &step, Vector4, .VECTOR4)
	case .VECTOR2I: out = int_snapped(&x, &step, Vector2i, .VECTOR2I)
	case .VECTOR3I: out = int_snapped(&x, &step, Vector3i, .VECTOR3I)
	case .VECTOR4I: out = int_snapped(&x, &step, Vector4i, .VECTOR4I)
	}
	return
}

real_snapped :: #force_inline proc "contextless" (x, step: ^Variant, $V: typeid, $T: gde.VariantType) -> Variant {
	v := v_map2(variant_value(V, x), variant_value(V, step), m_snapped)
	return borrowed(T, &v)
}

int_snapped :: #force_inline proc "contextless" (x, step: ^Variant, $V: typeid, $T: gde.VariantType) -> Variant {
	v := vi_map2(variant_value(V, x), variant_value(V, step), i_snapped)
	return borrowed(T, &v)
}

// lerp of two ints or floats is lerpf as floats; of two vectors or Colors their lerp, of two
// Quaternions or Bases their slerp, of two transforms their interpolate_with. `to` of a type other
// than `from`'s gives NIL.
variant_utility_lerp :: proc "contextless" (from, to, weight: Variant) -> (out: Variant) {
	from, to, weight := from, to, weight
	t := variant_tag(&from)
	if t not_in FROM_TYPES { return type_error(FROM_TYPES_ERROR) }
	if variant_tag(&to) != t { return }
	w := variant_as_double(&weight)
	#partial switch t {
	case .INT, .FLOAT:
		scalar_into(&out, .FLOAT, scalar_lerpf(variant_float(&from), variant_float(&to), w))
	case .VECTOR2:
		a := variant_value(Vector2, &from)
		r := vector2_lerp(&a, variant_value(Vector2, &to), w)
		out = borrowed(.VECTOR2, &r)
	case .VECTOR3:
		a := variant_value(Vector3, &from)
		r := vector3_lerp(&a, variant_value(Vector3, &to), w)
		out = borrowed(.VECTOR3, &r)
	case .VECTOR4:
		a := variant_value(Vector4, &from)
		r := vector4_lerp(&a, variant_value(Vector4, &to), w)
		out = borrowed(.VECTOR4, &r)
	case .COLOR:
		a := variant_value(Color, &from)
		r := color_lerp(&a, variant_value(Color, &to), w)
		out = borrowed(.COLOR, &r)
	case .QUATERNION:
		a := variant_value(Quaternion, &from)
		r := quaternion_slerp(&a, variant_value(Quaternion, &to), w)
		out = borrowed(.QUATERNION, &r)
	case .BASIS:
		a := from_variant(Basis, &from)
		variant_into(&out, basis_slerp(&a, from_variant(Basis, &to), w))
	case .TRANSFORM2D:
		a := from_variant(Transform2D, &from)
		variant_into(&out, transform2d_interpolate_with(&a, from_variant(Transform2D, &to), w))
	case .TRANSFORM3D:
		a := from_variant(Transform3D, &from)
		variant_into(&out, transform3d_interpolate_with(&a, from_variant(Transform3D, &to), w))
	}
	return
}

// `v` as Variant::operator double reads it: NIL, a bool, an int or a float as its value, a String
// parsed by String.to_float, and any other type 0.
variant_as_double :: proc "contextless" (v: ^Variant) -> f64 {
	if variant_tag(v) == .STRING { return string_to_float((^String)(internal[.STRING](v))) }
	return variant_float(v)
}

// wrap of three ints is wrapi of each as a 32-bit int, as Variant::operator int reads it; of any
// other mix of ints and floats wrapf as floats. Any other type gives NIL.
variant_utility_wrap :: proc "contextless" (value, min, max: Variant) -> (out: Variant) {
	value, lo, hi := value, min, max
	t := variant_tag(&value)
	if t not_in NUMBER_TYPES || variant_tag(&lo) not_in NUMBER_TYPES || variant_tag(&hi) not_in NUMBER_TYPES { return }
	if t == .INT && variant_tag(&lo) == .INT && variant_tag(&hi) == .INT {
		low32 :: #force_inline proc "contextless" (v: ^Variant) -> i64 { return i64(i32(variant_value(i64, v))) }
		scalar_into(&out, .INT, scalar_wrapi(low32(&value), low32(&lo), low32(&hi)))
	} else {
		scalar_into(&out, .FLOAT, scalar_wrapf(variant_float(&value), variant_float(&lo), variant_float(&hi)))
	}
	return
}

// max, or min for not MAX, of ints and floats: the first argument that each later one is not above
// (below for min), as it was passed, an int and a float compared as floats. An argument of any other
// type gives NIL.
variant_extreme :: #force_inline proc "contextless" (arg1, arg2: Variant, rest: []Variant, $MAX: bool) -> Variant {
	a, b := arg1, arg2
	if variant_tag(&a) not_in NUMBER_TYPES || variant_tag(&b) not_in NUMBER_TYPES { return {} }
	for &v in rest {
		if variant_tag(&v) not_in NUMBER_TYPES { return {} }
	}
	// Whether `v` replaces `at`: two ints and floats always compare.
	moves :: #force_inline proc "contextless" (at, v: ^Variant, $MAX: bool) -> bool {
		when MAX { less, _ := array_less(at, v) } else { less, _ := array_less(v, at) }
		return less
	}
	at := &a
	if moves(at, &b, MAX) { at = &b }
	for &v in rest {
		if moves(at, &v, MAX) { at = &v }
	}
	return at^
}

variant_utility_max :: proc "contextless" (arg1, arg2: Variant, rest: ..Variant) -> Variant {
	return variant_extreme(arg1, arg2, rest, true)
}

variant_utility_min :: proc "contextless" (arg1, arg2: Variant, rest: ..Variant) -> Variant {
	return variant_extreme(arg1, arg2, rest, false)
}

// clamp of any types: `min` when `value` is below it, then `max` when what is kept is above that,
// otherwise `value`, a copy of the one kept. Ints, floats and Strings compare in house as
// `array_less` does; any other pair through the engine's `<` and `>`, and a pair those refuse gives
// NIL.
variant_utility_clamp :: proc "contextless" (value, min, max: Variant) -> Variant {
	value, lo, hi := value, min, max
	at := &value
	below, ok := array_less(at, &lo)
	if !ok { below, ok = engine_compares(.LESS, at, &lo) }
	if !ok { return {} }
	if below { at = &lo }
	above: bool
	above, ok = array_less(&hi, at)
	if !ok { above, ok = engine_compares(.GREATER, at, &hi) }
	if !ok { return {} }
	if above { at = &hi }
	return stored_copy(at)
}

// `a op b` through the engine, booleanized; false for `ok` when the two types do not take `op`.
engine_compares :: proc "contextless" (op: gde.VariantOperator, a, b: ^Variant) -> (result: bool, ok: bool) {
	r := variant_eval(op, a, b) or_return
	defer gde.variant_destroy(&r)
	return variant_booleanize(&r), true
}
