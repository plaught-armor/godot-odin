// Short names for the Basis procs of package godot: `Basis.inverse(...)` is
// `godot.basis_inverse(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package Basis

import "../../godot"

Basis :: godot.Basis

IDENTITY :: godot.Basis_IDENTITY
FLIP_X   :: godot.Basis_FLIP_X
FLIP_Y   :: godot.Basis_FLIP_Y
FLIP_Z   :: godot.Basis_FLIP_Z

// The constructors, picked by the argument types: (), (Basis), (Quaternion), (axis: Vector3, angle: float) or (x, y, z: Vector3).
new                     :: godot.basis_new

determinant             :: godot.basis_determinant
from_euler              :: godot.basis_from_euler
from_scale              :: godot.basis_from_scale
get_euler               :: godot.basis_get_euler
get_rotation_quaternion :: godot.basis_get_rotation_quaternion
get_scale               :: godot.basis_get_scale
inverse                 :: godot.basis_inverse
is_conformal            :: godot.basis_is_conformal
is_equal_approx         :: godot.basis_is_equal_approx
is_finite               :: godot.basis_is_finite
is_orthonormal          :: godot.basis_is_orthonormal
looking_at              :: godot.basis_looking_at
mul_basis               :: godot.basis_mul_basis
mul_float               :: godot.basis_mul_float
mul_vector3             :: godot.basis_mul_vector3
orthonormalized         :: godot.basis_orthonormalized
rotated                 :: godot.basis_rotated
scaled                  :: godot.basis_scaled
scaled_local            :: godot.basis_scaled_local
slerp                   :: godot.basis_slerp
tdotx                   :: godot.basis_tdotx
tdoty                   :: godot.basis_tdoty
tdotz                   :: godot.basis_tdotz
transposed              :: godot.basis_transposed
