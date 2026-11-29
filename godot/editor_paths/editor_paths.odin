// Short names for the EditorPaths procs of package godot: `editor_paths.get_cache_dir(...)` is
// `godot.editor_paths_get_cache_dir(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package editor_paths

import "../../godot"

EditorPaths :: godot.EditorPaths

get_cache_dir            :: godot.editor_paths_get_cache_dir
get_config_dir           :: godot.editor_paths_get_config_dir
get_data_dir             :: godot.editor_paths_get_data_dir
get_project_settings_dir :: godot.editor_paths_get_project_settings_dir
get_self_contained_file  :: godot.editor_paths_get_self_contained_file
is_self_contained        :: godot.editor_paths_is_self_contained
