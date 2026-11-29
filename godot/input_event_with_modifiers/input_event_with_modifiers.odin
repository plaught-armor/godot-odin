// Short names for the InputEventWithModifiers procs of package godot: `input_event_with_modifiers.get_modifiers_mask(...)` is
// `godot.input_event_with_modifiers_get_modifiers_mask(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package input_event_with_modifiers

import "../../godot"

InputEventWithModifiers :: godot.InputEventWithModifiers

get_modifiers_mask               :: godot.input_event_with_modifiers_get_modifiers_mask
is_alt_pressed                   :: godot.input_event_with_modifiers_is_alt_pressed
is_command_or_control_autoremap  :: godot.input_event_with_modifiers_is_command_or_control_autoremap
is_command_or_control_pressed    :: godot.input_event_with_modifiers_is_command_or_control_pressed
is_ctrl_pressed                  :: godot.input_event_with_modifiers_is_ctrl_pressed
is_meta_pressed                  :: godot.input_event_with_modifiers_is_meta_pressed
is_shift_pressed                 :: godot.input_event_with_modifiers_is_shift_pressed
set_alt_pressed                  :: godot.input_event_with_modifiers_set_alt_pressed
set_command_or_control_autoremap :: godot.input_event_with_modifiers_set_command_or_control_autoremap
set_ctrl_pressed                 :: godot.input_event_with_modifiers_set_ctrl_pressed
set_meta_pressed                 :: godot.input_event_with_modifiers_set_meta_pressed
set_shift_pressed                :: godot.input_event_with_modifiers_set_shift_pressed
