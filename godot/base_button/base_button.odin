// Short names for the BaseButton procs of package godot: `base_button.get_action_mode(...)` is
// `godot.base_button_get_action_mode(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package base_button

import "../../godot"

BaseButton :: godot.BaseButton

get_action_mode                :: godot.base_button_get_action_mode
get_button_group               :: godot.base_button_get_button_group
get_button_mask                :: godot.base_button_get_button_mask
get_draw_mode                  :: godot.base_button_get_draw_mode
get_shortcut                   :: godot.base_button_get_shortcut
is_disabled                    :: godot.base_button_is_disabled
is_hovered                     :: godot.base_button_is_hovered
is_keep_pressed_outside        :: godot.base_button_is_keep_pressed_outside
is_pressed                     :: godot.base_button_is_pressed
is_shortcut_feedback           :: godot.base_button_is_shortcut_feedback
is_shortcut_in_tooltip_enabled :: godot.base_button_is_shortcut_in_tooltip_enabled
is_toggle_mode                 :: godot.base_button_is_toggle_mode
press                          :: godot.base_button_press
set_action_mode                :: godot.base_button_set_action_mode
set_button_group               :: godot.base_button_set_button_group
set_button_mask                :: godot.base_button_set_button_mask
set_disabled                   :: godot.base_button_set_disabled
set_keep_pressed_outside       :: godot.base_button_set_keep_pressed_outside
set_pressed                    :: godot.base_button_set_pressed
set_pressed_no_signal          :: godot.base_button_set_pressed_no_signal
set_shortcut                   :: godot.base_button_set_shortcut
set_shortcut_feedback          :: godot.base_button_set_shortcut_feedback
set_shortcut_in_tooltip        :: godot.base_button_set_shortcut_in_tooltip
set_toggle_mode                :: godot.base_button_set_toggle_mode
signal_button_down             :: godot.base_button_signal_button_down
signal_button_up               :: godot.base_button_signal_button_up
signal_pressed                 :: godot.base_button_signal_pressed
signal_toggled                 :: godot.base_button_signal_toggled
