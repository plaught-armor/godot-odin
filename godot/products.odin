package godot

// GDScript's `a * b` for the types Odin's `*` does not take. Each proc follows the engine's own
// code in core/math of the same version as the type's other procs, single-precision operations in
// the same order, so results match bit for bit.

import "base:intrinsics"

// GDScript's `a * b`, the member picked by the argument types.
mul :: proc {
	quaternion_mul_quaternion,
}

// A Quaternion must not be an array, whose `*` would compile and multiply component by component.
#assert(intrinsics.type_is_struct(Quaternion))

// The rotation `b`, then the rotation `a`.
quaternion_mul_quaternion :: proc "contextless" (a, b: Quaternion) -> Quaternion { return q_mul(a, b) }
