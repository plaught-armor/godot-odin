// Short names for the ColorRect procs of package godot: `ColorRect.get_color(...)` is
// `godot.color_rect_get_color(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package ColorRect

import "../../godot"

ColorRect :: godot.ColorRect

get_color :: godot.color_rect_get_color
set_color :: godot.color_rect_set_color
