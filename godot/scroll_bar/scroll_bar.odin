// Short names for the ScrollBar procs of package godot: `scroll_bar.get_custom_step(...)` is
// `godot.scroll_bar_get_custom_step(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package scroll_bar

import "../../godot"

ScrollBar :: godot.ScrollBar

get_custom_step  :: godot.scroll_bar_get_custom_step
set_custom_step  :: godot.scroll_bar_set_custom_step
signal_scrolling :: godot.scroll_bar_signal_scrolling
