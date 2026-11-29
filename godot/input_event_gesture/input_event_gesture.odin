// Short names for the InputEventGesture procs of package godot: `input_event_gesture.get_position(...)` is
// `godot.input_event_gesture_get_position(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package input_event_gesture

import "../../godot"

InputEventGesture :: godot.InputEventGesture

get_position :: godot.input_event_gesture_get_position
set_position :: godot.input_event_gesture_set_position
