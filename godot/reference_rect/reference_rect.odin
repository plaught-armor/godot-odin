// Short names for the ReferenceRect procs of package godot: `reference_rect.get_border_color(...)` is
// `godot.reference_rect_get_border_color(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package reference_rect

import "../../godot"

ReferenceRect :: godot.ReferenceRect

get_border_color :: godot.reference_rect_get_border_color
get_border_width :: godot.reference_rect_get_border_width
get_editor_only  :: godot.reference_rect_get_editor_only
set_border_color :: godot.reference_rect_set_border_color
set_border_width :: godot.reference_rect_set_border_width
set_editor_only  :: godot.reference_rect_set_editor_only
