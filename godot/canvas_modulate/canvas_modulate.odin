// Short names for the CanvasModulate procs of package godot: `canvas_modulate.get_color(...)` is
// `godot.canvas_modulate_get_color(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package canvas_modulate

import "../../godot"

CanvasModulate :: godot.CanvasModulate

get_color :: godot.canvas_modulate_get_color
set_color :: godot.canvas_modulate_set_color
