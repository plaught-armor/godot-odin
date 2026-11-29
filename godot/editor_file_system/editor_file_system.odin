// Short names for the EditorFileSystem procs of package godot: `editor_file_system.get_file_type(...)` is
// `godot.editor_file_system_get_file_type(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package editor_file_system

import "../../godot"

EditorFileSystem :: godot.EditorFileSystem

get_file_type         :: godot.editor_file_system_get_file_type
get_filesystem        :: godot.editor_file_system_get_filesystem
get_filesystem_path   :: godot.editor_file_system_get_filesystem_path
get_scanning_progress :: godot.editor_file_system_get_scanning_progress
is_importing          :: godot.editor_file_system_is_importing
is_scanning           :: godot.editor_file_system_is_scanning
reimport_files        :: godot.editor_file_system_reimport_files
scan                  :: godot.editor_file_system_scan
scan_sources          :: godot.editor_file_system_scan_sources
update_file           :: godot.editor_file_system_update_file
