// Short names for the SubViewportContainer procs of package godot: `sub_viewport_container.get_stretch_shrink(...)` is
// `godot.sub_viewport_container_get_stretch_shrink(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package sub_viewport_container

import "../../godot"

SubViewportContainer :: godot.SubViewportContainer

get_stretch_shrink      :: godot.sub_viewport_container_get_stretch_shrink
is_mouse_target_enabled :: godot.sub_viewport_container_is_mouse_target_enabled
is_stretch_enabled      :: godot.sub_viewport_container_is_stretch_enabled
set_mouse_target        :: godot.sub_viewport_container_set_mouse_target
set_stretch             :: godot.sub_viewport_container_set_stretch
set_stretch_shrink      :: godot.sub_viewport_container_set_stretch_shrink
