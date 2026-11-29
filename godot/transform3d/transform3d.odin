// Short names for the Transform3D procs of package godot: `transform3d.inverse(...)` is
// `godot.transform3d_inverse(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package transform3d

import "../../godot"

Transform3D :: godot.Transform3D

// The constructors, picked by the argument types: (), (Transform3D), (basis: Basis, origin: Vector3), (x, y, z, origin: Vector3) or (Projection).
new              :: godot.transform3d_new

affine_inverse   :: godot.transform3d_affine_inverse
interpolate_with :: godot.transform3d_interpolate_with
inverse          :: godot.transform3d_inverse
is_equal_approx  :: godot.transform3d_is_equal_approx
is_finite        :: godot.transform3d_is_finite
looking_at       :: godot.transform3d_looking_at
orthonormalized  :: godot.transform3d_orthonormalized
rotated          :: godot.transform3d_rotated
rotated_local    :: godot.transform3d_rotated_local
scaled           :: godot.transform3d_scaled
scaled_local     :: godot.transform3d_scaled_local
translated       :: godot.transform3d_translated
translated_local :: godot.transform3d_translated_local
