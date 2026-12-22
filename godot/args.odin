// What a parameter of an Odin proc can hold, past the Variant type `converts` compares: which
// Objects, and which elements in a typed Array or Dictionary. `method`, `callable`, `connect` and
// `await` ask it of each argument of a Variant call, before the proc runs, and `method` of the
// typed containers of a ptrcall; a parameter of any other type costs nothing.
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

// What a parameter makes of an argument.
@(private)
Arg_Take :: enum u8 {
	// It holds the argument as it is.
	SAME,
	// It holds a container converted from it, a new value to destroy after the call.
	MADE,
	REFUSED,
}

// How a parameter of type `A` takes `v`, of a Variant type that `converts` to `A`'s: a typed
// container by `typed_take`, anything else by `arg_fits`. `made` is set for MADE only.
@(private)
arg_take :: #force_inline proc "contextless" ($A: typeid, v: gde.ConstVariantPtr, made: ^Variant) -> Arg_Take {
	when intrinsics.type_is_specialization_of(A, TypedArray) || intrinsics.type_is_specialization_of(A, TypedDictionary) {
		took := typed_take(A, internal[variant_type(A)](auto_cast v), made)
		if took == .REFUSED { gde.variant_destroy(made) }
		return took
	} else {
		return .SAME if arg_fits(A, v) else .REFUSED
	}
}

// `arg_take` for argument `k` of a call: a container it makes takes the argument's place in
// `filled`, is kept in `made[k]`, over one `fill_args` built there, and is marked in `built`, for
// `made_drop`. False for a misfit, named in `err`. `made` is nil only in `call_plain`, none of
// whose parameters is a typed container.
@(private)
check_arg :: #force_inline proc "contextless" ($A: typeid, k: u32, filled: [^]gde.ConstVariantPtr, made: [^]Variant, built: ^u32, err: ^gde.CallError) -> bool {
	out: Variant = ---
	switch arg_take(A, filled[k], &out) {
	case .SAME:
		return true
	case .MADE:
		if built^ & (1 << k) != 0 { gde.variant_destroy(&made[k]) }
		made[k] = out
		filled[k] = &made[k]
		built^ |= 1 << k
		return true
	case .REFUSED:
	}
	err.error = .ERROR_INVALID_ARGUMENT
	err.argument = i32(k)
	err.expected = i32(variant_type(A))
	return false
}

// `typed_take` for slot `k` of a ptrcall's `COUNT`, when `A` is a typed container. A ptrcall cannot
// refuse: as in the engine's own methods, the proc then runs with an empty container of the type.
// The slots are the caller's, so they are copied to `own` before the first is replaced.
@(private)
take_slot :: #force_inline proc "contextless" ($A: typeid, $COUNT: int, k: u32, slots: ^[^]gde.ConstTypePtr, own: ^[MAX_ARGS]gde.ConstTypePtr, made: [^]Variant, built: ^u32) {
	when intrinsics.type_is_specialization_of(A, TypedArray) || intrinsics.type_is_specialization_of(A, TypedDictionary) {
		out: Variant = ---
		if typed_take(A, rawptr(slots[k]), &out) == .SAME { return }
		if built^ == 0 {
			intrinsics.mem_copy_non_overlapping(own, slots^, COUNT * size_of(gde.ConstTypePtr))
			slots^ = &own[0]
		}
		made[k] = out
		own[k] = gde.ConstTypePtr(&made[k]._opaque[VARIANT_DATA_WORD])
		built^ |= 1 << k
	}
}

// Destroys the arguments a call built, one per bit of `built`.
@(private)
made_drop :: #force_inline proc "contextless" (made: [^]Variant, built: u32) {
	for b := built; b != 0; b &= b - 1 { gde.variant_destroy(&made[intrinsics.count_trailing_zeros(b)]) }
}

// `arg_take` for one type `A`, for a caller that keeps it beside the Variant type.
@(private)
Arg_Check :: proc "contextless" (v: gde.ConstVariantPtr, made: ^Variant) -> Arg_Take

// The `Arg_Check` of `A`, nil when any value of its Variant type fits.
@(private)
arg_check :: proc "contextless" ($A: typeid) -> Arg_Check {
	when intrinsics.type_base_type(A) == rawptr || intrinsics.type_is_pointer(A) ||
	     intrinsics.type_is_specialization_of(A, TypedArray) || intrinsics.type_is_specialization_of(A, TypedDictionary) {
		return proc "contextless" (v: gde.ConstVariantPtr, made: ^Variant) -> Arg_Take { return arg_take(A, v, made) }
	} else {
		return nil
	}
}

// How a parameter of the typed container type `A` takes the Array or Dictionary at `src`: SAME when
// that is typed exactly so already, which says nothing of whether an object in it is still live.
// Any other is converted as the engine's own methods convert one, element by element, to the new
// container of the type in `made`, or REFUSED with an error logged, `made` then being empty.
@(private)
typed_take :: #force_inline proc "contextless" ($A: typeid, src: rawptr, made: ^Variant) -> Arg_Take {
	when intrinsics.type_is_specialization_of(A, TypedArray) {
		T :: intrinsics.type_polymorphic_record_parameter_value(A, 0)
		when T == Variant {
			return .SAME
		} else {
			return array_take((^Array)(src), variant_type(T), typed_class(T), made)
		}
	} else {
		K :: intrinsics.type_polymorphic_record_parameter_value(A, 0)
		V :: intrinsics.type_polymorphic_record_parameter_value(A, 1)
		when K == Variant { key_none: StringName; key_class := &key_none } else { key_class := typed_class(K) }
		when V == Variant { value_none: StringName; value_class := &value_none } else { value_class := typed_class(V) }
		return dict_take((^Dictionary)(src), variant_type(K), key_class, variant_type(V), value_class, made)
	}
}

@(private)
array_take :: proc "contextless" (src: ^Array, type: gde.VariantType, class: ^StringName, made: ^Variant) -> Arg_Take {
	if array_same_typed_known && array_stored_type(src) == type && container_type_names(src, ARRAY_TYPED_OFFSET, class, nil) { return .SAME }
	out := array_new()
	array_type_as(&out, type, class)
	if !array_same_typed_known && array_is_same_typed(&out, src^) {
		destroy[.ARRAY](&out)
		return .SAME
	}
	array_assign_live(&out, src^)
	// The Variant takes the reference.
	made^ = borrowed(.ARRAY, &out)
	return .REFUSED if array_is_empty(&out) && !array_is_empty(src) else .MADE
}

@(private)
dict_take :: proc "contextless" (src: ^Dictionary, key: gde.VariantType, key_class: ^StringName, value: gde.VariantType, value_class: ^StringName, made: ^Variant) -> Arg_Take {
	if dict_same_typed_known && dict_key_type(src) == key && dict_value_type(src) == value &&
	   container_type_names(src, DICT_KEY_TYPE_OFFSET, key_class, nil) && container_type_names(src, dict_value_type_offset, value_class, nil) {
		return .SAME
	}
	out := dictionary_new()
	script: Variant
	gde.dictionary_set_typed(&out, key, key_class, &script, value, value_class, &script)
	if !dict_same_typed_known && dictionary_is_same_typed(&out, src^) {
		destroy[.DICTIONARY](&out)
		return .SAME
	}
	dict_assign_live(&out, src^)
	made^ = borrowed(.DICTIONARY, &out)
	return .REFUSED if dictionary_is_empty(&out) && !dictionary_is_empty(src) else .MADE
}

// Array.assign to the typed `a`, unless its elements are Objects and one in `from`, which is typed
// otherwise, is freed: then `a` stays as it is, with an error. The engine looks for that in its
// debug builds only; an exported game reads the freed object to find its class.
@(private)
array_assign_live :: proc "contextless" (a: ^Array, from: Array) {
	if array_stored_assign(a, from) { return }
	src := from
	if array_get_typed_builtin(a) == i64(gde.VariantType.OBJECT) && !array_is_same_typed(a, from) && any_freed(array_read(&src)) {
		raw_error("odin: a freed object in an Array to be typed; nothing assigned", "assign", #file, #line, 1)
		return
	}
	array_assign(a, from)
}

// `array_assign_live` for Dictionary.assign, for the keys and the values.
@(private)
dict_assign_live :: proc "contextless" (d: ^Dictionary, from: Dictionary) {
	if dict_stored_assign(d, from) { return }
	src := from
	freed := false
	if dictionary_get_typed_key_builtin(d) == i64(gde.VariantType.OBJECT) && !dictionary_is_same_typed_key(d, from) {
		keys := dictionary_keys(&src)
		freed = any_freed(array_read(&keys))
		destroy[.ARRAY](&keys)
	}
	if !freed && dictionary_get_typed_value_builtin(d) == i64(gde.VariantType.OBJECT) && !dictionary_is_same_typed_value(d, from) {
		values := dictionary_values(&src)
		freed = any_freed(array_read(&values))
		destroy[.ARRAY](&values)
	}
	if freed {
		raw_error("odin: a freed object in a Dictionary to be typed; nothing assigned", "assign", #file, #line, 1)
		return
	}
	dictionary_assign(d, from)
}

// Whether an element of `vs` is an Object that has been freed.
@(private)
any_freed :: proc "contextless" (vs: []Variant) -> bool {
	for &v in vs { if variant_tag(&v) == .OBJECT && !object_arg_live(&v) { return true } }
	return false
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
