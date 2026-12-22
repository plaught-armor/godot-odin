// What a parameter of an Odin proc can hold, past the Variant type `converts` compares: which
// Objects. `method`, `callable`, `connect` and `await` ask it of each argument of a Variant call,
// before the proc runs; a parameter of any other type costs nothing.
package godot

import "base:intrinsics"
import gde "../gdextension"

// Whether `v`, of a Variant type that `converts` to `A`'s, is a value a parameter of type `A` can
// hold. An Object must be null or live, and for an engine class `A` one of that class or of one
// that inherits it, so that what the proc calls on it finds the object it expects. For `^T` of a
// registered class it need only be live: one of another class is nil there, as `instance_raw`
// finds. What a caller passed can be any object: a freed one, or the EncodedObjectAsID the engine
// makes of one that came over the network.
@(private)
arg_fits :: #force_inline proc "contextless" ($A: typeid, v: gde.ConstVariantPtr) -> bool {
	when intrinsics.type_base_type(A) == rawptr && A != Object && A != rawptr {
		return object_arg_is(v, class_arg_tag(A))
	} else when intrinsics.type_is_pointer(A) {
		return object_arg_live(v)
	} else {
		return true
	}
}

// `arg_fits` for argument `k` of a call, which on a misfit names it in `err`.
@(private)
check_arg :: #force_inline proc "contextless" ($A: typeid, k: i32, v: gde.ConstVariantPtr, err: ^gde.CallError) -> bool {
	if arg_fits(A, v) { return true }
	err.error = .ERROR_INVALID_ARGUMENT
	err.argument = k
	err.expected = i32(gde.VariantType.OBJECT)
	return false
}

// `arg_fits` for one type `A`, for a caller that keeps it beside the Variant type.
@(private)
Arg_Check :: proc "contextless" (v: gde.ConstVariantPtr) -> bool

// The `Arg_Check` of `A`, nil when any value of its Variant type fits.
@(private)
arg_check :: proc "contextless" ($A: typeid) -> Arg_Check {
	when intrinsics.type_base_type(A) == rawptr || intrinsics.type_is_pointer(A) {
		return proc "contextless" (v: gde.ConstVariantPtr) -> bool { return arg_fits(A, v) }
	} else {
		return nil
	}
}

@(private)
object_arg_live :: proc "contextless" (v: gde.ConstVariantPtr) -> bool {
	seen: rawptr
	return object_fits((^Variant)(v), nil, &seen)
}

// Without a tag, ClassDB does not know the class, so no object can be one: only null fits.
@(private)
object_arg_is :: proc "contextless" (v: gde.ConstVariantPtr, tag: rawptr) -> bool {
	if tag == nil { return variant_tag(v) == .NIL || (^Variant)(v)._opaque[VARIANT_DATA_WORD] == 0 }
	seen: rawptr
	return object_fits((^Variant)(v), tag, &seen)
}

// The class tag of engine class `A`, looked up at the first call that needs it and kept for the
// life of the library; threads that race to it store the same tag. nil when ClassDB has no such
// class, which is asked again each time.
@(private)
class_arg_tag :: proc "contextless" ($A: typeid) -> rawptr {
	@(static) tag: rawptr
	got := intrinsics.atomic_load_explicit(&tag, .Relaxed)
	if got == nil {
		got = gde.classdb_get_class_tag(typed_class(A))
		intrinsics.atomic_store_explicit(&tag, got, .Relaxed)
	}
	return got
}
