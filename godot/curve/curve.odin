// Short names for the Curve procs of package godot: `curve.add_point(...)` is
// `godot.curve_add_point(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package curve

import "../../godot"

Curve :: godot.Curve

add_point               :: godot.curve_add_point
bake                    :: godot.curve_bake
clean_dupes             :: godot.curve_clean_dupes
clear_points            :: godot.curve_clear_points
get_bake_resolution     :: godot.curve_get_bake_resolution
get_domain_range        :: godot.curve_get_domain_range
get_max_domain          :: godot.curve_get_max_domain
get_max_value           :: godot.curve_get_max_value
get_min_domain          :: godot.curve_get_min_domain
get_min_value           :: godot.curve_get_min_value
get_point_count         :: godot.curve_get_point_count
get_point_left_mode     :: godot.curve_get_point_left_mode
get_point_left_tangent  :: godot.curve_get_point_left_tangent
get_point_position      :: godot.curve_get_point_position
get_point_right_mode    :: godot.curve_get_point_right_mode
get_point_right_tangent :: godot.curve_get_point_right_tangent
get_value_range         :: godot.curve_get_value_range
remove_point            :: godot.curve_remove_point
sample                  :: godot.curve_sample
sample_baked            :: godot.curve_sample_baked
set_bake_resolution     :: godot.curve_set_bake_resolution
set_max_domain          :: godot.curve_set_max_domain
set_max_value           :: godot.curve_set_max_value
set_min_domain          :: godot.curve_set_min_domain
set_min_value           :: godot.curve_set_min_value
set_point_count         :: godot.curve_set_point_count
set_point_left_mode     :: godot.curve_set_point_left_mode
set_point_left_tangent  :: godot.curve_set_point_left_tangent
set_point_offset        :: godot.curve_set_point_offset
set_point_right_mode    :: godot.curve_set_point_right_mode
set_point_right_tangent :: godot.curve_set_point_right_tangent
set_point_value         :: godot.curve_set_point_value
signal_domain_changed   :: godot.curve_signal_domain_changed
signal_range_changed    :: godot.curve_signal_range_changed
