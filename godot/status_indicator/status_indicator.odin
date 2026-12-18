// Short names for the StatusIndicator procs of package godot: `status_indicator.get_icon(...)` is
// `godot.status_indicator_get_icon(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package status_indicator

import "../../godot"

StatusIndicator :: godot.StatusIndicator

get_icon       :: godot.status_indicator_get_icon
get_menu       :: godot.status_indicator_get_menu
get_rect       :: godot.status_indicator_get_rect
get_tooltip    :: godot.status_indicator_get_tooltip
is_visible     :: godot.status_indicator_is_visible
set_icon       :: godot.status_indicator_set_icon
set_menu       :: godot.status_indicator_set_menu
set_tooltip    :: godot.status_indicator_set_tooltip
set_visible    :: godot.status_indicator_set_visible
signal_pressed :: godot.status_indicator_signal_pressed
