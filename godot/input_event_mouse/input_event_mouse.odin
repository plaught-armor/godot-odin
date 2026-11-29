// Short names for the InputEventMouse procs of package godot: `input_event_mouse.get_button_mask(...)` is
// `godot.input_event_mouse_get_button_mask(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package input_event_mouse

import "../../godot"

InputEventMouse :: godot.InputEventMouse

get_button_mask     :: godot.input_event_mouse_get_button_mask
get_global_position :: godot.input_event_mouse_get_global_position
get_position        :: godot.input_event_mouse_get_position
set_button_mask     :: godot.input_event_mouse_set_button_mask
set_global_position :: godot.input_event_mouse_set_global_position
set_position        :: godot.input_event_mouse_set_position
