// Short names for the TouchScreenButton procs of package godot: `touch_screen_button.set_shape(...)` is
// `godot.touch_screen_button_set_shape(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package touch_screen_button

import "../../godot"

TouchScreenButton :: godot.TouchScreenButton

get_action              :: godot.touch_screen_button_get_action
get_bitmask             :: godot.touch_screen_button_get_bitmask
get_shape               :: godot.touch_screen_button_get_shape
get_texture_normal      :: godot.touch_screen_button_get_texture_normal
get_texture_pressed     :: godot.touch_screen_button_get_texture_pressed
get_visibility_mode     :: godot.touch_screen_button_get_visibility_mode
is_passby_press_enabled :: godot.touch_screen_button_is_passby_press_enabled
is_pressed              :: godot.touch_screen_button_is_pressed
is_shape_centered       :: godot.touch_screen_button_is_shape_centered
is_shape_visible        :: godot.touch_screen_button_is_shape_visible
set_action              :: godot.touch_screen_button_set_action
set_bitmask             :: godot.touch_screen_button_set_bitmask
set_passby_press        :: godot.touch_screen_button_set_passby_press
set_shape               :: godot.touch_screen_button_set_shape
set_shape_centered      :: godot.touch_screen_button_set_shape_centered
set_shape_visible       :: godot.touch_screen_button_set_shape_visible
set_texture_normal      :: godot.touch_screen_button_set_texture_normal
set_texture_pressed     :: godot.touch_screen_button_set_texture_pressed
set_visibility_mode     :: godot.touch_screen_button_set_visibility_mode
signal_pressed          :: godot.touch_screen_button_signal_pressed
signal_released         :: godot.touch_screen_button_signal_released
