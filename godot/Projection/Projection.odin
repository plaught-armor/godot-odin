// Short names for the Projection procs of package godot: `Projection.inverse(...)` is
// `godot.projection_inverse(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package Projection

import "../../godot"

Projection :: godot.Projection

IDENTITY :: godot.Projection_IDENTITY
ZERO     :: godot.Projection_ZERO

// The constructors, picked by the argument types: (), (Projection), (Transform3D) or (x, y, z, w: Vector4).
new                        :: godot.projection_new

create_depth_correction    :: godot.projection_create_depth_correction
create_fit_aabb            :: godot.projection_create_fit_aabb
create_for_hmd             :: godot.projection_create_for_hmd
create_frustum             :: godot.projection_create_frustum
create_frustum_aspect      :: godot.projection_create_frustum_aspect
create_light_atlas_rect    :: godot.projection_create_light_atlas_rect
create_orthogonal          :: godot.projection_create_orthogonal
create_orthogonal_aspect   :: godot.projection_create_orthogonal_aspect
create_perspective         :: godot.projection_create_perspective
create_perspective_hmd     :: godot.projection_create_perspective_hmd
determinant                :: godot.projection_determinant
flipped_y                  :: godot.projection_flipped_y
get_aspect                 :: godot.projection_get_aspect
get_far_plane_half_extents :: godot.projection_get_far_plane_half_extents
get_fov                    :: godot.projection_get_fov
get_fovy                   :: godot.projection_get_fovy
get_lod_multiplier         :: godot.projection_get_lod_multiplier
get_pixels_per_meter       :: godot.projection_get_pixels_per_meter
get_projection_plane       :: godot.projection_get_projection_plane
get_viewport_half_extents  :: godot.projection_get_viewport_half_extents
get_z_far                  :: godot.projection_get_z_far
get_z_near                 :: godot.projection_get_z_near
inverse                    :: godot.projection_inverse
is_orthogonal              :: godot.projection_is_orthogonal
jitter_offseted            :: godot.projection_jitter_offseted
mul_projection             :: godot.projection_mul_projection
mul_vector4                :: godot.projection_mul_vector4
perspective_znear_adjusted :: godot.projection_perspective_znear_adjusted
