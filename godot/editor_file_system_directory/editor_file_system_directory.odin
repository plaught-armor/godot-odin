// Short names for the EditorFileSystemDirectory procs of package godot: `editor_file_system_directory.find_dir_index(...)` is
// `godot.editor_file_system_directory_find_dir_index(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package editor_file_system_directory

import "../../godot"

EditorFileSystemDirectory :: godot.EditorFileSystemDirectory

find_dir_index                :: godot.editor_file_system_directory_find_dir_index
find_file_index               :: godot.editor_file_system_directory_find_file_index
get_file                      :: godot.editor_file_system_directory_get_file
get_file_count                :: godot.editor_file_system_directory_get_file_count
get_file_import_is_valid      :: godot.editor_file_system_directory_get_file_import_is_valid
get_file_path                 :: godot.editor_file_system_directory_get_file_path
get_file_script_class_extends :: godot.editor_file_system_directory_get_file_script_class_extends
get_file_script_class_name    :: godot.editor_file_system_directory_get_file_script_class_name
get_file_type                 :: godot.editor_file_system_directory_get_file_type
get_name                      :: godot.editor_file_system_directory_get_name
get_parent                    :: godot.editor_file_system_directory_get_parent
get_path                      :: godot.editor_file_system_directory_get_path
get_subdir                    :: godot.editor_file_system_directory_get_subdir
get_subdir_count              :: godot.editor_file_system_directory_get_subdir_count
