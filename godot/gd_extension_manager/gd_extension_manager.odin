// Short names for the GDExtensionManager procs of package godot: `gd_extension_manager.get_extension(...)` is
// `godot.gd_extension_manager_get_extension(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package gd_extension_manager

import "../../godot"

GDExtensionManager :: godot.GDExtensionManager

singleton                    :: godot.gd_extension_manager_singleton

get_extension                :: godot.gd_extension_manager_get_extension
get_loaded_extensions        :: godot.gd_extension_manager_get_loaded_extensions
is_extension_loaded          :: godot.gd_extension_manager_is_extension_loaded
load_extension               :: godot.gd_extension_manager_load_extension
load_extension_from_function :: godot.gd_extension_manager_load_extension_from_function
reload_extension             :: godot.gd_extension_manager_reload_extension
signal_extension_loaded      :: godot.gd_extension_manager_signal_extension_loaded
signal_extension_unloading   :: godot.gd_extension_manager_signal_extension_unloading
signal_extensions_reloaded   :: godot.gd_extension_manager_signal_extensions_reloaded
unload_extension             :: godot.gd_extension_manager_unload_extension
