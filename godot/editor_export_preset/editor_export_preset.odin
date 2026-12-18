// Short names for the EditorExportPreset procs of package godot: `editor_export_preset.are_advanced_options_enabled(...)` is
// `godot.editor_export_preset_are_advanced_options_enabled(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package editor_export_preset

import "../../godot"

EditorExportPreset :: godot.EditorExportPreset

are_advanced_options_enabled :: godot.editor_export_preset_are_advanced_options_enabled
get_custom_features          :: godot.editor_export_preset_get_custom_features
get_customized_files         :: godot.editor_export_preset_get_customized_files
get_customized_files_count   :: godot.editor_export_preset_get_customized_files_count
get_encrypt_directory        :: godot.editor_export_preset_get_encrypt_directory
get_encrypt_pck              :: godot.editor_export_preset_get_encrypt_pck
get_encryption_ex_filter     :: godot.editor_export_preset_get_encryption_ex_filter
get_encryption_in_filter     :: godot.editor_export_preset_get_encryption_in_filter
get_encryption_key           :: godot.editor_export_preset_get_encryption_key
get_exclude_filter           :: godot.editor_export_preset_get_exclude_filter
get_export_filter            :: godot.editor_export_preset_get_export_filter
get_export_path              :: godot.editor_export_preset_get_export_path
get_file_export_mode         :: godot.editor_export_preset_get_file_export_mode
get_files_to_export          :: godot.editor_export_preset_get_files_to_export
get_include_filter           :: godot.editor_export_preset_get_include_filter
get_or_env                   :: godot.editor_export_preset_get_or_env
get_patches                  :: godot.editor_export_preset_get_patches
get_preset_name              :: godot.editor_export_preset_get_preset_name
get_project_setting          :: godot.editor_export_preset_get_project_setting
get_script_export_mode       :: godot.editor_export_preset_get_script_export_mode
get_version                  :: godot.editor_export_preset_get_version
has                          :: godot.editor_export_preset_has
has_export_file              :: godot.editor_export_preset_has_export_file
is_dedicated_server          :: godot.editor_export_preset_is_dedicated_server
is_runnable                  :: godot.editor_export_preset_is_runnable
resolve_encryption_key       :: godot.editor_export_preset_resolve_encryption_key
