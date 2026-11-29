// Short names for the CanvasGroup procs of package godot: `canvas_group.get_clear_margin(...)` is
// `godot.canvas_group_get_clear_margin(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package canvas_group

import "../../godot"

CanvasGroup :: godot.CanvasGroup

get_clear_margin :: godot.canvas_group_get_clear_margin
get_fit_margin   :: godot.canvas_group_get_fit_margin
is_using_mipmaps :: godot.canvas_group_is_using_mipmaps
set_clear_margin :: godot.canvas_group_set_clear_margin
set_fit_margin   :: godot.canvas_group_set_fit_margin
set_use_mipmaps  :: godot.canvas_group_set_use_mipmaps
