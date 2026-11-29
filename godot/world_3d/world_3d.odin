// Short names for the World3D procs of package godot: `world_3d.get_camera_attributes(...)` is
// `godot.world3d_get_camera_attributes(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package world_3d

import "../../godot"

World3D :: godot.World3D

get_camera_attributes    :: godot.world3d_get_camera_attributes
get_direct_space_state   :: godot.world3d_get_direct_space_state
get_environment          :: godot.world3d_get_environment
get_fallback_environment :: godot.world3d_get_fallback_environment
get_navigation_map       :: godot.world3d_get_navigation_map
get_scenario             :: godot.world3d_get_scenario
get_space                :: godot.world3d_get_space
set_camera_attributes    :: godot.world3d_set_camera_attributes
set_environment          :: godot.world3d_set_environment
set_fallback_environment :: godot.world3d_set_fallback_environment
