// Short names for the World2D procs of package godot: `world_2d.get_canvas(...)` is
// `godot.world2d_get_canvas(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package world_2d

import "../../godot"

World2D :: godot.World2D

get_canvas             :: godot.world2d_get_canvas
get_direct_space_state :: godot.world2d_get_direct_space_state
get_navigation_map     :: godot.world2d_get_navigation_map
get_space              :: godot.world2d_get_space
