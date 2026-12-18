// Short names for the ButtonGroup procs of package godot: `button_group.get_buttons(...)` is
// `godot.button_group_get_buttons(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package button_group

import "../../godot"

ButtonGroup :: godot.ButtonGroup

get_buttons        :: godot.button_group_get_buttons
get_pressed_button :: godot.button_group_get_pressed_button
is_allow_unpress   :: godot.button_group_is_allow_unpress
set_allow_unpress  :: godot.button_group_set_allow_unpress
signal_pressed     :: godot.button_group_signal_pressed
