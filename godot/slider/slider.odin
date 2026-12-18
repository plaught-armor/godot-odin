// Short names for the Slider procs of package godot: `slider.get_ticks(...)` is
// `godot.slider_get_ticks(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package slider

import "../../godot"

Slider :: godot.Slider

get_ticks            :: godot.slider_get_ticks
get_ticks_on_borders :: godot.slider_get_ticks_on_borders
get_ticks_position   :: godot.slider_get_ticks_position
is_editable          :: godot.slider_is_editable
is_scrollable        :: godot.slider_is_scrollable
set_editable         :: godot.slider_set_editable
set_scrollable       :: godot.slider_set_scrollable
set_ticks            :: godot.slider_set_ticks
set_ticks_on_borders :: godot.slider_set_ticks_on_borders
set_ticks_position   :: godot.slider_set_ticks_position
signal_drag_ended    :: godot.slider_signal_drag_ended
signal_drag_started  :: godot.slider_signal_drag_started
