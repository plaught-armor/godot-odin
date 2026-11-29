// Short names for the Curve2D procs of package godot: `curve_2d.add_point(...)` is
// `godot.curve2d_add_point(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package curve_2d

import "../../godot"

Curve2D :: godot.Curve2D

add_point                  :: godot.curve2d_add_point
clear_points               :: godot.curve2d_clear_points
get_bake_interval          :: godot.curve2d_get_bake_interval
get_baked_length           :: godot.curve2d_get_baked_length
get_baked_points           :: godot.curve2d_get_baked_points
get_closest_offset         :: godot.curve2d_get_closest_offset
get_closest_point          :: godot.curve2d_get_closest_point
get_point_count            :: godot.curve2d_get_point_count
get_point_in               :: godot.curve2d_get_point_in
get_point_out              :: godot.curve2d_get_point_out
get_point_position         :: godot.curve2d_get_point_position
remove_point               :: godot.curve2d_remove_point
sample                     :: godot.curve2d_sample
sample_baked               :: godot.curve2d_sample_baked
sample_baked_with_rotation :: godot.curve2d_sample_baked_with_rotation
samplef                    :: godot.curve2d_samplef
set_bake_interval          :: godot.curve2d_set_bake_interval
set_point_count            :: godot.curve2d_set_point_count
set_point_in               :: godot.curve2d_set_point_in
set_point_out              :: godot.curve2d_set_point_out
set_point_position         :: godot.curve2d_set_point_position
tessellate                 :: godot.curve2d_tessellate
tessellate_even_length     :: godot.curve2d_tessellate_even_length
