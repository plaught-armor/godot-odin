// Short names for the Transform3D procs of package godot: `Transform3D.inverse(...)` is
// `godot.transform3d_inverse(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package Transform3D

import "../../godot"

Transform3D :: godot.Transform3D

IDENTITY :: godot.Transform3D_IDENTITY
FLIP_X   :: godot.Transform3D_FLIP_X
FLIP_Y   :: godot.Transform3D_FLIP_Y
FLIP_Z   :: godot.Transform3D_FLIP_Z

// The constructors, picked by the argument types: (), (Transform3D), (basis: Basis, origin: Vector3), (x, y, z, origin: Vector3) or (Projection).
new                      :: godot.transform3d_new

affine_inverse           :: godot.transform3d_affine_inverse
interpolate_with         :: godot.transform3d_interpolate_with
inverse                  :: godot.transform3d_inverse
is_equal_approx          :: godot.transform3d_is_equal_approx
is_finite                :: godot.transform3d_is_finite
looking_at               :: godot.transform3d_looking_at
mul_aabb                 :: godot.transform3d_mul_aabb
mul_float                :: godot.transform3d_mul_float
mul_packed_vector3_array :: godot.transform3d_mul_packed_vector3_array
mul_plane                :: godot.transform3d_mul_plane
mul_transform3d          :: godot.transform3d_mul_transform3d
mul_vector3              :: godot.transform3d_mul_vector3
orthonormalized          :: godot.transform3d_orthonormalized
rotated                  :: godot.transform3d_rotated
rotated_local            :: godot.transform3d_rotated_local
scaled                   :: godot.transform3d_scaled
scaled_local             :: godot.transform3d_scaled_local
translated               :: godot.transform3d_translated
translated_local         :: godot.transform3d_translated_local
