// Short names for the TextServerManager procs of package godot: `text_server_manager.add_interface(...)` is
// `godot.text_server_manager_add_interface(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package text_server_manager

import "../../godot"

TextServerManager :: godot.TextServerManager

singleton                :: godot.text_server_manager_singleton

add_interface            :: godot.text_server_manager_add_interface
find_interface           :: godot.text_server_manager_find_interface
get_interface            :: godot.text_server_manager_get_interface
get_interface_count      :: godot.text_server_manager_get_interface_count
get_interfaces           :: godot.text_server_manager_get_interfaces
get_primary_interface    :: godot.text_server_manager_get_primary_interface
remove_interface         :: godot.text_server_manager_remove_interface
set_primary_interface    :: godot.text_server_manager_set_primary_interface
signal_interface_added   :: godot.text_server_manager_signal_interface_added
signal_interface_removed :: godot.text_server_manager_signal_interface_removed
