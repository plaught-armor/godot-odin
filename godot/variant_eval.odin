// The operators `variant_eval` computes in house: scalars, vectors with each other and with scalars,
// and Strings and StringNames.
// Hand-written from the engine's operator table, variant_op.cpp, and the math types' operators.
package godot

import "base:intrinsics"
import "core:c/libc"
import gde "../gdextension"

// `a op b` for two scalars, null, bool, int or float, as the engine's operator table answers it.
// False for `done` where the engine must answer: either operand of another type, an operator out
// of range, and the int cases the engine reports as an error: division or modulo by zero, a
// negative operand to a shift, and a shift of 64 or more, which x86 masks.
@(private)
scalar_evaluate :: proc "contextless" (op: gde.VariantOperator, a, b: ^Variant) -> (out: Variant, valid, done: bool) {
	ta, tb := variant_tag(a), variant_tag(b)
	if ta > .FLOAT || tb > .FLOAT || op < .EQUAL || op >= .MAX { return }
	if op <= .GREATER_EQUAL { return scalar_compare(op, a, b, ta, tb) }
	// An int and a float, or two floats, and `+ - * /`, ahead of the operator switch. INT and
	// FLOAT are 2 and 3, so one test per tag takes both.
	if op <= .DIVIDE && u32(ta) | 1 == 3 && u32(tb) | 1 == 3 && (ta == .FLOAT || tb == .FLOAT) {
		x, y := scalar_number(a, ta), scalar_number(b, tb)
		r: f64
		#partial switch op {
		case .ADD: r = x + y
		case .SUBTRACT: r = x - y
		case .MULTIPLY: r = x * y
		case: r = x / y
		}
		return variant(r), true, true
	}
	#partial switch op {
	case .NEGATE, .POSITIVE, .BIT_NEGATE, .NOT:
		return scalar_unary(op, a, ta, tb)
	case .AND, .OR, .XOR:
		if ta == .NIL && tb == .NIL && op != .OR { return {}, false, true }
		x, y := scalar_truth(a, ta), scalar_truth(b, tb)
		r := x || y if op == .OR else x && y if op == .AND else x != y
		return variant(r), true, true
	case .IN:
		return {}, false, true
	}
	if ta != .INT && ta != .FLOAT || tb != .INT && tb != .FLOAT { return {}, false, true }
	if ta == .INT && tb == .INT { return int_arithmetic(op, variant_value(i64, a), variant_value(i64, b)) }
	x, y := scalar_number(a, ta), scalar_number(b, tb)
	#partial switch op {
	case .ADD: return variant(x + y), true, true
	case .SUBTRACT: return variant(x - y), true, true
	case .MULTIPLY: return variant(x * y), true, true
	case .DIVIDE: return variant(x / y), true, true
	case .POWER: return variant(libc.pow(x, y)), true, true
	}
	return {}, false, true
}

// `a op b` past `variant_eval`'s inline paths: a String or StringName through `string_evaluate`,
// a vector the SIMD lanes left through `vector_evaluate`, and the engine for the rest. Out of line,
// so the inline paths in `variant_eval` save no more registers than they use.
@(private)
typed_evaluate :: #force_no_inline proc "contextless" (op: gde.VariantOperator, a, b: ^Variant) -> (out: Variant, ok: bool) {
	done: bool
	ta, tb := variant_tag(a), variant_tag(b)
	if text_tag(ta) || text_tag(tb) {
		if out, ok, done = string_evaluate(op, a, b); done { return }
	} else if vector_tag(ta) || vector_tag(tb) {
		if out, ok, done = vector_evaluate(op, a, b); done { return }
	}
	valid: gde.Bool
	gde.variant_evaluate(op, a, b, &out, &valid)
	return out, valid != 0
}

// `a op b` for two ints, an arithmetic or bitwise operator. The engine's int division by -1
// negates through u64 so the minimum int does not trap, and its int power is the double `pow`
// truncated as cvttsd2si truncates.
@(private)
int_arithmetic :: #force_inline proc "contextless" (op: gde.VariantOperator, a, b: i64) -> (out: Variant, valid, done: bool) {
	r: i64
	#partial switch op {
	case .ADD: r = a + b
	case .SUBTRACT: r = a - b
	case .MULTIPLY: r = a * b
	case .DIVIDE:
		if b == 0 { return }
		r = i64(-u64(a)) if b == -1 else a / b
	case .MODULE:
		if b == 0 { return }
		r = 0 if b == -1 else a % b
	case .POWER: r = truncated_i64(libc.pow(f64(a), f64(b)))
	case .SHIFT_LEFT, .SHIFT_RIGHT:
		if a < 0 || b < 0 || b >= 64 { return }
		r = a << u64(b) if op == .SHIFT_LEFT else a >> u64(b)
	case .BIT_AND: r = a & b
	case .BIT_OR: r = a | b
	case .BIT_XOR: r = a ~ b
	case: return {}, false, true
	}
	return variant(r), true, true
}

// `a op b` for two scalars and a comparison: two ints compare as ints, an int and a float as
// doubles, two bools as ints, and null equals only null. Null orders against nothing, and a bool
// neither compares nor orders against a number. Two bools take `<=` and `>=` from 4.8 on.
@(private)
scalar_compare :: #force_inline proc "contextless" (op: gde.VariantOperator, a, b: ^Variant, ta, tb: gde.VariantType) -> (out: Variant, valid, done: bool) {
	ordered := op != .EQUAL && op != .NOT_EQUAL
	if ta == .NIL || tb == .NIL {
		if ordered { return {}, false, true }
		return variant((ta == tb) == (op == .EQUAL)), true, true
	}
	if (ta == .BOOL) != (tb == .BOOL) { return {}, false, true }
	if ta == .BOOL && (op == .LESS_EQUAL || op == .GREATER_EQUAL) && !dict_48 { return {}, false, true }
	c: int
	if ta == .FLOAT || tb == .FLOAT {
		x, y := scalar_number(a, ta), scalar_number(b, tb)
		r: bool
		#partial switch op {
		case .EQUAL: r = x == y
		case .NOT_EQUAL: r = x != y
		case .LESS: r = x < y
		case .LESS_EQUAL: r = x <= y
		case .GREATER: r = x > y
		case: r = x >= y
		}
		return variant(r), true, true
	} else if ta == .BOOL {
		c = int(variant_value(u8, a) != 0) - int(variant_value(u8, b) != 0)
	} else {
		x, y := variant_value(i64, a), variant_value(i64, b)
		c = 0 if x == y else -1 if x < y else 1
	}
	r: bool
	#partial switch op {
	case .EQUAL: r = c == 0
	case .NOT_EQUAL: r = c != 0
	case .LESS: r = c < 0
	case .LESS_EQUAL: r = c <= 0
	case .GREATER: r = c > 0
	case: r = c >= 0
	}
	return variant(r), true, true
}

// `op a` for a scalar, with `tb` the type of the second operand, which must be nil.
@(private)
scalar_unary :: proc "contextless" (op: gde.VariantOperator, a: ^Variant, ta, tb: gde.VariantType) -> (out: Variant, valid, done: bool) {
	if tb != .NIL { return {}, false, true }
	if op == .NOT { return variant(!scalar_truth(a, ta)), true, true }
	if ta == .INT {
		x := variant_value(i64, a)
		r := x if op == .POSITIVE else ~x if op == .BIT_NEGATE else i64(-u64(x))
		return variant(r), true, true
	}
	if ta != .FLOAT || op == .BIT_NEGATE { return {}, false, true }
	x := variant_value(f64, a)
	return variant(x if op == .POSITIVE else -x), true, true
}

// The scalar at `v`, of type `t`, as a condition reads it: null is false, a number is true when
// not zero, so NaN is true.
@(private)
scalar_truth :: #force_inline proc "contextless" (v: ^Variant, t: gde.VariantType) -> bool {
	#partial switch t {
	case .BOOL: return variant_value(u8, v) != 0
	case .INT: return variant_value(i64, v) != 0
	case .FLOAT: return variant_value(f64, v) != 0
	}
	return false
}

// The int or float at `v`, of type `t`, as a double.
@(private)
scalar_number :: #force_inline proc "contextless" (v: ^Variant, t: gde.VariantType) -> f64 {
	if t == .INT { return f64(variant_value(i64, v)) }
	return variant_value(f64, v)
}

// The four 32-bit lanes of a vector Variant's value, past which the Variant's words are zero.
@(private)
Lanes :: #simd[4]u32

// The common vector cases on four lanes at once, whatever the vector's type: two vectors of one
// type with `+`, `-`, `*`, a float vector's `/`, the comparisons and the orderings, and a vector
// with an int or float times or, on the right, divided by it, but for an int vector divided or
// meeting a float. The lanes past the vector's components are cleared on load, so they compute
// to zero, compare equal and are cleared again in the result. False for `done` on every other
// case, which `vector_evaluate` answers.
@(private)
vector_lanes :: #force_inline proc "contextless" (op: gde.VariantOperator, a, b: ^Variant, ta, tb: gde.VariantType) -> (out: Variant, valid, done: bool) {
	t := ta if vector_tag(ta) else tb
	n := u32(2) + u32(t >= .VECTOR3) + u32(t >= .VECTOR4)
	is_float := t == .VECTOR2 || t == .VECTOR3 || t == .VECTOR4
	mask := intrinsics.simd_lanes_lt(Lanes{0, 1, 2, 3}, Lanes{n, n, n, n})
	// The vector's lanes, `b`'s for a scalar times a vector.
	x := intrinsics.simd_bit_and(lanes_of(a if t == ta else b), mask)
	r: Lanes
	if ta == tb {
		y := intrinsics.simd_bit_and(lanes_of(b), mask)
		if op >= .EQUAL && op <= .GREATER_EQUAL { return lanes_compare(op, x, y, n, is_float) }
		if is_float {
			p, q := transmute(#simd[4]f32)x, transmute(#simd[4]f32)y
			#partial switch op {
			case .ADD: r = transmute(Lanes)intrinsics.simd_add(p, q)
			case .SUBTRACT: r = transmute(Lanes)intrinsics.simd_sub(p, q)
			case .MULTIPLY: r = transmute(Lanes)intrinsics.simd_mul(p, q)
			case .DIVIDE: r = transmute(Lanes)intrinsics.simd_div(p, q)
			case: return
			}
		} else {
			#partial switch op {
			case .ADD: r = intrinsics.simd_add(x, y)
			case .SUBTRACT: r = intrinsics.simd_sub(x, y)
			case .MULTIPLY: r = intrinsics.simd_mul(x, y)
			case: return
			}
		}
	} else {
		// A vector and a scalar: times on either side, divided by on the right.
		s, ts := b, tb
		if t != ta { s, ts = a, ta }
		if ts != .INT && ts != .FLOAT || op != .MULTIPLY && (op != .DIVIDE || t != ta) { return }
		if is_float {
			k := f32(variant_value(i64, s)) if ts == .INT else f32(variant_value(f64, s))
			p := transmute(#simd[4]f32)x
			kk := #simd[4]f32{k, k, k, k}
			r = transmute(Lanes)(intrinsics.simd_mul(p, kk) if op == .MULTIPLY else intrinsics.simd_div(p, kk))
		} else {
			if ts != .INT || op != .MULTIPLY { return }
			k := u32(variant_value(i64, s))
			r = intrinsics.simd_mul(x, Lanes{k, k, k, k})
		}
	}
	w := (^[3]u64)(&out)
	w[0] = u64(u32(t))
	intrinsics.unaligned_store((^Lanes)(&w[1]), intrinsics.simd_bit_and(r, mask))
	return out, true, true
}

// The four lanes at the value of the vector Variant at `v`.
@(private)
lanes_of :: #force_inline proc "contextless" (v: ^Variant) -> Lanes {
	return intrinsics.unaligned_load((^Lanes)(&v._opaque[VARIANT_DATA_WORD]))
}

// `x op y` for two vectors of `n` components as lanes, a comparison or an ordering: the first
// unequal component among the first `n - 1` orders the vectors strictly, and the last takes the
// operator itself, as `vector_pair` compares.
@(private)
lanes_compare :: #force_inline proc "contextless" (op: gde.VariantOperator, x, y: Lanes, n: u32, is_float: bool) -> (out: Variant, valid, done: bool) {
	eq, lt, gt, le, ge: u32
	if is_float {
		p, q := transmute(#simd[4]f32)x, transmute(#simd[4]f32)y
		eq = lane_bits(intrinsics.simd_lanes_eq(p, q))
		lt = lane_bits(intrinsics.simd_lanes_lt(p, q))
		gt = lane_bits(intrinsics.simd_lanes_gt(p, q))
		le = lane_bits(intrinsics.simd_lanes_le(p, q))
		ge = lane_bits(intrinsics.simd_lanes_ge(p, q))
	} else {
		p, q := transmute(#simd[4]i32)x, transmute(#simd[4]i32)y
		eq = lane_bits(intrinsics.simd_lanes_eq(p, q))
		lt = lane_bits(intrinsics.simd_lanes_lt(p, q))
		gt = lane_bits(intrinsics.simd_lanes_gt(p, q))
		le = lane_bits(intrinsics.simd_lanes_le(p, q))
		ge = lane_bits(intrinsics.simd_lanes_ge(p, q))
	}
	if op == .EQUAL || op == .NOT_EQUAL { return variant((eq == 0b1111) == (op == .EQUAL)), true, true }
	less := op == .LESS || op == .LESS_EQUAL
	if first := ~eq & (u32(1) << (n - 1) - 1); first != 0 {
		bit := first & -first
		return variant((lt if less else gt) & bit != 0), true, true
	}
	last := u32(1) << (n - 1)
	bits: u32
	#partial switch op {
	case .LESS: bits = lt
	case .LESS_EQUAL: bits = le
	case .GREATER: bits = gt
	case: bits = ge
	}
	return variant(bits & last != 0), true, true
}

// One bit per lane of a lane comparison, lane 0 lowest.
@(private)
lane_bits :: #force_inline proc "contextless" (m: #simd[4]$T) -> u32 {
	return u32(transmute(u8)intrinsics.simd_extract_msbs(m))
}

// `a op b` where a vector, Vector2 through Vector4i, meets a vector of its own type, a scalar or
// null. False for `done` where the engine must answer: neither operand a vector, the other operand
// of another type, `.IN`, an operator out of range, and the int cases the engine reports as an
// error, a zero divisor or modulus. The slow path behind `vector_lanes`, which answers the common
// pairs inline.
@(private)
vector_evaluate :: #force_no_inline proc "contextless" (op: gde.VariantOperator, a, b: ^Variant) -> (out: Variant, valid, done: bool) {
	ta, tb := variant_tag(a), variant_tag(b)
	if op < .EQUAL || op >= .MAX || op == .IN { return }
	t := ta if vector_tag(ta) else tb
	#partial switch t {
	case .VECTOR2: return vector_op(Vector2, Vector2, op, a, b, ta, tb)
	case .VECTOR2I: return vector_op(Vector2i, Vector2, op, a, b, ta, tb)
	case .VECTOR3: return vector_op(Vector3, Vector3, op, a, b, ta, tb)
	case .VECTOR3I: return vector_op(Vector3i, Vector3, op, a, b, ta, tb)
	case .VECTOR4: return vector_op(Vector4, Vector4, op, a, b, ta, tb)
	case .VECTOR4I: return vector_op(Vector4i, Vector4, op, a, b, ta, tb)
	}
	return
}

@(private)
vector_tag :: #force_inline proc "contextless" (t: gde.VariantType) -> bool {
	#partial switch t {
	case .VECTOR2, .VECTOR2I, .VECTOR3, .VECTOR3I, .VECTOR4, .VECTOR4I: return true
	}
	return false
}

// `a op b` with `V` the vector type of one operand and `F` its float counterpart. Null equals no
// vector; a vector takes the unary operators but `.BIT_NEGATE`; two vectors of one type take the
// arithmetic and the comparisons; a scalar multiplies on either side, divides on the right and,
// for an int vector and an int, takes the modulo.
@(private)
vector_op :: proc "contextless" ($V, $F: typeid, op: gde.VariantOperator, a, b: ^Variant, ta, tb: gde.VariantType) -> (out: Variant, valid, done: bool) {
	VT := variant_type(V)
	if ta == VT && tb == VT { return vector_pair(V, op, variant_value(V, a), variant_value(V, b)) }
	if ta == .NIL || tb == .NIL {
		if op == .EQUAL || op == .NOT_EQUAL { return variant(op == .NOT_EQUAL), true, true }
		if ta == .NIL { return {}, false, true }
		return vector_unary(V, op, variant_value(V, a))
	}
	if ta == VT && tb <= .FLOAT { return vector_scalar(V, F, op, variant_value(V, a), b, tb) }
	if tb == VT && ta <= .FLOAT {
		if op != .MULTIPLY { return {}, false, true }
		return vector_scalar(V, F, op, variant_value(V, b), a, ta)
	}
	return
}

// `op x` for a vector: `.NOT` is true when every component is zero.
@(private)
vector_unary :: proc "contextless" ($V: typeid, op: gde.VariantOperator, x: V) -> (out: Variant, valid, done: bool) {
	#partial switch op {
	case .NEGATE: return variant(-x), true, true
	case .POSITIVE: return variant(x), true, true
	case .NOT:
		zero := true
		#unroll for i in 0 ..< len(V) { zero &&= x[i] == 0 }
		return variant(zero), true, true
	}
	return {}, false, true
}

// `x op y` for two vectors of one type. The components compare in order: the first unequal pair
// orders the vectors, strictly, and the last pair takes the operator itself. An int vector divides
// as the engine does, a -1 divisor negating through u32 and giving modulo 0, and leaves a zero
// divisor to the engine, which reports it.
@(private)
vector_pair :: proc "contextless" ($V: typeid, op: gde.VariantOperator, x, y: V) -> (out: Variant, valid, done: bool) {
	N :: len(V)
	#partial switch op {
	case .EQUAL, .NOT_EQUAL:
		same := true
		#unroll for i in 0 ..< N { same &&= x[i] == y[i] }
		return variant(same == (op == .EQUAL)), true, true
	case .LESS ..= .GREATER_EQUAL:
		r: bool
		less := op == .LESS || op == .LESS_EQUAL
		#unroll for i in 0 ..< N - 1 {
			if x[i] != y[i] { return variant(x[i] < y[i] if less else x[i] > y[i]), true, true }
		}
		p, q := x[N - 1], y[N - 1]
		#partial switch op {
		case .LESS: r = p < q
		case .LESS_EQUAL: r = p <= q
		case .GREATER: r = p > q
		case: r = p >= q
		}
		return variant(r), true, true
	case .ADD: return variant(x + y), true, true
	case .SUBTRACT: return variant(x - y), true, true
	case .MULTIPLY: return variant(x * y), true, true
	case .DIVIDE, .MODULE:
		when intrinsics.type_is_float(intrinsics.type_elem_type(V)) {
			if op == .DIVIDE { return variant(x / y), true, true }
		} else {
			r: V
			#unroll for i in 0 ..< N {
				if y[i] == 0 { return }
				r[i] = int_divide(op, x[i], y[i])
			}
			return variant(r), true, true
		}
	}
	return {}, false, true
}

// `x op s` for a vector and the scalar at `s`, of type `ts`. A float vector takes the scalar as
// an f32. An int vector takes an int truncated to i32, while a float turns it into its float
// counterpart `F` first. An int vector leaves a zero divisor to the engine, which reports it.
@(private)
vector_scalar :: proc "contextless" ($V, $F: typeid, op: gde.VariantOperator, x: V, s: ^Variant, ts: gde.VariantType) -> (out: Variant, valid, done: bool) {
	if ts == .NIL || ts == .BOOL { return {}, false, true }
	when intrinsics.type_is_float(intrinsics.type_elem_type(V)) {
		k := f32(variant_value(i64, s)) if ts == .INT else f32(variant_value(f64, s))
		#partial switch op {
		case .MULTIPLY: return variant(x * k), true, true
		case .DIVIDE: return variant(x / k), true, true
		}
	} else {
		if ts == .FLOAT {
			d := variant_value(f64, s)
			if op != .MULTIPLY && op != .DIVIDE { return {}, false, true }
			if op == .DIVIDE && d == 0 { return }
			f: F
			#unroll for i in 0 ..< len(V) { f[i] = f32(x[i]) }
			return variant(f * f32(d) if op == .MULTIPLY else f / f32(d)), true, true
		}
		n := variant_value(i64, s)
		k := i32(n)
		#partial switch op {
		case .MULTIPLY: return variant(x * k), true, true
		case .DIVIDE, .MODULE:
			if k == 0 { return }
			r: V
			#unroll for i in 0 ..< len(V) { r[i] = int_divide(op, x[i], k) }
			return variant(r), true, true
		}
	}
	return {}, false, true
}

// `a / b` or `a % b` for an i32 and a divisor not zero, as the engine's `division_no_overflow`
// and `modulo_no_overflow` give them: a -1 divisor negates through u32, so the minimum does not
// trap, and gives modulo 0.
@(private)
int_divide :: #force_inline proc "contextless" (op: gde.VariantOperator, a, b: i32) -> i32 {
	if b == -1 { return i32(-u32(a)) if op == .DIVIDE else 0 }
	return a / b if op == .DIVIDE else a % b
}

// `a op b` where either operand is a String or StringName, as the engine's operator table answers
// it (core/variant/variant_op.cpp): `+`, `==`, `!=` and `in` across both types, `+` giving a String
// and the rest comparing text; `<`, `<=`, `>` and `>=` only within one type, a String by its
// characters and a StringName by its interned data's address; `not`, true for the empty String and
// the empty StringName; `==` and `!=` with null constant; `in` with a Dictionary, an Array or a
// PackedStringArray looked up in place. Every other pair with a String is invalid. False for `done`
// where the engine must answer: `%`, which formats, `in` an Object, an operator out of range, a
// container lookup the in-place readers decline, and any layout not proven at load.
@(private)
string_evaluate :: proc "contextless" (op: gde.VariantOperator, a, b: ^Variant) -> (out: Variant, valid, done: bool) {
	ta, tb := variant_tag(a), variant_tag(b)
	sa, sb := text_tag(ta), text_tag(tb)
	if !sa && !sb || op < .EQUAL || op >= .MAX || sa && op == .MODULE { return }
	if !string_layout_known || !name_layout_known || !dict_layout_known { return }
	if sa && sb { return text_pair(op, a, b, ta, tb) }
	other := tb if sa else ta
	if other == .NIL {
		#partial switch op {
		case .EQUAL:     return variant(false), true, true
		case .NOT_EQUAL: return variant(true), true, true
		case .NOT:
			if !sa { break }
			if ta == .STRING { return variant(len(string_read(operand_text(a, ta))) == 0), true, true }
			return variant((^rawptr)(&a._opaque[VARIANT_DATA_WORD])^ == nil), true, true
		}
		return {}, false, true
	}
	if !sa || op != .IN { return {}, false, true }
	// `in` a container: the String or StringName as the Variant it is, looked up as `has` would.
	payload := &b._opaque[VARIANT_DATA_WORD]
	has, ok: bool
	#partial switch tb {
	case .DICTIONARY:
		has, ok = dict_stored_has((^Dictionary)(payload), a^)
	case .ARRAY:
		has, ok = array_stored_has((^Array)(payload), a^)
	case .PACKED_STRING_ARRAY:
		// A Variant holds a packed array in a PackedArrayRef its data word points at.
		if !packed_layout_known { return }
		has, ok = packed_string_array_has((^PackedStringArray)(variant_packed(b)), operand_text(a, ta)^), true
	case .OBJECT:
		return
	case:
		return {}, false, true
	}
	if !ok { return }
	return variant(has), true, true
}

@(private)
text_tag :: #force_inline proc "contextless" (t: gde.VariantType) -> bool {
	return t == .STRING || t == .STRING_NAME
}

// The text of the String or StringName Variant `v` of type `t`, borrowed from it.
@(private)
operand_text :: #force_inline proc "contextless" (v: ^Variant, t: gde.VariantType) -> ^String {
	payload := &v._opaque[VARIANT_DATA_WORD]
	return name_text((^StringName)(payload)) if t == .STRING_NAME else (^String)(payload)
}

// `a == b`, `a != b` or `a in b` for two Strings or StringNames, `text_pair`'s compare and search
// that `variant_eval` takes inline: the compare with no call in it, the search with one. False for
// `done` on every other operator and before the layouts `string_evaluate` reads are proven.
@(private)
text_equal :: #force_inline proc "contextless" (op: gde.VariantOperator, a, b: ^Variant, ta, tb: gde.VariantType) -> (out: Variant, valid, done: bool) {
	if op != .EQUAL && op != .NOT_EQUAL && op != .IN || !string_layout_known || !name_layout_known || !dict_layout_known { return }
	x, y := operand_text(a, ta), operand_text(b, tb)
	if op == .IN { return variant(string_contains(y, x^)), true, true }
	same := (^rawptr)(x)^ == (^rawptr)(y)^
	if !same {
		n := string_stored_length(x)
		same = n == string_stored_length(y) && runes_equal((^[^]rune)(x)^, (^[^]rune)(y)^, int(n))
	}
	return variant(same == (op == .EQUAL)), true, true
}

// `a op b` for two Strings or StringNames, `string_evaluate`'s pairs.
@(private)
text_pair :: #force_inline proc "contextless" (op: gde.VariantOperator, a, b: ^Variant, ta, tb: gde.VariantType) -> (out: Variant, valid, done: bool) {
	x, y := operand_text(a, ta), operand_text(b, tb)
	#partial switch op {
	case .EQUAL:     return variant(string_equal(x, y)), true, true
	case .NOT_EQUAL: return variant(!string_equal(x, y)), true, true
	case .IN:        return variant(string_contains(y, x^)), true, true
	case .ADD:       return text_concat(x, y), true, true
	case .LESS ..= .GREATER_EQUAL:
		if ta != tb { return {}, false, true }
		if ta == .STRING_NAME {
			p := (^uintptr)(&a._opaque[VARIANT_DATA_WORD])^
			q := (^uintptr)(&b._opaque[VARIANT_DATA_WORD])^
			r := p < q if op == .LESS else p <= q if op == .LESS_EQUAL else p > q if op == .GREATER else p >= q
			return variant(r), true, true
		}
		// String's `<=`, `>` and `>=` are its `<` with the operands swapped or the answer negated.
		r: bool
		#partial switch op {
		case .LESS:          r = string_less(x, y)
		case .LESS_EQUAL:    r = !string_less(y, x)
		case .GREATER:       r = string_less(y, x)
		case .GREATER_EQUAL: r = !string_less(x, y)
		}
		return variant(r), true, true
	}
	return {}, false, true
}

// The String `x + y` in a STRING Variant. An empty side gives a copy of the other, sharing its
// storage, as String's `+` does.
@(private)
text_concat :: proc "contextless" (x, y: ^String) -> (out: Variant) {
	l, r := string_read(x), string_read(y)
	s: String
	switch {
	case len(l) == 0: s = string_copy(y)
	case len(r) == 0: s = string_copy(x)
	case:
		n := len(l) + len(r)
		w := string_storage(&s, n + 1)
		copy(w[:len(l)], l)
		copy(w[len(l):n], r)
		w[n] = 0
	}
	counted_into(&out, .STRING, &s)
	return
}
