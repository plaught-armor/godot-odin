package godot

import "base:intrinsics"
import gde "../gdextension"

// Array reads answered from the engine's storage, with no call, once `check_array_layout` proved it
// at load: the generated `size`, `is_empty`, `get`, `front`, `back`, `find`, `rfind`, `count` and
// `has` try these first (tools/odin_bindgen.py IN_PLACE) and make the engine call only when they
// return false. `is_typed`, `get_typed_builtin` and `is_read_only` read the same data. Each answers
// as Array does in Godot 4.7-stable (core/variant/array.cpp,
// variant_call.cpp): elements compare with StringLikeVariantComparator, which is
// Variant::hash_compare (the same type, then the value, a float NaN equal to a NaN and -0 to 0) with
// a String equal to a StringName of the same text. The in-place search handles a value of the types
// whose comparison it computes; any other value, a value a typed array would convert or reject, or a
// String met by a StringName (and the reverse) goes to the engine. `get`, `front` and `back` copy the
// element in place, and leave an out-of-range index or an empty array, and its error, to the engine.

// True when an Array is the engine's ArrayPrivate as `array_stored` reads it. `check_array_layout`
// decides it at load; without it every read calls the engine.
@(private)
array_layout_known: bool

// True when `array_layout_known` and a typed Array's script lies where `same_container_type` reads
// it. `check_array_layout` decides it at load; without it `is_same_typed` calls the engine.
@(private)
array_same_typed_known: bool

// True when a RefCounted Variant's object pointer is a Ref<RefCounted> that `ref_set_object` can
// repoint, as `stored_object_swap` does. `check_object_swap` decides it at load; without it a
// RefCounted over another is copied and the old one released through the engine's Variant calls.
@(private)
object_swap_known: bool

// Where ArrayPrivate keeps the pointer to its elements: after its 32-bit reference count, padded to
// 8 bytes, and the empty write proxy of its Vector<Variant>, padded to 8 bytes too. The elements
// follow the copy-on-write header that packed.odin reads, so the count sits PACKED_SIZE_OFFSET bytes
// before them.
@(private)
ARRAY_DATA_OFFSET :: 16

// Where ArrayPrivate keeps the element type of a typed array, the first field of its
// ContainerTypeValidate, after the pointer to the elements and the read-only pointer. NIL when the
// array is untyped.
@(private)
ARRAY_TYPED_OFFSET :: 32

// Whether the engine's ContainerTypeValidate ends in `where`, the name it gives in its errors,
// after its type (padded to 8 bytes), class name and script. Godot 4.7 and 4.8 have it; 4.9 dropped
// it (upstream 6a6fb7b16e), leaving the error text to the caller. `check_array_layout` sets it at
// load, from the engine version, with `container_size`, `array_private_size` and the Dictionary
// offsets that follow from it.
@(private)
container_where: bool

// The size of a ContainerTypeValidate: CONTAINER_WHERE_OFFSET bytes, plus 8 for `where` when
// `container_where`.
@(private)
container_size: uintptr

// Where ArrayPrivate keeps `where`, when `container_where`: its last field, after the type, the class
// name and the script.
@(private)
ARRAY_WHERE_OFFSET :: ARRAY_TYPED_OFFSET + CONTAINER_WHERE_OFFSET

// The size of an ArrayPrivate, which ends with its ContainerTypeValidate: 64 bytes with `where`,
// 56 without.
@(private)
array_private_size: uintptr

// True when `array_layout_known` and an ArrayPrivate is array_private_size bytes that
// `array_made` can allocate and fill as memnew(ArrayPrivate) does. `check_array_layout` decides it
// at load; without it `duplicate` and `slice` call the engine.
@(private)
array_private_known: bool

#assert(size_of(Array) == size_of(rawptr))
#assert(size_of(Variant) == 24)

// The elements of `a`, read from its storage. Only when `array_layout_known`.
@(private)
array_stored :: #force_inline proc "contextless" (a: ^Array) -> []Variant {
	d := (^rawptr)(uintptr((^rawptr)(a)^) + ARRAY_DATA_OFFSET)^
	if d == nil { return nil }
	return ([^]Variant)(d)[:(^i64)(uintptr(d) - PACKED_SIZE_OFFSET)^]
}

// The element count of `a`, read from its storage. Only when `array_layout_known`; the generated
// `size` and `is_empty` use it then.
@(private)
array_stored_size :: #force_inline proc "contextless" (a: ^Array) -> i64 {
	d := (^rawptr)(uintptr((^rawptr)(a)^) + ARRAY_DATA_OFFSET)^
	if d == nil { return 0 }
	return (^i64)(uintptr(d) - PACKED_SIZE_OFFSET)^
}

// The capacity of the storage of `a`, in elements, read from its header: 0 for none. Only when
// `array_layout_known`.
array_stored_capacity :: #force_inline proc "contextless" (a: ^Array) -> i64 {
	d := (^rawptr)(uintptr((^rawptr)(a)^) + ARRAY_DATA_OFFSET)^
	if d == nil { return 0 }
	return ([^]i64)(uintptr(d) - PACKED_DATA_OFFSET)[1]
}

// Where ArrayPrivate keeps its read-only pointer, nil until `make_read_only`: between the pointer
// to the elements and the element type.
@(private)
ARRAY_READ_ONLY_OFFSET :: 24

// Whether `a` was made read-only. Only when `array_layout_known`.
@(private)
array_stored_read_only :: #force_inline proc "contextless" (a: ^Array) -> bool {
	return (^rawptr)(uintptr((^rawptr)(a)^) + ARRAY_READ_ONLY_OFFSET)^ != nil
}

// The element type `a` is typed with, NIL when untyped. Only when `array_layout_known`.
@(private)
array_stored_type :: #force_inline proc "contextless" (a: ^Array) -> gde.VariantType {
	return gde.VariantType((^i32)(uintptr((^rawptr)(a)^) + ARRAY_TYPED_OFFSET)^)
}

// Whether the two ContainerTypes at `x` and `y` are equal as the engine compares them: the Variant
// type, then the class name and the script, one pointer each.
@(private)
same_container_type :: #force_inline proc "contextless" (x, y: uintptr) -> bool {
	return (^i32)(x)^ == (^i32)(y)^ && (^rawptr)(x + 8)^ == (^rawptr)(y + 8)^ && (^rawptr)(x + 16)^ == (^rawptr)(y + 16)^
}

// How Array::assign and Dictionary::assign take Objects from a container side typed by the
// ContainerType at `src` into one typed by the ContainerType at `dst`, when either is typed OBJECT:
// SHARE where the engine takes them as they are (the same type, or an OBJECT `dst` with no class
// name or script, or the class name of `src` and no script), CHECK where it validates each first
// (`object_fits`: from an untyped `src`, or an OBJECT `src` with no class name). ENGINE for every
// other pair, which the engine compares through ClassDB or a script, or rejects: a `dst` with a
// script, two class names that differ, and a `dst` class the engine does not define itself
// (`native_class_tag`), whose objects only it can check.
Object_Take :: enum u8 {
	ENGINE,
	SHARE,
	CHECK,
}

// The way `Object_Take` describes, and for CHECK the class tag each Object must have (nil for
// none, when `dst` names no class). For callers that checked the ContainerType layout
// (`array_same_typed_known`, `dict_same_typed_known`).
@(private)
object_take :: proc "contextless" (dst, src: uintptr) -> (take: Object_Take, tag: rawptr) {
	if same_container_type(dst, src) { return .SHARE, nil }
	if (^i32)(dst)^ != i32(gde.VariantType.OBJECT) || (^rawptr)(dst + 16)^ != nil { return }
	from := gde.VariantType((^i32)(src)^)
	if from != .NIL && from != .OBJECT { return }
	class, from_class := (^rawptr)(dst + 8)^, (^rawptr)(src + 8)^
	if class == nil { return .SHARE if from == .OBJECT else .CHECK, nil }
	if from == .OBJECT && from_class == class { return .SHARE, nil }
	if from == .OBJECT && from_class != nil { return }
	tag, _ = native_class_tag(class)
	if tag == nil { return }
	return .CHECK, tag
}

// Whether `v` passes the check Array::assign and Dictionary::assign make of each element taken
// into an OBJECT type (ContainerTypeValidate::validate_object): NIL, or an Object that is null, or
// live and, with `tag`, of that class or one inheriting it, as Object::is_class finds for an
// engine class. False for anything else, which the engine rejects with its error.
//
// `seen` is the C++ vtable of the last Object that passed against `tag` in this walk, nil at its
// start. Object::is_class_ptr is a virtual of the engine's C++ class, so an Object with the same
// vtable passes too, with no object_cast_to. An extension or script instance has its engine
// class's vtable. An ObjectID with bit 63 set is a RefCounted's (ObjectID::is_ref_counted), which
// the Variant keeps alive, so its Object* in the Variant is used with no lookup by ID.
@(private)
object_fits :: #force_inline proc "contextless" (v: ^Variant, tag: rawptr, seen: ^rawptr) -> bool {
	t := variant_tag(v)
	if t == .NIL { return true }
	if t != .OBJECT { return false }
	id := v._opaque[VARIANT_DATA_WORD]
	if id == 0 { return true }
	p := rawptr(uintptr(v._opaque[VARIANT_DATA_WORD + 1]))
	if id & (1 << 63) == 0 { p = gde.object_get_instance_from_id(gde.ObjectInstanceID(id)) }
	if p == nil { return false }
	if tag == nil { return true }
	vtable := (^rawptr)(p)^
	if vtable == seen^ { return true }
	if gde.object_cast_to(gde.ConstObjectPtr(p), tag) == nil { return false }
	seen^ = vtable
	return true
}

NATIVE_TAGS :: 64

@(private)
native_names: [NATIVE_TAGS]rawptr
@(private)
native_tags: [NATIVE_TAGS]rawptr
@(private)
native_seen: [NATIVE_TAGS]rawptr
@(private)
native_count: int

// The class tag of the class named by the StringName handle `class` when the engine defines that
// class itself (ClassDB API_CORE or API_EDITOR), whose tag `object_cast_to` matches exactly; nil
// for a class an extension registers, which shares the tag of its engine parent. Kept for up to
// NATIVE_TAGS names, each published after its tag so a thread reads both or neither: the engine
// never frees the names of its own classes, so a kept handle names the same class for good.
// `seen` points at the kept name's last C++ vtable to pass `object_fits` against the tag, shared
// by every thread and read and written relaxed, nil when the name is not kept (yet). A vtable
// passes against a tag for good, so any vtable stored there passes.
@(private)
native_class_tag :: proc "contextless" (class: rawptr) -> (tag: rawptr, seen: ^rawptr) {
	n := min(intrinsics.atomic_load_explicit(&native_count, .Acquire), NATIVE_TAGS)
	for i in 0 ..< n {
		if intrinsics.atomic_load_explicit(&native_names[i], .Acquire) == class { return native_tags[i], &native_seen[i] }
	}
	return native_class_keep(class)
}

// `native_class_tag` for a name not kept yet: asks the engine, and keeps the name when there is
// room.
@(private)
native_class_keep :: proc "contextless" (class: rawptr) -> (tag: rawptr, seen: ^rawptr) {
	c := class
	sn := (^StringName)(&c)
	api := class_db_class_get_api_type(class_db_singleton(), sn^)
	if api != .API_CORE && api != .API_EDITOR { return nil, nil }
	tag = gde.classdb_get_class_tag(sn)
	if tag == nil || intrinsics.atomic_load_explicit(&native_count, .Relaxed) >= NATIVE_TAGS { return tag, nil }
	i := intrinsics.atomic_add_explicit(&native_count, 1, .Acq_Rel)
	if i < NATIVE_TAGS {
		native_tags[i] = tag
		intrinsics.atomic_store_explicit(&native_names[i], class, .Release)
	}
	return tag, nil
}

// Whether the ContainerType `at` bytes into the storage of the container `c` names class `class`
// and script `script`, nil for none.
@(private)
container_type_names :: proc "contextless" (c: rawptr, at: uintptr, class: ^StringName, script: gde.ObjectPtr) -> bool {
	t := uintptr((^rawptr)(c)^) + at
	return (^rawptr)(t + 8)^ == (^rawptr)(class)^ && (^rawptr)(t + 16)^ == rawptr(script)
}

// A script for the layout checks to type a container with, and the Variant that owns it:
// destroying the Variant frees the script. A ScriptExtension, the one Script class registered when
// the checks run. Nil and a NIL Variant when the engine has none: `is_same_typed` then calls the
// engine.
@(private)
layout_script :: proc "contextless" () -> (script: gde.ObjectPtr, owner: Variant) {
	class := name_of("ScriptExtension")
	// Asked first: constructing a class the engine does not have prints an error.
	if gde.classdb_get_class_tag(&class) != nil { script = gde.classdb_construct_object3(&class) }
	destroy[.STRING_NAME](&class)
	if script == nil { return }
	object_notification(Object(script), 0, false)
	// The script is made holding one reference and the Variant takes its own: drop the first.
	from_type[.OBJECT](&owner, &script)
	_ = ref_counted_unreference(RefCounted(script))
	return
}

// Whether `a` and `other` are typed alike. `other` is read from its value, not through its
// address: a container taken by value and then read through a pointer is first stored a byte at a
// time, and the read waits on those stores. Only when `array_same_typed_known`.
@(private)
array_stored_same_typed :: #force_inline proc "contextless" (a: ^Array, other: Array) -> bool {
	return same_container_type(uintptr((^rawptr)(a)^) + ARRAY_TYPED_OFFSET, uintptr(transmute(rawptr)other) + ARRAY_TYPED_OFFSET)
}

// Sets `array_layout_known` and `array_same_typed_known` from Arrays of known contents: one of three ints shared by two
// references, one grown by pushes so its capacity differs from its size, one emptied by a resize,
// four typed ones, one of them to a class and one to a class and a script, and a read-only one.
check_array_layout :: proc "contextless" () {
	// The elements where the engine indexes them, after the header of reference count 1 (the
	// Vector is not shared, the ArrayPrivate is), capacity and size `n`.
	holds :: proc "contextless" (a: ^Array, n: i64) -> bool {
		d := (^rawptr)(uintptr((^rawptr)(a)^) + ARRAY_DATA_OFFSET)^
		if d == nil || d != rawptr(gde.array_operator_index_const(a, 0)) { return false }
		if rawptr(&([^]Variant)(d)[n - 1]) != rawptr(gde.array_operator_index_const(a, n - 1)) { return false }
		h := ([^]i64)(uintptr(d) - PACKED_DATA_OFFSET)
		return h[0] == 1 && h[1] >= n && h[2] == n && array_stored_type(a) == .NIL
	}
	a := array_new()
	for k in 0 ..< 3 { array_push_back(&a, variant(i64(k))) }
	b := array_new_from_array(a)
	c := array_new()
	for k in 0 ..< 37 { array_push_back(&c, variant(i64(k))) }
	e := array_new()
	array_resize(&e, 2)
	array_resize(&e, 0)
	no_class: StringName
	no_script: Variant
	ti := array_new()
	gde.array_set_typed(&ti, .INT, &no_class, &no_script)
	tn := array_new()
	gde.array_set_typed(&tn, .STRING_NAME, &no_class, &no_script)
	node := name_of("Node")
	to := array_new()
	gde.array_set_typed(&to, .OBJECT, &node, &no_script)
	script, script_owner := layout_script()
	ts := array_new()
	gde.array_set_typed(&ts, .OBJECT, &node, &script_owner)
	ro := array_new()
	array_make_read_only(&ro)
	array_layout_known =
		holds(&a, 3) && holds(&b, 3) && holds(&c, 37) &&
		(^rawptr)(uintptr((^rawptr)(&e)^) + ARRAY_DATA_OFFSET)^ == nil && array_size(&e) == 0 &&
		array_stored_type(&ti) == .INT && array_stored_type(&tn) == .STRING_NAME &&
		array_stored_type(&to) == .OBJECT && (^rawptr)(&node)^ != nil &&
		container_type_names(&to, ARRAY_TYPED_OFFSET, &node, nil) && container_type_names(&ti, ARRAY_TYPED_OFFSET, &no_class, nil) &&
		array_stored_read_only(&ro) && !array_stored_read_only(&a) && !array_stored_read_only(&ti)
	array_same_typed_known = array_layout_known && script != nil &&
		array_stored_type(&ts) == .OBJECT && container_type_names(&ts, ARRAY_TYPED_OFFSET, &node, script)
	debug := os_is_debug_build(os_singleton())
	v: gde.GodotVersion2
	gde.get_godot_version2(&v)
	container_where = v.major == 4 && v.minor < 9
	container_size = CONTAINER_WHERE_OFFSET + (8 if container_where else 0)
	array_private_size = ARRAY_TYPED_OFFSET + container_size
	array_private_known = array_layout_known && name_layout_known && private_shaped(&e, "container", debug) &&
		private_shaped(&ti, "TypedArray", debug) && private_shaped(&to, "TypedArray", debug)
	if array_private_known && container_where {
		array_untyped_where = (^rawptr)(uintptr((^rawptr)(&e)^) + ARRAY_WHERE_OFFSET)^
		array_typed_where = (^rawptr)(uintptr((^rawptr)(&ti)^) + ARRAY_WHERE_OFFSET)^
	}
	for x in ([?]^Array{&ro, &ts, &to, &tn, &ti, &e, &c, &b, &a}) { destroy[.ARRAY](x) }
	gde.variant_destroy(&script_owner)
	destroy[.STRING_NAME](&node)
	check_object_swap()
}

// Whether the ArrayPrivate of `a`, held by `a` alone and not read-only, is laid out as
// `array_made` fills one: a reference count of 1, no read-only proxy, and, when `container_where`,
// `where` naming `named`, as an untyped Array's names "container" and a typed one's "TypedArray". A
// `debug` build pads each allocation with its size, so there the size must be `array_private_size`
// too.
@(private)
private_shaped :: proc "contextless" (a: ^Array, named: string, debug: bool) -> bool {
	p := uintptr((^rawptr)(a)^)
	if (^u32)(p)^ != 1 || (^rawptr)(p + ARRAY_READ_ONLY_OFFSET)^ != nil { return false }
	// Memory::alloc_static's padding: the size, then the element count, then the data. Checked
	// before `where` is read, so a debug engine without it never reads past the allocation.
	if debug && (^u64)(p - 16)^ != u64(array_private_size) { return false }
	if !container_where { return true }
	at := (^cstring)(p + ARRAY_WHERE_OFFSET)^
	return at != nil && string(at) == named
}

// How the in-place reads compare and copy a Variant of each type: by its value at byte 8 (as
// `check_borrow_layout` proves) when it holds nothing counted or allocated, each float component
// equal to the same or to -0 for 0, NaN for NaN; a String by its text; a StringName by its name
// pointer, as StringName's `==` does; and ENGINE for a type the engine compares and copies.
@(private)
Array_Elem :: enum u8 {
	ENGINE,
	NIL,
	BOOL,
	WORD,
	DOUBLE,
	REAL_2,
	REAL_3,
	REAL_4,
	INT_2,
	INT_3,
	INT_4,
	STRING,
	NAME,
}

@(private)
ARRAY_ELEM := [gde.VariantType]Array_Elem {
	.NIL = .NIL, .BOOL = .BOOL, .INT = .WORD, .FLOAT = .DOUBLE, .STRING = .STRING,
	.VECTOR2 = .REAL_2, .VECTOR2I = .INT_2, .RECT2 = .REAL_4, .RECT2I = .INT_4,
	.VECTOR3 = .REAL_3, .VECTOR3I = .INT_3, .TRANSFORM2D = .ENGINE, .VECTOR4 = .REAL_4,
	.VECTOR4I = .INT_4, .PLANE = .REAL_4, .QUATERNION = .REAL_4, .AABB = .ENGINE, .BASIS = .ENGINE,
	.TRANSFORM3D = .ENGINE, .PROJECTION = .ENGINE, .COLOR = .REAL_4, .STRING_NAME = .NAME,
	.NODE_PATH = .ENGINE, .RID = .WORD, .OBJECT = .ENGINE, .CALLABLE = .ENGINE, .SIGNAL = .ENGINE,
	.DICTIONARY = .ENGINE, .ARRAY = .ENGINE, .PACKED_BYTE_ARRAY = .ENGINE,
	.PACKED_INT32_ARRAY = .ENGINE, .PACKED_INT64_ARRAY = .ENGINE, .PACKED_FLOAT32_ARRAY = .ENGINE,
	.PACKED_FLOAT64_ARRAY = .ENGINE, .PACKED_STRING_ARRAY = .ENGINE, .PACKED_VECTOR2_ARRAY = .ENGINE,
	.PACKED_VECTOR3_ARRAY = .ENGINE, .PACKED_COLOR_ARRAY = .ENGINE, .PACKED_VECTOR4_ARRAY = .ENGINE,
	.VARIANT_MAX = .ENGINE,
}

// The kind of `t`; ENGINE for a tag outside the table.
@(private)
array_elem :: #force_inline proc "contextless" (t: gde.VariantType) -> Array_Elem {
	return ARRAY_ELEM[t] if u32(t) < u32(gde.VariantType.VARIANT_MAX) else .ENGINE
}

// The value of a NIL Variant: none, so two NILs are always equal.
@(private)
Array_Nil :: struct {}

// Which search `array_search` runs.
@(private)
Array_Search :: enum u8 { FIND, RFIND, COUNT }

// Whether `a` and `b` are the same float under Math::is_same.
@(private)
float_same :: #force_inline proc "contextless" (a, b: $F) -> bool {
	return a == b || (a != a && b != b)
}

// Whether the values of Variants `x` and `v`, both of the type whose value is an `E`, compare equal
// under Variant::hash_compare.
@(private)
array_value_same :: #force_inline proc "contextless" ($E: typeid, x, v: ^Variant) -> bool {
	p, q := (^E)(&x._opaque[1]), (^E)(&v._opaque[1])
	when E == String {
		return elem_eq(p, q)
	} else when E == f64 {
		return float_same(p^, q^)
	} else when E == [2]f32 || E == [3]f32 || E == [4]f32 {
		#unroll for k in 0 ..< len(p^) { if !float_same(p[k], q[k]) { return false } }
		return true
	} else {
		return p^ == q^
	}
}

// The search `op` for `v` over `xs`, whose values compare as `E`s: the first index from `from` up
// for FIND, the last from `from` down for RFIND, both -1 when none matches, or the count of matches
// for COUNT. False when an element of type `cross`, which StringLikeVariantComparator compares by
// text, is met first: the engine answers then.
@(private)
array_scan :: proc "contextless" ($E: typeid, xs: []Variant, v: ^Variant, cross: gde.VariantType, from: i64, $OP: Array_Search) -> (i64, bool) {
	tag := variant_tag(v)
	when OP == .RFIND {
		for k in 0 ..= from {
			x := &xs[from - k]
			t := variant_tag(x)
			if t == cross { return 0, false }
			hit := t == tag
			when E != Array_Nil { hit = hit && array_value_same(E, x, v) }
			if hit { return from - k, true }
		}
		return -1, true
	} else {
		// A proc's `when` opens no scope: `found` exists only for the COUNT it serves.
		when OP != .FIND { found := i64(0) }
		for i in from ..< i64(len(xs)) {
			x := &xs[i]
			t := variant_tag(x)
			if t == cross { return 0, false }
			hit := t == tag
			when E != Array_Nil { hit = hit && array_value_same(E, x, v) }
			when OP == .FIND {
				if hit { return i, true }
			} else {
				found += i64(hit)
			}
		}
		when OP == .FIND { return -1, true } else { return found, true }
	}
}

// `array_scan` for the kind of `v`. False for a kind the engine compares.
@(private)
array_search :: proc "contextless" (xs: []Variant, v: ^Variant, from: i64, $OP: Array_Search) -> (i64, bool) {
	no := gde.VariantType.VARIANT_MAX
	switch array_elem(variant_tag(v)) {
	case .ENGINE: return 0, false
	case .NIL:    return array_scan(Array_Nil, xs, v, no, from, OP)
	case .BOOL:   return array_scan(u8, xs, v, no, from, OP)
	case .WORD:   return array_scan(i64, xs, v, no, from, OP)
	case .DOUBLE: return array_scan(f64, xs, v, no, from, OP)
	case .REAL_2: return array_scan([2]f32, xs, v, no, from, OP)
	case .REAL_3: return array_scan([3]f32, xs, v, no, from, OP)
	case .REAL_4: return array_scan([4]f32, xs, v, no, from, OP)
	case .INT_2:  return array_scan([2]i32, xs, v, no, from, OP)
	case .INT_3:  return array_scan([3]i32, xs, v, no, from, OP)
	case .INT_4:  return array_scan([4]i32, xs, v, no, from, OP)
	case .STRING: return array_scan(String, xs, v, .STRING_NAME, from, OP)
	case .NAME:   return array_scan(rawptr, xs, v, .STRING, from, OP)
	}
	return 0, false
}

// The elements of `a` when the engine would search them for `v` without converting it: the array
// untyped or typed as `v`'s type. False otherwise, or before `check_array_layout` proved the layout.
@(private)
array_searchable :: #force_inline proc "contextless" (a: ^Array, v: ^Variant) -> ([]Variant, bool) {
	if !array_layout_known { return nil, false }
	typed := array_stored_type(a)
	if typed != .NIL && typed != variant_tag(v) { return nil, false }
	return array_stored(a), true
}

// Array.find in place: the first index from `from` up of an element equal to `v`, or -1. The start
// is the engine's int, so the low 32 bits of `from`, and a negative one finds nothing. False when the
// engine answers.
@(private)
array_stored_find :: #force_inline proc "contextless" (a: ^Array, v: Variant, from: i64) -> (i64, bool) {
	vw := variant_reload(v)
	v := (^Variant)(&vw)
	xs, ok := array_searchable(a, v)
	if !ok { return 0, false }
	from := from
	from = i64(i32(from))
	if len(xs) == 0 || from < 0 { return -1, true }
	return array_search(xs, v, from, .FIND)
}

// Array.rfind in place: the last index from `from` down of an element equal to `v`, or -1. A
// negative start counts from the end, and one still outside the array starts at the last element.
// The start is the engine's int, so the low 32 bits of `from`. False when the engine answers.
@(private)
array_stored_rfind :: #force_inline proc "contextless" (a: ^Array, v: Variant, from: i64) -> (i64, bool) {
	vw := variant_reload(v)
	v := (^Variant)(&vw)
	xs, ok := array_searchable(a, v)
	if !ok { return 0, false }
	n := i64(len(xs))
	if n == 0 { return -1, true }
	from := from
	from = i64(i32(from))
	if from < 0 { from += n }
	if from < 0 || from >= n { from = n - 1 }
	return array_search(xs, v, from, .RFIND)
}

// Array.count in place: how many elements equal `v`. False when the engine answers.
@(private)
array_stored_count :: #force_inline proc "contextless" (a: ^Array, v: Variant) -> (i64, bool) {
	vw := variant_reload(v)
	v := (^Variant)(&vw)
	xs, ok := array_searchable(a, v)
	if !ok { return 0, false }
	return array_search(xs, v, 0, .COUNT)
}

// Array.has in place: whether an element equals `v`. False when the engine answers.
@(private)
array_stored_has :: #force_inline proc "contextless" (a: ^Array, v: Variant) -> (bool, bool) {
	at, ok := array_stored_find(a, v, 0)
	return at != -1, ok
}

// Array.get in place: a copy of element `index`, its value copied as is when it holds nothing
// counted or allocated and through the engine's Variant copy otherwise. False when the engine
// answers, as it does for an index out of range, with its error.
@(private)
array_stored_get :: #force_inline proc "contextless" (a: ^Array, index: i64) -> (out: Variant, ok: bool) {
	if !array_layout_known { return }
	xs := array_stored(a)
	if index < 0 || index >= i64(len(xs)) { return }
	return stored_copy(&xs[index]), true
}

// Array.set in place: element `index` of `a` becomes a copy of `v`, made by `stored_copy`, the old
// element released by `stored_release` after the copy is taken, as the engine's assignment
// releases it. True when stored. False with nothing written when the engine must do more: a
// read-only Array or an index out of range, where it prints its error; a value
// `array_value_fits` leaves to it; and a failed allocation. Storage shared with a duplicate is
// forked first (`array_slot`). The generated `set` tries this first (tools/odin_bindgen.py
// IN_PLACE).
@(private)
array_stored_set :: #force_inline proc "contextless" (a: ^Array, index: i64, v: Variant) -> bool {
	if !array_layout_known || array_stored_read_only(a) { return false }
	if u64(index) >= u64(array_stored_size(a)) { return false }
	w := variant_reload(v)
	slot, _, ok := array_slot(a, 0)
	if !ok { return false }
	x := &([^]Variant)(slot^)[index]
	// The common store inline, with the type check `stored_kind` makes; the copy for the rest out of
	// line, which inlined slowed the common store from 2.9 ns to 6.7 ns.
	if stored_put(x, (^Variant)(&w), array_stored_type(a)) { return true }
	return array_stored_replace(a, x, v)
}

// `array_stored_set` of a value `stored_put` leaves: when it fits `a` (`array_value_fits`), the
// element `x` of `a` becomes a copy of `v` (`stored_copy`), the old element released after
// (`stored_replace`).
@(private)
array_stored_replace :: proc "contextless" (a: ^Array, x: ^Variant, v: Variant) -> bool {
	vw := variant_reload(v)
	v := (^Variant)(&vw)
	if !array_value_fits(a, v) { return false }
	if stored_object_swap(x, v) { return true }
	c := stored_copy(v)
	stored_replace(x, &c)
	return true
}

// Whether `a` keeps `v` as given, as ContainerTypeValidate::validate passes it: any value when
// untyped, a value of its type, and for an OBJECT type what `container_object_fits` passes. False
// for a value the engine converts, checks or refuses.
@(private)
array_value_fits :: #force_inline proc "contextless" (a: ^Array, v: ^Variant) -> bool {
	typed := array_stored_type(a)
	if typed == .NIL { return true }
	if typed == .OBJECT { return array_same_typed_known && container_object_fits(uintptr((^rawptr)(a)^) + ARRAY_TYPED_OFFSET, v) }
	return variant_tag(v) == typed
}

// Whether ContainerTypeValidate::validate passes `v` as given into the ContainerType at `t`, typed
// OBJECT: NIL, and an Object `object_fits` passes against the type's class, which the engine must
// define itself (`native_class_tag`). False when the engine must validate: a script on the type, a
// class an extension registers, a freed Object or one of another class, where it prints its
// error, and anything else, which it converts or rejects. For callers that checked the
// ContainerType layout (`array_same_typed_known`, `dict_same_typed_known`).
@(private)
container_object_fits :: proc "contextless" (t: uintptr, v: ^Variant) -> bool {
	if (^rawptr)(t + 16)^ != nil { return false }
	tag, kept: rawptr
	slot := &kept
	if class := (^rawptr)(t + 8)^; class != nil {
		tag, slot = native_class_tag(class)
		if tag == nil { return false }
		if slot == nil { slot = &kept }
	}
	last := intrinsics.atomic_load_explicit(slot, .Relaxed)
	seen := last
	if !object_fits(v, tag, &seen) { return false }
	if seen != last { intrinsics.atomic_store_explicit(slot, seen, .Relaxed) }
	return true
}

// The elements of `a`, which is not read-only, to write in place, storage shared with a duplicate
// forked first (`array_slot`). False when the engine must write: a read-only Array, where it
// prints its error, and a failed allocation. Only when `array_layout_known`.
@(private)
array_stored_own :: #force_inline proc "contextless" (a: ^Array) -> ([]Variant, bool) {
	slot, h, ok := array_slot(a, 0)
	if !ok { return nil, false }
	if h == nil { return nil, true }
	return ([^]Variant)(slot^)[:h[2]], true
}

// Array.fill in place: every element of `a` becomes a copy of `v`, what an element held released
// after it (`array_fill_from`). A value of a type the engine copies itself is copied by `stored_copy`
// for each element. False with nothing written when the engine must do more: for an Array
// `array_stored_own` leaves to it and for a value `array_value_fits` leaves to it. The generated
// `fill` tries this first (tools/odin_bindgen.py IN_PLACE).
@(private)
array_stored_fill :: #force_inline proc "contextless" (a: ^Array, v: Variant) -> bool {
	if !array_layout_known { return false }
	v := v
	tag := variant_tag(&v)
	if !array_value_fits(a, &v) { return false }
	kind := array_elem(tag)
	xs, ok := array_stored_own(a)
	if !ok { return false }
	if kind == .ENGINE || (kind == .STRING && !string_layout_known) || (kind == .NAME && !name_layout_known) {
		return array_fill_from(a, xs, 0, &v)
	}
	at := rawptr(&v._opaque[VARIANT_DATA_WORD])
	from := ([^]u64)(&v)
	for &x, i in xs {
		if stored_holds(&x) { return array_fill_from(a, xs, i, &v) }
		if kind == .NAME {
			name_ref((^StringName)(at))
		} else if kind == .STRING {
			string_ref((^String)(at))
		}
		(^u32)(&x)^ = u32(tag)
		to := ([^]u64)(&x)
		to[1], to[2] = from[1], from[2]
	}
	return true
}

// `array_stored_fill` of `a`, whose elements are `own` (`array_stored_own`), from element `first`
// on, for elements that hold something to release and a `v` the engine copies. Freeing an object
// runs its destructor, which may change `a`, so the elements are read again after each release that
// may free one, any but a String's or a StringName's, and the fill goes on over what `a` then
// holds.
@(private)
array_fill_from :: #force_no_inline proc "contextless" (a: ^Array, own: []Variant, first: int, v: ^Variant) -> bool {
	xs := own
	for i := first; i < len(xs); i += 1 {
		c := stored_copy(v)
		frees := array_elem(variant_tag(&xs[i])) == .ENGINE
		stored_replace(&xs[i], &c)
		if frees { xs = array_stored_own(a) or_return }
	}
	return true
}

// Array.reverse where it only swaps: the elements of `a` in the opposite order, each moved as its
// 24 bytes, as the engine's swap moves a Variant. False with nothing written for an Array
// `array_stored_own` leaves to the engine. The generated `reverse` tries this first
// (tools/odin_bindgen.py IN_PLACE).
@(private)
array_stored_reverse :: #force_inline proc "contextless" (a: ^Array) -> bool {
	if !array_layout_known { return false }
	xs, ok := array_stored_own(a)
	if !ok { return false }
	#no_bounds_check for i in 0 ..< len(xs) / 2 {
		xs[i], xs[len(xs) - 1 - i] = xs[len(xs) - 1 - i], xs[i]
	}
	return true
}

// Makes the Variant at `x`, inside an Array or a Dictionary typed `typed` (NIL when untyped), a
// copy of `v`. True when stored. False with nothing written when the engine must do more than
// store: `v` is of another type than `typed`, which the engine converts or refuses; `x` holds
// something counted or allocated, which it releases; or `v` is of a type it copies itself.
@(private)
stored_put :: #force_inline proc "contextless" (x, v: ^Variant, typed: gde.VariantType) -> bool {
	kind, ok := stored_kind(v, typed)
	if !ok { return false }
	switch array_elem(variant_tag(x)) {
	case .ENGINE, .STRING, .NAME: return false
	case .NIL, .BOOL, .WORD, .DOUBLE, .REAL_2, .REAL_3, .REAL_4, .INT_2, .INT_3, .INT_4:
	}
	stored_write(x, v, kind)
	return true
}

// The kind of `v` when an Array or a Dictionary typed `typed` (NIL when untyped) can store it as
// `stored_write` does. False when the engine must store it: `v` is of another type than `typed`,
// which the engine converts or refuses, or of a type it copies itself.
@(private)
stored_kind :: #force_inline proc "contextless" (v: ^Variant, typed: gde.VariantType) -> (Array_Elem, bool) {
	tag := variant_tag(v)
	if typed != .NIL && typed != tag { return .ENGINE, false }
	kind := array_elem(tag)
	if kind == .ENGINE || (kind == .STRING && !string_layout_known) || (kind == .NAME && !name_layout_known) { return kind, false }
	return kind, true
}

// Writes a copy of `v`, of kind `kind` from `stored_kind`, over the Variant at `x`, which holds
// nothing to release or is not yet constructed.
@(private)
stored_write :: #force_inline proc "contextless" (x, v: ^Variant, kind: Array_Elem) {
	at := rawptr(&v._opaque[VARIANT_DATA_WORD])
	if kind == .NAME {
		name_ref((^StringName)(at))
	} else if kind == .STRING {
		string_ref((^String)(at))
	}
	// The type and the two words of the value go over one at a time. The caller has often just
	// written `v` in those same pieces, and one 24-byte copy would wait for them to reach memory.
	// The loads are volatile so that LLVM does not merge the two value words into one 16-byte load,
	// which waits the same way on two 8-byte stores. The type goes in as a whole word with its
	// padding zeroed, since a later read of the element copies that word whole, and an 8-byte load
	// over a 4-byte store waits too (pop_back of an element push_back just wrote, 4.4 to 5.3 ns).
	from, to := ([^]u64)(v), ([^]u64)(x)
	to[0] = u64((^u32)(v)^)
	to[1], to[2] = intrinsics.volatile_load(&from[1]), intrinsics.volatile_load(&from[2])
}

// Moves the Variant `c` over `x`, which holds nothing to release, word by word: `c` is often one
// the engine's Variant copy just wrote in 8-byte pieces, which a 16-byte load of its two value
// words waits on (Array.set of a RefCounted, about half of array_set's own time), as an 8-byte
// load of the type waits on the 4-byte store of it. The type goes in as a whole word with its
// padding zeroed, as `stored_write` puts it. The loads are volatile so that LLVM does not merge
// them.
@(private)
stored_move :: #force_inline proc "contextless" (x, c: ^Variant) {
	from, to := ([^]u64)(c), ([^]u64)(x)
	to[0] = u64(intrinsics.volatile_load((^u32)(c)))
	to[1], to[2] = intrinsics.volatile_load(&from[1]), intrinsics.volatile_load(&from[2])
}

// A copy of `x`, its value copied as is when it holds nothing counted or allocated, a StringName by
// `name_ref`, a String by `string_ref`, and through the engine's Variant copy otherwise. You
// destroy it.
@(private)
stored_copy :: #force_inline proc "contextless" (x: ^Variant) -> (out: Variant) {
	// A StringName or String takes its new reference here and is then copied as is, through the
	// same switch as before: a separate branch for it splits the copy into byte stores, which the
	// caller's wide read of `out` stalls on.
	elem := array_elem(variant_tag(x))
	at := rawptr(&x._opaque[VARIANT_DATA_WORD])
	if elem == .NAME && name_layout_known {
		name_ref((^StringName)(at))
		elem = .NIL
	} else if elem == .STRING && string_layout_known {
		string_ref((^String)(at))
		elem = .NIL
	}
	switch elem {
	case .ENGINE:
		// An Object that is not a RefCounted holds no reference (ObjData::ref takes one only for an
		// ObjectID with bit 63 set), so its Variant is copied as is, freed or not.
		if variant_tag(x) == .OBJECT && x._opaque[VARIANT_DATA_WORD] & (1 << 63) == 0 { out = x^ } else { gde.variant_new_copy(&out, x) }
	case .STRING, .NAME: gde.variant_new_copy(&out, x)
	case .NIL, .BOOL, .WORD, .DOUBLE, .REAL_2, .REAL_3, .REAL_4, .INT_2, .INT_3, .INT_4: out = x^
	}
	return
}

// `stored_copy` of each of the `n` Variants at `src` into `dst`, which holds nothing to release:
// all their bytes copied at once, then a reference taken in place for each that holds one. Copying
// them one at a time through `stored_copy` built each copy on the stack and then moved it, a
// third more time for an Array fork of 64 ints.
@(private)
stored_copy_run :: proc "contextless" (dst, src: [^]Variant, n: int) {
	intrinsics.mem_copy_non_overlapping(dst, src, n * size_of(Variant))
	#no_bounds_check for i in 0 ..< n {
		x := &dst[i]
		at := rawptr(&x._opaque[VARIANT_DATA_WORD])
		switch array_elem(variant_tag(x)) {
		case .NAME: if name_layout_known { name_ref((^StringName)(at)) } else { gde.variant_new_copy(x, &src[i]) }
		case .STRING: if string_layout_known { string_ref((^String)(at)) } else { gde.variant_new_copy(x, &src[i]) }
		case .ENGINE:
			// An Object that is not a RefCounted holds no reference (`stored_copy`).
			if variant_tag(x) != .OBJECT || x._opaque[VARIANT_DATA_WORD] & (1 << 63) != 0 { gde.variant_new_copy(x, &src[i]) }
		case .NIL, .BOOL, .WORD, .DOUBLE, .REAL_2, .REAL_3, .REAL_4, .INT_2, .INT_3, .INT_4:
		}
	}
}

// Array.front in place: a copy of the first element. False when the engine answers, as it does for
// an empty array, with its error.
@(private)
array_stored_front :: #force_inline proc "contextless" (a: ^Array) -> (Variant, bool) {
	return array_stored_get(a, 0)
}

// Array.back in place: a copy of the last element. False when the engine answers, as it does for an
// empty array, with its error.
@(private)
array_stored_back :: #force_inline proc "contextless" (a: ^Array) -> (Variant, bool) {
	if !array_layout_known { return {}, false }
	return array_stored_get(a, array_stored_size(a) - 1)
}

// Array.pick_random in place: a copy of element `Math::rand() % size`, as the engine picks. The draw
// comes from the engine's global generator through the `randi` utility, which returns
// `Math::rand()`, so `seed` repeats the engine's picks; that generator's state is the engine's, so
// the one draw stays an engine call. False when the engine answers, as it does for an empty array,
// with its error.
@(private)
array_stored_pick_random :: #force_inline proc "contextless" (a: ^Array) -> (Variant, bool) {
	if !array_layout_known { return {}, false }
	n := array_stored_size(a)
	if n == 0 { return {}, false }
	return array_stored_get(a, utility_randi() % n)
}

// The slot of `a` that holds its storage, and the storage's header, nil when `a` has none, for a
// write that changes the size by `delta`, as `packed_own` gives a packed array's: storage shared
// with a duplicate is first forked (`array_fork`) to the capacity CowData gives it. Then `a` alone
// holds it. Not ok, with nothing changed, when the engine must write: a read-only Array, where it
// prints its error, and a failed allocation. Only when `array_layout_known`.
@(private)
array_slot :: #force_inline proc "contextless" (a: ^Array, delta: i64) -> (slot: ^rawptr, h: [^]i64, ok: bool) {
	if array_stored_read_only(a) { return nil, nil, false }
	slot = (^rawptr)(uintptr((^rawptr)(a)^) + ARRAY_DATA_OFFSET)
	if slot^ == nil { return slot, nil, true }
	h = ([^]i64)(uintptr(slot^) - PACKED_DATA_OFFSET)
	if intrinsics.atomic_load(&h[0]) == 1 { return slot, h, true }
	h = array_fork(slot, h, cow_capacity(h[1], h[2] + max(delta, 0)), array_stored_type(a))
	return slot, h, h != nil
}

// `cow_fork` for Variants: the storage at `slot`, with header `h`, that other Arrays share,
// replaced by new storage of `capacity`, at least its size, holding a copy of each element made by
// `stored_copy`, or as its 24 bytes for an Array typed `t` to a scalar (`array_counted`). Then this
// Array's reference to the old storage is given up, which frees it when that was the last, each
// element of an Array `array_counted` holds released first as `stored_release` releases it. The new
// header; nil with nothing changed when the allocator fails.
@(private)
array_fork :: proc "contextless" (slot: ^rawptr, h: [^]i64, capacity: i64, t: gde.VariantType) -> [^]i64 {
	old := ([^]Variant)(slot^)
	slot^ = nil
	n := cow_realloc(slot, capacity, size_of(Variant))
	if n == nil {
		slot^ = old
		return nil
	}
	size := h[2]
	xs := ([^]Variant)(slot^)
	counted := array_counted(t)
	if counted {
		stored_copy_run(xs, old, int(size))
	} else {
		intrinsics.mem_copy_non_overlapping(xs, old, int(size) * size_of(Variant))
	}
	n[2] = size
	if intrinsics.atomic_sub(&h[0], 1) != 1 { return n }
	if counted {
		#no_bounds_check for i in 0 ..< size { stored_release(&old[i]) }
	}
	static_free(h)
	return n
}

// Releases what Variant `x` holds through the engine's Variant destructor when it holds something
// counted or allocated, as the destructor of an Array's element does. An Object that is not a
// RefCounted holds nothing to release (ObjData::unref).
@(private)
stored_release :: #force_inline proc "contextless" (x: ^Variant) {
	if stored_holds(x) { gde.variant_destroy(x) }
}

// Whether `x` holds something `stored_release` must release.
@(private)
stored_holds :: #force_inline proc "contextless" (x: ^Variant) -> bool {
	switch array_elem(variant_tag(x)) {
	case .ENGINE: return variant_tag(x) != .OBJECT || x._opaque[VARIANT_DATA_WORD] & (1 << 63) != 0
	case .STRING, .NAME: return true
	case .NIL, .BOOL, .WORD, .DOUBLE, .REAL_2, .REAL_3, .REAL_4, .INT_2, .INT_3, .INT_4:
	}
	return false
}

// Moves the Variant `c` over `x`, inside an Array or a Dictionary, and then releases what `x` held.
// That may free an object, whose destructor may read or change the container, so the new value is
// in place first, and `x` must not be used after.
@(private)
stored_replace :: #force_inline proc "contextless" (x, c: ^Variant) {
	old: Variant = ---
	stored_move(&old, x)
	stored_move(x, c)
	stored_release(&old)
}

// Whether `v`, a RefCounted, went into `x`, a RefCounted, in place: the engine's one
// `ref_set_object` takes the new reference and then releases the old, freeing its object when that
// was the last, the order Variant::ObjData::ref keeps, in place of a Variant copy and destroy. The
// ObjectID goes in first, so the old object's destructor, should it read `x`, finds the new
// object whole. A new object that cannot be referenced, as ObjData::ref leaves it, leaves `x` an
// empty Object. False with nothing written for anything else, and when `object_swap_known` is not.
@(private)
stored_object_swap :: #force_inline proc "contextless" (x, v: ^Variant) -> bool {
	if !object_swap_known || variant_tag(x) != .OBJECT || variant_tag(v) != .OBJECT { return false }
	if x._opaque[VARIANT_DATA_WORD] & v._opaque[VARIANT_DATA_WORD] & (1 << 63) == 0 { return false }
	x._opaque[VARIANT_DATA_WORD] = v._opaque[VARIANT_DATA_WORD]
	to := &x._opaque[VARIANT_DATA_WORD + 1]
	gde.ref_set_object(gde.RefPtr(to), gde.ObjectPtr(uintptr(v._opaque[VARIANT_DATA_WORD + 1])))
	if to^ == 0 { x._opaque[VARIANT_DATA_WORD] = 0 }
	return true
}

// Sets `object_swap_known` from two RefCounted, each held by one Variant alone: after
// `stored_object_swap` of the second over the first, both Variants hold the second, whose count is
// then 2, and the first is freed; destroying both then frees the second. Only when
// `array_layout_known`, whose checks prove the Variant's ObjectID and pointer words.
@(private)
check_object_swap :: proc "contextless" () {
	if !array_layout_known { return }
	class := name_of("RefCounted")
	defer destroy[.STRING_NAME](&class)
	o1, o2 := gde.classdb_construct_object3(&class), gde.classdb_construct_object3(&class)
	x, y: Variant
	from_type[.OBJECT](&x, &o1)
	from_type[.OBJECT](&y, &o2)
	// Each Variant now holds its own reference, so the one the construction took goes.
	release(RefCounted(o1))
	release(RefCounted(o2))
	id1, id2 := x._opaque[VARIANT_DATA_WORD], y._opaque[VARIANT_DATA_WORD]
	object_swap_known = true
	swapped := stored_object_swap(&x, &y)
	object_swap_known =
		swapped && id1 & id2 & (1 << 63) != 0 && x._opaque == y._opaque &&
		gde.object_get_instance_from_id(gde.ObjectInstanceID(id1)) == nil &&
		ref_counted_get_reference_count(RefCounted(o2)) == 2
	gde.variant_destroy(&x)
	gde.variant_destroy(&y)
	object_swap_known = object_swap_known && gde.object_get_instance_from_id(gde.ObjectInstanceID(id2)) == nil
}

// Array.insert, push_back, push_front and append in place: a copy of `v` goes in at `index` of
// `a`, counted from the end when negative as insert counts it, and the elements from there move up
// one by their 24 bytes, as the engine's CowData relocates them. Storage that is missing or full
// is made or grown as CowData makes it (`cow_reserve`). True when stored. False with nothing
// written when the engine must do more: for an Array `array_slot` leaves to it, for an index out
// of range, where it prints its error, for a value `stored_kind` leaves to it, and for a failed
// allocation. The generated methods try this first (tools/odin_bindgen.py IN_PLACE), push_back
// and append at the size, push_front at 0.
@(private)
array_stored_insert :: #force_inline proc "contextless" (a: ^Array, index: i64, v: Variant) -> bool {
	if !array_layout_known { return false }
	if array_stored_read_only(a) { return false }
	n := array_stored_size(a)
	at := index + n if index < 0 else index
	if u64(at) > u64(n) { return false }
	vw := variant_reload(v)
	v := (^Variant)(&vw)
	kind, stores := stored_kind(v, array_stored_type(a))
	if !stores {
		if !array_value_fits(a, v) { return false }
		v^ = stored_copy(v)
		kind = .NIL
	}
	slot, h, ok := array_slot(a, 1)
	if ok { h = cow_reserve(slot, h, 1, size_of(Variant)) }
	if h == nil {
		if !stores { stored_release(v) }
		return false
	}
	xs := ([^]Variant)(slot^)
	#no_bounds_check {
		if at < n { small_move(&xs[at + 1], &xs[at], int(n - at) * size_of(Variant)) }
		stored_write(&xs[at], v, kind)
	}
	h[2] = n + 1
	return true
}

// Array.push_back and append in place, as `array_stored_insert` at the size.
@(private)
array_stored_push_back :: #force_inline proc "contextless" (a: ^Array, v: Variant) -> bool {
	if !array_layout_known { return false }
	return array_stored_insert(a, array_stored_size(a), v)
}

// Array.remove_at in place: element `index` of `a`, counted from the end when negative, is taken
// out as `array_taken` takes it, then released through the engine's Variant destructor when it
// holds something counted or allocated. False with nothing written when the engine must do more:
// for an Array `array_slot` leaves to it and for an index out of range, where it prints its error.
// The generated `remove_at` tries this first (tools/odin_bindgen.py IN_PLACE).
@(private)
array_stored_remove_at :: #force_inline proc "contextless" (a: ^Array, index: i64) -> bool {
	if !array_layout_known { return false }
	x, ok := array_taken(a, index)
	if !ok { return false }
	stored_release(&x)
	return true
}

// Array.pop_at, pop_back and pop_front in place: element `index` of `a`, counted from the end when
// negative, is taken out as `array_taken` takes it, with its references. A NIL Variant for an
// empty Array, as the engine answers with no error. False with nothing written when the engine
// must do more, as for `array_stored_remove_at`. The generated methods try this first
// (tools/odin_bindgen.py IN_PLACE), pop_back at -1, pop_front at 0.
@(private)
array_stored_pop_at :: #force_inline proc "contextless" (a: ^Array, index: i64) -> (out: Variant, ok: bool) {
	if !array_layout_known || array_stored_read_only(a) { return }
	if array_stored_size(a) == 0 { return {}, true }
	return array_taken(a, index)
}

// Array.erase in place: the first element of `a` equal to `v`, as `array_stored_find` compares
// them, removed as `array_stored_remove_at` removes it, and nothing done when none is. False with
// nothing written when the engine must answer: for a search `array_stored_find` leaves to it, for
// a read-only Array, where it prints its error, and for a removal `array_stored_remove_at` leaves
// to it. The generated `erase` tries this first (tools/odin_bindgen.py IN_PLACE).
@(private)
array_stored_erase :: #force_inline proc "contextless" (a: ^Array, v: Variant) -> bool {
	at, ok := array_stored_find(a, v, 0)
	if !ok || array_stored_read_only(a) { return false }
	return at < 0 || array_stored_remove_at(a, at)
}

// Element `index` of `a`, counted from the end when negative, moved out as its 24 bytes, the
// elements after it moved down one over it as the engine's CowData relocates them, and the storage
// then freed or shrunk as CowData frees or shrinks it (`cow_shrink`). Not ok with nothing written
// for an Array `array_slot` leaves to the engine and for an index out of range.
@(private)
array_taken :: #force_inline proc "contextless" (a: ^Array, index: i64) -> (x: Variant, ok: bool) {
	if array_stored_read_only(a) { return }
	size := array_stored_size(a)
	at := index + size if index < 0 else index
	if u64(at) >= u64(size) { return }
	slot, h, owned := array_slot(a, -1)
	if !owned { return }
	n := size - 1
	xs := ([^]Variant)(slot^)
	#no_bounds_check {
		x = xs[at]
		if at < n { small_move(&xs[at], &xs[at + 1], int(n - at) * size_of(Variant)) }
	}
	h[2] = n
	cow_shrink(slot, h, n, size_of(Variant))
	return x, true
}

// Whether an Array typed `t` may hold elements `stored_release` must release: an untyped one, and
// one typed to a String, a StringName or a type the engine counts or allocates. An Array typed to
// a scalar holds only that type, which needs no release.
@(private)
array_counted :: #force_inline proc "contextless" (t: gde.VariantType) -> bool {
	#partial switch array_elem(t) {
	case .ENGINE, .NIL, .STRING, .NAME: return true
	}
	return false
}

// CowData::_unref for the elements of an Array, at `slot`: the Array gives up its reference to its
// storage and is left with none, and the storage is freed when that was the last reference, each
// element released first as `stored_release` releases it unless the Array is typed `t` to a
// scalar, whose elements hold nothing to release.
@(private)
array_unref :: proc "contextless" (slot: ^rawptr, t: gde.VariantType) {
	p := slot^
	if p == nil { return }
	slot^ = nil
	h := ([^]i64)(uintptr(p) - PACKED_DATA_OFFSET)
	if intrinsics.atomic_sub(&h[0], 1) != 1 { return }
	if array_counted(t) {
		#no_bounds_check for &x in ([^]Variant)(p)[:h[2]] { stored_release(&x) }
	}
	static_free(h)
}

// Array.clear in place, which is Vector::clear: `a` is left empty as `array_unref` leaves it.
// False with nothing changed for a read-only Array, where the engine prints its error. The
// generated `clear` tries this first (tools/odin_bindgen.py IN_PLACE).
@(private)
array_stored_clear :: #force_inline proc "contextless" (a: ^Array) -> bool {
	if !array_layout_known || array_stored_read_only(a) { return false }
	array_unref((^rawptr)(uintptr((^rawptr)(a)^) + ARRAY_DATA_OFFSET), array_stored_type(a))
	return true
}

// The value Array::resize gives each new element of an Array typed `t`: NIL for an untyped Array
// and for one typed OBJECT, and otherwise the default VariantInternal::initialize makes, all zeros
// but a Quaternion's w and a Color's alpha of 1. Not ok for a type whose default the engine
// allocates.
@(private)
array_fresh :: #force_inline proc "contextless" (t: gde.VariantType) -> (out: Variant, ok: bool) {
	if t == .NIL || t == .OBJECT { return {}, true }
	if array_elem(t) == .ENGINE { return {}, false }
	(^u32)(&out)^ = u32(t)
	if t == .QUATERNION || t == .COLOR { (^f32)(uintptr(&out) + VARIANT_DATA_OFFSET + 12)^ = 1 }
	return out, true
}

// Releases the elements of `a` from `size` on, in order, each leaving NIL in its place. Freeing an
// object runs its destructor, which may change `a`, so the storage is read again after each
// release, and elements added meanwhile go too. The slot of `a` that holds its storage and the
// storage's header. Not ok when a destructor left `a` read-only or with fewer than `size` elements,
// or a fork failed: the engine then resizes what is left.
@(private)
array_cut :: proc "contextless" (a: ^Array, size: i64) -> (slot: ^rawptr, h: [^]i64, ok: bool) {
	slot, h = array_slot(a, 0) or_return
	for i := size; h != nil && i < h[2]; i += 1 {
		x := &([^]Variant)(slot^)[i]
		if !stored_holds(x) { continue }
		nothing: Variant
		stored_replace(x, &nothing)
		slot, h = array_slot(a, 0) or_return
	}
	return slot, h, h != nil && h[2] >= size
}

// Array.resize in place: the size of `a` becomes `size`. The elements cut off are released as
// `stored_release` releases them (`array_cut`) and the storage then shrunk as CowData shrinks it
// (`cow_shrink`), a size of 0 leaving `a` with none as `array_unref` does; a new element is
// `array_fresh`'s value, in storage grown as CowData grows it (`cow_reserve`). True when done,
// and the generated `resize` then returns OK (tools/odin_bindgen.py IN_PLACE). False with nothing
// changed when the engine must answer: for a negative size and a read-only Array, where it prints
// its error and returns one, for an Array `array_slot` leaves to it, for new elements of a type
// whose default it allocates, and for a failed allocation.
@(private)
array_stored_resize :: proc "contextless" (a: ^Array, size: i64) -> bool {
	if !array_layout_known || size < 0 || array_stored_read_only(a) { return false }
	n := array_stored_size(a)
	if size == n { return true }
	if size == 0 {
		array_unref((^rawptr)(uintptr((^rawptr)(a)^) + ARRAY_DATA_OFFSET), array_stored_type(a))
		return true
	}
	fresh: Variant
	if size > n {
		ok: bool
		fresh, ok = array_fresh(array_stored_type(a))
		if !ok { return false }
	}
	slot, h, owned := array_slot(a, size - n)
	if !owned { return false }
	if size < n {
		if array_counted(array_stored_type(a)) {
			slot, h = array_cut(a, size) or_return
		}
		h[2] = size
		cow_shrink(slot, h, size, size_of(Variant))
		return true
	}
	h = cow_reserve(slot, h, size - n, size_of(Variant))
	if h == nil { return false }
	xs := ([^]Variant)(slot^)
	#no_bounds_check for i in n ..< size { xs[i] = fresh }
	h[2] = size
	return true
}

// A new empty Array typed as `a`, allocated as memnew(ArrayPrivate) allocates one: a reference
// count of 1, no read-only proxy, no elements, and the ContainerTypeValidate of `a` copied, its
// class name with one more reference. Not ok, with nothing made, when the engine must make it:
// before `array_private_known`, for a type with a script, whose references the engine counts, and
// when the allocator fails.
@(private)
array_made :: proc "contextless" (a: ^Array) -> (out: Array, ok: bool) {
	if !array_private_known { return }
	from := uintptr((^rawptr)(a)^) + ARRAY_TYPED_OFFSET
	if (^rawptr)(from + 16)^ != nil { return }
	p := static_alloc(uint(array_private_size))
	if p == nil { return }
	intrinsics.mem_zero(p, ARRAY_TYPED_OFFSET)
	(^u32)(p)^ = 1
	to := uintptr(p) + ARRAY_TYPED_OFFSET
	intrinsics.mem_copy_non_overlapping(rawptr(to), rawptr(from), array_private_size - ARRAY_TYPED_OFFSET)
	name_ref((^StringName)(to + 8))
	(^rawptr)(&out)^ = p
	return out, true
}

// The `where` of an untyped Array's ContainerTypeValidate, the engine's static "container" string,
// read by `check_array_layout` from an Array the engine made, for `array_untyped`.
@(private)
array_untyped_where: rawptr

// A new empty untyped Array, its ArrayPrivate allocated as Array() allocates one: a reference
// count of 1, no read-only proxy, no elements, and a ContainerTypeValidate of type NIL with no
// class name or script, its `where` the engine's "container". Not ok, with nothing made, before
// `array_private_known` and when the allocator fails.
@(private)
array_untyped :: #force_inline proc "contextless" () -> (out: Array, ok: bool) {
	return array_blank(.NIL, array_untyped_where)
}

// The `where` of a typed Array's ContainerTypeValidate, the engine's static "TypedArray" string,
// read by `check_array_layout` from an Array the engine typed, for `array_typed`.
@(private)
array_typed_where: rawptr

// A new empty Array of type `t` with no class name or script, its ArrayPrivate allocated as Array()
// allocates one and its ContainerTypeValidate's `where` set to `named`, as `array_untyped` and
// `array_typed` describe. Not ok, with nothing made, before `array_private_known` and when the
// allocator fails.
@(private)
array_blank :: proc "contextless" (t: gde.VariantType, named: rawptr) -> (out: Array, ok: bool) {
	if !array_private_known { return }
	p := static_alloc(uint(array_private_size))
	if p == nil { return }
	intrinsics.mem_zero(p, array_private_size)
	(^u32)(p)^ = 1
	(^i32)(uintptr(p) + ARRAY_TYPED_OFFSET)^ = i32(t)
	if container_where { (^rawptr)(uintptr(p) + ARRAY_WHERE_OFFSET)^ = named }
	(^rawptr)(&out)^ = p
	return out, true
}

// The typed Array constructor in place (Array::Array(const Array &, uint32_t, const StringName &,
// const Variant &) in core/variant/array.cpp of Godot 4.7-stable) for a type `type_` with no
// script: a new Array as `array_untyped` makes one, typed `type_` as Array::set_typed types it, a
// class name with one more reference for OBJECT, its `where` the engine's "TypedArray" even for
// NIL, then Array::assign of `base`. When `type_` is NIL or `base` is typed to it, and for OBJECT
// where `object_take` lets it share once each element passes `object_fits` where it says CHECK,
// the new Array shares the storage of `base` with one more reference. Otherwise it gets storage of
// its own, sized as Array::resize sizes it for that many (`cow_reserve`): from an untyped `base`,
// a copy of each element that holds `type_` (`stored_copy`) and the conversion of each that does
// not; from a `base` typed otherwise, the conversion of each. A conversion is built as
// Variant::construct builds it, for the pairs `array_converts` lists (`array_convert`). Not ok,
// with nothing made, when the engine must construct: for an out-of-range type, a class name on a
// type other than OBJECT or a script, which it checks, a `base` typed or holding an element it
// converts otherwise, checks or rejects, before `array_private_known` and when the allocator
// fails. The generated typed constructor tries this first (tools/odin_bindgen.py
// LIFETIME_IN_PLACE).
@(private)
array_typed :: proc "contextless" (base: ^Array, type_: i64, class_name: ^StringName, script: ^Variant) -> (out: Array, ok: bool) {
	if !array_private_known || type_ < 0 || type_ > i64(gde.VariantType.OBJECT) || variant_tag(script) != .NIL { return }
	t := gde.VariantType(type_)
	class := (^rawptr)(class_name)^
	if class != nil && t != .OBJECT { return }
	from := array_stored_type(base)
	src := (^rawptr)(uintptr((^rawptr)(base)^) + ARRAY_DATA_OFFSET)^
	if t == .OBJECT {
		if !array_same_typed_known { return }
		typed := [3]rawptr{rawptr(uintptr(gde.VariantType.OBJECT)), class, nil}
		take, tag := object_take(uintptr(&typed), uintptr((^rawptr)(base)^) + ARRAY_TYPED_OFFSET)
		if take == .ENGINE { return }
		if take == .CHECK {
			seen: rawptr
			for &y in array_stored(base) { if !object_fits(&y, tag, &seen) { return } }
		}
		out = array_blank(t, array_typed_where) or_return
		(^StringName)(uintptr((^rawptr)(&out)^) + ARRAY_TYPED_OFFSET + 8)^ = name_ref(class_name)
	} else if array_takes_as_is(t, from) {
		out = array_blank(t, array_typed_where) or_return
	} else {
		ys := array_stored(base)
		mixed := array_converts_all(ys, t, from) or_return
		out = array_blank(t, array_typed_where) or_return
		p := (^rawptr)(&out)^
		if !array_fill_converted((^rawptr)(uintptr(p) + ARRAY_DATA_OFFSET), ys, t, mixed) {
			static_free(p)
			return {}, false
		}
		return out, true
	}
	if src != nil { intrinsics.atomic_add(&([^]i64)(uintptr(src) - PACKED_DATA_OFFSET)[0], 1) }
	(^rawptr)(uintptr((^rawptr)(&out)^) + ARRAY_DATA_OFFSET)^ = src
	return out, true
}

// Whether Array::assign converts in house the elements `ys` of an Array typed `from` into one
// typed `t`, a pair `array_takes_as_is` does not pass: when `from` is untyped or a type
// `array_converts` lists for `t`, and each element holds `t` or such a type. `mixed` is whether any
// element needs converting. False when the engine must convert or reject one.
@(private)
array_converts_all :: proc "contextless" (ys: []Variant, t, from: gde.VariantType) -> (mixed: bool, ok: bool) {
	if from != .NIL && !array_converts(from, t) { return }
	for &y in ys {
		u := variant_tag(&y)
		if u == t { continue }
		if !array_converts(u, t) { return }
		mixed = true
	}
	return mixed, true
}

// Writes to `slot`, which holds no storage, new storage for the elements `ys` as an Array typed
// `t` holds them, sized as Array::resize sizes it for that many (`cow_reserve`): a copy of each
// that holds `t` (`stored_copy`) and the conversion of each that does not (`array_convert`), for
// elements `array_converts_all` passed with `mixed`. No storage for no elements. False with `slot`
// left empty when the allocator fails.
@(private)
array_fill_converted :: proc "contextless" (slot: ^rawptr, ys: []Variant, t: gde.VariantType, mixed: bool) -> bool {
	if len(ys) == 0 { return true }
	h := cow_reserve(slot, nil, i64(len(ys)), size_of(Variant))
	if h == nil { return false }
	xs := ([^]Variant)(slot^)
	// A counted type has no in-house conversion, so every element of `ys` holds `t`.
	if array_counted(t) {
		stored_copy_run(xs, raw_data(ys), len(ys))
	} else if mixed {
		#no_bounds_check for &y, i in ys {
			if variant_tag(&y) == t { xs[i] = y } else { array_convert(&xs[i], t, &y) }
		}
	} else {
		intrinsics.mem_copy_non_overlapping(xs, raw_data(ys), len(ys) * size_of(Variant))
	}
	h[2] = i64(len(ys))
	return true
}

// Whether `array_convert` builds a `to` from a `from` in house: the pairs Variant::can_convert_strict
// (core/variant/variant.cpp of Godot 4.7-stable) allows among bool, int and float, and between the
// integer and float forms of Vector2, Vector3, Vector4 and Rect2. The engine builds the other pairs
// it allows, such as a String from a StringName or a Transform3D from a Basis.
@(private)
array_converts :: #force_inline proc "contextless" (from, to: gde.VariantType) -> bool {
	#partial switch to {
	case .BOOL:     return from == .INT || from == .FLOAT
	case .INT:      return from == .BOOL || from == .FLOAT
	case .FLOAT:    return from == .BOOL || from == .INT
	case .VECTOR2:  return from == .VECTOR2I
	case .VECTOR2I: return from == .VECTOR2
	case .VECTOR3:  return from == .VECTOR3I
	case .VECTOR3I: return from == .VECTOR3
	case .VECTOR4:  return from == .VECTOR4I
	case .VECTOR4I: return from == .VECTOR4
	case .RECT2:    return from == .RECT2I
	case .RECT2I:   return from == .RECT2
	}
	return false
}

// Writes to `out` the `to` that Variant::construct(to, out, &y, 1, error) constructs from `y`, a
// pair `array_converts` allows, in the layout `check_borrow_layout` proves. A bool is whether the
// number is not zero, so NaN is true; a number from a bool is 1 or 0; an int from a float drops the
// fraction, and a NaN or one out of range gives the minimum int, as the engine's x86-64 conversion
// gives it (`truncated_i64`); a float from an int rounds to the nearest. The integer form of a
// vector or Rect2 converts each float component to a 32-bit int the same way (`truncated_i32`),
// and the float form rounds each component to the nearest 32-bit float.
@(private)
array_convert :: proc "contextless" (out: ^Variant, to: gde.VariantType, y: ^Variant) {
	d := rawptr(uintptr(y) + VARIANT_DATA_OFFSET)
	from := variant_tag(y)
	#partial switch to {
	case .BOOL:
		b := (^i64)(d)^ != 0 if from == .INT else (^f64)(d)^ != 0
		scalar_into(out, .BOOL, u64(b))
		return
	case .INT:
		n := i64((^bool)(d)^) if from == .BOOL else truncated_i64((^f64)(d)^)
		scalar_into(out, .INT, n)
		return
	case .FLOAT:
		f := f64(i64((^bool)(d)^)) if from == .BOOL else f64((^i64)(d)^)
		scalar_into(out, .FLOAT, f)
		return
	}
	n := 2
	#partial switch to {
	case .VECTOR3, .VECTOR3I: n = 3
	case .VECTOR4, .VECTOR4I, .RECT2, .RECT2I: n = 4
	}
	w := (^[3]u64)(out)
	w^ = {u64(u32(to)), 0, 0}
	#partial switch to {
	case .VECTOR2, .VECTOR3, .VECTOR4, .RECT2:
		for i in 0 ..< n { ([^]f32)(&w[1])[i] = f32(([^]i32)(d)[i]) }
	case:
		for i in 0 ..< n { ([^]i32)(&w[1])[i] = truncated_i32(([^]f32)(d)[i]) }
	}
}

// `x` without its fraction as x86-64's cvttsd2si gives it, which the engine's int64_t(double)
// compiles to: the minimum int for NaN and for a value outside the int range. A plain i64(x) is
// undefined there, and the optimizer may give any value.
@(private)
truncated_i64 :: #force_inline proc "contextless" (x: f64) -> i64 {
	if x >= -9223372036854775808.0 && x < 9223372036854775808.0 { return i64(x) }
	return min(i64)
}

// `x` without its fraction as x86-64's cvttss2si gives it for a 32-bit int, which the engine's
// int32_t(float) compiles to: the minimum for NaN and for a value outside the range.
@(private)
truncated_i32 :: #force_inline proc "contextless" (x: f32) -> i32 {
	if x >= -2147483648.0 && x < 2147483648.0 { return i32(x) }
	return min(i32)
}

// The Array constructor from a packed array of `E` at `from` (VariantConstructorToArray::ptr_construct
// in core/variant/variant_construct.h of Godot 4.7-stable): a new untyped Array (`array_untyped`)
// holding each element as the Variant it constructs, an integer as an INT, a float as a FLOAT, a
// String with one more reference and a vector or Color inline, in the layout `check_borrow_layout`
// proves. The storage is sized as Array::resize sizes it for that many (`cow_reserve`), and an
// empty packed array gives an Array with none. Not ok, with nothing made, before
// `array_private_known` and when the allocator fails. Only when `packed_layout_known`, and
// `string_layout_known` for a String (tools/odin_bindgen.py LIFETIME_IN_PLACE).
@(private)
array_from_packed :: proc "contextless" ($E: typeid, from: rawptr) -> (out: Array, ok: bool) {
	xs := packed_stored(E, from)
	out = array_untyped() or_return
	if len(xs) == 0 { return out, true }
	p := (^rawptr)(&out)^
	slot := (^rawptr)(uintptr(p) + ARRAY_DATA_OFFSET)
	h := cow_reserve(slot, nil, i64(len(xs)), size_of(Variant))
	if h == nil {
		static_free(p)
		return {}, false
	}
	vs := ([^]Variant)(slot^)
	#no_bounds_check for &x, i in xs {
		when E == String {
			c := string_ref(&x)
			counted_into(&vs[i], .STRING, &c)
		} else when intrinsics.type_is_integer(E) {
			scalar_into(&vs[i], .INT, i64(x))
		} else when intrinsics.type_is_float(E) {
			scalar_into(&vs[i], .FLOAT, f64(x))
		} else {
			// Whole words first, as `scalar_into` writes them, then the value over the data.
			w := (^[3]u64)(&vs[i])
			w^ = {u64(u32(variant_type(E))), 0, 0}
			(^E)(&w[1])^ = x
		}
	}
	h[2] = i64(len(xs))
	return out, true
}

// A copy of Array `a`, which you destroy, made as Array's copy constructor does (Array::_ref in
// core/variant/array.cpp of Godot 4.7-stable): one more reference on its ArrayPrivate, whose 32-bit
// count sits at its start. `a` is a live Array holding its own reference, so the count is at least
// 1 and cannot reach 0 meanwhile, which is why the engine's conditional increment is a plain one
// here, as `packed_ref` makes it. Not ok, with nothing made, for an Array with no ArrayPrivate,
// where the engine prints its error. Only when `array_private_known` (tools/odin_bindgen.py
// LIFETIME_IN_PLACE, `array_lifetimes`).
@(private)
array_ref :: #force_inline proc "contextless" (a: ^Array) -> (out: Array, ok: bool) {
	p := (^rawptr)(a)^
	if p == nil { return }
	intrinsics.atomic_add_explicit((^u32)(p), 1, .Acq_Rel)
	(^rawptr)(&out)^ = p
	return out, true
}

// Array's destructor in place (Array::_unref in core/variant/array.cpp of Godot 4.7-stable): `a`
// gives up its reference to its ArrayPrivate and is left with none. When that was the last, the
// class name of a typed Array is given up as the StringName destructor gives it up, the elements
// go as `array_unref` releases them, and the ArrayPrivate is freed as memdelete frees it. True when
// done; false with nothing changed for an Array with a read-only proxy or a script on its type,
// which the engine's destructors release. Only when `array_private_known` (tools/odin_bindgen.py
// LIFETIME_IN_PLACE, `array_lifetimes`).
@(private)
array_stored_destroy :: proc "contextless" (a: ^Array) -> bool {
	p := (^rawptr)(a)^
	if p == nil { return true }
	at := uintptr(p)
	if (^rawptr)(at + ARRAY_READ_ONLY_OFFSET)^ != nil || (^rawptr)(at + ARRAY_TYPED_OFFSET + 16)^ != nil { return false }
	t := array_stored_type(a)
	(^rawptr)(a)^ = nil
	if intrinsics.atomic_sub_explicit((^u32)(p), 1, .Acq_Rel) != 1 { return true }
	// ~ArrayPrivate's order: the ContainerTypeValidate, declared last, goes first.
	destroy[.STRING_NAME]((^StringName)(at + ARRAY_TYPED_OFFSET + 8))
	array_unref((^rawptr)(at + ARRAY_DATA_OFFSET), t)
	static_free(p)
	return true
}

// The engine's Array default and copy constructors and destructor, which `array_lifetimes` keeps
// for when `array_untyped` cannot allocate and for the Arrays `array_ref` and
// `array_stored_destroy` leave to it.
@(private)
engine_array_empty: gde.PtrConstructor
@(private)
engine_array_copy: gde.PtrConstructor
@(private)
engine_array_destroy: gde.PtrDestructor

// Points the `make_empty`, `copy_from` and `destroy` entries of Array at `array_untyped`,
// `array_ref` and `array_stored_destroy`, for `load_lifetimes`, each falling back to the engine's
// entry where those leave the Array to it.
@(private)
array_lifetimes :: proc "contextless" () {
	engine_array_empty, engine_array_copy, engine_array_destroy = make_empty[.ARRAY], copy_from[.ARRAY], destroy[.ARRAY]
	make_empty[.ARRAY] = proc "c" (base: gde.UninitializedTypePtr, args: [^]gde.ConstTypePtr) {
		if a, ok := array_untyped(); ok {
			(^Array)(base)^ = a
		} else {
			engine_array_empty(base, args)
		}
	}
	copy_from[.ARRAY] = proc "c" (base: gde.UninitializedTypePtr, args: [^]gde.ConstTypePtr) {
		if container_unset(args[0]) {
			make_empty[.ARRAY](base, nil)
		} else if a, ok := array_ref((^Array)(args[0])); ok {
			(^Array)(base)^ = a
		} else {
			engine_array_copy(base, args)
		}
	}
	destroy[.ARRAY] = proc "c" (p: gde.TypePtr) {
		if array_stored_destroy((^Array)(p)) { return }
		engine_array_destroy(p)
		// The engine's destructor may leave its pointer behind (4.8 drops that store); nil it
		// as `array_stored_destroy` does, so a destroyed Array reads as empty on every engine.
		(^Array)(p)^ = {}
	}
}

// Array.duplicate in place: a new Array typed as `a`, made as `array_made` makes it. Not `deep`,
// it shares the storage of `a`, with one more reference, as a copy of the Vector shares it; `deep`,
// it holds a copy of each element as `array_stored_slice` copies the whole Array. Not ok, with
// nothing made, when the engine must make it, as for those two. The generated `duplicate` tries
// this first (tools/odin_bindgen.py IN_PLACE).
@(private)
array_stored_duplicate :: proc "contextless" (a: ^Array, deep: bool) -> (out: Array, ok: bool) {
	if deep { return array_stored_slice(a, 0, i64(max(i32)), 1, true) }
	out = array_made(a) or_return
	d := (^rawptr)(uintptr((^rawptr)(a)^) + ARRAY_DATA_OFFSET)^
	if d == nil { return out, true }
	intrinsics.atomic_add(&([^]i64)(uintptr(d) - PACKED_DATA_OFFSET)[0], 1)
	(^rawptr)(uintptr((^rawptr)(&out)^) + ARRAY_DATA_OFFSET)^ = d
	return out, true
}

// Array.slice in place: a new Array typed as `a`, made as `array_made` makes it, holding the
// elements of `a` from `begin` towards `end`, not included, `step` apart, each copied as
// `stored_copy` copies it, in storage made as CowData makes it for that many (`cow_reserve`). The
// bounds are counted from the end when negative and held to the size, as the engine holds them,
// after the engine's cut of each argument to its 32-bit int. With `deep`, the engine's deep copy of
// an element is that same copy for every kind but those it copies itself. Not ok, with nothing
// made, when the engine must answer: for a step of 0 and bounds the step runs away from, where it
// prints its error, `deep` for an element of a kind it copies itself, for an Array `array_made`
// leaves to it and for a failed allocation. The generated `slice` tries this first
// (tools/odin_bindgen.py IN_PLACE).
@(private)
array_stored_slice :: proc "contextless" (a: ^Array, begin, end, step: i64, deep: bool) -> (out: Array, ok: bool) {
	if !array_layout_known { return }
	first, last, by := i64(i32(begin)), i64(i32(end)), i64(i32(step))
	if by == 0 { return }
	xs := array_stored(a)
	s := i64(len(xs))
	if s == 0 || (first < -s && by < 0) || (first >= s && by > 0) { return array_made(a) }
	first = clamp(first, -s, s - 1)
	if first < 0 { first += s }
	last = clamp(last, -s - 1, s)
	if last < 0 { last += s }
	if (by > 0 && first > last) || (by < 0 && first < last) { return }
	count := (last - first) / by + (1 if (last - first) % by != 0 else 0)
	if deep {
		#no_bounds_check for i in 0 ..< count {
			if array_elem(variant_tag(&xs[first + i * by])) == .ENGINE { return }
		}
	}
	out = array_made(a) or_return
	if count == 0 { return out, true }
	slot := (^rawptr)(uintptr((^rawptr)(&out)^) + ARRAY_DATA_OFFSET)
	h := cow_reserve(slot, nil, count, size_of(Variant))
	if h == nil {
		destroy[.ARRAY](&out)
		return {}, false
	}
	ys := ([^]Variant)(slot^)
	#no_bounds_check for i in 0 ..< count { ys[i] = stored_copy(&xs[first + i * by]) }
	h[2] = count
	return out, true
}

// Whether Array.append_array and assign take the elements of an Array typed `from` into one typed
// `to` as they are, sharing or copying them with no conversion: when `to` is untyped, or both are
// typed to the same builtin type. The engine converts or checks for any other pair, and for an
// OBJECT type, whose class and script it compares, so those are left to it.
@(private)
array_takes_as_is :: #force_inline proc "contextless" (to, from: gde.VariantType) -> bool {
	return to == .NIL || (to == from && to != .OBJECT)
}

// Array.append_array in place: a copy of each element of `other`, made as `stored_copy` makes it or
// as its 24 bytes when `other` is typed to a scalar (`array_counted`), goes on the end of `a`, in
// storage forked (`array_slot`) and grown as CowData grows it (`cow_reserve`). On 4.8 an `a` with
// no storage shares that of `other` instead, with one more reference, as CowData::append does; 4.7
// allocates it. `other` may be `a` or share its storage: its elements are read after the growth,
// from wherever its storage then is. False with nothing written when the engine must append: for
// a pair of types `array_takes_as_is` leaves to it, for an Array `array_slot` leaves to it and for
// a failed allocation. The generated `append_array` tries this first (tools/odin_bindgen.py
// IN_PLACE).
@(private)
array_stored_append_array :: proc "contextless" (a: ^Array, other: Array) -> bool {
	if !array_layout_known || array_stored_read_only(a) { return false }
	o := transmute(rawptr)other
	from := array_stored_type((^Array)(&o))
	if !array_takes_as_is(array_stored_type(a), from) { return false }
	src := (^rawptr)(uintptr(o) + ARRAY_DATA_OFFSET)
	if src^ == nil { return true }
	count := (^i64)(uintptr(src^) - PACKED_SIZE_OFFSET)^
	slot := (^rawptr)(uintptr((^rawptr)(a)^) + ARRAY_DATA_OFFSET)
	if slot^ == nil && packed_48 {
		intrinsics.atomic_add(&([^]i64)(uintptr(src^) - PACKED_DATA_OFFSET)[0], 1)
		slot^ = src^
		return true
	}
	if count == 0 { return true }
	_, h, ok := array_slot(a, count)
	if !ok { return false }
	h = cow_reserve(slot, h, count, size_of(Variant))
	if h == nil { return false }
	xs := ([^]Variant)(slot^)[h[2]:]
	ys := ([^]Variant)(src^)
	if array_counted(from) {
		stored_copy_run(xs, ys, int(count))
	} else {
		intrinsics.mem_copy_non_overlapping(xs, ys, int(count) * size_of(Variant))
	}
	h[2] += count
	return true
}

// Array.assign in place. For a pair of types `array_takes_as_is` passes, and for an OBJECT type
// `object_take` lets it share, once each element passes `object_fits` where it says CHECK, `a`
// gives up its storage as `array_unref` gives it up and shares that of `other`, with one more
// reference, as the engine's Vector assignment does, nothing changed when they already share it.
// For a pair whose
// elements it converts in house (`array_converts_all`), `a` gets new storage of the elements of
// `other` as its type holds them (`array_fill_converted`), then gives up its old storage, as
// Array::assign builds a Vector and assigns it. As in the engine, a read-only `a` is assigned too.
// False with nothing written for any other pair or element, which the engine converts, checks or
// rejects, and when the allocator fails.
@(private)
array_stored_assign :: proc "contextless" (a: ^Array, other: Array) -> bool {
	if !array_layout_known { return false }
	o := transmute(rawptr)other
	t, from := array_stored_type(a), array_stored_type((^Array)(&o))
	slot := (^rawptr)(uintptr((^rawptr)(a)^) + ARRAY_DATA_OFFSET)
	if (t == .OBJECT || from == .OBJECT) && t != .NIL {
		if !array_same_typed_known { return false }
		take, tag := object_take(uintptr((^rawptr)(a)^) + ARRAY_TYPED_OFFSET, uintptr(o) + ARRAY_TYPED_OFFSET)
		if take == .ENGINE { return false }
		if take == .CHECK {
			seen: rawptr
			for &y in array_stored((^Array)(&o)) { if !object_fits(&y, tag, &seen) { return false } }
		}
	} else if !array_takes_as_is(t, from) {
		ys := array_stored((^Array)(&o))
		mixed := array_converts_all(ys, t, from) or_return
		fresh: rawptr
		if !array_fill_converted(&fresh, ys, t, mixed) { return false }
		array_unref(slot, t)
		slot^ = fresh
		return true
	}
	d := (^rawptr)(uintptr(o) + ARRAY_DATA_OFFSET)^
	if slot^ == d { return true }
	if d != nil { intrinsics.atomic_add(&([^]i64)(uintptr(d) - PACKED_DATA_OFFSET)[0], 1) }
	array_unref(slot, array_stored_type(a))
	slot^ = d
	return true
}

// Whether `x` sorts before `y` under Variant::evaluate of OP_LESS, as _ArrayVariantSort and the
// engine's min and max compare: two ints as ints, an int and a float as doubles, two Strings by
// `string_less`. False for `ok` on any other pair, which the engine compares.
@(private)
array_less :: #force_inline proc "contextless" (x, y: ^Variant) -> (less: bool, ok: bool) {
	tx, ty := variant_tag(x), variant_tag(y)
	p, q := rawptr(&x._opaque[VARIANT_DATA_WORD]), rawptr(&y._opaque[VARIANT_DATA_WORD])
	if tx == .INT && ty == .INT { return (^i64)(p)^ < (^i64)(q)^, true }
	if (tx == .INT || tx == .FLOAT) && (ty == .INT || ty == .FLOAT) {
		a := f64((^i64)(p)^) if tx == .INT else (^f64)(p)^
		b := f64((^i64)(q)^) if ty == .INT else (^f64)(q)^
		return a < b, true
	}
	if tx == .STRING && ty == .STRING && string_layout_known { return string_less((^String)(p), (^String)(q)), true }
	return false, false
}

// Array.min, or Array.max for MAX, in place: from an empty Array NIL, otherwise a copy of the
// element the engine's loop keeps, the first that each later one is not below (above for MAX).
// False when two elements compared are a pair `array_less` leaves to the engine, which answers NIL
// for one it cannot compare. The generated `min` and `max` try this first
// (tools/odin_bindgen.py IN_PLACE).
@(private)
array_stored_extreme :: proc "contextless" (a: ^Array, $MAX: bool) -> (out: Variant, ok: bool) {
	if !array_layout_known { return }
	xs := array_stored(a)
	if len(xs) == 0 { return {}, true }
	at := 0
	#no_bounds_check for i in 1 ..< len(xs) {
		when MAX {
			moves, valid := array_less(&xs[at], &xs[i])
		} else {
			moves, valid := array_less(&xs[i], &xs[at])
		}
		if !valid { return }
		if moves { at = i }
	}
	#no_bounds_check return stored_copy(&xs[at]), true
}

// How `array_stored_sort` sorts the elements `xs`: INT when every one is an int, FLOAT when every
// one is a float and none -0, STRING when every one is a String with no character 0. Then two
// elements that neither sorts before are the same value, and every correct sort gives the
// engine's order. NAN when every one is a float and one is a NaN, by `nan_less` as packed float
// arrays with a NaN sort, and MIXED_NAN when they are ints and floats and one is a NaN, by
// `mixed_less`: the engine's `<` cannot order a NaN, and a release build's introsort may then run
// past the array. False for any other mix, which `variants_sort` takes.
@(private)
Array_Sort_Kind :: enum u8 {
	INT,
	FLOAT,
	NAN,
	MIXED_NAN,
	STRING,
}

@(private)
array_sort_kind :: proc "contextless" (xs: []Variant) -> (Array_Sort_Kind, bool) {
	#no_bounds_check #partial switch variant_tag(&xs[0]) {
	case .INT, .FLOAT:
		ints, nan, minus_zero := 0, false, false
		for &x in xs {
			tag := variant_tag(&x)
			b := (^u64)(&x._opaque[VARIANT_DATA_WORD])^
			if tag == .INT { ints += 1; continue }
			if tag != .FLOAT { return .INT, false }
			nan |= transmute(f64)b != transmute(f64)b
			minus_zero |= b == 1 << 63
		}
		switch {
		case ints == len(xs): return .INT, true
		case ints > 0:        return .MIXED_NAN, nan
		case nan:             return .NAN, true
		}
		return .FLOAT, !minus_zero
	case .STRING:
		if !string_layout_known { return .STRING, false }
		for &x in xs {
			if variant_tag(&x) != .STRING { return .STRING, false }
			for c in string_read((^String)(&x._opaque[VARIANT_DATA_WORD])) { if c == 0 { return .STRING, false } }
		}
		return .STRING, true
	}
	return .INT, false
}

// Array.sort in place, storage that a duplicate shares forked first (`array_stored_own`). A mix
// `array_sort_kind` refuses goes to `variants_sort`. Of the others the values, 8 bytes each, or 16 with
// their tags for MIXED_NAN, are gathered to the front of the storage, sorted there by `sort_keys`,
// and spread back to their Variants: each write lands on words already read, so no other storage
// is needed but the radix scratch. False with the order as it was for what the engine sorts: a
// read-only Array, where it prints its error, and a failed allocation.
// The generated `sort` tries this first (tools/odin_bindgen.py IN_PLACE).
@(private)
array_stored_sort :: proc "contextless" (a: ^Array) -> bool {
	if !array_layout_known { return false }
	xs := array_stored(a)
	n := len(xs)
	if n >= 1 << 32 { return false }
	kind, uniform := Array_Sort_Kind.INT, true
	if n >= 2 { kind, uniform = array_sort_kind(xs) }
	ys, ok := array_stored_own(a)
	if !ok { return false }
	if n < 2 { return true }
	if !uniform {
		variants_sort(ys)
		return true
	}
	words := ([^]u64)(raw_data(ys))
	if kind == .MIXED_NAN {
		#no_bounds_check for i in 0 ..< n { words[2 * i], words[2 * i + 1] = words[3 * i] & 0xffff_ffff, words[3 * i + 1] }
		sorted := sort_keys(([^]Mixed_Number)(words)[:n])
		#no_bounds_check for k in 0 ..< n {
			i := n - 1 - k
			tag, v := words[2 * i], words[2 * i + 1]
			words[3 * i], words[3 * i + 1], words[3 * i + 2] = tag, v, 0
		}
		return sorted
	}
	#no_bounds_check for i in 0 ..< n { words[i] = words[3 * i + 1] }
	sorted: bool
	tag := gde.VariantType.FLOAT
	switch kind {
	case .INT:       sorted = sort_keys(([^]i64)(words)[:n]); tag = .INT
	case .FLOAT:     sorted = sort_keys(([^]f64)(words)[:n])
	case .NAN:       sorted = sort_keys(([^]Nan_Sorted(f64))(words)[:n])
	case .STRING:    sorted = sort_keys(([^]String)(words)[:n]); tag = .STRING
	case .MIXED_NAN: sorted = false
	}
	#no_bounds_check for k in 0 ..< n {
		i := n - 1 - k
		v := words[i]
		words[3 * i], words[3 * i + 1], words[3 * i + 2] = u64(tag), v, 0
	}
	return sorted
}

// Array.bsearch in place: Span::bisect with `array_less`, the index of the first element not below
// `v`, or with `before` false the first that `v` is below. False when the engine answers: for a
// typed Array given a value of another type, which it converts or refuses, for one typed to a
// class, whose value it checks against the class, and when an element met and `v` are a pair
// `array_less` leaves to it. The generated `bsearch` tries this first
// (tools/odin_bindgen.py IN_PLACE).
@(private)
array_stored_bsearch :: proc "contextless" (a: ^Array, v: Variant, before: bool) -> (i64, bool) {
	if !array_layout_known { return 0, false }
	v := v
	typed := array_stored_type(a)
	if typed == .OBJECT || (typed != .NIL && typed != variant_tag(&v)) { return 0, false }
	xs := array_stored(a)
	lo, hi := 0, len(xs)
	// Each step halves hi - lo, so 64 steps cover any length.
	#no_bounds_check for _ in 0 ..< 64 {
		if lo >= hi { break }
		mid := int(uint(lo + hi) >> 1)
		less, ok: bool
		if before {
			less, ok = array_less(&xs[mid], &v)
		} else {
			less, ok = array_less(&v, &xs[mid])
			less = !less
		}
		if !ok { return 0, false }
		if less { lo = mid + 1 } else { hi = mid }
	}
	return i64(lo), true
}

// Array.hash in place: Array::recursive_hash of core/variant/array.cpp, murmur3 over each element's
// Variant::recursive_hash from the hash of the type ARRAY, then fmix32, as `variant_stored_hash`
// hashes each. False for an element it leaves to the engine, and for nesting deeper than the
// engine's MAX_RECURSION of 100, where it prints its error. The generated `hash` tries this first
// (tools/odin_bindgen.py IN_PLACE).
@(private)
array_stored_hash :: proc "contextless" (a: ^Array) -> (i64, bool) {
	if !array_layout_known { return 0, false }
	h, ok := array_hash_at(a, 0)
	return i64(h), ok
}

// MAX_RECURSION of core/typedefs.h: how deep Array::recursive_hash and Dictionary::recursive_hash
// go before their error.
@(private)
HASH_DEPTH :: 100

// LLVM tuning for `array_hash_at` and `dict_hash_at`, whose murmur3 chains wait on each step: a
// `rol` for the rotate where the default x86-64-v2 tuning picks `shld`, a cycle slower on Zen 4,
// and `h * 5 + c` in one `lea` instead of a `lea` and an `add`, as the engine build compiles them.
// Tuning only: no instruction the CPU might lack.
@(private)
HASH_TUNING :: "-fast-shld-rotate,-slow-3ops-lea" when ODIN_ARCH == .amd64 else ""

// The hash of `x` when it holds an int, the common element and key, without the jump table of
// `variant_stored_hash`: a branch the loop predicts beats the indirect jump. False for other types.
@(private)
variant_int_hash :: #force_inline proc "contextless" (x: ^Variant) -> (u32, bool) {
	if variant_tag(x) != .INT { return 0, false }
	return hash_one_u64((^u64)(&x._opaque[VARIANT_DATA_WORD])^), true
}

// Variant::recursive_hash of `x` at recursion count `depth`: nil, bools, ints, floats, Strings,
// StringNames, RIDs, Objects, whose pointer is hashed, Vector2s, Vector3s, and Arrays and
// Dictionaries inline, every other type through `variant_other_hash`. The two vectors sit here as
// the common element of a hashed Array: through the out-of-line call, an Array of 8 Vector2s hashed
// in 37.5 ns against the engine's 36.6, inline in 30. False where the engine must answer: a String or
// StringName or Dictionary before the layout checks that read them have passed, nesting past
// HASH_DEPTH, and what `variant_other_hash` leaves to it.
@(private)
variant_stored_hash :: #force_inline proc "contextless" (x: ^Variant, depth: int) -> (e: u32, ok: bool) {
	at := rawptr(&x._opaque[VARIANT_DATA_WORD])
	ok = true
	#partial switch variant_tag(x) {
	case .NIL:       e = 0
	case .BOOL:      e = u32((^u8)(at)^ != 0)
	case .INT, .RID: e = hash_one_u64((^u64)(at)^)
	case .FLOAT:     e = murmur3_one_double((^f64)(at)^)
	case .OBJECT:    e = hash_one_u64((^u64)(uintptr(at) + 8)^)
	case .STRING:
		ok = string_layout_known
		if ok { e = string_djb2((^String)(at)) }
	case .STRING_NAME:
		ok = dict_layout_known
		if ok { e = name_stored_hash((^StringName)(at)) }
	case .VECTOR2:
		xs := (^[2]f32)(at)
		e = fmix32(murmur3_one_float(xs[1], murmur3_one_float(xs[0], 0x7F07C65)))
	case .VECTOR3:
		xs := (^[3]f32)(at)
		e = fmix32(murmur3_one_float(xs[2], murmur3_one_float(xs[1], murmur3_one_float(xs[0], 0x7F07C65))))
	case .ARRAY:
		e, ok = array_hash_at((^Array)(at), depth)
	case .DICTIONARY:
		ok = dict_layout_known
		if ok { e, ok = dict_hash_at((^Dictionary)(at), depth) }
	case:
		e, ok = variant_other_hash(x)
	}
	return
}

// hash_fmix32 of core/templates/hashfuncs.h.
@(private)
fmix32 :: #force_inline proc "contextless" (x: u32) -> u32 {
	h := x
	h ~= h >> 16
	h *= 0x85ebca6b
	h ~= h >> 13
	h *= 0xc2b2ae35
	h ~= h >> 16
	return h
}

// Array::recursive_hash of `a` at recursion count `depth`, for `array_stored_hash`. Recursion is
// held to HASH_DEPTH + 1 calls.
@(private, enable_target_feature = HASH_TUNING)
array_hash_at :: proc "contextless" (a: ^Array, depth: int) -> (u32, bool) {
	if depth > HASH_DEPTH { return 0, false }
	h := murmur3_one_32(u32(gde.VariantType.ARRAY), 0x7F07C65)
	c1 := murmur_c1
	for &x in array_stored(a) {
		e, ok := variant_int_hash(&x)
		if !ok {
			e, ok = variant_stored_hash(&x, depth + 1)
			if !ok { return 0, false }
		}
		h = murmur3_one_32_by(e, h, c1)
	}
	return fmix32(h), true
}

// Array.get_typed_class_name in place: a copy of the class name `a` is typed with, empty when none.
// False without `name_layout_known`, when the engine answers. The generated
// `get_typed_class_name` tries this first (tools/odin_bindgen.py IN_PLACE).
@(private)
array_stored_typed_class_name :: #force_inline proc "contextless" (a: ^Array) -> (StringName, bool) {
	if !array_layout_known || !name_layout_known { return {}, false }
	return container_class_name(uintptr((^rawptr)(a)^) + ARRAY_TYPED_OFFSET), true
}

// A copy of the class name of the ContainerTypeValidate at `at`, empty when it has none.
@(private)
container_class_name :: #force_inline proc "contextless" (at: uintptr) -> StringName {
	return name_ref((^StringName)(at + 8))
}

// Array.get_typed_script in place for an Array typed with no script: the Object Variant with no
// object that the engine makes of its null Ref<Script>. False when `a` has a script, whose
// reference the engine takes, and while `array_same_typed_known` has not proven where it is kept.
// The generated `get_typed_script` tries this first (tools/odin_bindgen.py IN_PLACE).
@(private)
array_stored_typed_script :: #force_inline proc "contextless" (a: ^Array) -> (out: Variant, ok: bool) {
	if !array_same_typed_known { return }
	return container_no_script(uintptr((^rawptr)(a)^) + ARRAY_TYPED_OFFSET)
}

// The script of the ContainerTypeValidate at `at` when it has none: the Object Variant with no
// object the engine makes of its null Ref<Script>. False when it has one.
@(private)
container_no_script :: #force_inline proc "contextless" (at: uintptr) -> (out: Variant, ok: bool) {
	if (^rawptr)(at + 16)^ != nil { return }
	(^i32)(&out)^ = i32(gde.VariantType.OBJECT)
	return out, true
}

// Array.make_read_only in place: a read-only Array is left as it is; any other gets the NIL Variant
// the engine marks it with, allocated as memnew(Variant) allocates it, and freed by the engine with
// the Array. False when the engine must mark it: without `array_layout_known` and when the
// allocation fails. The generated `make_read_only` tries this first (tools/odin_bindgen.py
// IN_PLACE).
@(private)
array_stored_make_read_only :: proc "contextless" (a: ^Array) -> bool {
	if !array_layout_known { return false }
	return read_only_mark((^rawptr)(uintptr((^rawptr)(a)^) + ARRAY_READ_ONLY_OFFSET))
}

// Sets the read-only pointer at `slot` of an Array or Dictionary, when unset, to a NIL Variant
// allocated as memnew(Variant) allocates it, which the engine frees with the container. False when
// the allocation fails.
@(private)
read_only_mark :: proc "contextless" (slot: ^rawptr) -> bool {
	if slot^ != nil { return true }
	v := (^Variant)(static_alloc(size_of(Variant)))
	if v == nil { return false }
	v^ = {}
	slot^ = v
	return true
}
