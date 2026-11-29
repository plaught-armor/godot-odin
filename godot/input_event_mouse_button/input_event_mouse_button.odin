// Short names for the InputEventMouseButton procs of package godot: `input_event_mouse_button.get_button_index(...)` is
// `godot.input_event_mouse_button_get_button_index(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package input_event_mouse_button

import "../../godot"

InputEventMouseButton :: godot.InputEventMouseButton

get_button_index :: godot.input_event_mouse_button_get_button_index
get_factor       :: godot.input_event_mouse_button_get_factor
is_double_click  :: godot.input_event_mouse_button_is_double_click
set_button_index :: godot.input_event_mouse_button_set_button_index
set_canceled     :: godot.input_event_mouse_button_set_canceled
set_double_click :: godot.input_event_mouse_button_set_double_click
set_factor       :: godot.input_event_mouse_button_set_factor
set_pressed      :: godot.input_event_mouse_button_set_pressed
