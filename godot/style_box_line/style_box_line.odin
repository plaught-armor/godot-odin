// Short names for the StyleBoxLine procs of package godot: `style_box_line.get_color(...)` is
// `godot.style_box_line_get_color(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package style_box_line

import "../../godot"

StyleBoxLine :: godot.StyleBoxLine

get_color      :: godot.style_box_line_get_color
get_grow_begin :: godot.style_box_line_get_grow_begin
get_grow_end   :: godot.style_box_line_get_grow_end
get_thickness  :: godot.style_box_line_get_thickness
is_vertical    :: godot.style_box_line_is_vertical
set_color      :: godot.style_box_line_set_color
set_grow_begin :: godot.style_box_line_set_grow_begin
set_grow_end   :: godot.style_box_line_set_grow_end
set_thickness  :: godot.style_box_line_set_thickness
set_vertical   :: godot.style_box_line_set_vertical
