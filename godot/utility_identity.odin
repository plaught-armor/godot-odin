#+private
package godot

import "base:intrinsics"
import gde "../gdextension"

// The @GlobalScope functions that name or identify a value, in house: typeof, type_string,
// error_string, rid_from_int64, is_same, is_instance_id_valid, is_instance_valid and
// instance_from_id. Each `utility_<name>` in godot/gen_utility.odin forwards to
// `variant_utility_<name>` here (tools/odin_bindgen.py UTILITY_VARIANT_IN_HOUSE) instead of calling
// the engine's utility function. Each follows VariantUtilityFunctions in
// core/variant/variant_utility.cpp of Godot 4.7-stable, which 4.8 keeps. The object lookups call
// ObjectDB through the interface's `object_get_instance_from_id`, which owns the instance table.
//
// error_string and type_string read their argument's low 32 bits, as the ptrcall's enum does.
// type_string of a type out of range is left to the engine, which logs its error and returns
// "<invalid type>"; 4.7 and 4.8 word that error differently.

// Variant::get_type_name of each type, which type_string returns.
TYPE_NAMES := [gde.VariantType]string {
	.NIL = "Nil", .BOOL = "bool", .INT = "int", .FLOAT = "float", .STRING = "String",
	.VECTOR2 = "Vector2", .VECTOR2I = "Vector2i", .RECT2 = "Rect2", .RECT2I = "Rect2i",
	.VECTOR3 = "Vector3", .VECTOR3I = "Vector3i", .TRANSFORM2D = "Transform2D", .VECTOR4 = "Vector4",
	.VECTOR4I = "Vector4i", .PLANE = "Plane", .QUATERNION = "Quaternion", .AABB = "AABB",
	.BASIS = "Basis", .TRANSFORM3D = "Transform3D", .PROJECTION = "Projection", .COLOR = "Color",
	.STRING_NAME = "StringName", .NODE_PATH = "NodePath", .RID = "RID", .OBJECT = "Object",
	.CALLABLE = "Callable", .SIGNAL = "Signal", .DICTIONARY = "Dictionary", .ARRAY = "Array",
	.PACKED_BYTE_ARRAY = "PackedByteArray", .PACKED_INT32_ARRAY = "PackedInt32Array",
	.PACKED_INT64_ARRAY = "PackedInt64Array", .PACKED_FLOAT32_ARRAY = "PackedFloat32Array",
	.PACKED_FLOAT64_ARRAY = "PackedFloat64Array", .PACKED_STRING_ARRAY = "PackedStringArray",
	.PACKED_VECTOR2_ARRAY = "PackedVector2Array", .PACKED_VECTOR3_ARRAY = "PackedVector3Array",
	.PACKED_COLOR_ARRAY = "PackedColorArray", .PACKED_VECTOR4_ARRAY = "PackedVector4Array",
	.VARIANT_MAX = "",
}

// error_names of core/error/error_list.cpp, indexed by Error, which error_string returns.
ERROR_NAMES := [int(Error.ERR_PRINTER_ON_FIRE) + 1]string {
	"OK", "Failed", "Unavailable", "Unconfigured", "Unauthorized", "Parameter out of range",
	"Out of memory", "File not found", "File: Bad drive", "File: Bad path",
	"File: Permission denied", "File already in use", "Can't open file", "Can't write file",
	"Can't read file", "File unrecognized", "File corrupt", "Missing dependencies for file",
	"End of file", "Can't open", "Can't create", "Query failed", "Already in use", "Locked",
	"Timeout", "Can't connect", "Can't resolve", "Connection error", "Can't acquire resource",
	"Can't fork", "Invalid data", "Invalid parameter", "Already exists", "Does not exist",
	"Can't read database", "Can't write database", "Compilation failed", "Method not found",
	"Link failed", "Script failed", "Cyclic link detected", "Invalid declaration",
	"Duplicate symbol", "Parse error", "Busy", "Skip", "Help", "Bug", "Printer on fire",
}

variant_utility_typeof :: proc "contextless" (variable: Variant) -> i64 {
	v := variable
	return i64(variant_tag(&v))
}

// The ptrcall reads `type_` as a Variant::Type, an enum of 32 bits, so only the low 32 bits count.
variant_utility_type_string :: proc "contextless" (type_: i64) -> String {
	t := i32(type_)
	if t < 0 || t >= i32(gde.VariantType.VARIANT_MAX) { return engine_type_string(type_) }
	return string_copy(type_name_string(t))
}

// The String of each TYPE_NAMES entry, made on its first type_string and kept as `intern` keeps
// its names, so each call after that is one more reference instead of a new String.
@(private = "file")
type_name_strings: [gde.VariantType.VARIANT_MAX]String

// The String TYPE_NAMES holds for type `t`, made once and kept. Safe from any thread.
@(private = "file")
type_name_string :: proc "contextless" (t: i32) -> ^String {
	slot := (^u64)(&type_name_strings[t])
	if intrinsics.atomic_load_explicit(slot, .Acquire) == 0 {
		made := string_of(TYPE_NAMES[gde.VariantType(t)])
		_, stored := intern_store(slot, transmute(u64)made)
		if !stored { destroy[.STRING](&made) }
	}
	return &type_name_strings[t]
}

// type_string of `type_` out of range, through the engine, which logs its error.
@(cold)
engine_type_string :: proc "contextless" (type_: i64) -> (out: String) {
	@(static) fn_word: gde.PtrUtilityFunction
	fn := utility_function_once(&fn_word, "type_string", 942708242)
	t := type_
	args := [1]gde.ConstTypePtr{&t}
	fn(&out, &args[0], 1)
	return
}

// The ptrcall reads `error` as an Error, an enum of 32 bits, so only the low 32 bits count.
variant_utility_error_string :: proc "contextless" (error: i64) -> String {
	e := i32(error)
	if e < 0 || int(e) >= len(ERROR_NAMES) { return string_of("(invalid error code)") }
	return string_of(ERROR_NAMES[e])
}

variant_utility_rid_from_int64 :: proc "contextless" (base: i64) -> RID {
	return RID{{u64(base)}}
}

variant_utility_is_instance_id_valid :: proc "contextless" (id: i64) -> bool {
	return gde.object_get_instance_from_id(gde.ObjectInstanceID(u64(id))) != nil
}

variant_utility_instance_from_id :: proc "contextless" (instance_id: i64) -> Object {
	return Object(gde.object_get_instance_from_id(gde.ObjectInstanceID(u64(instance_id))))
}

// Variant::get_validated_object: an OBJECT whose instance id ObjectDB still finds.
variant_utility_is_instance_valid :: proc "contextless" (instance: Variant) -> bool {
	v := instance
	if variant_tag(&v) != .OBJECT { return false }
	id := v._opaque[VARIANT_DATA_WORD]
	return id != 0 && gde.object_get_instance_from_id(gde.ObjectInstanceID(id)) != nil
}

// Variant::identity_compare: the same type, then the same instance id for an OBJECT, the same
// storage for an Array, a Dictionary or a packed array, and otherwise Variant::hash_compare, under
// which a float NaN equals a NaN. The heap values (AABB, Transform2D, Basis, Transform3D,
// Projection) compare by component under Math::is_same, as their `is_same` does; Callable, Signal
// and NodePath through the interface's `variant_hash_compare`.
variant_utility_is_same :: proc "contextless" (a: Variant, b: Variant) -> bool {
	x, y := a, b
	t := variant_tag(&x)
	if t != variant_tag(&y) { return false }
	#partial switch t {
	case .OBJECT, .DICTIONARY, .ARRAY, .PACKED_BYTE_ARRAY, .PACKED_INT32_ARRAY, .PACKED_INT64_ARRAY,
	     .PACKED_FLOAT32_ARRAY, .PACKED_FLOAT64_ARRAY, .PACKED_STRING_ARRAY, .PACKED_VECTOR2_ARRAY,
	     .PACKED_VECTOR3_ARRAY, .PACKED_COLOR_ARRAY, .PACKED_VECTOR4_ARRAY:
		return x._opaque[VARIANT_DATA_WORD] == y._opaque[VARIANT_DATA_WORD]
	case .AABB: return heap_same(6, &x, &y)
	case .TRANSFORM2D: return heap_same(6, &x, &y)
	case .BASIS: return heap_same(9, &x, &y)
	case .TRANSFORM3D: return heap_same(12, &x, &y)
	case .PROJECTION: return heap_same(16, &x, &y)
	}
	switch array_elem(t) {
	case .ENGINE: return gde.variant_hash_compare(&x, &y) != 0
	case .NIL:    return true
	case .BOOL:   return array_value_same(u8, &x, &y)
	case .WORD:   return array_value_same(i64, &x, &y)
	case .DOUBLE: return array_value_same(f64, &x, &y)
	case .REAL_2: return array_value_same([2]f32, &x, &y)
	case .REAL_3: return array_value_same([3]f32, &x, &y)
	case .REAL_4: return array_value_same([4]f32, &x, &y)
	case .INT_2:  return array_value_same([2]i32, &x, &y)
	case .INT_3:  return array_value_same([3]i32, &x, &y)
	case .INT_4:  return array_value_same([4]i32, &x, &y)
	case .STRING: return array_value_same(String, &x, &y)
	case .NAME:   return array_value_same(rawptr, &x, &y)
	}
	return false
}

// Whether the `$N` reals that Variants `x` and `y` point to are the same under Math::is_same.
heap_same :: #force_inline proc "contextless" ($N: int, x, y: ^Variant) -> bool {
	p := (^[N]f32)(uintptr(x._opaque[VARIANT_DATA_WORD]))
	q := (^[N]f32)(uintptr(y._opaque[VARIANT_DATA_WORD]))
	#unroll for k in 0 ..< N { if !float_same(p[k], q[k]) { return false } }
	return true
}
