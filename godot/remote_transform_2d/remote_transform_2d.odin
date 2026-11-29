// Short names for the RemoteTransform2D procs of package godot: `remote_transform_2d.force_update_cache(...)` is
// `godot.remote_transform2d_force_update_cache(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package remote_transform_2d

import "../../godot"

RemoteTransform2D :: godot.RemoteTransform2D

force_update_cache         :: godot.remote_transform2d_force_update_cache
get_remote_node            :: godot.remote_transform2d_get_remote_node
get_update_position        :: godot.remote_transform2d_get_update_position
get_update_rotation        :: godot.remote_transform2d_get_update_rotation
get_update_scale           :: godot.remote_transform2d_get_update_scale
get_use_global_coordinates :: godot.remote_transform2d_get_use_global_coordinates
set_remote_node            :: godot.remote_transform2d_set_remote_node
set_update_position        :: godot.remote_transform2d_set_update_position
set_update_rotation        :: godot.remote_transform2d_set_update_rotation
set_update_scale           :: godot.remote_transform2d_set_update_scale
set_use_global_coordinates :: godot.remote_transform2d_set_use_global_coordinates
