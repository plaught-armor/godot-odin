package godot

import gde "../gdextension"

// Variant::recursive_hash of core/variant/variant.cpp for the types `variant_stored_hash` keeps out
// of its inline switch: the math types but Vector2 and Vector3, Color, NodePath, Callable, Signal
// and the packed arrays. None of them holds a Variant, so none recurses. The engine gives 0 for the
// types it does not hash, Objects aside. False where the engine must answer: a custom Callable, which hashes itself,
// and a type whose storage the layout checks have not cleared.

// HASH_MURMUR3_SEED of core/templates/hashfuncs.h.
@(private)
MURMUR3_SEED :: u32(0x7F07C65)

// hash_murmur3_one_float of core/templates/hashfuncs.cpp: -0 hashes as 0 and every NaN as the
// quiet NaN.
@(private)
murmur3_one_float :: #force_inline proc "contextless" (x: f32, seed: u32, c1: u32 = 0xcc9e2d51) -> u32 {
	bits := transmute(u32)x
	if x == 0 { bits = 0 } else if x != x { bits = 0x7fc00000 }
	return murmur3_one_32_by(bits, seed, c1)
}

// `murmur3_one_float` of the float whose bits are `bits`, its zero and NaN folded by integer
// selects in place of float compares.
@(private)
murmur3_one_float_bits :: #force_inline proc "contextless" (bits: u32, seed: u32) -> u32 {
	mag := bits & 0x7fff_ffff
	bits := 0 if mag == 0 else bits
	bits = 0x7fc00000 if mag > 0x7f800000 else bits
	return murmur3_one_32(bits, seed)
}

// The hash of Vector2 or Vector3 `v`, for `variant_hash`. A lone Variant's words sit in general
// registers, where the float compares of `murmur3_one_float` cost a move to a vector register and
// two branches each: a Vector3 hashed in 4.94 ns against the engine's 4.02. Array elements keep
// `variant_stored_hash`'s compares, as loaded from memory: there the selects, which LLVM's SLP
// pass moves to vector registers, cost an Array of 8 Vector2s 4 ns.
@(private)
vector_variant_hash :: #force_inline proc "contextless" (v: ^Variant) -> u32 {
	xy := (^u64)(&v._opaque[VARIANT_DATA_WORD])^
	h := murmur3_one_float_bits(u32(xy >> 32), murmur3_one_float_bits(u32(xy), MURMUR3_SEED))
	if variant_tag(v) == .VECTOR3 { h = murmur3_one_float_bits(u32(v._opaque[VARIANT_DATA_WORD + 1]), h) }
	return fmix32(h)
}

// hash_murmur3_one_double of core/templates/hashfuncs.cpp from `seed`, as `murmur3_one_double`
// hashes from the default seed.
@(private)
murmur3_one_double_from :: #force_inline proc "contextless" (x: f64, seed: u32) -> u32 {
	bits := transmute(u64)x
	if x == 0 { bits = 0 } else if x != x { bits = 0x7ff8000000000000 }
	return murmur3_one_32(u32(bits >> 32), murmur3_one_32(u32(bits), seed))
}

// The murmur3 chain over `xs` from the seed with each float through `murmur3_one_float`, as the
// hash of every real math type and Color takes its components in memory order, without fmix32.
@(private, enable_target_feature = HASH_TUNING)
reals_chain :: proc "contextless" (xs: []f32) -> u32 {
	h := MURMUR3_SEED
	c1 := murmur_c1
	for x in xs { h = murmur3_one_float(x, h, c1) }
	return h
}

// The hash of an integer vector or Rect2i: its components as u32 through murmur3, then fmix32.
@(private, enable_target_feature = HASH_TUNING)
ints_hash :: proc "contextless" (xs: []i32) -> u32 {
	h := MURMUR3_SEED
	c1 := murmur_c1
	for x in xs { h = murmur3_one_32_by(u32(x), h, c1) }
	return fmix32(h)
}

// hash_murmur3_buffer of core/templates/hashfuncs.cpp from the seed: 4-byte blocks, then the tail,
// then the length and fmix32. Kept out of line: one copy of the block loop, which LLVM aligns.
// Four blocks per pass: one at a time, 64 bytes hashed in 12.9 ns against the engine's 12.1, and
// four in 11.9.
@(private, enable_target_feature = HASH_TUNING)
murmur3_buffer :: #force_no_inline proc "contextless" (data: []u8) -> u32 #no_bounds_check {
	h := MURMUR3_SEED
	c1 := murmur_c1
	p := raw_data(data)
	end := p[len(data) &~ 3:]
	wide := p[len(data) &~ 15:]
	for ; p < wide; p = p[16:] {
		h = murmur3_one_32_by(u32((^u32le)(p)^), h, c1)
		h = murmur3_one_32_by(u32((^u32le)(p[4:])^), h, c1)
		h = murmur3_one_32_by(u32((^u32le)(p[8:])^), h, c1)
		h = murmur3_one_32_by(u32((^u32le)(p[12:])^), h, c1)
	}
	for ; p < end; p = p[4:] { h = murmur3_one_32_by(u32((^u32le)(p)^), h, c1) }
	k: u32
	switch len(data) & 3 {
	case 3: k ~= u32(p[2]) << 16; fallthrough
	case 2: k ~= u32(p[1]) << 8; fallthrough
	case 1:
		k ~= u32(p[0])
		k *= 0xcc9e2d51
		k = (k << 15) | (k >> 17)
		k *= 0x1b873593
		h ~= k
	}
	h ~= u32(len(data))
	return fmix32(h)
}

// The hash of a packed byte, int32 or int64 array of `size` bytes at `p`: hash_murmur3_one_64(0)
// when empty, which skips fmix32, else `murmur3_buffer`.
@(private)
packed_bytes_hash :: #force_inline proc "contextless" (p: rawptr, size: int) -> u32 {
	if size == 0 { return murmur3_one_32(0, murmur3_one_32(0, MURMUR3_SEED)) }
	return murmur3_buffer(([^]u8)(p)[:size])
}

// The size in bytes and the data of packed byte, int32 or int64 array Variant `v`, the arrays that
// hash with `packed_bytes_hash`; false for any other type or before the packed layout checks have
// passed. `variant_hash` takes these before its other paths: through the out-of-line
// `variant_other_hash`, 64 bytes hashed in 15.7 ns against the engine's 12.4, and straight from
// here in 13.
@(private)
variant_hashed_bytes :: #force_inline proc "contextless" (v: ^Variant) -> (p: rawptr, size: int, ok: bool) {
	if !packed_layout_known { return }
	a := variant_packed(v)
	#partial switch variant_tag(v) {
	case .PACKED_BYTE_ARRAY:
		xs := packed_stored(u8, a)
		return raw_data(xs), len(xs), true
	case .PACKED_INT32_ARRAY:
		xs := packed_stored(i32, a)
		return raw_data(xs), len(xs) * 4, true
	case .PACKED_INT64_ARRAY:
		xs := packed_stored(i64, a)
		return raw_data(xs), len(xs) * 8, true
	}
	return
}

// The hash of a packed array of real vectors or Colors, `xs` their components: the seed when
// empty, else the chain and fmix32.
@(private)
packed_reals_hash :: #force_inline proc "contextless" (xs: []f32) -> u32 {
	if len(xs) == 0 { return MURMUR3_SEED }
	return fmix32(reals_chain(xs))
}

// The djb2 of String `s` continued from `h`, as String::hash takes a concatenation; `stopped`
// when it met a 0, where String::hash ends. Only when `string_layout_known`.
@(private)
djb2_more :: proc "contextless" (h: u32, s: ^String) -> (out: u32, stopped: bool) {
	out = h
	p := ([^]u32)((^rawptr)(s)^)
	if p == nil { return }
	for i in 0 ..< string_stored_length(s) {
		if p[i] == 0 { return out, true }
		out = out * 33 + p[i]
	}
	return
}

// The djb2 of the names of `list` joined with `sep`: the hash of the StringName that NodePath's
// get_concatenated_names or get_concatenated_subnames makes. Only when `name_layout_known`.
@(private)
names_djb2 :: proc "contextless" (list: []StringName, sep: u32) -> u32 {
	h := u32(5381)
	for &name, i in list {
		if i > 0 { h = h * 33 + sep }
		stopped: bool
		h, stopped = djb2_more(h, name_text(&name))
		if stopped { break }
	}
	return h
}

// NodePath::hash of `p`: the cached hash when filled, else `node_path_fill_hash`. False before the
// layout checks that read it have passed.
@(private)
node_path_full_hash :: #force_inline proc "contextless" (p: ^NodePath) -> (u32, bool) {
	if !node_path_layout_known { return 0, false }
	if h, ok := node_path_stored_hash(p); ok { return h, true }
	return node_path_fill_hash(p)
}

// NodePath::_update_hash_cache of core/string/node_path.cpp on non-empty `p`: the hash of the pair
// of its concatenated names and subnames, inverted for a relative path, stored in its cache and
// returned, as the engine's NodePath::hash fills the cache on first use. False before the layout
// checks for names and Strings have passed. Only when `node_path_layout_known`.
@(private, cold)
node_path_fill_hash :: proc "contextless" (p: ^NodePath) -> (u32, bool) {
	if !name_layout_known || !string_layout_known { return 0, false }
	h1 := names_djb2(node_path_stored_list(p, NODE_PATH_NAMES_OFFSET), '/')
	h2 := names_djb2(node_path_stored_list(p, NODE_PATH_SUBNAMES_OFFSET), ':')
	h := hash_one_u64(u64(h1) << 32 | u64(h2))
	if !node_path_stored_absolute(p) { h = ~h }
	data := (^rawptr)(p)^
	(^u32)(uintptr(data) + NODE_PATH_HASH_OFFSET)^ = h
	(^u8)(uintptr(data) + NODE_PATH_HASH_VALID_OFFSET)^ = 1
	return h, true
}

// The hash of a packed array Variant `v` of `type`.
@(private, enable_target_feature = HASH_TUNING)
packed_variant_hash :: proc "contextless" (v: ^Variant, type: gde.VariantType) -> (h: u32, ok: bool) {
	p := variant_packed(v) if packed_layout_known else internal[type](v)
	ok = true
	#partial switch type {
	case .PACKED_BYTE_ARRAY:
		xs := packed_read_byte((^PackedByteArray)(p))
		h = packed_bytes_hash(raw_data(xs), len(xs))
	case .PACKED_INT32_ARRAY:
		xs := packed_read_int32((^PackedInt32Array)(p))
		h = packed_bytes_hash(raw_data(xs), len(xs) * 4)
	case .PACKED_INT64_ARRAY:
		xs := packed_read_int64((^PackedInt64Array)(p))
		h = packed_bytes_hash(raw_data(xs), len(xs) * 8)
	case .PACKED_FLOAT32_ARRAY:
		xs := packed_read_float32((^PackedFloat32Array)(p))
		h = murmur3_one_float(0, MURMUR3_SEED) if len(xs) == 0 else fmix32(reals_chain(xs))
	case .PACKED_FLOAT64_ARRAY:
		xs := packed_read_float64((^PackedFloat64Array)(p))
		if len(xs) == 0 { return murmur3_one_double_from(0, MURMUR3_SEED), true }
		h = MURMUR3_SEED
		for x in xs { h = murmur3_one_double_from(x, h) }
		h = fmix32(h)
	case .PACKED_STRING_ARRAY:
		if !string_layout_known { return 0, false }
		xs := packed_read_string((^PackedStringArray)(p))
		h = MURMUR3_SEED
		c1 := murmur_c1
		for &x in xs { h = murmur3_one_32_by(string_djb2(&x), h, c1) }
		if len(xs) > 0 { h = fmix32(h) }
	case .PACKED_VECTOR2_ARRAY:
		xs := packed_read_vector2((^PackedVector2Array)(p))
		h = packed_reals_hash(([^]f32)(raw_data(xs))[:len(xs) * 2])
	case .PACKED_VECTOR3_ARRAY:
		xs := packed_read_vector3((^PackedVector3Array)(p))
		h = packed_reals_hash(([^]f32)(raw_data(xs))[:len(xs) * 3])
	case .PACKED_VECTOR4_ARRAY:
		xs := packed_read_vector4((^PackedVector4Array)(p))
		h = packed_reals_hash(([^]f32)(raw_data(xs))[:len(xs) * 4])
	case .PACKED_COLOR_ARRAY:
		xs := packed_read_color((^PackedColorArray)(p))
		h = packed_reals_hash(([^]f32)(raw_data(xs))[:len(xs) * 4])
	case:
		ok = false
	}
	return
}

// Variant::recursive_hash of `x` for every type outside `variant_stored_hash`'s inline switch.
// Kept out of line, as the inline switch sits in the container hash loops.
@(private, enable_target_feature = HASH_TUNING)
variant_other_hash :: proc "contextless" (x: ^Variant) -> (u32, bool) {
	at := rawptr(&x._opaque[VARIANT_DATA_WORD])
	type := variant_tag(x)
	#partial switch type {
	case .VECTOR4, .RECT2, .PLANE, .QUATERNION: return fmix32(reals_chain(variant_reals(4, x, false))), true
	case .COLOR: return fmix32(reals_chain((^[4]f32)(at)[:])), true
	case .VECTOR2I: return ints_hash((^[2]i32)(at)[:]), true
	case .VECTOR3I: return ints_hash((^[3]i32)(at)[:]), true
	case .VECTOR4I, .RECT2I: return ints_hash((^[4]i32)(at)[:]), true
	case .TRANSFORM2D, .AABB: return fmix32(reals_chain(variant_reals(6, x, true))), true
	case .BASIS: return fmix32(reals_chain(variant_reals(9, x, true))), true
	case .TRANSFORM3D: return fmix32(reals_chain(variant_reals(12, x, true))), true
	case .PROJECTION: return fmix32(reals_chain(variant_reals(16, x, true))), true
	case .NODE_PATH: return node_path_full_hash((^NodePath)(at))
	case .CALLABLE:
		if !callable_hash_known { return 0, false }
		h, ok := callable_stored_hash((^Callable)(at))
		return u32(h), ok
	case .SIGNAL:
		if !callable_layout_known || !dict_layout_known { return 0, false }
		id := u64(signal_stored_object_id((^Signal)(at)))
		h := name_stored_hash((^StringName)(at))
		return murmur3_one_32(u32(id >> 32), murmur3_one_32(u32(id), h)), true
	case .PACKED_BYTE_ARRAY ..= .PACKED_VECTOR4_ARRAY:
		return packed_variant_hash(x, type)
	}
	return 0, false
}

// GDScript's `hash(variable)`, computed in house where `variant_hash` can. Out of line under
// HASH_TUNING: inlined, the caller's tuning rotates by `shld`, and a Vector3 hashed in 4.27 ns
// against 3.35 here and the engine's 4.02.
@(enable_target_feature = HASH_TUNING)
variant_utility_hash :: #force_no_inline proc "contextless" (variable: Variant) -> i64 {
	v := variable
	return variant_hash(&v)
}
