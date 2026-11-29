// Short names for the InputEventFromWindow procs of package godot: `input_event_from_window.get_window_id(...)` is
// `godot.input_event_from_window_get_window_id(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package input_event_from_window

import "../../godot"

InputEventFromWindow :: godot.InputEventFromWindow

get_window_id :: godot.input_event_from_window_get_window_id
set_window_id :: godot.input_event_from_window_set_window_id
