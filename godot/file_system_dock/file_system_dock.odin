// Short names for the FileSystemDock procs of package godot: `file_system_dock.add_resource_tooltip_plugin(...)` is
// `godot.file_system_dock_add_resource_tooltip_plugin(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package file_system_dock

import "../../godot"

FileSystemDock :: godot.FileSystemDock

add_resource_tooltip_plugin    :: godot.file_system_dock_add_resource_tooltip_plugin
navigate_to_path               :: godot.file_system_dock_navigate_to_path
remove_resource_tooltip_plugin :: godot.file_system_dock_remove_resource_tooltip_plugin
signal_display_mode_changed    :: godot.file_system_dock_signal_display_mode_changed
signal_file_removed            :: godot.file_system_dock_signal_file_removed
signal_files_moved             :: godot.file_system_dock_signal_files_moved
signal_folder_color_changed    :: godot.file_system_dock_signal_folder_color_changed
signal_folder_moved            :: godot.file_system_dock_signal_folder_moved
signal_folder_removed          :: godot.file_system_dock_signal_folder_removed
signal_inherit                 :: godot.file_system_dock_signal_inherit
signal_instantiate             :: godot.file_system_dock_signal_instantiate
signal_resource_removed        :: godot.file_system_dock_signal_resource_removed
signal_selection_changed       :: godot.file_system_dock_signal_selection_changed
