#+private
package godot

// The scalar @GlobalScope math functions, in house: each `utility_<name>` in
// godot/gen_utility.odin forwards to `scalar_<name>` here (tools/odin_bindgen.py
// UTILITY_IN_HOUSE) instead of calling the engine's utility function. Each follows
// VariantUtilityFunctions in core/variant/variant_utility.cpp and Math:: in
// core/math/math_funcs.h and math_funcs.cpp of Godot 4.7-stable, which 4.8 keeps: the same
// double operations in the same order, and the same C library calls, which the engine links
// from the host's libm.
//
// Three engine behaviours are written out where Odin's own operation differs:
// - A double to integer conversion follows x86-64's cvttsd2si, the minimum integer for NaN or
//   a value out of range (`truncated_i64`, `i_of_double`), where Odin's is undefined.
// - The constants the engine folds in double precision (pi / 180, the decibel factors) are
//   written by their bits, as the engine's compiler rounds them.
// - `posmod` by zero logs the engine's ERR_FAIL_COND_V_MSG error and returns 0.
//
// Two differ on purpose: `posmod` and `wrapi` of the lowest int64 by -1 give 0 where the
// engine's division traps and the engine dies, and a NaN result may carry a different sign bit
// (4.7's abs clears the sign of a NaN and 4.8's keeps it).

import "base:intrinsics"
import "core:c/libc"
import gde "../gdextension"

SCALAR_PI :: f64(0h400921FB54442D18)
SCALAR_TAU :: f64(0h401921FB54442D18)
SCALAR_HALF_PI :: f64(0h3FF921FB54442D18)
// PI / 180.0 and 180.0 / PI, each rounded once.
SCALAR_DEG_TO_RAD :: f64(0h3F91DF46A2529D39)
SCALAR_RAD_TO_DEG :: f64(0h404CA5DC1A63C1F8)
// 8.6858896380650365530225783783321 and 0.11512925464970228420089957273422.
SCALAR_LINEAR_TO_DB :: f64(0h40215F2CED384F29)
SCALAR_DB_TO_LINEAR :: f64(0h3FBD791C5F888822)
// CMP_EPSILON, 0.00001.
SCALAR_EPSILON :: f64(0h3EE4F8B588E368F1)

// Math::step_decimals's table: 0.9999, 0.09999 and so on to 0.0000000009999.
@(rodata) SCALAR_STEP_DECIMALS := [10]f64 {
	0h3FEFFF2E48E8A71E, 0h3FB998F1D3ED527E, 0h3F847A5B0FF10ECB, 0h3F5061E273273F09,
	0h3F1A36371EA531A8, 0h3EE4F82C188427BA, 0h3EB0C689AD36862E, 0h3E7AD742AEBDA37D,
	0h3E457902256482CB, 0h3E112D9B511D356F,
}

// Math::abs, with the sign bit cleared as 4.7's std::abs does.
scalar_abs :: #force_inline proc "contextless" (x: f64) -> f64 {
	return transmute(f64)(transmute(u64)x & 0x7FFF_FFFF_FFFF_FFFF)
}

// SIGN: 1, -1, or 0 for zero and NaN.
scalar_sign :: #force_inline proc "contextless" (x: f64) -> f64 {
	return 1 if x > 0 else (-1 if x < 0 else 0)
}

// CLAMP: `lo` when below it, then `hi` when above it, else `x`, so a NaN `x` stays.
scalar_clamp :: #force_inline proc "contextless" (x, lo, hi: $T) -> T {
	return lo if x < lo else (hi if x > hi else x)
}

scalar_sin :: #force_inline proc "contextless" (x: f64) -> f64 { return libc.sin(x) }
scalar_cos :: #force_inline proc "contextless" (x: f64) -> f64 { return libc.cos(x) }
scalar_tan :: #force_inline proc "contextless" (x: f64) -> f64 { return libc.tan(x) }
scalar_sinh :: #force_inline proc "contextless" (x: f64) -> f64 { return libc.sinh(x) }
scalar_cosh :: #force_inline proc "contextless" (x: f64) -> f64 { return libc.cosh(x) }
scalar_tanh :: #force_inline proc "contextless" (x: f64) -> f64 { return libc.tanh(x) }
scalar_atan :: #force_inline proc "contextless" (x: f64) -> f64 { return libc.atan(x) }
scalar_atan2 :: #force_inline proc "contextless" (y, x: f64) -> f64 { return libc.atan2(y, x) }
scalar_asinh :: #force_inline proc "contextless" (x: f64) -> f64 { return libc.asinh(x) }
scalar_sqrt :: #force_inline proc "contextless" (x: f64) -> f64 { return libc.sqrt(x) }
scalar_fmod :: #force_inline proc "contextless" (x, y: f64) -> f64 { return libc.fmod(x, y) }
scalar_pow :: #force_inline proc "contextless" (x, y: f64) -> f64 { return libc.pow(x, y) }
scalar_log :: #force_inline proc "contextless" (x: f64) -> f64 { return libc.log(x) }
scalar_exp :: #force_inline proc "contextless" (x: f64) -> f64 { return libc.exp(x) }
scalar_floorf :: #force_inline proc "contextless" (x: f64) -> f64 { return libc.floor(x) }
scalar_ceilf :: #force_inline proc "contextless" (x: f64) -> f64 { return libc.ceil(x) }
scalar_roundf :: #force_inline proc "contextless" (x: f64) -> f64 { return libc.round(x) }
scalar_floori :: #force_inline proc "contextless" (x: f64) -> i64 { return truncated_i64(libc.floor(x)) }
scalar_ceili :: #force_inline proc "contextless" (x: f64) -> i64 { return truncated_i64(libc.ceil(x)) }
scalar_roundi :: #force_inline proc "contextless" (x: f64) -> i64 { return truncated_i64(libc.round(x)) }

// The inverse functions clamp their argument to the domain, as Math:: does.
scalar_asin :: #force_inline proc "contextless" (x: f64) -> f64 {
	return -SCALAR_HALF_PI if x < -1 else (SCALAR_HALF_PI if x > 1 else libc.asin(x))
}
scalar_acos :: #force_inline proc "contextless" (x: f64) -> f64 {
	return SCALAR_PI if x < -1 else (0 if x > 1 else libc.acos(x))
}
scalar_acosh :: #force_inline proc "contextless" (x: f64) -> f64 {
	return 0 if x < 1 else libc.acosh(x)
}
scalar_atanh :: #force_inline proc "contextless" (x: f64) -> f64 {
	return -libc.HUGE_VAL if x <= -1 else (libc.HUGE_VAL if x >= 1 else libc.atanh(x))
}

// fmod moved into the divisor's sign; adding 0.0 turns a -0 into +0.
scalar_fposmod :: #force_inline proc "contextless" (x, y: f64) -> f64 {
	v := libc.fmod(x, y)
	if (v < 0 && y > 0) || (v > 0 && y < 0) { v += y }
	v += 0.0
	return v
}

scalar_posmod :: #force_inline proc "contextless" (x, y: i64) -> i64 {
	if y == 0 {
		posmod_by_zero_error()
		return 0
	}
	if y == -1 { return 0 }
	v := x % y
	if (v < 0 && y > 0) || (v > 0 && y < 0) { v += y }
	return v
}

// The error Math::posmod's ERR_FAIL_COND_V_MSG logs for a zero divisor.
@(cold) posmod_by_zero_error :: proc "contextless" () {
	gde.print_error_with_message("Condition \"p_y == 0\" is true. Returning: 0",
		"Division by zero in posmod is undefined. Returning 0 as fallback.", "posmod", #file, #line, 1)
}

scalar_absf :: #force_inline proc "contextless" (x: f64) -> f64 { return scalar_abs(x) }
scalar_absi :: #force_inline proc "contextless" (x: i64) -> i64 { return x if x > 0 else -x }
scalar_signf :: #force_inline proc "contextless" (x: f64) -> f64 { return scalar_sign(x) }
scalar_signi :: #force_inline proc "contextless" (x: i64) -> i64 { return 1 if x > 0 else (-1 if x < 0 else 0) }

scalar_snappedf :: #force_inline proc "contextless" (x, step: f64) -> f64 {
	return libc.floor(x / step + 0.5) * step if step != 0 else x
}
// The int step widens to double, and the double result truncates back.
scalar_snappedi :: #force_inline proc "contextless" (x: f64, step: i64) -> i64 {
	return truncated_i64(scalar_snappedf(x, f64(step)))
}

scalar_is_nan :: #force_inline proc "contextless" (x: f64) -> bool { return x != x }
scalar_is_inf :: #force_inline proc "contextless" (x: f64) -> bool { return scalar_abs(x) == libc.HUGE_VAL }
scalar_is_finite :: #force_inline proc "contextless" (x: f64) -> bool { return x == x && scalar_abs(x) != libc.HUGE_VAL }
scalar_is_zero_approx :: #force_inline proc "contextless" (x: f64) -> bool { return scalar_abs(x) < SCALAR_EPSILON }

// Exact equality first, for infinities, then a tolerance of epsilon scaled by `a`, at least epsilon.
scalar_is_equal_approx :: #force_inline proc "contextless" (a, b: f64) -> bool {
	if a == b { return true }
	tolerance := SCALAR_EPSILON * scalar_abs(a)
	if tolerance < SCALAR_EPSILON { tolerance = SCALAR_EPSILON }
	return scalar_abs(a - b) < tolerance
}

scalar_ease :: proc "contextless" (x, c: f64) -> f64 {
	x := x
	if x < 0 {
		x = 0
	} else if x > 1.0 {
		x = 1.0
	}
	if c > 0 {
		return 1.0 - libc.pow(1.0 - x, 1.0 / c) if c < 1.0 else libc.pow(x, c)
	}
	if c < 0 {
		if x < 0.5 { return libc.pow(x * 2.0, -c) * 0.5 }
		return (1.0 - libc.pow(1.0 - (x - 0.5) * 2.0, -c)) * 0.5 + 0.5
	}
	return 0
}

// The fraction left after the engine's (int) cast, a 32-bit truncation, checked against the table.
scalar_step_decimals :: proc "contextless" (step: f64) -> i64 {
	a := scalar_abs(step)
	decs := a - f64(i_of_double(a))
	for d, i in SCALAR_STEP_DECIMALS {
		if decs >= d { return i64(i) }
	}
	return 0
}

scalar_lerpf :: #force_inline proc "contextless" (from, to, weight: f64) -> f64 {
	return from + (to - from) * weight
}

scalar_cubic_interpolate :: #force_inline proc "contextless" (from, to, pre, post, weight: f64) -> f64 {
	w2 := weight * weight
	return 0.5 * ((from * 2.0) + (-pre + to) * weight + (2.0 * pre - 5.0 * from + 4.0 * to - post) * w2 +
		(-pre + 3.0 * from - 3.0 * to + post) * (w2 * weight))
}

// Barry-Goldman, as Math::cubic_interpolate_in_time.
scalar_cubic_interpolate_in_time :: proc "contextless" (from, to, pre, post, weight, to_t, pre_t, post_t: f64) -> f64 {
	t := scalar_lerpf(0.0, to_t, weight)
	a1 := scalar_lerpf(pre, from, 0.0 if pre_t == 0 else (t - pre_t) / -pre_t)
	a2 := scalar_lerpf(from, to, 0.5 if to_t == 0 else t / to_t)
	a3 := scalar_lerpf(to, post, 1.0 if post_t - to_t == 0 else (t - to_t) / (post_t - to_t))
	b1 := scalar_lerpf(a1, a2, 0.0 if to_t - pre_t == 0 else (t - pre_t) / (to_t - pre_t))
	b2 := scalar_lerpf(a2, a3, 1.0 if post_t == 0 else t / post_t)
	return scalar_lerpf(b1, b2, 0.5 if to_t == 0 else t / to_t)
}

// The four angles each brought within a turn of the one before, as the angle forms of
// Math::cubic_interpolate do.
scalar_unwrap_angles :: #force_inline proc "contextless" (from, to, pre, post: f64) -> (f, t, a, b: f64) {
	f = libc.fmod(from, SCALAR_TAU)
	pre_diff := libc.fmod(pre - f, SCALAR_TAU)
	a = f + libc.fmod(2.0 * pre_diff, SCALAR_TAU) - pre_diff
	to_diff := libc.fmod(to - f, SCALAR_TAU)
	t = f + libc.fmod(2.0 * to_diff, SCALAR_TAU) - to_diff
	post_diff := libc.fmod(post - t, SCALAR_TAU)
	b = t + libc.fmod(2.0 * post_diff, SCALAR_TAU) - post_diff
	return
}

scalar_cubic_interpolate_angle :: proc "contextless" (from, to, pre, post, weight: f64) -> f64 {
	f, t, a, b := scalar_unwrap_angles(from, to, pre, post)
	return scalar_cubic_interpolate(f, t, a, b, weight)
}

scalar_cubic_interpolate_angle_in_time :: proc "contextless" (from, to, pre, post, weight, to_t, pre_t, post_t: f64) -> f64 {
	f, t, a, b := scalar_unwrap_angles(from, to, pre, post)
	return scalar_cubic_interpolate_in_time(f, t, a, b, weight, to_t, pre_t, post_t)
}

scalar_bezier_interpolate :: #force_inline proc "contextless" (start, control_1, control_2, end, t: f64) -> f64 {
	omt := 1.0 - t
	omt2 := omt * omt
	omt3 := omt2 * omt
	t2 := t * t
	t3 := t2 * t
	return start * omt3 + control_1 * omt2 * t * 3.0 + control_2 * omt * t2 * 3.0 + end * t3
}

scalar_bezier_derivative :: #force_inline proc "contextless" (start, control_1, control_2, end, t: f64) -> f64 {
	omt := 1.0 - t
	omt2 := omt * omt
	t2 := t * t
	return (control_1 - start) * 3.0 * omt2 + (control_2 - control_1) * 6.0 * omt * t + (end - control_2) * 3.0 * t2
}

scalar_angle_difference :: #force_inline proc "contextless" (from, to: f64) -> f64 {
	d := libc.fmod(to - from, SCALAR_TAU)
	return libc.fmod(2.0 * d, SCALAR_TAU) - d
}

scalar_lerp_angle :: #force_inline proc "contextless" (from, to, weight: f64) -> f64 {
	return from + scalar_angle_difference(from, to) * weight
}

scalar_inverse_lerp :: #force_inline proc "contextless" (from, to, value: f64) -> f64 {
	return (value - from) / (to - from)
}

scalar_remap :: #force_inline proc "contextless" (value, istart, istop, ostart, ostop: f64) -> f64 {
	return scalar_lerpf(ostart, ostop, scalar_inverse_lerp(istart, istop, value))
}

scalar_smoothstep :: #force_inline proc "contextless" (from, to, x: f64) -> f64 {
	if scalar_is_equal_approx(from, to) {
		if from <= to { return 0.0 if x <= from else 1.0 }
		return 1.0 if x <= to else 0.0
	}
	s := scalar_clamp((x - from) / (to - from), 0.0, 1.0)
	return s * s * (3.0 - 2.0 * s)
}

scalar_move_toward :: #force_inline proc "contextless" (from, to, delta: f64) -> f64 {
	return to if scalar_abs(to - from) <= delta else from + scalar_sign(to - from) * delta
}

// A negative delta moves no further than pi away from `to`.
scalar_rotate_toward :: #force_inline proc "contextless" (from, to, delta: f64) -> f64 {
	difference := scalar_angle_difference(from, to)
	abs_difference := scalar_abs(difference)
	return from + scalar_clamp(delta, abs_difference - SCALAR_PI, abs_difference) * (1.0 if difference >= 0.0 else -1.0)
}

scalar_deg_to_rad :: #force_inline proc "contextless" (deg: f64) -> f64 { return deg * SCALAR_DEG_TO_RAD }
scalar_rad_to_deg :: #force_inline proc "contextless" (rad: f64) -> f64 { return rad * SCALAR_RAD_TO_DEG }
scalar_linear_to_db :: #force_inline proc "contextless" (lin: f64) -> f64 { return libc.log(lin) * SCALAR_LINEAR_TO_DB }
scalar_db_to_linear :: #force_inline proc "contextless" (db: f64) -> f64 { return libc.exp(db * SCALAR_DB_TO_LINEAR) }

// A range of -1 gives 0 with no division, where the engine's traps on the lowest int64.
//
// The engine takes ((r + range) % range) for the remainder r = (value - lo) % range, a second
// division. Since |r| < |range|, that is r + range when r is nonzero with the sign opposite to
// range's, and r otherwise; the division stays only where r + range wraps, which keeps the
// engine's result there too.
scalar_wrapi :: #force_inline proc "contextless" (value, lo, hi: i64) -> i64 {
	range := hi - lo
	if range == 0 { return lo }
	if range == -1 { return lo }
	r := (value - lo) % range
	t, wrapped := intrinsics.overflow_add(r, range)
	if wrapped { return lo + t % range }
	return lo + (t if r != 0 && (r < 0) != (range < 0) else r)
}

scalar_wrapf :: #force_inline proc "contextless" (value, lo, hi: f64) -> f64 {
	range := hi - lo
	if scalar_is_zero_approx(range) { return lo }
	result := value - (range * libc.floor((value - lo) / range))
	if scalar_is_equal_approx(result, hi) { return lo }
	return result
}

scalar_pingpong :: #force_inline proc "contextless" (value, length: f64) -> f64 {
	if length == 0.0 { return 0.0 }
	q := (value - length) / (length * 2.0)
	fract := q - libc.floor(q)
	return scalar_abs(fract * length * 2.0 - length)
}

scalar_maxi :: #force_inline proc "contextless" (a, b: i64) -> i64 { return a if a > b else b }
scalar_maxf :: #force_inline proc "contextless" (a, b: f64) -> f64 { return a if a > b else b }
scalar_mini :: #force_inline proc "contextless" (a, b: i64) -> i64 { return a if a < b else b }
scalar_minf :: #force_inline proc "contextless" (a, b: f64) -> f64 { return a if a < b else b }
scalar_clampi :: #force_inline proc "contextless" (value, lo, hi: i64) -> i64 { return scalar_clamp(value, lo, hi) }
scalar_clampf :: #force_inline proc "contextless" (value, lo, hi: f64) -> f64 { return scalar_clamp(value, lo, hi) }

// The next power of two at or above `value` as an unsigned 64-bit number: 0 and anything above
// 2^63 give 0.
scalar_nearest_po2 :: #force_inline proc "contextless" (value: i64) -> i64 {
	n := u64(value) - 1
	n |= n >> 1
	n |= n >> 2
	n |= n >> 4
	n |= n >> 8
	n |= n >> 16
	n |= n >> 32
	return i64(n + 1)
}
