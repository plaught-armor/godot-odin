// Short names for the InputEventScreenTouch procs of package godot: `input_event_screen_touch.get_index(...)` is
// `godot.input_event_screen_touch_get_index(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package input_event_screen_touch

import "../../godot"

InputEventScreenTouch :: godot.InputEventScreenTouch

get_index      :: godot.input_event_screen_touch_get_index
get_position   :: godot.input_event_screen_touch_get_position
is_double_tap  :: godot.input_event_screen_touch_is_double_tap
is_long_press  :: godot.input_event_screen_touch_is_long_press
set_canceled   :: godot.input_event_screen_touch_set_canceled
set_double_tap :: godot.input_event_screen_touch_set_double_tap
set_index      :: godot.input_event_screen_touch_set_index
set_long_press :: godot.input_event_screen_touch_set_long_press
set_position   :: godot.input_event_screen_touch_set_position
set_pressed    :: godot.input_event_screen_touch_set_pressed
