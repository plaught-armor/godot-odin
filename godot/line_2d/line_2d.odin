// Short names for the Line2D procs of package godot: `line_2d.add_point(...)` is
// `godot.line2d_add_point(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package line_2d

import "../../godot"

Line2D :: godot.Line2D

add_point           :: godot.line2d_add_point
clear_points        :: godot.line2d_clear_points
get_antialiased     :: godot.line2d_get_antialiased
get_begin_cap_mode  :: godot.line2d_get_begin_cap_mode
get_curve           :: godot.line2d_get_curve
get_default_color   :: godot.line2d_get_default_color
get_end_cap_mode    :: godot.line2d_get_end_cap_mode
get_gradient        :: godot.line2d_get_gradient
get_joint_mode      :: godot.line2d_get_joint_mode
get_point_count     :: godot.line2d_get_point_count
get_point_position  :: godot.line2d_get_point_position
get_points          :: godot.line2d_get_points
get_round_precision :: godot.line2d_get_round_precision
get_sharp_limit     :: godot.line2d_get_sharp_limit
get_texture         :: godot.line2d_get_texture
get_texture_mode    :: godot.line2d_get_texture_mode
get_width           :: godot.line2d_get_width
is_closed           :: godot.line2d_is_closed
remove_point        :: godot.line2d_remove_point
set_antialiased     :: godot.line2d_set_antialiased
set_begin_cap_mode  :: godot.line2d_set_begin_cap_mode
set_closed          :: godot.line2d_set_closed
set_curve           :: godot.line2d_set_curve
set_default_color   :: godot.line2d_set_default_color
set_end_cap_mode    :: godot.line2d_set_end_cap_mode
set_gradient        :: godot.line2d_set_gradient
set_joint_mode      :: godot.line2d_set_joint_mode
set_point_position  :: godot.line2d_set_point_position
set_points          :: godot.line2d_set_points
set_round_precision :: godot.line2d_set_round_precision
set_sharp_limit     :: godot.line2d_set_sharp_limit
set_texture         :: godot.line2d_set_texture
set_texture_mode    :: godot.line2d_set_texture_mode
set_width           :: godot.line2d_set_width
