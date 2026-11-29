// Short names for the InputEventAction procs of package godot: `input_event_action.get_action(...)` is
// `godot.input_event_action_get_action(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package input_event_action

import "../../godot"

InputEventAction :: godot.InputEventAction

get_action      :: godot.input_event_action_get_action
get_event_index :: godot.input_event_action_get_event_index
get_strength    :: godot.input_event_action_get_strength
set_action      :: godot.input_event_action_set_action
set_event_index :: godot.input_event_action_set_event_index
set_pressed     :: godot.input_event_action_set_pressed
set_strength    :: godot.input_event_action_set_strength
