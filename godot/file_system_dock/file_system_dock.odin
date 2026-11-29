// Short names for the FileSystemDock procs of package godot: `file_system_dock.add_resource_tooltip_plugin(...)` is
// `godot.file_system_dock_add_resource_tooltip_plugin(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package file_system_dock

import "../../godot"

FileSystemDock :: godot.FileSystemDock

add_resource_tooltip_plugin    :: godot.file_system_dock_add_resource_tooltip_plugin
navigate_to_path               :: godot.file_system_dock_navigate_to_path
remove_resource_tooltip_plugin :: godot.file_system_dock_remove_resource_tooltip_plugin
