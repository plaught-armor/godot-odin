// Short names for the VirtualJoystick procs of package godot: `virtual_joystick.get_action_down(...)` is
// `godot.virtual_joystick_get_action_down(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package virtual_joystick

import "../../godot"

VirtualJoystick :: godot.VirtualJoystick

get_action_down          :: godot.virtual_joystick_get_action_down
get_action_left          :: godot.virtual_joystick_get_action_left
get_action_right         :: godot.virtual_joystick_get_action_right
get_action_up            :: godot.virtual_joystick_get_action_up
get_clampzone_ratio      :: godot.virtual_joystick_get_clampzone_ratio
get_deadzone_ratio       :: godot.virtual_joystick_get_deadzone_ratio
get_initial_offset_ratio :: godot.virtual_joystick_get_initial_offset_ratio
get_joystick_mode        :: godot.virtual_joystick_get_joystick_mode
get_joystick_size        :: godot.virtual_joystick_get_joystick_size
get_tip_size             :: godot.virtual_joystick_get_tip_size
get_visibility_mode      :: godot.virtual_joystick_get_visibility_mode
set_action_down          :: godot.virtual_joystick_set_action_down
set_action_left          :: godot.virtual_joystick_set_action_left
set_action_right         :: godot.virtual_joystick_set_action_right
set_action_up            :: godot.virtual_joystick_set_action_up
set_clampzone_ratio      :: godot.virtual_joystick_set_clampzone_ratio
set_deadzone_ratio       :: godot.virtual_joystick_set_deadzone_ratio
set_initial_offset_ratio :: godot.virtual_joystick_set_initial_offset_ratio
set_joystick_mode        :: godot.virtual_joystick_set_joystick_mode
set_joystick_size        :: godot.virtual_joystick_set_joystick_size
set_tip_size             :: godot.virtual_joystick_set_tip_size
set_visibility_mode      :: godot.virtual_joystick_set_visibility_mode
signal_flick_canceled    :: godot.virtual_joystick_signal_flick_canceled
signal_flicked           :: godot.virtual_joystick_signal_flicked
signal_pressed           :: godot.virtual_joystick_signal_pressed
signal_released          :: godot.virtual_joystick_signal_released
signal_tapped            :: godot.virtual_joystick_signal_tapped
