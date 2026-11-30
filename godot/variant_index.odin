// The dynamic Variant operations that need no engine state, computed in house: `v[i]` read and
// written (Variant::get_indexed and set_indexed, core/variant/variant_setget.cpp), `has_member`
// over the builtin member names, and the can_convert tables (core/variant/variant.cpp). Each
// answers what the engine would, and leaves to it only what an unproven layout or a case the
// engine checks further keeps from us.
package godot

import "core:c/libc"
import gde "../gdextension"

// What `indexed_get` and `indexed_set` did: read or wrote element `i` (HIT), found `i` out of range
// or the container read-only (OUT), found a value of the wrong type for a write or a Variant that
// takes no index (NONE), or left the whole operation to the engine (ENGINE).
@(private)
Indexed :: enum u8 { HIT, OUT, NONE, ENGINE }

// `i` counted from the end when negative, as the engine's indexed access of a sized container
// takes it; -1 when it then falls outside `0 ..< n`.
@(private)
index_wrap :: #force_inline proc "contextless" (i, n: i64) -> i64 {
	i := i
	if i < 0 { i += n }
	return i if i >= 0 && i < n else -1
}

// Element `i` of packed array `a` as the Variant the engine's getter makes: an int or a float
// widened, any other element copied. OUT when `i` is out of range, counting from the end when
// negative.
@(private)
packed_index_get :: #force_inline proc "contextless" ($E: typeid, a: rawptr, i: i64) -> (out: Variant, r: Indexed) {
	xs := packed_stored(E, a)
	k := index_wrap(i, i64(len(xs)))
	if k < 0 { return {}, .OUT }
	when E == u8 || E == i32 || E == i64 {
		variant_into(&out, i64(xs[k]))
	} else when E == f32 || E == f64 {
		variant_into(&out, f64(xs[k]))
	} else {
		variant_into(&out, xs[k])
	}
	return out, .HIT
}

// Variant::get_indexed: element `i` of `v`, a new Variant the caller destroys.
@(private)
indexed_get :: proc "contextless" (v: ^Variant, i: i64) -> (out: Variant, r: Indexed) {
	d := rawptr(&v._opaque[VARIANT_DATA_WORD])
	heap := rawptr(uintptr(v._opaque[VARIANT_DATA_WORD]))
	t := variant_tag(v)
	switch t {
	case .VECTOR2, .VECTOR3, .VECTOR4, .QUATERNION, .COLOR:
		// A builtin's components take no index from the end.
		if u64(i) >= u64(builtin_components(t)) { return {}, .OUT }
		variant_into(&out, f64(([^]f32)(d)[i]))
		return out, .HIT
	case .VECTOR2I, .VECTOR3I, .VECTOR4I:
		if u64(i) >= u64(builtin_components(t)) { return {}, .OUT }
		variant_into(&out, i64(([^]i32)(d)[i]))
		return out, .HIT
	case .TRANSFORM2D:
		if u64(i) >= 3 { return {}, .OUT }
		variant_into(&out, (^[3]Vector2)(heap)[i])
		return out, .HIT
	case .BASIS:
		// Basis::get_column: the rows' components at `i`.
		if u64(i) >= 3 { return {}, .OUT }
		rows := (^[3][3]f32)(heap)
		variant_into(&out, Vector3{rows[0][i], rows[1][i], rows[2][i]})
		return out, .HIT
	case .PROJECTION:
		if u64(i) >= 4 { return {}, .OUT }
		variant_into(&out, (^[4]Vector4)(heap)[i])
		return out, .HIT
	case .STRING:
		if !string_layout_known { return {}, .ENGINE }
		chars := string_read((^String)(d))
		k := index_wrap(i, i64(len(chars)))
		if k < 0 { return {}, .OUT }
		s := string_of_runes(chars[k:k + 1])
		variant_into(&out, s)
		destroy[.STRING](&s)
		return out, .HIT
	case .ARRAY:
		if !array_layout_known { return {}, .ENGINE }
		xs := array_stored((^Array)(d))
		k := index_wrap(i, i64(len(xs)))
		if k < 0 { return {}, .OUT }
		return stored_copy(&xs[k]), .HIT
	case .DICTIONARY:
		key: Variant
		variant_into(&key, i)
		e, ok := dict_lookup((^Dictionary)(d), &key)
		if !ok { return {}, .ENGINE }
		if e == nil { return {}, .OUT }
		return stored_copy(&e.value), .HIT
	case .PACKED_BYTE_ARRAY, .PACKED_INT32_ARRAY, .PACKED_INT64_ARRAY, .PACKED_FLOAT32_ARRAY,
	     .PACKED_FLOAT64_ARRAY, .PACKED_STRING_ARRAY, .PACKED_VECTOR2_ARRAY, .PACKED_VECTOR3_ARRAY,
	     .PACKED_COLOR_ARRAY, .PACKED_VECTOR4_ARRAY:
		if !packed_layout_known || (t == .PACKED_STRING_ARRAY && !string_layout_known) { return {}, .ENGINE }
		a := variant_packed(v)
		#partial switch t {
		case .PACKED_BYTE_ARRAY:    return packed_index_get(u8, a, i)
		case .PACKED_INT32_ARRAY:   return packed_index_get(i32, a, i)
		case .PACKED_INT64_ARRAY:   return packed_index_get(i64, a, i)
		case .PACKED_FLOAT32_ARRAY: return packed_index_get(f32, a, i)
		case .PACKED_FLOAT64_ARRAY: return packed_index_get(f64, a, i)
		case .PACKED_STRING_ARRAY:  return packed_index_get(String, a, i)
		case .PACKED_VECTOR2_ARRAY: return packed_index_get(Vector2, a, i)
		case .PACKED_VECTOR3_ARRAY: return packed_index_get(Vector3, a, i)
		case .PACKED_COLOR_ARRAY:   return packed_index_get(Color, a, i)
		case:                       return packed_index_get(Vector4, a, i)
		}
	case .NIL, .BOOL, .INT, .FLOAT, .RECT2, .RECT2I, .PLANE, .AABB, .TRANSFORM3D, .STRING_NAME,
	     .NODE_PATH, .RID, .OBJECT, .CALLABLE, .SIGNAL:
		return {}, .NONE
	case .VARIANT_MAX:
	}
	return {}, .ENGINE
}

// The components of a vector, Quaternion or Color, which `indexed_get` and `indexed_set` index.
@(private)
builtin_components :: #force_inline proc "contextless" (t: gde.VariantType) -> int {
	#partial switch t {
	case .VECTOR2, .VECTOR2I: return 2
	case .VECTOR3, .VECTOR3I: return 3
	}
	return 4
}

// The number an int or float Variant holds, as the engine's numeric setters read it; false for
// any other type.
@(private)
indexed_number :: #force_inline proc "contextless" (x: ^Variant) -> (f: f64, n: i64, ok: bool) {
	#partial switch variant_tag(x) {
	case .INT:   n = variant_value(i64, x); return f64(n), n, true
	case .FLOAT: f = variant_value(f64, x); return f, 0, true
	}
	return
}

// Element `i` of packed array `a` set to `x`, which must be of the element's type, as the
// engine's typed setter checks it: the type first, then the index.
@(private)
packed_index_put :: #force_inline proc "contextless" ($E: typeid, a: rawptr, i: i64, x: ^Variant, type: gde.VariantType) -> Indexed {
	if variant_tag(x) != type { return .NONE }
	k := index_wrap(i, packed_stored_size(a))
	if k < 0 { return .OUT }
	when E == String {
		ok := packed_stored_set(a, k, (^String)(&x._opaque[VARIANT_DATA_WORD])^)
	} else {
		ok := packed_stored_set(a, k, variant_value(E, x))
	}
	return .HIT if ok else .ENGINE
}

// `f` cut to an int32 as the engine's C++ cast does on x86, with cvttsd2si: toward zero, and the
// lowest int32 for a NaN or a value out of range, where an Odin cast is undefined. A byte takes
// the low 8 bits of that, as the compiled cast to uint8_t does.
@(private)
x86_i32 :: #force_inline proc "contextless" (f: f64) -> i32 {
	return i32(f) if f > -2147483649.0 && f < 2147483648.0 else min(i32)
}

// `x86_i32` for an int64: the lowest int64 for a NaN or a value out of range.
@(private)
x86_i64 :: #force_inline proc "contextless" (f: f64) -> i64 {
	return i64(f) if f >= -9223372036854775808.0 && f < 9223372036854775808.0 else min(i64)
}

// Element `i` of numeric packed array `a` set to the int or float `x`, cast to `E` as the engine
// casts it: the index checked first, then the type.
@(private)
packed_number_put :: #force_inline proc "contextless" ($E: typeid, a: rawptr, i: i64, x: ^Variant) -> Indexed {
	k := index_wrap(i, packed_stored_size(a))
	if k < 0 { return .OUT }
	f, n, ok := indexed_number(x)
	if !ok { return .NONE }
	stored: bool
	when E == f32 || E == f64 {
		stored = packed_stored_set(a, k, E(f) if variant_tag(x) == .FLOAT else E(n))
	} else {
		when E == i64 {
			stored = packed_stored_set(a, k, n if variant_tag(x) == .INT else x86_i64(f))
		} else {
			stored = packed_stored_set(a, k, E(n) if variant_tag(x) == .INT else E(x86_i32(f)))
		}
	}
	return .HIT if stored else .ENGINE
}

// Variant::set_indexed: element `i` of `v` set to `x`. Nothing is written unless HIT.
@(private)
indexed_set :: proc "contextless" (v: ^Variant, i: i64, x: ^Variant) -> Indexed {
	d := rawptr(&v._opaque[VARIANT_DATA_WORD])
	heap := rawptr(uintptr(v._opaque[VARIANT_DATA_WORD]))
	t := variant_tag(v)
	xt := variant_tag(x)
	switch t {
	case .VECTOR2, .VECTOR3, .VECTOR4, .QUATERNION, .COLOR:
		if u64(i) >= u64(builtin_components(t)) { return .OUT }
		f, n, ok := indexed_number(x)
		if !ok { return .NONE }
		([^]f32)(d)[i] = f32(f) if xt == .FLOAT else f32(n)
		return .HIT
	case .VECTOR2I, .VECTOR3I, .VECTOR4I:
		if u64(i) >= u64(builtin_components(t)) { return .OUT }
		f, n, ok := indexed_number(x)
		if !ok { return .NONE }
		([^]i32)(d)[i] = i32(n) if xt == .INT else x86_i32(f)
		return .HIT
	// The engine's setters for these check the value's type but do not return on a mismatch: any
	// value is stored, its data bytes read as the column type, and the write counts as valid. That
	// is kept here, bytes and all, so the two agree.
	case .TRANSFORM2D:
		if u64(i) >= 3 { return .OUT }
		(^[3]Vector2)(heap)[i] = variant_value(Vector2, x)
		return .HIT
	case .BASIS:
		if u64(i) >= 3 { return .OUT }
		c := variant_value(Vector3, x)
		rows := (^[3][3]f32)(heap)
		rows[0][i], rows[1][i], rows[2][i] = c[0], c[1], c[2]
		return .HIT
	case .PROJECTION:
		if u64(i) >= 4 { return .OUT }
		(^[4]Vector4)(heap)[i] = variant_value(Vector4, x)
		return .HIT
	case .STRING:
		if xt != .STRING { return .NONE }
		if !string_layout_known { return .ENGINE }
		s := (^String)(d)
		chars := string_read(s)
		k := index_wrap(i, i64(len(chars)))
		if k < 0 { return .OUT }
		with := string_read((^String)(&x._opaque[VARIANT_DATA_WORD]))
		// An empty String removes the character, as String::remove_at does; any other puts its first
		// character in its place, in a String of its own.
		fresh: String
		if len(with) == 0 {
			fresh = string_erase(s, k, 1)
		} else {
			fresh = string_of_runes(chars)
			string_read(&fresh)[k] = with[0]
		}
		destroy[.STRING](s)
		s^ = fresh
		return .HIT
	case .ARRAY:
		if !array_layout_known { return .ENGINE }
		a := (^Array)(d)
		if array_stored_read_only(a) { return .OUT }
		k := index_wrap(i, array_stored_size(a))
		if k < 0 { return .OUT }
		return .HIT if array_stored_set(a, k, x^) else .ENGINE
	case .DICTIONARY:
		key: Variant
		variant_into(&key, i)
		return .HIT if dict_stored_set((^Dictionary)(d), key, x^) else .ENGINE
	case .PACKED_BYTE_ARRAY, .PACKED_INT32_ARRAY, .PACKED_INT64_ARRAY, .PACKED_FLOAT32_ARRAY,
	     .PACKED_FLOAT64_ARRAY, .PACKED_STRING_ARRAY, .PACKED_VECTOR2_ARRAY, .PACKED_VECTOR3_ARRAY,
	     .PACKED_COLOR_ARRAY, .PACKED_VECTOR4_ARRAY:
		if !packed_layout_known || (t == .PACKED_STRING_ARRAY && !string_layout_known) { return .ENGINE }
		a := variant_packed(v)
		#partial switch t {
		case .PACKED_BYTE_ARRAY:    return packed_number_put(u8, a, i, x)
		case .PACKED_INT32_ARRAY:   return packed_number_put(i32, a, i, x)
		case .PACKED_INT64_ARRAY:   return packed_number_put(i64, a, i, x)
		case .PACKED_FLOAT32_ARRAY: return packed_number_put(f32, a, i, x)
		case .PACKED_FLOAT64_ARRAY: return packed_number_put(f64, a, i, x)
		case .PACKED_STRING_ARRAY:  return packed_index_put(String, a, i, x, .STRING)
		case .PACKED_VECTOR2_ARRAY: return packed_index_put(Vector2, a, i, x, .VECTOR2)
		case .PACKED_VECTOR3_ARRAY: return packed_index_put(Vector3, a, i, x, .VECTOR3)
		case .PACKED_COLOR_ARRAY:   return packed_index_put(Color, a, i, x, .COLOR)
		case:                       return packed_index_put(Vector4, a, i, x, .VECTOR4)
		}
	case .NIL, .BOOL, .INT, .FLOAT, .RECT2, .RECT2I, .PLANE, .AABB, .TRANSFORM3D, .STRING_NAME,
	     .NODE_PATH, .RID, .OBJECT, .CALLABLE, .SIGNAL:
		return .NONE
	case .VARIANT_MAX:
	}
	return .ENGINE
}

// The member names of each builtin type, as the engine registers them (variant_setget.cpp) and
// extension_api.json lists them.
@(private)
MEMBERS_XY :: [?]cstring{"x", "y"}
@(private)
MEMBERS_XYZ :: [?]cstring{"x", "y", "z"}
@(private)
MEMBERS_XYZW :: [?]cstring{"x", "y", "z", "w"}
@(private)
MEMBERS_BOX :: [?]cstring{"position", "size", "end"}
@(private)
MEMBERS_TRANSFORM2D :: [?]cstring{"x", "y", "origin"}
@(private)
MEMBERS_PLANE :: [?]cstring{"x", "y", "z", "d", "normal"}
@(private)
MEMBERS_TRANSFORM3D :: [?]cstring{"basis", "origin"}
@(private)
MEMBERS_COLOR :: [?]cstring{"r", "g", "b", "a", "r8", "g8", "b8", "a8", "h", "s", "v", "ok_hsl_h", "ok_hsl_s", "ok_hsl_l"}

// The lists above as static StringNames, made by `load_member_names`. The engine interns every
// StringName, so a name equals one of these exactly when it points at the same entry.
@(private)
Member_Names :: struct {
	xy:     [len(MEMBERS_XY)]StringName,
	xyz:    [len(MEMBERS_XYZ)]StringName,
	xyzw:   [len(MEMBERS_XYZW)]StringName,
	box:    [len(MEMBERS_BOX)]StringName,
	t2:     [len(MEMBERS_TRANSFORM2D)]StringName,
	plane:  [len(MEMBERS_PLANE)]StringName,
	t3:     [len(MEMBERS_TRANSFORM3D)]StringName,
	color:  [len(MEMBERS_COLOR)]StringName,
	loaded: bool,
}
@(private)
member_names: Member_Names

// Makes `member_names`. Static StringNames live as long as the engine, so nothing frees them.
load_member_names :: proc "contextless" () {
	load :: #force_inline proc "contextless" (out: []StringName, texts: []cstring) {
		for text, i in texts { out[i] = static_name(text) }
	}
	@(static, rodata) xy := MEMBERS_XY
	@(static, rodata) xyz := MEMBERS_XYZ
	@(static, rodata) xyzw := MEMBERS_XYZW
	@(static, rodata) box := MEMBERS_BOX
	@(static, rodata) t2 := MEMBERS_TRANSFORM2D
	@(static, rodata) plane := MEMBERS_PLANE
	@(static, rodata) t3 := MEMBERS_TRANSFORM3D
	@(static, rodata) color := MEMBERS_COLOR
	m := &member_names
	load(m.xy[:], xy[:])
	load(m.xyz[:], xyz[:])
	load(m.xyzw[:], xyzw[:])
	load(m.box[:], box[:])
	load(m.t2[:], t2[:])
	load(m.plane[:], plane[:])
	load(m.t3[:], t3[:])
	load(m.color[:], color[:])
	m.loaded = true
}

// The member of builtin type `t` that `member` names, as its position in the type's member list
// above, which is the engine's registration order; -1 when `t` has no such member. False when the
// engine answers, for an out-of-range type or before `load_member_names`.
@(private)
builtin_member :: proc "contextless" (t: gde.VariantType, member: ^StringName) -> (index: int, ok: bool) {
	m := &member_names
	if !m.loaded || t < .NIL || t >= .VARIANT_MAX { return -1, false }
	names: []StringName
	#partial switch t {
	case .VECTOR2, .VECTOR2I:                           names = m.xy[:]
	case .VECTOR3, .VECTOR3I, .BASIS:                   names = m.xyz[:]
	case .VECTOR4, .VECTOR4I, .QUATERNION, .PROJECTION: names = m.xyzw[:]
	case .RECT2, .RECT2I, .AABB:                        names = m.box[:]
	case .TRANSFORM2D:                                  names = m.t2[:]
	case .PLANE:                                        names = m.plane[:]
	case .TRANSFORM3D:                                  names = m.t3[:]
	case .COLOR:                                        names = m.color[:]
	case: return -1, true
	}
	p := (^rawptr)(member)^
	for &n, i in names {
		if (^rawptr)(&n)^ == p { return i, true }
	}
	return -1, true
}

// Variant::has_member of builtin type `t`: whether `member` names one of its members. False when
// the engine answers, as for `builtin_member`.
@(private)
builtin_has_member :: #force_inline proc "contextless" (t: gde.VariantType, member: ^StringName) -> (has, ok: bool) {
	k, known := builtin_member(t, member)
	return k >= 0, known
}

// Members past these in MEMBERS_COLOR: r8 to a8, h, s and v, then the OK HSL ones.
@(private) COLOR_R8 :: 4
@(private) COLOR_H :: 8
@(private) COLOR_OK_HSL :: 11

// The smallest and largest of a Color's r, g and b, as the engine's MIN and MAX templates pick
// them: `a < b ? a : b`, so a NaN in `b` wins and one in `a` loses.
@(private)
color_min_max :: #force_inline proc "contextless" (c: ^Color) -> (lo, hi: f32) {
	lo = c.r if c.r < c.g else c.g
	lo = lo if lo < c.b else c.b
	hi = c.r if c.r > c.g else c.g
	hi = hi if hi > c.b else c.b
	return
}

// Color::get_h, get_s and get_v, member `COLOR_H + k` for k = 0, 1 and 2.
@(private)
color_hsv_part :: proc "contextless" (c: ^Color, k: int) -> f32 {
	lo, hi := color_min_max(c)
	delta := hi - lo
	switch k {
	case 1: return delta / hi if hi != 0 else 0
	case 2: return hi
	}
	if delta == 0 { return 0 }
	h: f32
	if c.r == hi {
		h = (c.g - c.b) / delta
	} else if c.g == hi {
		h = 2 + (c.b - c.r) / delta
	} else {
		h = 4 + (c.r - c.g) / delta
	}
	h /= 6
	return h + 1 if h < 0 else h
}

// Color::get_r8 and its kind: `int32_t(CLAMP(Math::round(x * 255.0f), 0.0f, 255.0f))`, where a
// NaN passes the clamp and converts to the lowest int32.
@(private)
color_byte_of :: #force_inline proc "contextless" (x: f32) -> i32 {
	r := libc.roundf(x * 255)
	return c_to_i32(0 if r < 0 else (255 if r > 255 else r))
}

// Variant::get_named for a builtin's member `k`, as `builtin_member` finds it, into `out`. False
// when the engine computes it: the OK HSL members of a Color.
@(private)
member_get :: proc "contextless" (v: ^Variant, k: int, out: ^Variant) -> bool {
	d := rawptr(&v._opaque[VARIANT_DATA_WORD])
	heap := rawptr(uintptr(v._opaque[VARIANT_DATA_WORD]))
	#partial switch variant_tag(v) {
	case .VECTOR2, .VECTOR3, .VECTOR4, .QUATERNION:
		variant_into(out, f64(([^]f32)(d)[k]))
	case .VECTOR2I, .VECTOR3I, .VECTOR4I:
		variant_into(out, i64(([^]i32)(d)[k]))
	case .PLANE:
		// x, y, z and d sit in that order; normal is the first three.
		if k == 4 { variant_into(out, (^Vector3)(d)^) } else { variant_into(out, f64(([^]f32)(d)[k])) }
	case .COLOR:
		c := (^Color)(d)
		switch {
		case k < COLOR_R8:     variant_into(out, f64(([^]f32)(d)[k]))
		case k < COLOR_H:      variant_into(out, i64(color_byte_of(([^]f32)(d)[k - COLOR_R8])))
		case k < COLOR_OK_HSL: variant_into(out, f64(color_hsv_part(c, k - COLOR_H)))
		case:                  return false
		}
	case .RECT2:
		r := (^[2]Vector2)(d)
		variant_into(out, r[0] + r[1] if k == 2 else r[k])
	case .RECT2I:
		r := (^[2]Vector2i)(d)
		variant_into(out, r[0] + r[1] if k == 2 else r[k])
	case .AABB:
		r := (^[2]Vector3)(heap)
		variant_into(out, r[0] + r[1] if k == 2 else r[k])
	case .TRANSFORM2D:
		variant_into(out, (^[3]Vector2)(heap)[k])
	case .BASIS:
		rows := (^[3][3]f32)(heap)
		variant_into(out, Vector3{rows[0][k], rows[1][k], rows[2][k]})
	case .TRANSFORM3D:
		t := (^Transform3D)(heap)
		if k == 0 { variant_into(out, t.basis) } else { variant_into(out, t.origin) }
	case .PROJECTION:
		variant_into(out, (^[4]Vector4)(heap)[k])
	case:
		return false
	}
	return true
}

// Variant::get_named: member `name` of `v` into `out`, a new Variant the caller destroys. HIT for a
// builtin's member or a Dictionary's key; NONE, with nothing written, for a Dictionary that holds
// no such key. ENGINE for an Object's property, and for a name that is not a member, which the
// engine still answers with a Callable when it names a method.
@(private)
named_get :: proc "contextless" (v: ^Variant, name: ^StringName, out: ^Variant) -> Indexed {
	t := variant_tag(v)
	if t == .DICTIONARY {
		key := borrowed(.STRING_NAME, name)
		e, ok := dict_lookup((^Dictionary)(&v._opaque[VARIANT_DATA_WORD]), &key)
		if !ok { return .ENGINE }
		if e == nil { return .NONE }
		out^ = stored_copy(&e.value)
		return .HIT
	}
	k, known := builtin_member(t, name)
	if !known || k < 0 { return .ENGINE }
	return .HIT if member_get(v, k, out) else .ENGINE
}

// Variant::set_named for a builtin's member `k` to `x`: an int or a float for a number member,
// converted as C converts it to the member's type; the member's own type for any other, as the
// engine's setters check it. NONE, with nothing written, for a value they refuse.
@(private)
member_set :: proc "contextless" (v: ^Variant, k: int, x: ^Variant) -> Indexed {
	d := rawptr(&v._opaque[VARIANT_DATA_WORD])
	// The types held in the Variant return before the heap types read the data word as a pointer.
	// LLVM hoists that 8-byte read above a single switch, where after a 4-byte member store it
	// misses store forwarding: Color.r8 set in 4.96 ns against the engine's 4.6. Color, checked
	// ahead of the switch's jump table, sets in 3.27.
	if variant_tag(v) == .COLOR { return color_member_set((^Color)(d), k, x) }
	xt := variant_tag(x)
	f, n, number := indexed_number(x)
	#partial switch variant_tag(v) {
	case .VECTOR2, .VECTOR3, .VECTOR4, .QUATERNION:
		if !number { return .NONE }
		([^]f32)(d)[k] = f32(f) if xt == .FLOAT else f32(n)
		return .HIT
	case .VECTOR2I, .VECTOR3I, .VECTOR4I:
		if !number { return .NONE }
		([^]i32)(d)[k] = x86_i32(f) if xt == .FLOAT else i32(n)
		return .HIT
	case .PLANE:
		if k == 4 {
			if xt != .VECTOR3 { return .NONE }
			(^Vector3)(d)^ = variant_value(Vector3, x)
		} else {
			if !number { return .NONE }
			([^]f32)(d)[k] = f32(f) if xt == .FLOAT else f32(n)
		}
		return .HIT
	case .RECT2:
		if xt != .VECTOR2 { return .NONE }
		r := (^[2]Vector2)(d)
		// Rect2::set_end keeps the position and moves the far corner.
		if k == 2 { r[1] = variant_value(Vector2, x) - r[0] } else { r[k] = variant_value(Vector2, x) }
		return .HIT
	case .RECT2I:
		if xt != .VECTOR2I { return .NONE }
		r := (^[2]Vector2i)(d)
		if k == 2 { r[1] = variant_value(Vector2i, x) - r[0] } else { r[k] = variant_value(Vector2i, x) }
		return .HIT
	}
	heap := rawptr(uintptr(v._opaque[VARIANT_DATA_WORD]))
	#partial switch variant_tag(v) {
	case .AABB:
		if xt != .VECTOR3 { return .NONE }
		r := (^[2]Vector3)(heap)
		if k == 2 { r[1] = variant_value(Vector3, x) - r[0] } else { r[k] = variant_value(Vector3, x) }
	case .TRANSFORM2D:
		if xt != .VECTOR2 { return .NONE }
		(^[3]Vector2)(heap)[k] = variant_value(Vector2, x)
	case .BASIS:
		if xt != .VECTOR3 { return .NONE }
		c := variant_value(Vector3, x)
		rows := (^[3][3]f32)(heap)
		rows[0][k], rows[1][k], rows[2][k] = c[0], c[1], c[2]
	case .TRANSFORM3D:
		t := (^Transform3D)(heap)
		if k == 0 {
			if xt != .BASIS { return .NONE }
			t.basis = (^Basis)(uintptr(x._opaque[VARIANT_DATA_WORD]))^
		} else {
			if xt != .VECTOR3 { return .NONE }
			t.origin = variant_value(Vector3, x)
		}
	case .PROJECTION:
		if xt != .VECTOR4 { return .NONE }
		(^[4]Vector4)(heap)[k] = variant_value(Vector4, x)
	case:
		return .ENGINE
	}
	return .HIT
}

// A Color's member `k` set to the int or float `x`: r to a directly; r8 to a8 through
// `set_r8(int32_t)`, clamped to 0 to 255 and divided by 255; h, s and v through `set_hsv` with
// the other two read back. ENGINE for the OK HSL members.
@(private)
color_member_set :: proc "contextless" (c: ^Color, k: int, x: ^Variant) -> Indexed {
	f, n, number := indexed_number(x)
	if !number { return .NONE }
	is_float := variant_tag(x) == .FLOAT
	part := f32(f) if is_float else f32(n)
	switch {
	case k < COLOR_R8:
		([^]f32)(c)[k] = part
	case k < COLOR_H:
		b := x86_i32(f) if is_float else i32(n)
		([^]f32)(c)[k - COLOR_R8] = f32(clamp(b, 0, 255)) / 255
	case k < COLOR_OK_HSL:
		hsv := [3]f32{color_hsv_part(c, 0), color_hsv_part(c, 1), color_hsv_part(c, 2)}
		hsv[k - COLOR_H] = part
		c^ = color_from_hsv(f64(hsv[0]), f64(hsv[1]), f64(hsv[2]), f64(c.a))
	case:
		return .ENGINE
	}
	return .HIT
}

// Variant::set_named: member `name` of `v` set to `x`. HIT when written; NONE, with nothing
// written, for a value the member refuses, a name that is not a member, or a type with no members
// that is not an Object or Dictionary. ENGINE for an Object's property, and for a Dictionary that
// `dict_stored_set` leaves to the engine.
@(private)
named_set :: proc "contextless" (v: ^Variant, name: ^StringName, x: ^Variant) -> Indexed {
	t := variant_tag(v)
	#partial switch t {
	case .OBJECT:
		return .ENGINE
	case .DICTIONARY:
		key := borrowed(.STRING_NAME, name)
		return .HIT if dict_stored_set((^Dictionary)(&v._opaque[VARIANT_DATA_WORD]), key, x^) else .ENGINE
	}
	k, known := builtin_member(t, name)
	if !known { return .ENGINE }
	if k < 0 { return .NONE }
	return member_set(v, k, x)
}

// The types each type converts from under Variant::can_convert, by target. A target the engine's
// switch leaves out (NIL, PLANE, AABB, CALLABLE, SIGNAL, DICTIONARY) takes none, beyond the rules
// `variant_can_convert` applies first.
@(private)
CAN_CONVERT := #partial [gde.VariantType]bit_set[gde.VariantType; u64]{
	.BOOL = {.INT, .FLOAT, .STRING},
	.INT = {.BOOL, .FLOAT, .STRING},
	.FLOAT = {.BOOL, .INT, .STRING},
	.STRING = ~bit_set[gde.VariantType; u64]{.OBJECT},
	.VECTOR2 = {.VECTOR2I},
	.VECTOR2I = {.VECTOR2},
	.RECT2 = {.RECT2I},
	.RECT2I = {.RECT2},
	.TRANSFORM2D = {.TRANSFORM3D},
	.VECTOR3 = {.VECTOR3I},
	.VECTOR3I = {.VECTOR3},
	.VECTOR4 = {.VECTOR4I},
	.VECTOR4I = {.VECTOR4},
	.QUATERNION = {.BASIS},
	.BASIS = {.QUATERNION},
	.TRANSFORM3D = {.TRANSFORM2D, .QUATERNION, .BASIS, .PROJECTION},
	.PROJECTION = {.TRANSFORM3D},
	.COLOR = {.STRING, .INT},
	.RID = {.OBJECT},
	.STRING_NAME = {.STRING},
	.NODE_PATH = {.STRING},
	.ARRAY = PACKED_TYPES,
	.PACKED_BYTE_ARRAY = {.ARRAY},
	.PACKED_INT32_ARRAY = {.ARRAY},
	.PACKED_INT64_ARRAY = {.ARRAY},
	.PACKED_FLOAT32_ARRAY = {.ARRAY},
	.PACKED_FLOAT64_ARRAY = {.ARRAY},
	.PACKED_STRING_ARRAY = {.ARRAY},
	.PACKED_VECTOR2_ARRAY = {.ARRAY},
	.PACKED_VECTOR3_ARRAY = {.ARRAY},
	.PACKED_COLOR_ARRAY = {.ARRAY},
	.PACKED_VECTOR4_ARRAY = {.ARRAY},
}

// CAN_CONVERT for Variant::can_convert_strict, which differs only in refusing a String to a bool
// or number, and taking only a StringName or NodePath to a String.
@(private)
CAN_CONVERT_STRICT := #partial [gde.VariantType]bit_set[gde.VariantType; u64]{
	.BOOL = {.INT, .FLOAT},
	.INT = {.BOOL, .FLOAT},
	.FLOAT = {.BOOL, .INT},
	.STRING = {.NODE_PATH, .STRING_NAME},
}

@(private)
PACKED_TYPES :: bit_set[gde.VariantType; u64]{
	.PACKED_BYTE_ARRAY, .PACKED_INT32_ARRAY, .PACKED_INT64_ARRAY, .PACKED_FLOAT32_ARRAY,
	.PACKED_FLOAT64_ARRAY, .PACKED_STRING_ARRAY, .PACKED_VECTOR2_ARRAY, .PACKED_VECTOR3_ARRAY,
	.PACKED_COLOR_ARRAY, .PACKED_VECTOR4_ARRAY,
}

// Variant::can_convert, or can_convert_strict when `strict`: the same type and a null target
// always, a null source only to an Object, and otherwise the target's row. False for `ok` when a
// type is out of range, which the engine answers.
@(private)
builtin_can_convert :: #force_inline proc "contextless" (from, to: gde.VariantType, strict: bool) -> (can, ok: bool) {
	if from < .NIL || from >= .VARIANT_MAX || to < .NIL || to >= .VARIANT_MAX { return false, false }
	if from == to || to == .NIL { return true, true }
	if from == .NIL { return to == .OBJECT, true }
	if strict && to <= .STRING { return from in CAN_CONVERT_STRICT[to], true }
	return from in CAN_CONVERT[to], true
}
