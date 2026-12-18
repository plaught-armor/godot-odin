// Short names for the NavigationServer2DManager procs of package godot: `NavigationServer2DManager.register_server(...)` is
// `godot.navigation_server2d_manager_register_server(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package NavigationServer2DManager

import "../../godot"

NavigationServer2DManager :: godot.NavigationServer2DManager

singleton          :: godot.navigation_server2d_manager_singleton

register_server    :: godot.navigation_server2d_manager_register_server
set_default_server :: godot.navigation_server2d_manager_set_default_server
