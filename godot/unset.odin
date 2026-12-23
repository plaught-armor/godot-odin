package godot

import "base:intrinsics"
import gde "../gdextension"

// An Array, Dictionary, TypedArray or TypedDictionary never assigned is a null pointer, which the
// engine never makes and reads without a check. Everything that takes one treats it as empty: a
// read sees a shared empty container, a write starts the container in place, and a value that
// leaves for the engine, as a return, a Variant or an argument, is a new empty one.

// The empty containers a read of an unset one sees. Nothing writes to them: every caller of
// `container_read` and `container_value` only reads.
@(private)
empty_array: Array
@(private)
empty_dictionary: Dictionary

@(private)
containers_open :: proc "contextless" () {
	make_empty[.ARRAY](&empty_array, nil)
	make_empty[.DICTIONARY](&empty_dictionary, nil)
}

@(private)
containers_close :: proc "contextless" () {
	array_destroy(&empty_array)
	dictionary_destroy(&empty_dictionary)
}

// Whether the container at `self` was never assigned.
@(private)
container_unset :: #force_inline proc "contextless" (self: rawptr) -> bool {
	return intrinsics.expect((^rawptr)(self)^ == nil, false)
}

// `self`, or the shared empty container when `self` is unset: for a method that only reads it.
@(private)
container_read :: proc {
	array_or_empty,
	dictionary_or_empty,
}

@(private)
array_or_empty :: #force_inline proc "contextless" (self: ^Array) -> ^Array {
	if container_unset(self) { return &empty_array }
	return self
}

@(private)
dictionary_or_empty :: #force_inline proc "contextless" (self: ^Dictionary) -> ^Dictionary {
	if container_unset(self) { return &empty_dictionary }
	return self
}

// `x`, or the shared empty container when `x` is unset: for an argument the callee reads and does
// not keep. Borrowed, as `x` is.
@(private)
container_value :: proc {
	array_value_or_empty,
	dictionary_value_or_empty,
}

@(private)
array_value_or_empty :: #force_inline proc "contextless" (x: Array) -> Array {
	x := x
	return empty_array if container_unset(&x) else x
}

@(private)
dictionary_value_or_empty :: #force_inline proc "contextless" (x: Dictionary) -> Dictionary {
	x := x
	return empty_dictionary if container_unset(&x) else x
}

// Makes an unset `self` an empty untyped container in place: for a method that writes to it.
@(private)
container_start :: proc {
	array_start,
	dictionary_start,
}

@(private)
array_start :: #force_inline proc "contextless" (self: ^Array) {
	if container_unset(self) { make_empty[.ARRAY](self, nil) }
}

@(private)
dictionary_start :: #force_inline proc "contextless" (self: ^Dictionary) {
	if container_unset(self) { make_empty[.DICTIONARY](self, nil) }
}

// A new empty container of type `A`, typed as `A` says.
@(private)
container_new :: #force_no_inline proc "contextless" ($A: typeid) -> (out: A) {
	when A == Array || A == Dictionary {
		make_empty[variant_type(A)](&out, nil)
	} else {
		typed_new(&out)
	}
	return
}

@(private)
typed_new :: proc {
	typed_array_new,
	typed_dictionary_new,
}

@(private)
typed_array_new :: proc "contextless" (out: ^TypedArray($T)) { out^ = array_typed_of([]T{}) }

@(private)
typed_dictionary_new :: proc "contextless" (out: ^TypedDictionary($K, $V)) { out^ = dict_typed_of([]K{}, []V{}) }

// The word an engine method takes for the container `x`: `x` itself, or a new empty container when
// `x` is unset, since the engine may keep what it is given. The engine types an untyped one itself
// where it wants a typed one. `container_given_end` drops it after the call.
@(private)
container_given :: #force_inline proc "contextless" (x: $A) -> [1]uintptr {
	x := x
	if container_unset(&x) { make_empty[variant_type(A)](&x, nil) }
	return transmute([1]uintptr)x
}

@(private)
container_given_end :: #force_inline proc "contextless" (x: $A, given: ^[1]uintptr) {
	x := x
	if container_unset(&x) { destroy[variant_type(A)](given) }
}
