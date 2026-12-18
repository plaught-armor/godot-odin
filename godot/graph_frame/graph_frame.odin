// Short names for the GraphFrame procs of package godot: `graph_frame.get_autoshrink_margin(...)` is
// `godot.graph_frame_get_autoshrink_margin(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package graph_frame

import "../../godot"

GraphFrame :: godot.GraphFrame

get_autoshrink_margin     :: godot.graph_frame_get_autoshrink_margin
get_drag_margin           :: godot.graph_frame_get_drag_margin
get_tint_color            :: godot.graph_frame_get_tint_color
get_title                 :: godot.graph_frame_get_title
get_titlebar_hbox         :: godot.graph_frame_get_titlebar_hbox
is_autoshrink_enabled     :: godot.graph_frame_is_autoshrink_enabled
is_tint_color_enabled     :: godot.graph_frame_is_tint_color_enabled
set_autoshrink_enabled    :: godot.graph_frame_set_autoshrink_enabled
set_autoshrink_margin     :: godot.graph_frame_set_autoshrink_margin
set_drag_margin           :: godot.graph_frame_set_drag_margin
set_tint_color            :: godot.graph_frame_set_tint_color
set_tint_color_enabled    :: godot.graph_frame_set_tint_color_enabled
set_title                 :: godot.graph_frame_set_title
signal_autoshrink_changed :: godot.graph_frame_signal_autoshrink_changed
