// Short names for the Curve3D procs of package godot: `curve_3d.add_point(...)` is
// `godot.curve3d_add_point(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package curve_3d

import "../../godot"

Curve3D :: godot.Curve3D

add_point                  :: godot.curve3d_add_point
clear_points               :: godot.curve3d_clear_points
get_bake_interval          :: godot.curve3d_get_bake_interval
get_baked_length           :: godot.curve3d_get_baked_length
get_baked_points           :: godot.curve3d_get_baked_points
get_baked_tilts            :: godot.curve3d_get_baked_tilts
get_baked_up_vectors       :: godot.curve3d_get_baked_up_vectors
get_closest_offset         :: godot.curve3d_get_closest_offset
get_closest_point          :: godot.curve3d_get_closest_point
get_point_count            :: godot.curve3d_get_point_count
get_point_in               :: godot.curve3d_get_point_in
get_point_out              :: godot.curve3d_get_point_out
get_point_position         :: godot.curve3d_get_point_position
get_point_tilt             :: godot.curve3d_get_point_tilt
is_closed                  :: godot.curve3d_is_closed
is_up_vector_enabled       :: godot.curve3d_is_up_vector_enabled
remove_point               :: godot.curve3d_remove_point
sample                     :: godot.curve3d_sample
sample_baked               :: godot.curve3d_sample_baked
sample_baked_up_vector     :: godot.curve3d_sample_baked_up_vector
sample_baked_with_rotation :: godot.curve3d_sample_baked_with_rotation
samplef                    :: godot.curve3d_samplef
set_bake_interval          :: godot.curve3d_set_bake_interval
set_closed                 :: godot.curve3d_set_closed
set_point_count            :: godot.curve3d_set_point_count
set_point_in               :: godot.curve3d_set_point_in
set_point_out              :: godot.curve3d_set_point_out
set_point_position         :: godot.curve3d_set_point_position
set_point_tilt             :: godot.curve3d_set_point_tilt
set_up_vector_enabled      :: godot.curve3d_set_up_vector_enabled
tessellate                 :: godot.curve3d_tessellate
tessellate_even_length     :: godot.curve3d_tessellate_even_length
