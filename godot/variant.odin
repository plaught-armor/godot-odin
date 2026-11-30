// Odin values in and out of Variants and ptrcall slots, chosen by the Odin type at compile time.
// Hand-written; the class registration in class.odin builds its call paths from these.
package godot

import "base:intrinsics"
import "core:c/libc"
import gde "../gdextension"

// Variant <-> typed value conversions, fetched once by `load_variants` for every Variant type.
to_type: [gde.VariantType]gde.TypeFromVariantConstructorFunc
from_type: [gde.VariantType]gde.VariantFromTypeConstructorFunc
make_empty: [gde.VariantType]gde.PtrConstructor
destroy: [gde.VariantType]gde.PtrDestructor
copy_from: [gde.VariantType]gde.PtrConstructor
internal: [gde.VariantType]gde.VariantGetInternalPtrFunc

// Where a Variant keeps a String or StringName: past the 8 bytes of the type tag and padding.
// `check_string_layout` and `check_name_layout` prove it for each.
@(private)
VARIANT_DATA_OFFSET :: 8
// The word of `Variant._opaque` that starts at VARIANT_DATA_OFFSET.
@(private)
VARIANT_DATA_WORD :: VARIANT_DATA_OFFSET / 8

// True on a release engine, where Memory::alloc_static, realloc_static and free_static without
// padding are bare `malloc`, `realloc` and `free`: there `static_alloc`, `static_realloc` and
// `static_free` call libc themselves. A debug or editor build pads each block with its size and
// counts it in the static memory usage, which no API lets an extension add to, so there they call
// `mem_alloc2`, `mem_realloc2` and `mem_free2`. Either way the engine frees the blocks as its own.
// `load_variants` sets it from OS.is_debug_build.
@(private)
libc_static: bool

// `n` bytes as Memory::alloc_static allocates them without padding, the way `memnew`, `memalloc`
// and CowData do. Nil when the allocator fails.
@(private)
static_alloc :: #force_inline proc "contextless" (n: uint) -> rawptr {
	return libc.malloc(n) if libc_static else gde.mem_alloc2(n, gde.Bool(0))
}

// Block `p`, from `static_alloc` or the engine, resized to `n` bytes above 0 as
// Memory::realloc_static resizes it without padding. Nil, with `p` kept, when the allocator fails.
@(private)
static_realloc :: #force_inline proc "contextless" (p: rawptr, n: uint) -> rawptr {
	return libc.realloc(p, n) if libc_static else gde.mem_realloc2(p, n, gde.Bool(0))
}

// Frees `p`, from `static_alloc` or the engine, as Memory::free_static does without padding.
@(private)
static_free :: #force_inline proc "contextless" (p: rawptr) {
	if libc_static { libc.free(p) } else { gde.mem_free2(p, gde.Bool(0)) }
}

// Fills the conversion tables. Called once at load, before any class registers.
load_variants :: proc "contextless" () {
	for type in gde.VariantType {
		if type == .NIL || type == .VARIANT_MAX { continue }
		to_type[type] = gde.get_variant_to_type_constructor(type)
		from_type[type] = gde.get_variant_from_type_constructor(type)
		make_empty[type] = gde.variant_get_ptr_constructor(type, 0)
		destroy[type] = gde.variant_get_ptr_destructor(type)
		copy_from[type] = gde.variant_get_ptr_constructor(type, 1)
		internal[type] = gde.variant_get_ptr_internal_getter(type)
	}
	engine_name_from_text = gde.variant_get_ptr_constructor(.STRING_NAME, 2)
	debug := os_is_debug_build(os_singleton())
	libc_static = !debug
	murmur_c1 = 0xcc9e2d51
	load_compression()
	check_borrow_layout()
	check_string_layout()
	check_name_layout()
	check_packed_layout()
	check_array_layout()
	check_dict_layout()
	check_node_path_layout()
	check_callable_layout()
	report_unproven()
	load_lifetimes()
	load_query_keys()
	math_checks = debug
}

// The engine's StringName destructor, which `name_destroyed` hands the last reference of a
// StringName to.
@(private)
engine_name_destroy: gde.PtrDestructor

// Points the String, StringName, NodePath, packed array, Array and Dictionary entries of
// `make_empty`, `copy_from` and `destroy` at the in-house lifetimes, so every caller of the tables
// skips the engine call. Runs after
// `report_unproven`, which stops the process unless both layouts are proven, as the layout checks
// themselves call the engine's entries to compare against.
@(private)
load_lifetimes :: proc "contextless" () {
	engine_name_destroy = destroy[.STRING_NAME]
	make_empty[.STRING] = proc "c" (base: gde.UninitializedTypePtr, _: [^]gde.ConstTypePtr) { (^String)(base)^ = {} }
	copy_from[.STRING] = proc "c" (base: gde.UninitializedTypePtr, args: [^]gde.ConstTypePtr) {
		(^String)(base)^ = string_ref((^String)(args[0]))
	}
	destroy[.STRING] = proc "c" (p: gde.TypePtr) { string_release((^String)(p)) }
	make_empty[.STRING_NAME] = proc "c" (base: gde.UninitializedTypePtr, _: [^]gde.ConstTypePtr) {
		(^StringName)(base)^ = {}
	}
	copy_from[.STRING_NAME] = proc "c" (base: gde.UninitializedTypePtr, args: [^]gde.ConstTypePtr) {
		(^StringName)(base)^ = name_ref((^StringName)(args[0]))
	}
	destroy[.STRING_NAME] = name_destroyed
	make_empty[.NODE_PATH] = proc "c" (base: gde.UninitializedTypePtr, _: [^]gde.ConstTypePtr) { (^NodePath)(base)^ = {} }
	copy_from[.NODE_PATH] = proc "c" (base: gde.UninitializedTypePtr, args: [^]gde.ConstTypePtr) {
		(^NodePath)(base)^ = node_path_ref((^NodePath)(args[0]))
	}
	destroy[.NODE_PATH] = proc "c" (p: gde.TypePtr) { node_path_release((^NodePath)(p)) }
	packed_lifetimes(.PACKED_BYTE_ARRAY, u8)
	packed_lifetimes(.PACKED_INT32_ARRAY, i32)
	packed_lifetimes(.PACKED_INT64_ARRAY, i64)
	packed_lifetimes(.PACKED_FLOAT32_ARRAY, f32)
	packed_lifetimes(.PACKED_FLOAT64_ARRAY, f64)
	packed_lifetimes(.PACKED_STRING_ARRAY, String)
	packed_lifetimes(.PACKED_VECTOR2_ARRAY, Vector2)
	packed_lifetimes(.PACKED_VECTOR3_ARRAY, Vector3)
	packed_lifetimes(.PACKED_COLOR_ARRAY, Color)
	packed_lifetimes(.PACKED_VECTOR4_ARRAY, Vector4)
	array_lifetimes()
	dict_lifetimes()
	name_cache_start()
}

// Points the `make_empty`, `copy_from` and `destroy` entries of packed array type `t`, of `E`
// elements, at `packed_ref` and `packed_stored_clear`, for `load_lifetimes`.
@(private)
packed_lifetimes :: proc "contextless" ($t: gde.VariantType, $E: typeid) {
	make_empty[t] = proc "c" (base: gde.UninitializedTypePtr, _: [^]gde.ConstTypePtr) { (^[2]rawptr)(base)^ = {} }
	copy_from[t] = proc "c" (base: gde.UninitializedTypePtr, args: [^]gde.ConstTypePtr) {
		(^[2]rawptr)(base)^ = packed_ref((^[2]rawptr)(args[0]))
	}
	destroy[t] = proc "c" (p: gde.TypePtr) { packed_stored_clear(E, p) }
}

// The StringName destructor in house: a reference given up by `name_release`, or the last one
// handed to the engine's destructor, which takes the name out of its table under the table's lock.
@(private)
name_destroyed :: proc "c" (p: gde.TypePtr) {
	if !name_release((^StringName)(p)) { engine_name_destroy(p) }
}

// Stops the process at load when any layout check failed, after logging an engine error naming
// each one. A failed check means the engine build no longer matches the layout the in-place reads
// were written against, so the extension does not run on it.
@(private)
report_unproven :: proc "contextless" () {
	Check :: struct { known: bool, what: cstring }
	checks := [?]Check{
		{string_layout_known, "String"}, {name_layout_known, "StringName"}, {packed_layout_known, "packed arrays"},
		{array_layout_known, "Array"}, {array_same_typed_known, "typed Array script"},
		{array_private_known, "ArrayPrivate"}, {dict_layout_known, "Dictionary"},
		{dict_same_typed_known, "typed Dictionary script"}, {dict_private_known, "DictionaryPrivate"},
		{node_path_layout_known, "NodePath"}, {callable_layout_known, "Callable and Signal"},
		{callable_hash_known, "Callable.hash"}, {callable_create_known, "Callable.create"},
		{object_swap_known, "RefCounted Variant swap"},
	}
	failed := false
	for c in checks {
		if c.known { continue }
		gde.print_error("godot_odin: layout check failed at load", c.what, #file, #line, 1)
		failed = true
	}
	if failed { fail("godot_odin: this engine build's layout differs from the one the bindings read in place", "load") }
}

// Whether every layout check at load passed: those of String, the packed arrays, Array, its
// private part, Dictionary and NodePath. Always true once loaded: `report_unproven` stops the
// process at load when one fails.
layouts_proven :: proc "contextless" () -> bool {
	return string_layout_known && name_layout_known && packed_layout_known && array_layout_known && array_private_known &&
		dict_layout_known && node_path_layout_known
}

// The Variant type an Odin type crosses as: bool, any integer, enum or bit_set, any float, a builtin struct,
// an engine class (any `distinct rawptr`) or a pointer to a registered class's struct as OBJECT,
// an Odin `string` as STRING, and Variant itself as NIL.
variant_type :: proc "contextless" ($A: typeid) -> gde.VariantType {
	when A == bool { return .BOOL }
	else when intrinsics.type_is_integer(A) || intrinsics.type_is_enum(A) || intrinsics.type_is_bit_set(A) { return .INT }
	else when intrinsics.type_is_float(A) { return .FLOAT }
	else when A == String || A == string { return .STRING }
	else when A == Vector2 { return .VECTOR2 }
	else when A == Vector2i { return .VECTOR2I }
	else when A == Rect2 { return .RECT2 }
	else when A == Rect2i { return .RECT2I }
	else when A == Vector3 { return .VECTOR3 }
	else when A == Vector3i { return .VECTOR3I }
	else when A == Transform2D { return .TRANSFORM2D }
	else when A == Vector4 { return .VECTOR4 }
	else when A == Vector4i { return .VECTOR4I }
	else when A == Plane { return .PLANE }
	else when A == Quaternion { return .QUATERNION }
	else when A == AABB { return .AABB }
	else when A == Basis { return .BASIS }
	else when A == Transform3D { return .TRANSFORM3D }
	else when A == Projection { return .PROJECTION }
	else when A == Color { return .COLOR }
	else when A == StringName { return .STRING_NAME }
	else when A == NodePath { return .NODE_PATH }
	else when A == RID { return .RID }
	else when A == Callable { return .CALLABLE }
	else when A == Signal { return .SIGNAL }
	else when A == Dictionary { return .DICTIONARY }
	else when A == Array { return .ARRAY }
	else when intrinsics.type_is_specialization_of(A, TypedDictionary) { return .DICTIONARY }
	else when intrinsics.type_is_specialization_of(A, TypedArray) { return .ARRAY }
	else when A == PackedByteArray { return .PACKED_BYTE_ARRAY }
	else when A == PackedInt32Array { return .PACKED_INT32_ARRAY }
	else when A == PackedInt64Array { return .PACKED_INT64_ARRAY }
	else when A == PackedFloat32Array { return .PACKED_FLOAT32_ARRAY }
	else when A == PackedFloat64Array { return .PACKED_FLOAT64_ARRAY }
	else when A == PackedStringArray { return .PACKED_STRING_ARRAY }
	else when A == PackedVector2Array { return .PACKED_VECTOR2_ARRAY }
	else when A == PackedVector3Array { return .PACKED_VECTOR3_ARRAY }
	else when A == PackedColorArray { return .PACKED_COLOR_ARRAY }
	else when A == PackedVector4Array { return .PACKED_VECTOR4_ARRAY }
	else when A == Variant { return .NIL }
	else when intrinsics.type_base_type(A) == rawptr { return .OBJECT }
	else when intrinsics.type_is_pointer(A) && intrinsics.type_is_struct(intrinsics.type_elem_type(A)) { return .OBJECT }
	else { #panic("godot_odin: this Odin type has no Variant type") }
}

// The argument metadata the engine shows for an Odin type: the integer or float width.
variant_meta :: proc "contextless" ($A: typeid) -> gde.ClassMethodArgumentMetadata {
	when A == i8 { return .INT_IS_INT8 }
	else when A == i16 { return .INT_IS_INT16 }
	else when A == i32 { return .INT_IS_INT32 }
	else when A == i64 || A == int { return .INT_IS_INT64 }
	else when A == u8 { return .INT_IS_UINT8 }
	else when A == u16 { return .INT_IS_UINT16 }
	else when A == u32 { return .INT_IS_UINT32 }
	else when A == u64 || A == uint { return .INT_IS_UINT64 }
	else when A == f32 { return .REAL_IS_FLOAT }
	else when A == f64 { return .REAL_IS_DOUBLE }
	else { return .NONE }
}

// True for the Variant types that own a reference: copying one bitwise borrows it, and a copy made
// by a constructor must be destroyed.
counted :: proc "contextless" (type: gde.VariantType) -> bool {
	#partial switch type {
	case .STRING, .STRING_NAME, .NODE_PATH, .CALLABLE, .SIGNAL, .DICTIONARY, .ARRAY, .NIL:
		return true
	}
	return type >= .PACKED_BYTE_ARRAY && type < .VARIANT_MAX
}

// A bit_set as the engine's flags integer: bit `k` set for element value `k`. The set's lowest
// element must be 0 (`enumerate_flags` and `fields` check), so its bits are the engine's.
bits_of :: #force_inline proc "contextless" (value: $A) -> i64 where intrinsics.type_is_bit_set(A) {
	return i64(transmute(intrinsics.type_bit_set_underlying_type(A))value)
}

// The bit_set `A` for the engine's flags integer `bits`; bits past the set's width are dropped.
set_of :: #force_inline proc "contextless" ($A: typeid, bits: i64) -> A where intrinsics.type_is_bit_set(A) {
	return transmute(A)intrinsics.type_bit_set_underlying_type(A)(bits)
}

// A ptrcall argument as Odin type `A`, borrowed for the call when it owns a reference. The engine
// passes every integer as int64, every float as double, a bool as one byte, an object by pointer.
// A pointer to a registered class's struct is the object's instance, nil when the object is null
// or of another class. A null object may arrive as a nil slot rather than a slot holding nil. An
// Odin `string` is a UTF-8 copy in the temp allocator, valid until the engine call returns.
from_slot :: #force_inline proc "contextless" ($A: typeid, p: gde.ConstTypePtr) -> A {
	when A == bool { return (^u8)(p)^ != 0 }
	else when intrinsics.type_is_integer(A) || intrinsics.type_is_enum(A) { return A((^i64)(p)^) }
	else when intrinsics.type_is_bit_set(A) { return set_of(A, (^i64)(p)^) }
	else when intrinsics.type_is_float(A) { return A((^f64)(p)^) }
	else when intrinsics.type_base_type(A) == rawptr { return nil if p == nil else A((^rawptr)(p)^) }
	else when intrinsics.type_is_pointer(A) {
		if p == nil { return nil }
		return A(instance_raw((^rawptr)(p)^, class_slot(intrinsics.type_elem_type(A))^))
	}
	else when A == string {
		context = ctx
		return utf8((^String)(p)^, context.temp_allocator)
	}
	else { return (^A)(p)^ }
}

// Returns `obj` into a ptrcall slot, handing over the one reference a counted object's return carries.
@(private)
object_to_slot :: proc "contextless" (p: gde.TypePtr, obj: rawptr) {
	if obj == nil {
		(^rawptr)(p)^ = nil
		return
	}
	context = ctx
	if rc := counted_object(obj); rc != nil {
		gde.ref_set_object(p, gde.ObjectPtr(obj))
		ref_counted_unreference(rc)
	} else {
		(^rawptr)(p)^ = obj
	}
}

// Writes `value` into a ptrcall return slot, which the engine has already constructed; a counted
// value moves in, so the caller gives up its reference. An instance goes in as its object and a
// RefCounted one moves in too: return a kept instance through `share`.
to_slot :: #force_inline proc "contextless" (p: gde.TypePtr, value: $A) {
	when A == bool { (^u8)(p)^ = 1 if value else 0 }
	else when intrinsics.type_is_integer(A) || intrinsics.type_is_enum(A) { (^i64)(p)^ = i64(value) }
	else when intrinsics.type_is_bit_set(A) { (^i64)(p)^ = bits_of(value) }
	else when intrinsics.type_is_float(A) { (^f64)(p)^ = f64(value) }
	else when intrinsics.type_base_type(A) == rawptr { object_to_slot(p, rawptr(value)) }
	else when intrinsics.type_is_pointer(A) { object_to_slot(p, rawptr(object_of(value)) if value != nil else nil) }
	else when A == Variant {
		gde.variant_destroy(auto_cast p)
		(^A)(p)^ = value
	} else when A == string {
		destroy[.STRING](auto_cast p)
		(^String)(p)^ = string_of(value)
	} else {
		if counted(variant_type(A)) { destroy[variant_type(A)](auto_cast p) }
		(^A)(p)^ = value
	}
}

// True when a Variant of type `have` reads as `want` the way the engine's own binds convert:
// int, float and bool into one another, null into an object, anything into a Variant.
converts :: proc "contextless" (have, want: gde.VariantType) -> bool {
	if have == want || want == .NIL { return true }
	#partial switch want {
	case .INT, .FLOAT, .BOOL:
		return have == .INT || have == .FLOAT || have == .BOOL
	case .OBJECT:
		return have == .NIL
	}
	return false
}

// True when a Variant of type `have` becomes `want` only through a new value, as the engine's strict
// conversion allows: an Array to a packed array, or a packed array to an Array. The caller builds it
// with `reshape`.
reshapes :: proc "contextless" (have, want: gde.VariantType) -> bool {
	packed :: proc "contextless" (t: gde.VariantType) -> bool {
		return t >= .PACKED_BYTE_ARRAY && t <= .PACKED_VECTOR4_ARRAY
	}
	return (have == .ARRAY && packed(want)) || (packed(have) && want == .ARRAY)
}

// Constructs into `out` the `want` that `v` converts to, for a `v` that passed `reshapes`; the caller
// destroys `out`. False when the engine refuses, as an Array holding a value the packed type cannot.
reshape :: proc "contextless" (v: gde.ConstVariantPtr, want: gde.VariantType, out: ^Variant) -> bool {
	arg := v
	err: gde.CallError
	gde.variant_construct(want, out, &arg, 1, &err)
	return err.error == .OK
}

// A Variant argument as Odin type `A`, converted as `converts` allows and borrowed for the call
// when it owns a reference, or for an Odin `string` a UTF-8 copy in the temp allocator, valid until
// the engine call returns. `v` must already have passed `converts`.
from_variant :: proc "contextless" ($A: typeid, v: gde.ConstVariantPtr) -> A {
	when A == bool { return variant_bool(v) }
	else when intrinsics.type_is_integer(A) || intrinsics.type_is_enum(A) { return A(variant_int(v)) }
	else when intrinsics.type_is_bit_set(A) { return set_of(A, variant_int(v)) }
	else when intrinsics.type_is_float(A) { return A(variant_float(v)) }
	else when intrinsics.type_base_type(A) == rawptr || intrinsics.type_is_pointer(A) {
		if variant_tag(v) == .NIL { return nil }
		out: rawptr
		to_type[.OBJECT](&out, auto_cast v)
		when intrinsics.type_base_type(A) == rawptr {
			return A(out)
		} else {
			return A(instance_raw(out, class_slot(intrinsics.type_elem_type(A))^))
		}
	} else when A == Variant { return (^Variant)(v)^ }
	else when A == string {
		context = ctx
		return utf8((^String)(internal[.STRING](auto_cast v))^, context.temp_allocator)
	}
	else { return (^A)(internal[variant_type(A)](auto_cast v))^ }
}

// A Variant of type `type` that aliases `value^` with no copy and no new reference, for handing a
// Callable, Signal, Dictionary or Array to an engine call that only reads it, such as `variant_call`. The caller must
// not destroy it or let the engine keep it. Built from the engine's Variant layout: the type tag in
// the first 4 bytes, the value inline at byte 8. `check_borrow_layout` proves that layout at load.
// It saves a copy and two atomic reference counts per call, about 9 ns per Callable.call (bench/).
borrowed :: #force_inline proc "contextless" (type: gde.VariantType, value: ^$A) -> (v: Variant) where size_of(A) <= 16 {
	(^u32)(&v._opaque[0])^ = u32(type)
	(^A)(&v._opaque[1])^ = value^
	return
}

// Writes a scalar Variant of type `type` holding `value` (an int, float or bool) to `out`, in the
// engine's layout: the type tag in the first 4 bytes, the value inline at byte 8, the rest zero.
// `check_borrow_layout` proves that layout at load. It writes whole words in place: copying a
// Variant built as a local splits into byte stores, and the engine's 16-byte load of the result
// then stalls until they land.
@(private)
scalar_into :: #force_inline proc "contextless" (out: ^Variant, type: gde.VariantType, value: $A) where size_of(A) <= 8 {
	w := (^[3]u64)(out)
	w[0] = u64(u32(type))
	w[1] = transmute(u64)value when size_of(A) == 8 else u64(value)
	w[2] = 0
}

// Writes a STRING or STRING_NAME Variant of type `type` to `out` that holds `value^`, a String or
// StringName whose reference the Variant takes over, as the engine's Variant constructor stores it
// (core/variant/variant.cpp in Godot 4.7-stable): the type tag in the first 4 bytes, the pointer to
// the String's characters or the StringName's interned data at `VARIANT_DATA_OFFSET`, the rest
// zero. `check_string_layout` and `check_name_layout` prove it.
@(private)
counted_into :: #force_inline proc "contextless" (out: ^Variant, type: gde.VariantType, value: ^$A) where size_of(A) == 8 {
	scalar_into(out, type, (^u64)(value)^)
}

// The Variant the engine's Plane and AABB intersection binds return: a Vector3 when `found`, else
// nil. A Vector3 needs no construction, so it is written in place in the layout
// `check_borrow_layout` proves: the type tag in the first 4 bytes, the value at byte 8, the rest
// zero. A zeroed Variant is nil.
@(private) vector3_hit :: #force_inline proc "contextless" (found: bool, v: Vector3) -> (out: Variant) {
	if found {
		(^u32)(&out._opaque[0])^ = u32(gde.VariantType.VECTOR3)
		(^Vector3)(&out._opaque[1])^ = v
	}
	return
}

// A Variant as the words it is made of: its type tag, the padding after it, and its value.
Variant_Words :: struct {
	tag:   u32,
	pad:   u32,
	words: [2]u64,
}

#assert(size_of(Variant_Words) == size_of(Variant))

// A copy of `v` made of a 4-byte read of its tag and 8-byte reads of the rest, the padding zeroed,
// in the layout `check_borrow_layout` proves; read it through `(^Variant)(&copy)`. A plain copy of
// a Variant parameter reads 16 bytes at once and writes them back a byte at a time, and a CPU
// cannot forward either from the narrower writes of a caller that has just built the Variant: it
// stalls for about 5 ns per copy. The compiler fence between the two word reads emits nothing; it
// stops LLVM from merging them back into one 16-byte read, which it did once inlining changed
// around the Dictionary probe (a1e5d2a) and which doubled Dictionary.has on ints.
variant_reload :: #force_inline proc "contextless" (v: Variant) -> Variant_Words {
	lo := (transmute([3]u64)v)[1]
	intrinsics.atomic_signal_fence(.Seq_Cst)
	hi := (transmute([3]u64)v)[2]
	return {tag = (transmute([6]u32)v)[0], words = {lo, hi}}
}

// The type of the Variant at `v`, read from its tag as `gde.variant_get_type` answers it, with no
// call. `check_borrow_layout` proves the layout at load.
variant_tag :: #force_inline proc "contextless" (v: gde.ConstVariantPtr) -> gde.VariantType {
	return gde.VariantType((^u32)(v)^)
}

// The scalar inside the Variant at `v`, which holds an int (`i64`), a float (`f64`) or a bool (`u8`)
// as `variant_tag` says. Read at byte 8 with no call; `check_borrow_layout` proves it at load.
@(private)
variant_value :: #force_inline proc "contextless" ($A: typeid, v: gde.ConstVariantPtr) -> A {
	return (^A)(uintptr(v) + 8)^
}

// Stops the load when the engine's Variant layout is not the one `borrowed`, `scalar_into`,
// `variant_tag` and `variant_value` read, and plane.odin writes: the type tag first, an int's, a
// float's, a bool's and a Vector3's value at byte 8, the value of each inline type of the variant
// codec in packed.odin at byte 8, and a Callable's, a Signal's, a Dictionary's and an Array's value
// at byte 8.
@(private)
check_borrow_layout :: proc "contextless" () {
	n := i64(0x0123_4567_89ab_cdef)
	v: Variant
	from_type[.INT](&v, &n)
	if variant_tag(&v) != gde.variant_get_type(&v) || variant_tag(&v) != .INT || variant_value(i64, &v) != n {
		fail("odin: unexpected Variant layout", "INT")
	}
	x := f64(-1.0e300)
	from_type[.FLOAT](&v, &x)
	if variant_tag(&v) != .FLOAT || variant_value(f64, &v) != x {
		fail("odin: unexpected Variant layout", "FLOAT")
	}
	for b in ([2]gde.Bool{1, 0}) {
		b := b
		from_type[.BOOL](&v, &b)
		if variant_tag(&v) != .BOOL || variant_value(u8, &v) != u8(b) {
			fail("odin: unexpected Variant layout", "BOOL")
		}
	}
	p := Vector3{1.5, -2.25, 3.125}
	from_type[.VECTOR3](&v, &p)
	if variant_tag(&v) != .VECTOR3 || variant_value(Vector3, &v) != p {
		fail("odin: unexpected Variant layout", "VECTOR3")
	}
	// The inline types of the variant codec (packed.odin): each value at byte 8, as many words as
	// the codec reads and writes. Each word is a float that makes a valid value of each type.
	for type in CODEC_INLINE {
		words: [4]u32 = {0x3fc0_0000, 0xc010_0000, 0x4048_0000, 0x3f80_0000}
		w: Variant
		from_type[type](&w, &words)
		got := (^[4]u32)(&w._opaque[1])
		for i in 0 ..< int(CODEC_WORDS[type]) {
			if variant_tag(&w) != type || got[i] != words[i] { fail("odin: unexpected Variant layout", "inline codec type") }
		}
	}
	for type in ([4]gde.VariantType{.CALLABLE, .SIGNAL, .DICTIONARY, .ARRAY}) {
		e: Variant
		if rawptr(internal[type](&e)) != rawptr(&e._opaque[1]) {
			fail("odin: unexpected Variant layout", "CALLABLE, SIGNAL, DICTIONARY or ARRAY")
		}
	}
}

// A new Variant holding `value`; a counted value is copied, so the caller keeps its own reference.
// An instance goes in as its object, which the Variant references when it is RefCounted.
variant :: proc "contextless" (value: $A) -> (out: Variant) {
	variant_into(&out, value)
	return
}

// Constructs `out`, which holds nothing that needs destroying, as `variant(value)` would. Writing
// straight into the destination saves a 24-byte copy that would read the engine's narrower stores
// back as one wide load. A String or StringName takes its new reference in place once its layout is
// proven, as the engine's constructor does, and a `string` moves the String made from it in.
variant_into :: proc "contextless" (out: ^Variant, value: $A) {
	// A scalar is written in place, in the layout `check_borrow_layout` proves: it holds nothing to
	// construct.
	when A == bool {
		scalar_into(out, .BOOL, u8(1 if value else 0))
	} else when intrinsics.type_is_integer(A) || intrinsics.type_is_enum(A) {
		scalar_into(out, .INT, i64(value))
	} else when intrinsics.type_is_bit_set(A) {
		scalar_into(out, .INT, bits_of(value))
	} else when intrinsics.type_is_float(A) {
		scalar_into(out, .FLOAT, f64(value))
	} else when intrinsics.type_is_pointer(A) && intrinsics.type_base_type(A) != rawptr {
		if value == nil {
			gde.variant_new_nil(out)
		} else {
			o := rawptr(object_of(value))
			from_type[.OBJECT](out, &o)
		}
	} else when intrinsics.type_base_type(A) == rawptr {
		if value == nil {
			gde.variant_new_nil(out)
		} else {
			o := rawptr(value)
			from_type[.OBJECT](out, &o)
		}
	} else when A == Variant {
		v := value
		gde.variant_new_copy(out, &v)
	} else when A == string {
		s := string_of(value)
		if string_layout_known {
			// The new String's one reference becomes the Variant's: nothing to copy or destroy.
			counted_into(out, .STRING, &s)
		} else {
			from_type[.STRING](out, &s)
			destroy[.STRING](&s)
		}
	} else when A == String {
		s := value
		if string_layout_known {
			c := string_ref(&s)
			counted_into(out, .STRING, &c)
		} else {
			from_type[.STRING](out, &s)
		}
	} else when A == StringName {
		n := value
		if name_layout_known {
			c := name_ref(&n)
			counted_into(out, .STRING_NAME, &c)
		} else {
			from_type[.STRING_NAME](out, &n)
		}
	} else {
		v := value
		from_type[variant_type(A)](out, &v)
	}
}

// The Variant `v` read as int64, float64 or bool, converting between the three.
variant_int :: proc "contextless" (v: gde.ConstVariantPtr) -> (out: i64) {
	#partial switch variant_tag(v) {
	case .INT:
		return variant_value(i64, v)
	case .FLOAT:
		return i64(variant_float(v))
	case .BOOL:
		return 1 if variant_bool(v) else 0
	}
	return
}

variant_float :: proc "contextless" (v: gde.ConstVariantPtr) -> (out: f64) {
	#partial switch variant_tag(v) {
	case .FLOAT:
		return variant_value(f64, v)
	case .INT:
		return f64(variant_int(v))
	case .BOOL:
		return 1.0 if variant_bool(v) else 0.0
	}
	return
}

variant_bool :: proc "contextless" (v: gde.ConstVariantPtr) -> bool {
	#partial switch variant_tag(v) {
	case .BOOL:
		return variant_value(u8, v) != 0
	case .INT:
		return variant_int(v) != 0
	case .FLOAT:
		return variant_float(v) != 0.0
	}
	return false
}

// The dynamic Variant operations, as GDScript runs them on an untyped value. Each borrows its
// arguments; what it answers is new, and the caller destroys it.

// `a op b`, as GDScript evaluates it: `.ADD` adds, `.EQUAL` compares, `.IN` tests whether `a` is
// in `b`. A unary operator, `.NEGATE`, `.POSITIVE`, `.BIT_NEGATE` or `.NOT`, takes a nil `b`: the
// engine registers it for no other second type. False, with `out` nil, when the two types do not
// take the operator; an error, such as an int divided by zero, also answers false, with `out` the
// engine's message String. Two scalars, null, bool, int or float, are computed in house, with the
// minimum int divided by -1 giving the minimum and its modulo 0, as 4.8's engine gives them where
// 4.7's traps.
variant_eval :: proc "contextless" (op: gde.VariantOperator, a, b: ^Variant) -> (out: Variant, ok: bool) {
	done: bool
	if out, ok, done = scalar_evaluate(op, a, b); done { return }
	valid: gde.Bool
	gde.variant_evaluate(op, a, b, &out, &valid)
	return out, valid != 0
}

// `a op b` for two scalars, null, bool, int or float, as the engine's operator table answers it.
// False for `done` where the engine must answer: either operand of another type, an operator out
// of range, and the int cases the engine reports as an error: division or modulo by zero, a
// negative operand to a shift, and a shift of 64 or more, which x86 masks.
@(private)
scalar_evaluate :: proc "contextless" (op: gde.VariantOperator, a, b: ^Variant) -> (out: Variant, valid, done: bool) {
	ta, tb := variant_tag(a), variant_tag(b)
	if ta > .FLOAT || tb > .FLOAT || op < .EQUAL || op >= .MAX { return }
	#partial switch op {
	case .EQUAL ..= .GREATER_EQUAL:
		return scalar_compare(op, a, b, ta, tb)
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

// `a op b` for two ints, an arithmetic or bitwise operator. The engine's int division by -1
// negates through u64 so the minimum int does not trap, and its int power is the double `pow`
// truncated as cvttsd2si truncates.
@(private)
int_arithmetic :: proc "contextless" (op: gde.VariantOperator, a, b: i64) -> (out: Variant, valid, done: bool) {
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
scalar_compare :: proc "contextless" (op: gde.VariantOperator, a, b: ^Variant, ta, tb: gde.VariantType) -> (out: Variant, valid, done: bool) {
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

// Walks any Variant GDScript's `for` walks: an Array's elements, a Dictionary's keys, a String's
// characters, a range's ints, an object that defines `_iter_init`. Made by `variant_iter`, read by
// `variant_next` and freed by `variant_iter_end`.
Variant_Iter :: struct {
	self: ^Variant,
	iter: Variant,
	more: bool,
}

// An iterator over `v`, which must outlive it, and false when `v` cannot be walked. Free it with
// `variant_iter_end` either way:
//
//	it, ok := godot.variant_iter(&v)
//	defer godot.variant_iter_end(&it)
//	for x in godot.variant_next(&it) { defer gde.variant_destroy(&x); ... }
variant_iter :: proc "contextless" (v: ^Variant) -> (it: Variant_Iter, ok: bool) {
	valid: gde.Bool
	it.self = v
	it.more = gde.variant_iter_init(v, &it.iter, &valid) != 0
	if valid == 0 { it.more = false }
	return it, valid != 0
}

// The next value of `it`, which the caller destroys, and false once there are none.
variant_next :: proc "contextless" (it: ^Variant_Iter) -> (value: Variant, more: bool) {
	if !it.more { return {}, false }
	valid: gde.Bool
	gde.variant_iter_get(it.self, &it.iter, &value, &valid)
	if valid == 0 {
		gde.variant_destroy(&value)
		it.more = false
		return {}, false
	}
	it.more = gde.variant_iter_next(it.self, &it.iter, &valid) != 0 && valid != 0
	return value, true
}

// Frees what `variant_iter` made.
variant_iter_end :: proc "contextless" (it: ^Variant_Iter) {
	gde.variant_destroy(&it.iter)
	it.more = false
}

// `v.method(args)`, called by name as GDScript calls an untyped value: a builtin's method or an
// object's. The error is `.OK` when the call ran.
variant_call :: proc "contextless" (v: ^Variant, method: StringName, args: ..Variant) -> (out: Variant, err: gde.CallError) {
	method := method
	ptrs: [32]rawptr = ---
	if len(args) > 32 { fail("odin: too many arguments", "variant_call") }
	for i in 0 ..< len(args) { ptrs[i] = &args[i] }
	gde.variant_call(v, &method, auto_cast &ptrs[0], gde.Int(len(args)), &out, &err)
	return
}

// `Type.method(args)`, a builtin type's static method called by name, such as
// `Color.html("#fff")`.
variant_call_static :: proc "contextless" (type: gde.VariantType, method: StringName, args: ..Variant) -> (out: Variant, err: gde.CallError) {
	method := method
	ptrs: [32]rawptr = ---
	if len(args) > 32 { fail("odin: too many arguments", "variant_call_static") }
	for i in 0 ..< len(args) { ptrs[i] = &args[i] }
	gde.variant_call_static(type, &method, auto_cast &ptrs[0], gde.Int(len(args)), &out, &err)
	return
}

// Whether `v` has a method named `method`: a builtin's, or an object's, script methods included.
variant_has_method :: proc "contextless" (v: ^Variant, method: StringName) -> bool {
	method := method
	return gde.variant_has_method(v, &method) != 0
}

// Whether builtin type `type` has a member named `member`, as Vector2 has `x`.
variant_has_member :: proc "contextless" (type: gde.VariantType, member: StringName) -> bool {
	member := member
	if has, ok := builtin_has_member(type, &member); ok { return has }
	return gde.variant_has_member(type, &member) != 0
}

// Whether `key in v` holds, and false for `valid` when `v` takes no keys.
variant_has_key :: proc "contextless" (v, key: ^Variant) -> (has: bool, valid: bool) {
	// Variant::has_key: a Dictionary looks the key up, an Object asks itself, and any other type
	// is not keyed.
	#partial switch variant_tag(v) {
	case .DICTIONARY:
		if r, ok := dict_stored_has((^Dictionary)(&v._opaque[VARIANT_DATA_WORD]), key^); ok { return r, true }
	case .OBJECT, .VARIANT_MAX:
	case:
		if u32(variant_tag(v)) < u32(gde.VariantType.VARIANT_MAX) { return false, false }
	}
	ok: gde.Bool
	has = gde.variant_has_key(v, key, &ok) != 0
	return has, ok != 0
}

// `v.name`, a builtin's member or an object's property, as `v.get(name)` reads it. False, with
// `out` nil, when `v` has no such member.
variant_get_named :: proc "contextless" (v: ^Variant, name: StringName) -> (out: Variant, found: bool) {
	name := name
	switch named_get(v, &name, &out) {
	case .HIT:          return out, true
	case .NONE, .OUT:   return {}, false
	case .ENGINE:
	}
	valid: gde.Bool
	gde.variant_get_named(v, &name, &out, &valid)
	return out, valid != 0
}

// `v.name = value`. False when `v` has no such member or it does not take `value`.
variant_set_named :: proc "contextless" (v: ^Variant, name: StringName, value: ^Variant) -> bool {
	name := name
	switch named_set(v, &name, value) {
	case .HIT:          return true
	case .NONE, .OUT:   return false
	case .ENGINE:
	}
	valid: gde.Bool
	gde.variant_set_named(v, &name, value, &valid)
	return valid != 0
}

// `v[i]` for an Array, packed array, String or vector; a negative `i` counts from the end. `valid`
// is false when the read failed, and `in_range` then tells an `i` out of range from a `v` that
// takes no index.
variant_get_index :: proc "contextless" (v: ^Variant, i: int) -> (out: Variant, valid: bool, in_range: bool) {
	r: Indexed
	out, r = indexed_get(v, i64(i))
	switch r {
	case .HIT:    return out, true, true
	case .OUT:    return {}, false, false
	case .NONE:   return {}, false, true
	case .ENGINE:
	}
	ok, oob: gde.Bool
	gde.variant_get_indexed(v, gde.Int(i), &out, &ok, &oob)
	return out, ok != 0, oob == 0
}

// `v[i] = value`, with `valid` and `in_range` as for `variant_get_index`.
variant_set_index :: proc "contextless" (v: ^Variant, i: int, value: ^Variant) -> (valid: bool, in_range: bool) {
	switch indexed_set(v, i64(i), value) {
	case .HIT:    return true, true
	case .OUT:    return false, false
	case .NONE:   return false, true
	case .ENGINE:
	}
	ok, oob: gde.Bool
	gde.variant_set_indexed(v, gde.Int(i), value, &ok, &oob)
	return ok != 0, oob == 0
}

// A copy of `v`, as `duplicate` copies: an Array or Dictionary gets new storage, its elements
// copied too when `deep`, and a Resource a new instance. Any other value is copied as is.
variant_duplicate :: proc "contextless" (v: ^Variant, deep := false) -> (out: Variant) {
	if r, ok := stored_duplicate(v, deep); ok { return r }
	gde.variant_duplicate(v, &out, gde.Bool(deep))
	return
}

// Variant::duplicate in place: an Array or Dictionary as its own `duplicate` makes it, and any type
// that is not a container or an Object a copy of `v`, as the engine returns `*this`. False when the
// engine must make it: an Object, which it duplicates when it is a Resource; a packed array, whose
// Variant holds a reference object only the engine makes; and an Array or Dictionary its
// `duplicate` leaves to the engine.
@(private)
stored_duplicate :: proc "contextless" (v: ^Variant, deep: bool) -> (out: Variant, ok: bool) {
	t := variant_tag(v)
	#partial switch t {
	case .ARRAY:
		a := array_stored_duplicate((^Array)(&v._opaque[VARIANT_DATA_WORD]), deep) or_return
		return borrowed(.ARRAY, &a), true
	case .DICTIONARY:
		d := dict_stored_duplicate((^Dictionary)(&v._opaque[VARIANT_DATA_WORD]), deep) or_return
		return borrowed(.DICTIONARY, &d), true
	case .OBJECT:
		return {}, false
	}
	if t >= .PACKED_BYTE_ARRAY || t < .NIL { return {}, false }
	return stored_copy(v), true
}

// `bool(v)` as an `if` reads it: false for null, zero, an empty String or container, or a freed
// object.
variant_booleanize :: proc "contextless" (v: ^Variant) -> bool {
	if zero, ok := variant_is_zero(v); ok { return !zero }
	return gde.variant_booleanize(v) != 0
}

// `str(v)`, which the caller destroys.
variant_stringify :: proc "contextless" (v: ^Variant) -> String {
	return variant_text(v)
}

// The hash GDScript's `hash(v)` gives, computed in house by `variant_hashed_bytes` and
// `variant_stored_hash` and asked of the engine only where those cannot answer. `nested` is how
// many containers deep `v` sits when the hash is taken inside another container's: the engine
// stops, with an error, past 100 levels counted from there.
variant_hash :: proc "contextless" (v: ^Variant, nested := 0) -> i64 {
	if p, size, ok := variant_hashed_bytes(v); ok { return i64(packed_bytes_hash(p, size)) }
	if h, ok := variant_stored_hash(v, nested); ok { return i64(h) }
	if nested > 0 { return i64(gde.variant_recursive_hash(v, gde.Int(nested))) }
	return i64(gde.variant_hash(v))
}

// Whether a Variant of type `from` converts to `to`, as the engine's `Variant::can_convert`
// decides, or with `strict` as `can_convert_strict` does, which refuses lossy conversions such as
// a String to an int. Wider than `converts`, which follows the rules of a bound call.
variant_can_convert :: proc "contextless" (from, to: gde.VariantType, strict := false) -> bool {
	if can, ok := builtin_can_convert(from, to, strict); ok { return can }
	if strict { return gde.variant_can_convert_strict(from, to) != 0 }
	return gde.variant_can_convert(from, to) != 0
}
