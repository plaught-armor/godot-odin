// Short names for the PhysicsServer2DManager procs of package godot: `physics_server_2d_manager.register_server(...)` is
// `godot.physics_server2d_manager_register_server(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package physics_server_2d_manager

import "../../godot"

PhysicsServer2DManager :: godot.PhysicsServer2DManager

singleton          :: godot.physics_server2d_manager_singleton

register_server    :: godot.physics_server2d_manager_register_server
set_default_server :: godot.physics_server2d_manager_set_default_server
