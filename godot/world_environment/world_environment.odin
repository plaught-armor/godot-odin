// Short names for the WorldEnvironment procs of package godot: `world_environment.get_camera_attributes(...)` is
// `godot.world_environment_get_camera_attributes(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package world_environment

import "../../godot"

WorldEnvironment :: godot.WorldEnvironment

get_camera_attributes :: godot.world_environment_get_camera_attributes
get_compositor        :: godot.world_environment_get_compositor
get_environment       :: godot.world_environment_get_environment
set_camera_attributes :: godot.world_environment_set_camera_attributes
set_compositor        :: godot.world_environment_set_compositor
set_environment       :: godot.world_environment_set_environment
