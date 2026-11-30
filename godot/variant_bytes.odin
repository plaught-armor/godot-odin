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

// `bytes_to_var` and `bytes_to_var_with_objects` in house: decode_variant of core/io/marshalls.cpp
// read back, each value its header and then its data, as `variant_bytes` writes them. Math types
// with the 64-bit flag hold doubles, which become the 32-bit real_t; Colors are always 32-bit.
// Text stops at its first 0 byte, as String::append_utf8 stops. A packed byte array counts its
// padding to 4 bytes even past the end of the buffer, as the engine's used size does, so a value
// after it in a container reads from there. Bytes after the value are ignored.
//
// Left to the engine, for the whole buffer: any buffer it rejects, where it prints its error and
// returns nil; text that is not strict UTF-8 or that starts with a byte order mark; an Object other
// than a null one, which it builds as an EncodedObjectAsID or instantiates; a typed container of
// Objects with elements, or whose type is a script in full; an element, key or value of a typed
// container that is not exactly its type, which the engine converts or rejects; a NodePath in the
// obsolete format; nesting past MAX_RECURSION_DEPTH; and any value whose layout is unproven.

// The bytes decode_variant reads, from `at`. `at` may pass the end after a packed byte array's
// padding, and every read after that fails.
Bytes_In :: struct {
	p: []u8,
	at: int,
}

// `bytes_to_var(bytes)`.
variant_utility_bytes_to_var :: proc "contextless" (bytes: PackedByteArray) -> Variant {
	b := bytes
	if out, ok := variant_unbytes(&b, false); ok { return out }
	return engine_bytes_to_var(&b, "bytes_to_var")
}

// `bytes_to_var_with_objects(bytes)`.
variant_utility_bytes_to_var_with_objects :: proc "contextless" (bytes: PackedByteArray) -> Variant {
	b := bytes
	if out, ok := variant_unbytes(&b, true); ok { return out }
	return engine_bytes_to_var(&b, "bytes_to_var_with_objects")
}

// bytes_to_var or bytes_to_var_with_objects, `name`, through the engine. Both share their hash.
@(cold)
engine_bytes_to_var :: proc "contextless" (b: ^PackedByteArray, $name: cstring) -> (out: Variant) {
	@(static) fn: gde.PtrUtilityFunction
	if fn == nil { fn = utility_function(name, 4249819452) }
	args := [1]gde.ConstTypePtr{b}
	fn(&out, &args[0], 1)
	return
}

// The value the bytes of `b` encode, its Objects in full when `full`. False with nothing made for
// what the engine must decode.
variant_unbytes :: proc "contextless" (b: ^PackedByteArray, full: bool) -> (out: Variant, ok: bool) {
	if !packed_layout_known || !string_layout_known || !name_layout_known || !callable_layout_known ||
	   !node_path_layout_known || !array_layout_known || !array_private_known || !array_same_typed_known ||
	   !dict_layout_known || !dict_private_known || !dict_same_typed_known { return }
	r := Bytes_In{p = packed_stored(u8, b)}
	ok = unbytes_put(&r, &out, full, 0)
	return
}

// The bytes left to read; below 0 past the end.
unbytes_left :: #force_inline proc "contextless" (r: ^Bytes_In) -> int {
	return len(r.p) - r.at
}

// A little-endian u32.
unbytes_u32 :: #force_inline proc "contextless" (r: ^Bytes_In) -> (x: u32, ok: bool) {
	if unbytes_left(r) < 4 { return }
	x = u32((^u32le)(&raw_data(r.p)[r.at])^)
	r.at += 4
	return x, true
}

// A little-endian u64.
unbytes_u64 :: #force_inline proc "contextless" (r: ^Bytes_In) -> (x: u64, ok: bool) {
	if unbytes_left(r) < 8 { return }
	x = u64((^u64le)(&raw_data(r.p)[r.at])^)
	r.at += 8
	return x, true
}

// _decode_string: a byte count, that many bytes of UTF-8, and padding to 4 bytes. The text stops
// at its first 0 byte. False, with nothing made, where the engine fails or prints an error, and
// for a byte order mark, which it skips.
unbytes_text :: proc "contextless" (r: ^Bytes_In) -> (s: String, ok: bool) {
	n := int(i32(unbytes_u32(r) or_return))
	if n < 0 || n + (-n & 3) > unbytes_left(r) { return }
	s = utf8_text_until(r.p[r.at:][:n], true) or_return
	r.at += n + (-n & 3)
	return s, true
}

// Gives up StringName `n`.
unbytes_drop_name :: #force_inline proc "contextless" (n: ^StringName) {
	if !name_release(n) { destroy[.STRING_NAME](n) }
}

// `n` reals into `dst`: doubles when `wide`, which become 32-bit floats, else 32-bit floats.
unbytes_reals :: proc "contextless" (r: ^Bytes_In, dst: []f32, wide: bool) -> bool {
	size := len(dst) * (8 if wide else 4)
	if unbytes_left(r) < size { return false }
	src := raw_data(r.p)[r.at:]
	if wide {
		for &x, i in dst { x = f32((^f64le)(&src[i * 8])^) }
	} else {
		intrinsics.mem_copy_non_overlapping(raw_data(dst), src, size)
	}
	r.at += size
	return true
}

// The reals decode_variant reads for each real math type, inline in a Variant up to 4 and on the
// heap above.
UNBYTES_REALS := #partial [gde.VariantType]int {
	.VECTOR2 = 2, .RECT2 = 4, .VECTOR3 = 3, .TRANSFORM2D = 6, .VECTOR4 = 4, .PLANE = 4,
	.QUATERNION = 4, .AABB = 6, .BASIS = 9, .TRANSFORM3D = 12, .PROJECTION = 16,
}

// The 32-bit words decode_variant reads for each integer math type and Color, inline in a Variant.
UNBYTES_WORDS := #partial [gde.VariantType]int {
	.VECTOR2I = 2, .RECT2I = 4, .VECTOR3I = 3, .VECTOR4I = 4, .COLOR = 4,
}

// decode_variant into `out`, all zero bits, at `depth`. False, with `out` still holding nothing,
// for what the engine must decode.
unbytes_put :: proc "contextless" (r: ^Bytes_In, out: ^Variant, full: bool, depth: int) -> bool {
	if depth > BYTES_MOST_DEPTH { return false }
	header := unbytes_u32(r) or_return
	if header & 0xff >= u32(gde.VariantType.VARIANT_MAX) { return false }
	type := gde.VariantType(header & 0xff)
	wide := header & BYTES_FLAG_64 != 0
	at := rawptr(&out._opaque[VARIANT_DATA_WORD])
	switch type {
	case .NIL:
	case .BOOL:
		x := unbytes_u32(r) or_return
		scalar_into(out, .BOOL, u8(x != 0))
	case .INT:
		if wide {
			scalar_into(out, .INT, i64(unbytes_u64(r) or_return))
		} else {
			scalar_into(out, .INT, i64(i32(unbytes_u32(r) or_return)))
		}
	case .FLOAT:
		if wide {
			scalar_into(out, .FLOAT, transmute(f64)(unbytes_u64(r) or_return))
		} else {
			scalar_into(out, .FLOAT, f64(transmute(f32)(unbytes_u32(r) or_return)))
		}
	case .STRING:
		s := unbytes_text(r) or_return
		counted_into(out, .STRING, &s)
	case .STRING_NAME:
		s := unbytes_text(r) or_return
		n := name_from_text(&s)
		string_release(&s)
		counted_into(out, .STRING_NAME, &n)
	case .VECTOR2, .RECT2, .VECTOR3, .VECTOR4, .PLANE, .QUATERNION:
		unbytes_reals(r, ([^]f32)(at)[:UNBYTES_REALS[type]], wide) or_return
		(^u32)(out)^ = u32(type)
	case .TRANSFORM2D, .AABB, .BASIS, .TRANSFORM3D, .PROJECTION:
		buf: [16]f32
		unbytes_reals(r, buf[:UNBYTES_REALS[type]], wide) or_return
		from_type[type](out, &buf)
	case .VECTOR2I, .RECT2I, .VECTOR3I, .VECTOR4I, .COLOR:
		size := UNBYTES_WORDS[type] * 4
		if unbytes_left(r) < size { return false }
		intrinsics.mem_copy_non_overlapping(at, &raw_data(r.p)[r.at], size)
		r.at += size
		(^u32)(out)^ = u32(type)
	case .RID:
		scalar_into(out, .RID, unbytes_u64(r) or_return)
	case .CALLABLE:
		(^u32)(out)^ = u32(type)
	case .SIGNAL:
		s := unbytes_text(r) or_return
		n := name_from_text(&s)
		string_release(&s)
		id, ok := unbytes_u64(r)
		if !ok {
			unbytes_drop_name(&n)
			return false
		}
		(^u32)(out)^ = u32(type)
		(^StringName)(at)^ = n
		out._opaque[VARIANT_DATA_WORD + 1] = id
	case .OBJECT:
		// Only a null Object: an id of 0, or in full a class name that is empty.
		if wide {
			if (unbytes_u64(r) or_return) != 0 { return false }
		} else {
			if !full { return false }
			s := unbytes_text(r) or_return
			empty := len(string_read(&s)) == 0
			string_release(&s)
			if !empty { return false }
		}
		(^u32)(out)^ = u32(type)
	case .NODE_PATH:
		return unbytes_node_path(r, out)
	case .DICTIONARY:
		return unbytes_dictionary(r, out, header, full, depth)
	case .ARRAY:
		return unbytes_array(r, out, header, full, depth)
	case .PACKED_BYTE_ARRAY ..= .PACKED_VECTOR4_ARRAY:
		return unbytes_packed(r, out, type, wide)
	case .VARIANT_MAX:
		return false
	}
	return true
}

// A NodePath: its name count with the top bit set, its subname count and its flags, then each name
// and subname as text, built as NodePath(names, subnames, absolute) builds it: the empty path for
// no names, no subnames and a relative path, otherwise new data of reference count 1, as
// `node_path_parsed` makes it. False for the old format, which the engine rejects, and the
// obsolete one, flagged 2.
unbytes_node_path :: proc "contextless" (r: ^Bytes_In, out: ^Variant) -> bool {
	names := unbytes_u32(r) or_return
	if names & 0x80000000 == 0 { return false }
	names &= 0x7fffffff
	subnames := unbytes_u32(r) or_return
	flags := unbytes_u32(r) or_return
	if flags & 2 != 0 || (i64(names) + i64(subnames)) * 4 > i64(unbytes_left(r)) { return false }
	absolute := flags & 1 != 0
	if names == 0 && subnames == 0 && !absolute {
		out^ = {}
		(^u32)(out)^ = u32(gde.VariantType.NODE_PATH)
		return true
	}
	data := static_alloc(NODE_PATH_DATA_SIZE)
	if data == nil { return false }
	intrinsics.mem_zero(data, NODE_PATH_DATA_SIZE)
	(^u32)(data)^ = 1
	(^bool)(uintptr(data) + NODE_PATH_ABSOLUTE_OFFSET)^ = absolute
	p: NodePath
	(^rawptr)(&p)^ = data
	lists := [2][^]StringName{
		node_path_list_storage(data, NODE_PATH_NAMES_OFFSET, int(names)),
		node_path_list_storage(data, NODE_PATH_SUBNAMES_OFFSET, int(subnames)),
	}
	counts := [2]u32{names, subnames}
	for w, k in lists { for i in 0 ..< counts[k] { w[i] = {} } }
	for w, k in lists {
		for i in 0 ..< counts[k] {
			s, ok := unbytes_text(r)
			if !ok {
				destroy[.NODE_PATH](&p)
				return false
			}
			w[i] = name_from_text(&s)
			string_release(&s)
		}
	}
	counted_into(out, .NODE_PATH, &p)
	return true
}

// _decode_container_type for ContainerTypeKind `kind`: the type, and for OBJECT its class name,
// which holds its own reference: EncodedObjectAsID unless objects are decoded in full. False for
// what the engine must decode: a type out of range or bad text, where it fails, and a script in
// full, which it loads.
unbytes_container :: proc "contextless" (r: ^Bytes_In, kind: u32, full: bool) -> (t: gde.VariantType, class: StringName, ok: bool) {
	@(static) as_id: StringName
	switch Container_Kind(kind) {
	case .NONE:
		return .NIL, {}, true
	case .BUILTIN:
		x := unbytes_u32(r) or_return
		if x >= u32(gde.VariantType.VARIANT_MAX) { return }
		t = gde.VariantType(x)
		if t != .OBJECT || full { return t, {}, true }
	case .CLASS_NAME, .SCRIPT:
		s := unbytes_text(r) or_return
		if full && Container_Kind(kind) == .CLASS_NAME {
			class = name_from_text(&s)
			string_release(&s)
			return .OBJECT, class, true
		}
		string_release(&s)
		if full { return }
	}
	if as_id == {} { as_id = static_name("EncodedObjectAsID") }
	return .OBJECT, name_ref(&as_id), true
}

// An Array: the header's ContainerTypeKind, its element type, the size with its top bit ignored,
// then each element, its storage sized to them. Typed with set_typed when its type is not NIL.
unbytes_array :: proc "contextless" (r: ^Bytes_In, out: ^Variant, header: u32, full: bool, depth: int) -> bool {
	t, class := unbytes_container(r, header >> BYTES_ELEMENT_SHIFT & 3, full) or_return
	count, ok := unbytes_u32(r)
	count &= 0x7fffffff
	// Each element takes at least 4 bytes.
	if !ok || i64(count) * 4 > i64(unbytes_left(r)) || (t == .OBJECT && count > 0) {
		unbytes_drop_name(&class)
		return false
	}
	a: Array
	a, ok = array_blank(t, array_untyped_where if t == .NIL else array_typed_where)
	if !ok {
		unbytes_drop_name(&class)
		return false
	}
	p := uintptr((^rawptr)(&a)^)
	(^StringName)(p + ARRAY_TYPED_OFFSET + 8)^ = class
	if count > 0 {
		slot := (^rawptr)(p + ARRAY_DATA_OFFSET)
		h := cow_realloc(slot, i64(count), size_of(Variant))
		if h == nil {
			destroy[.ARRAY](&a)
			return false
		}
		xs := ([^]Variant)(slot^)
		for i in 0 ..< i64(count) {
			xs[i] = {}
			if !unbytes_put(r, &xs[i], full, depth + 1) {
				destroy[.ARRAY](&a)
				return false
			}
			h[2] = i + 1
			if t != .NIL && variant_tag(&xs[i]) != t {
				destroy[.ARRAY](&a)
				return false
			}
		}
	}
	counted_into(out, .ARRAY, &a)
	return true
}

// A Dictionary: the header's ContainerTypeKinds, its key and value types, the size with its top
// bit ignored, then each key and value, set as `dict[key] = value` sets them. Typed with set_typed
// when either type is not NIL.
unbytes_dictionary :: proc "contextless" (r: ^Bytes_In, out: ^Variant, header: u32, full: bool, depth: int) -> bool {
	kt, key_class := unbytes_container(r, header >> BYTES_ELEMENT_SHIFT & 3, full) or_return
	vt, value_class, ok := unbytes_container(r, header >> BYTES_VALUE_SHIFT & 3, full)
	count: u32
	if ok { count, ok = unbytes_u32(r) }
	count &= 0x7fffffff
	// Each key and value takes at least 4 bytes.
	d: Dictionary
	if ok && i64(count) * 8 <= i64(unbytes_left(r)) && ((kt != .OBJECT && vt != .OBJECT) || count == 0) {
		d, ok = dict_blank(kt, vt, dict_untyped_where if kt == .NIL && vt == .NIL else dict_typed_where)
	} else {
		ok = false
	}
	if !ok {
		unbytes_drop_name(&key_class)
		unbytes_drop_name(&value_class)
		return false
	}
	p := uintptr((^rawptr)(&d)^)
	(^StringName)(p + DICT_KEY_TYPE_OFFSET + 8)^ = key_class
	(^StringName)(p + DICT_VALUE_TYPE_OFFSET + 8)^ = value_class
	for _ in 0 ..< count {
		key, value: Variant
		ok = unbytes_put(r, &key, full, depth + 1)
		ok = ok && unbytes_put(r, &value, full, depth + 1)
		ok = ok && (kt == .NIL || variant_tag(&key) == kt) && (vt == .NIL || variant_tag(&value) == vt)
		ok = ok && dict_stored_set(&d, key, value)
		stored_release(&key)
		stored_release(&value)
		if !ok {
			destroy[.DICTIONARY](&d)
			return false
		}
	}
	counted_into(out, .DICTIONARY, &d)
	return true
}

// A packed array of `type` after its header: the size, then the elements. Bytes count their
// padding; each String is text; the vector arrays hold doubles when `wide`, which become 32-bit
// floats.
unbytes_packed :: proc "contextless" (r: ^Bytes_In, out: ^Variant, type: gde.VariantType, wide: bool) -> bool {
	n := int(i32(unbytes_u32(r) or_return))
	a: [2]u64
	#partial switch type {
	case .PACKED_BYTE_ARRAY:
		if n < 0 || n > unbytes_left(r) { return false }
		if n > 0 { intrinsics.mem_copy_non_overlapping(packed_storage(u8, &a, n), &raw_data(r.p)[r.at], n) }
		r.at += n + (-n & 3)
	case .PACKED_INT32_ARRAY, .PACKED_FLOAT32_ARRAY: unbytes_flat(r, &a, n, u32, 1, false) or_return
	case .PACKED_INT64_ARRAY, .PACKED_FLOAT64_ARRAY: unbytes_flat(r, &a, n, u64, 1, false) or_return
	case .PACKED_VECTOR2_ARRAY: unbytes_flat(r, &a, n, Vector2, 2, wide) or_return
	case .PACKED_VECTOR3_ARRAY: unbytes_flat(r, &a, n, Vector3, 3, wide) or_return
	case .PACKED_VECTOR4_ARRAY: unbytes_flat(r, &a, n, [4]f32, 4, wide) or_return
	case .PACKED_COLOR_ARRAY: unbytes_flat(r, &a, n, [4]f32, 4, false) or_return
	case .PACKED_STRING_ARRAY:
		// A count below 0 is the empty array. Each String takes at least 4 bytes.
		if n > 0 {
			if n * 4 > unbytes_left(r) { return false }
			w := packed_storage(String, &a, n)
			intrinsics.mem_zero(w, n * size_of(String))
			for i in 0 ..< n {
				ok: bool
				w[i], ok = unbytes_text(r)
				if !ok {
					destroy[type](&a)
					return false
				}
			}
		}
	}
	from_type[type](out, &a)
	destroy[type](&a)
	return true
}

// `n` elements of `E` into packed array `a`: `C` doubles each when `wide`, which become 32-bit
// floats, else `E` as its bytes.
unbytes_flat :: proc "contextless" (r: ^Bytes_In, a: rawptr, n: int, $E: typeid, $C: int, wide: bool) -> bool {
	size := C * 8 if wide else size_of(E)
	if n < 0 || n * size > unbytes_left(r) { return false }
	if n == 0 { return true }
	w := packed_storage(E, a, n)
	if wide {
		unbytes_reals(r, ([^]f32)(w)[:n * C], true) or_return
	} else {
		intrinsics.mem_copy_non_overlapping(w, &raw_data(r.p)[r.at], n * size)
		r.at += n * size
	}
	return true
}
