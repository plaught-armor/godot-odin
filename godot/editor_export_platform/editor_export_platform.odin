// Short names for the EditorExportPlatform procs of package godot: `editor_export_platform.add_message(...)` is
// `godot.editor_export_platform_add_message(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package editor_export_platform

import "../../godot"

EditorExportPlatform :: godot.EditorExportPlatform

add_message               :: godot.editor_export_platform_add_message
clear_messages            :: godot.editor_export_platform_clear_messages
create_preset             :: godot.editor_export_platform_create_preset
export_pack               :: godot.editor_export_platform_export_pack
export_pack_patch         :: godot.editor_export_platform_export_pack_patch
export_project            :: godot.editor_export_platform_export_project
export_project_files      :: godot.editor_export_platform_export_project_files
export_zip                :: godot.editor_export_platform_export_zip
export_zip_patch          :: godot.editor_export_platform_export_zip_patch
find_export_template      :: godot.editor_export_platform_find_export_template
gen_export_flags          :: godot.editor_export_platform_gen_export_flags
get_current_presets       :: godot.editor_export_platform_get_current_presets
get_forced_export_files   :: godot.editor_export_platform_get_forced_export_files
get_internal_export_files :: godot.editor_export_platform_get_internal_export_files
get_message_category      :: godot.editor_export_platform_get_message_category
get_message_count         :: godot.editor_export_platform_get_message_count
get_message_text          :: godot.editor_export_platform_get_message_text
get_message_type          :: godot.editor_export_platform_get_message_type
get_os_name               :: godot.editor_export_platform_get_os_name
get_worst_message_type    :: godot.editor_export_platform_get_worst_message_type
save_pack                 :: godot.editor_export_platform_save_pack
save_pack_patch           :: godot.editor_export_platform_save_pack_patch
save_zip                  :: godot.editor_export_platform_save_zip
save_zip_patch            :: godot.editor_export_platform_save_zip_patch
ssh_push_to_remote        :: godot.editor_export_platform_ssh_push_to_remote
ssh_run_on_remote         :: godot.editor_export_platform_ssh_run_on_remote
ssh_run_on_remote_no_wait :: godot.editor_export_platform_ssh_run_on_remote_no_wait
