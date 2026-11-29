// Short names for the GDExtension procs of package godot: `gd_extension.get_minimum_library_initialization_level(...)` is
// `godot.gd_extension_get_minimum_library_initialization_level(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package gd_extension

import "../../godot"

GDExtension :: godot.GDExtension

get_minimum_library_initialization_level :: godot.gd_extension_get_minimum_library_initialization_level
is_library_open                          :: godot.gd_extension_is_library_open
