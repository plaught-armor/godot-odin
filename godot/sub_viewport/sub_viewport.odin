// Short names for the SubViewport procs of package godot: `sub_viewport.get_clear_mode(...)` is
// `godot.sub_viewport_get_clear_mode(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package sub_viewport

import "../../godot"

SubViewport :: godot.SubViewport

get_clear_mode                      :: godot.sub_viewport_get_clear_mode
get_size                            :: godot.sub_viewport_get_size
get_size_2d_override                :: godot.sub_viewport_get_size_2d_override
get_update_mode                     :: godot.sub_viewport_get_update_mode
get_view_count                      :: godot.sub_viewport_get_view_count
is_size_2d_override_stretch_enabled :: godot.sub_viewport_is_size_2d_override_stretch_enabled
set_clear_mode                      :: godot.sub_viewport_set_clear_mode
set_size                            :: godot.sub_viewport_set_size
set_size_2d_override                :: godot.sub_viewport_set_size_2d_override
set_size_2d_override_stretch        :: godot.sub_viewport_set_size_2d_override_stretch
set_update_mode                     :: godot.sub_viewport_set_update_mode
set_view_count                      :: godot.sub_viewport_set_view_count
