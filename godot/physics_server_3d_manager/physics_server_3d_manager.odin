// Short names for the PhysicsServer3DManager procs of package godot: `physics_server_3d_manager.register_server(...)` is
// `godot.physics_server3d_manager_register_server(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package physics_server_3d_manager

import "../../godot"

PhysicsServer3DManager :: godot.PhysicsServer3DManager

singleton          :: godot.physics_server3d_manager_singleton

register_server    :: godot.physics_server3d_manager_register_server
set_default_server :: godot.physics_server3d_manager_set_default_server
