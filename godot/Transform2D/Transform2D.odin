// Short names for the Transform2D procs of package godot: `Transform2D.inverse(...)` is
// `godot.transform2d_inverse(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package Transform2D

import "../../godot"

Transform2D :: godot.Transform2D

IDENTITY :: godot.Transform2D_IDENTITY
FLIP_X   :: godot.Transform2D_FLIP_X
FLIP_Y   :: godot.Transform2D_FLIP_Y

// The constructors, picked by the argument types: (), (Transform2D), (rotation: float, position: Vector2), (rotation: float, scale: Vector2, skew: float, position: Vector2) or (x, y, origin: Vector2).
new                      :: godot.transform2d_new

affine_inverse           :: godot.transform2d_affine_inverse
basis_xform              :: godot.transform2d_basis_xform
basis_xform_inv          :: godot.transform2d_basis_xform_inv
determinant              :: godot.transform2d_determinant
get_origin               :: godot.transform2d_get_origin
get_rotation             :: godot.transform2d_get_rotation
get_scale                :: godot.transform2d_get_scale
get_skew                 :: godot.transform2d_get_skew
interpolate_with         :: godot.transform2d_interpolate_with
inverse                  :: godot.transform2d_inverse
is_conformal             :: godot.transform2d_is_conformal
is_equal_approx          :: godot.transform2d_is_equal_approx
is_finite                :: godot.transform2d_is_finite
looking_at               :: godot.transform2d_looking_at
mul_float                :: godot.transform2d_mul_float
mul_packed_vector2_array :: godot.transform2d_mul_packed_vector2_array
mul_rect2                :: godot.transform2d_mul_rect2
mul_transform2d          :: godot.transform2d_mul_transform2d
mul_vector2              :: godot.transform2d_mul_vector2
orthonormalized          :: godot.transform2d_orthonormalized
rotated                  :: godot.transform2d_rotated
rotated_local            :: godot.transform2d_rotated_local
scaled                   :: godot.transform2d_scaled
scaled_local             :: godot.transform2d_scaled_local
translated               :: godot.transform2d_translated
translated_local         :: godot.transform2d_translated_local
