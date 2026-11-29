// Short names for the Gradient procs of package godot: `gradient.add_point(...)` is
// `godot.gradient_add_point(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package gradient

import "../../godot"

Gradient :: godot.Gradient

add_point                     :: godot.gradient_add_point
get_color                     :: godot.gradient_get_color
get_colors                    :: godot.gradient_get_colors
get_interpolation_color_space :: godot.gradient_get_interpolation_color_space
get_interpolation_mode        :: godot.gradient_get_interpolation_mode
get_offset                    :: godot.gradient_get_offset
get_offsets                   :: godot.gradient_get_offsets
get_point_count               :: godot.gradient_get_point_count
remove_point                  :: godot.gradient_remove_point
reverse                       :: godot.gradient_reverse
sample                        :: godot.gradient_sample
set_color                     :: godot.gradient_set_color
set_colors                    :: godot.gradient_set_colors
set_interpolation_color_space :: godot.gradient_set_interpolation_color_space
set_interpolation_mode        :: godot.gradient_set_interpolation_mode
set_offset                    :: godot.gradient_set_offset
set_offsets                   :: godot.gradient_set_offsets
