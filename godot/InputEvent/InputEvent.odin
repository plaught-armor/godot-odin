// Short names for the InputEvent procs of package godot: `InputEvent.accumulate(...)` is
// `godot.input_event_accumulate(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package InputEvent

import "../../godot"

InputEvent :: godot.InputEvent

DEVICE_ID_EMULATION :: godot.InputEvent_DEVICE_ID_EMULATION
DEVICE_ID_KEYBOARD  :: godot.InputEvent_DEVICE_ID_KEYBOARD
DEVICE_ID_MOUSE     :: godot.InputEvent_DEVICE_ID_MOUSE

accumulate          :: godot.input_event_accumulate
as_text             :: godot.input_event_as_text
get_action_strength :: godot.input_event_get_action_strength
get_device          :: godot.input_event_get_device
is_action           :: godot.input_event_is_action
is_action_pressed   :: godot.input_event_is_action_pressed
is_action_released  :: godot.input_event_is_action_released
is_action_type      :: godot.input_event_is_action_type
is_canceled         :: godot.input_event_is_canceled
is_echo             :: godot.input_event_is_echo
is_match            :: godot.input_event_is_match
is_pressed          :: godot.input_event_is_pressed
is_released         :: godot.input_event_is_released
set_device          :: godot.input_event_set_device
xformed_by          :: godot.input_event_xformed_by
