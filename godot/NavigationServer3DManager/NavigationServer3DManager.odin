// Short names for the NavigationServer3DManager procs of package godot: `NavigationServer3DManager.register_server(...)` is
// `godot.navigation_server3d_manager_register_server(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package NavigationServer3DManager

import "../../godot"

NavigationServer3DManager :: godot.NavigationServer3DManager

singleton          :: godot.navigation_server3d_manager_singleton

register_server    :: godot.navigation_server3d_manager_register_server
set_default_server :: godot.navigation_server3d_manager_set_default_server
