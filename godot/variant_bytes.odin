#+private
package godot

import "base:intrinsics"
import gde "../gdextension"

// `var_to_bytes` and `var_to_bytes_with_objects` in house: encode_variant of core/io/marshalls.cpp,
// a size pass and then a write pass, as VariantUtilityFunctions::var_to_bytes makes its buffer.
// Each value is a little-endian u32 header, its type with flags from bit 16, then its data padded
// to 4 bytes. real_t is a 32-bit float here, so the real math types, Colors and the packed vector
// arrays are their floats in memory order, and the integer ones their 32-bit ints. An int that a
// 32-bit int holds takes 4 bytes, and a float that a 32-bit float holds exactly, any NaN aside;
// others take 8 bytes and the 64-bit flag. Text is its UTF-8 after a u32 byte count.
//
// Left to the engine, for the whole value: an Object that is not null, which the engine encodes as
// its instance id or its stored properties; a container typed with a script when objects are
// encoded in full, which takes the script's path; a character above 0x1FFFFF, which the engine's
// UTF-8 encoder reports; nesting past MAX_RECURSION_DEPTH, where the engine prints its error; and
// any value whose layout is unproven.

// The flag in a header for an int or float of 64 bits; for an Object, the flag that it is encoded
// as its instance id.
BYTES_FLAG_64 :: u32(1 << 16)

// Where a header keeps the ContainerTypeKind of a typed Array's elements or a typed Dictionary's
// keys, two bits each, and of a typed Dictionary's values.
BYTES_ELEMENT_SHIFT :: 16
BYTES_VALUE_SHIFT :: 18

// ContainerTypeKind of core/io/marshalls.cpp: a builtin type, encoded as a u32, or a class name or
// a script path, encoded as text. Without objects in full, a class or script encodes as
// EncodedObjectAsID.
Container_Kind :: enum u32 { NONE, BUILTIN, CLASS_NAME, SCRIPT }

// Variant::MAX_RECURSION_DEPTH of core/variant/variant.h: encode_variant fails, with an error, at
// a depth above it.
BYTES_MOST_DEPTH :: 1024

// The bytes encode_variant has counted, or written from `p` on the write pass.
Bytes_Out :: struct {
	p: [^]u8,
	n: int,
}

// `var_to_bytes(variable)`.
variant_utility_var_to_bytes :: proc "contextless" (variable: Variant) -> PackedByteArray {
	v := variable
	if out, ok := variant_bytes(&v, false); ok { return out }
	return engine_var_to_bytes(&v, "var_to_bytes")
}

// `var_to_bytes_with_objects(variable)`.
variant_utility_var_to_bytes_with_objects :: proc "contextless" (variable: Variant) -> PackedByteArray {
	v := variable
	if out, ok := variant_bytes(&v, true); ok { return out }
	return engine_var_to_bytes(&v, "var_to_bytes_with_objects")
}

// var_to_bytes or var_to_bytes_with_objects, `name`, through the engine. Both share their hash.
@(cold)
engine_var_to_bytes :: proc "contextless" (v: ^Variant, $name: cstring) -> (out: PackedByteArray) {
	@(static) fn: gde.PtrUtilityFunction
	if fn == nil { fn = utility_function(name, 2947269930) }
	args := [1]gde.ConstTypePtr{v}
	fn(&out, &args[0], 1)
	return
}

// The encoding of `v`, its Objects in full when `full`. False with nothing made for what the
// engine must encode.
variant_bytes :: proc "contextless" (v: ^Variant, full: bool) -> (out: PackedByteArray, ok: bool) {
	if !packed_layout_known { return }
	size: Bytes_Out
	if !bytes_put(&size, v, full, 0, false) { return }
	w := Bytes_Out{p = packed_byte_storage(&out, size.n)}
	bytes_put(&w, v, full, 0, true)
	return out, true
}

// A little-endian u32.
bytes_u32 :: #force_inline proc "contextless" (w: ^Bytes_Out, x: u32, $WRITE: bool) {
	when WRITE { (^u32le)(&w.p[w.n])^ = u32le(x) }
	w.n += 4
}

// `size` bytes from `src`.
bytes_raw :: #force_inline proc "contextless" (w: ^Bytes_Out, src: rawptr, size: int, $WRITE: bool) {
	when WRITE { if size > 0 { intrinsics.mem_copy_non_overlapping(&w.p[w.n], src, size) } }
	w.n += size
}

// Zeros up to the next multiple of 4 bytes.
bytes_pad :: #force_inline proc "contextless" (w: ^Bytes_Out, $WRITE: bool) {
	when WRITE { for i in 0 ..< -w.n & 3 { w.p[w.n + i] = 0 } }
	w.n += -w.n & 3
}

// _encode_string of String `s`: its UTF-8 byte count, the bytes, and padding. With `nul`, as a
// PackedStringArray encodes each String, a 0 byte follows the text and is counted. False for a
// character above 0x1FFFFF.
bytes_text :: proc "contextless" (w: ^Bytes_Out, s: ^String, nul: bool, $WRITE: bool) -> bool {
	chars := string_read(s)
	n := 0
	for c in chars {
		u := u32(c)
		if u > 0x1fffff { return false }
		n += 1 + int(u > 0x7f) + int(u > 0x7ff) + int(u > 0xffff)
	}
	bytes_u32(w, u32(n + int(nul)), WRITE)
	when WRITE {
		at := w.n
		for c in chars { at += utf8_put(w.p[at:], u32(c)) }
		if nul { w.p[at] = 0 }
	}
	w.n += n + int(nul)
	bytes_pad(w, WRITE)
	return true
}

// _encode_string of ASCII `s`.
bytes_ascii :: #force_inline proc "contextless" (w: ^Bytes_Out, s: string, $WRITE: bool) {
	bytes_u32(w, u32(len(s)), WRITE)
	bytes_raw(w, raw_data(s), len(s), WRITE)
	bytes_pad(w, WRITE)
}

// The ContainerTypeKind of the ContainerType at `at`: its Variant type, then its class name and its
// script, one pointer each.
container_kind :: #force_inline proc "contextless" (at: uintptr, full: bool) -> Container_Kind {
	if (^i32)(at)^ == 0 { return .NONE }
	if (^rawptr)(at + 16)^ != nil { return .SCRIPT if full else .CLASS_NAME }
	if (^rawptr)(at + 8)^ != nil { return .CLASS_NAME }
	return .BUILTIN
}

// _encode_container_type of the ContainerType at `at`. False for a script in full, which the engine
// encodes as its path.
bytes_container :: proc "contextless" (w: ^Bytes_Out, at: uintptr, full: bool, $WRITE: bool) -> bool {
	switch container_kind(at, full) {
	case .NONE:
	case .BUILTIN: bytes_u32(w, u32((^i32)(at)^), WRITE)
	case .CLASS_NAME:
		if full { return bytes_text(w, name_text((^StringName)(at + 8)), false, WRITE) }
		bytes_ascii(w, "EncodedObjectAsID", WRITE)
	case .SCRIPT: return false
	}
	return true
}

// encode_variant of `v` at `depth`: counts its bytes, and writes them too when WRITE. False for
// what the engine must encode, after which `w` is of no use.
bytes_put :: proc "contextless" (w: ^Bytes_Out, v: ^Variant, full: bool, depth: int, $WRITE: bool) -> bool {
	if depth > BYTES_MOST_DEPTH { return false }
	at := rawptr(&v._opaque[VARIANT_DATA_WORD])
	type := variant_tag(v)
	header := u32(type)
	#partial switch type {
	case .NIL, .CALLABLE:
		bytes_u32(w, header, WRITE)
	case .BOOL:
		bytes_u32(w, header, WRITE)
		bytes_u32(w, u32((^u8)(at)^ != 0), WRITE)
	case .INT:
		x := (^i64)(at)^
		if x == i64(i32(x)) {
			bytes_u32(w, header, WRITE)
			bytes_u32(w, u32(x), WRITE)
		} else {
			bytes_u32(w, header | BYTES_FLAG_64, WRITE)
			bytes_raw(w, at, 8, WRITE)
		}
	case .FLOAT:
		x := (^f64)(at)^
		f := f32(x)
		if f64(f) == x {
			bytes_u32(w, header, WRITE)
			bytes_raw(w, &f, 4, WRITE)
		} else {
			bytes_u32(w, header | BYTES_FLAG_64, WRITE)
			bytes_raw(w, at, 8, WRITE)
		}
	case .STRING:
		if !string_layout_known { return false }
		bytes_u32(w, header, WRITE)
		return bytes_text(w, (^String)(at), false, WRITE)
	case .STRING_NAME:
		if !string_layout_known || !name_layout_known { return false }
		bytes_u32(w, header, WRITE)
		return bytes_text(w, name_text((^StringName)(at)), false, WRITE)
	case .VECTOR2, .VECTOR2I:
		bytes_u32(w, header, WRITE)
		bytes_raw(w, at, 8, WRITE)
	case .VECTOR3, .VECTOR3I:
		bytes_u32(w, header, WRITE)
		bytes_raw(w, at, 12, WRITE)
	case .VECTOR4, .VECTOR4I, .RECT2, .RECT2I, .PLANE, .QUATERNION, .COLOR:
		bytes_u32(w, header, WRITE)
		bytes_raw(w, at, 16, WRITE)
	case .TRANSFORM2D, .AABB:
		bytes_u32(w, header, WRITE)
		bytes_raw(w, raw_data(variant_reals(6, v, true)), 24, WRITE)
	case .BASIS:
		bytes_u32(w, header, WRITE)
		bytes_raw(w, raw_data(variant_reals(9, v, true)), 36, WRITE)
	case .TRANSFORM3D:
		bytes_u32(w, header, WRITE)
		bytes_raw(w, raw_data(variant_reals(12, v, true)), 48, WRITE)
	case .PROJECTION:
		bytes_u32(w, header, WRITE)
		bytes_raw(w, raw_data(variant_reals(16, v, true)), 64, WRITE)
	case .RID:
		bytes_u32(w, header, WRITE)
		bytes_raw(w, at, 8, WRITE)
	case .OBJECT:
		// A null Object encodes as nil; any other is left to the engine.
		if (^rawptr)(uintptr(at) + 8)^ != nil { return false }
		bytes_u32(w, u32(gde.VariantType.NIL), WRITE)
	case .SIGNAL:
		if !callable_layout_known || !string_layout_known || !name_layout_known { return false }
		bytes_u32(w, header, WRITE)
		if !bytes_text(w, name_text((^StringName)(at)), false, WRITE) { return false }
		id := u64(signal_stored_object_id((^Signal)(at)))
		bytes_raw(w, &id, 8, WRITE)
	case .NODE_PATH:
		if !node_path_layout_known || !string_layout_known || !name_layout_known { return false }
		return bytes_node_path(w, (^NodePath)(at), WRITE)
	case .ARRAY:
		if !array_layout_known { return false }
		return bytes_array(w, (^Array)(at), full, depth, WRITE)
	case .DICTIONARY:
		if !dict_layout_known { return false }
		return bytes_dictionary(w, (^Dictionary)(at), full, depth, WRITE)
	case .PACKED_BYTE_ARRAY ..= .PACKED_VECTOR4_ARRAY:
		bytes_u32(w, header, WRITE)
		return bytes_packed(w, variant_packed(v), type, WRITE)
	case:
		return false
	}
	return true
}

// A NodePath: its name count with the top bit set, its subname count, 1 when absolute, then each
// name and subname as text.
bytes_node_path :: proc "contextless" (w: ^Bytes_Out, p: ^NodePath, $WRITE: bool) -> bool {
	names := node_path_stored_list(p, NODE_PATH_NAMES_OFFSET)
	subnames := node_path_stored_list(p, NODE_PATH_SUBNAMES_OFFSET)
	bytes_u32(w, u32(gde.VariantType.NODE_PATH), WRITE)
	bytes_u32(w, u32(len(names)) | 0x80000000, WRITE)
	bytes_u32(w, u32(len(subnames)), WRITE)
	bytes_u32(w, u32(node_path_stored_absolute(p)), WRITE)
	for &name in names { if !bytes_text(w, name_text(&name), false, WRITE) { return false } }
	for &name in subnames { if !bytes_text(w, name_text(&name), false, WRITE) { return false } }
	return true
}

// An Array: the header with its element ContainerTypeKind, the element type, the size, then each
// element. A typed Array waits on `array_same_typed_known`, which proves where its class name and
// script sit.
bytes_array :: proc "contextless" (w: ^Bytes_Out, a: ^Array, full: bool, depth: int, $WRITE: bool) -> bool {
	typed := uintptr((^rawptr)(a)^) + ARRAY_TYPED_OFFSET
	kind := container_kind(typed, full)
	if kind != .NONE && !array_same_typed_known { return false }
	bytes_u32(w, u32(gde.VariantType.ARRAY) | u32(kind) << BYTES_ELEMENT_SHIFT, WRITE)
	if !bytes_container(w, typed, full, WRITE) { return false }
	xs := array_stored(a)
	bytes_u32(w, u32(len(xs)), WRITE)
	for &x in xs { if !bytes_put(w, &x, full, depth + 1, WRITE) { return false } }
	return true
}

// A Dictionary: the header with its key and value ContainerTypeKinds, the key and value types, the
// size, then each key and value in insertion order. A typed one waits on `dict_same_typed_known`.
bytes_dictionary :: proc "contextless" (w: ^Bytes_Out, d: ^Dictionary, full: bool, depth: int, $WRITE: bool) -> bool {
	base := uintptr((^rawptr)(d)^)
	keys := container_kind(base + DICT_KEY_TYPE_OFFSET, full)
	values := container_kind(base + DICT_VALUE_TYPE_OFFSET, full)
	if (keys != .NONE || values != .NONE) && !dict_same_typed_known { return false }
	bytes_u32(w, u32(gde.VariantType.DICTIONARY) | u32(keys) << BYTES_ELEMENT_SHIFT | u32(values) << BYTES_VALUE_SHIFT, WRITE)
	if !bytes_container(w, base + DICT_KEY_TYPE_OFFSET, full, WRITE) { return false }
	if !bytes_container(w, base + DICT_VALUE_TYPE_OFFSET, full, WRITE) { return false }
	m := dict_map(d)
	bytes_u32(w, m.size, WRITE)
	el := m.head
	for _ in 0 ..< m.size {
		if !bytes_put(w, &el.key, full, depth + 1, WRITE) { return false }
		if !bytes_put(w, &el.value, full, depth + 1, WRITE) { return false }
		el = el.next
	}
	return true
}

// A packed array `p` of `type`, after its header: the size, then the elements. Bytes are padded;
// each String is text with a 0 byte.
bytes_packed :: proc "contextless" (w: ^Bytes_Out, p: rawptr, type: gde.VariantType, $WRITE: bool) -> bool {
	#partial switch type {
	case .PACKED_BYTE_ARRAY:
		xs := packed_stored(u8, p)
		bytes_u32(w, u32(len(xs)), WRITE)
		bytes_raw(w, raw_data(xs), len(xs), WRITE)
		bytes_pad(w, WRITE)
	case .PACKED_INT32_ARRAY, .PACKED_FLOAT32_ARRAY:
		xs := packed_stored(u32, p)
		bytes_u32(w, u32(len(xs)), WRITE)
		bytes_raw(w, raw_data(xs), len(xs) * 4, WRITE)
	case .PACKED_INT64_ARRAY, .PACKED_FLOAT64_ARRAY:
		xs := packed_stored(u64, p)
		bytes_u32(w, u32(len(xs)), WRITE)
		bytes_raw(w, raw_data(xs), len(xs) * 8, WRITE)
	case .PACKED_VECTOR2_ARRAY:
		xs := packed_stored(Vector2, p)
		bytes_u32(w, u32(len(xs)), WRITE)
		bytes_raw(w, raw_data(xs), len(xs) * 8, WRITE)
	case .PACKED_VECTOR3_ARRAY:
		xs := packed_stored(Vector3, p)
		bytes_u32(w, u32(len(xs)), WRITE)
		bytes_raw(w, raw_data(xs), len(xs) * 12, WRITE)
	case .PACKED_VECTOR4_ARRAY, .PACKED_COLOR_ARRAY:
		xs := packed_stored([4]f32, p)
		bytes_u32(w, u32(len(xs)), WRITE)
		bytes_raw(w, raw_data(xs), len(xs) * 16, WRITE)
	case .PACKED_STRING_ARRAY:
		if !string_layout_known { return false }
		xs := packed_stored(String, p)
		bytes_u32(w, u32(len(xs)), WRITE)
		for &x in xs { if !bytes_text(w, &x, true, WRITE) { return false } }
	case:
		return false
	}
	return true
}
