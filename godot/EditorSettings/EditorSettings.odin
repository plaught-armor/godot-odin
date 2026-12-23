// Short names for the EditorSettings procs of package godot: `EditorSettings.add_property_info(...)` is
// `godot.editor_settings_add_property_info(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package EditorSettings

import "../../godot"

EditorSettings :: godot.EditorSettings

NOTIFICATION_EDITOR_SETTINGS_CHANGED :: godot.EditorSettings_NOTIFICATION_EDITOR_SETTINGS_CHANGED

add_property_info               :: godot.editor_settings_add_property_info
add_shortcut                    :: godot.editor_settings_add_shortcut
check_changed_settings_in_group :: godot.editor_settings_check_changed_settings_in_group
erase                           :: godot.editor_settings_erase
get_changed_settings            :: godot.editor_settings_get_changed_settings
get_favorites                   :: godot.editor_settings_get_favorites
get_project_metadata            :: godot.editor_settings_get_project_metadata
get_recent_dirs                 :: godot.editor_settings_get_recent_dirs
get_setting                     :: godot.editor_settings_get_setting
get_shortcut                    :: godot.editor_settings_get_shortcut
get_shortcut_list               :: godot.editor_settings_get_shortcut_list
has_setting                     :: godot.editor_settings_has_setting
has_shortcut                    :: godot.editor_settings_has_shortcut
is_shortcut                     :: godot.editor_settings_is_shortcut
mark_setting_changed            :: godot.editor_settings_mark_setting_changed
remove_shortcut                 :: godot.editor_settings_remove_shortcut
set_builtin_action_override     :: godot.editor_settings_set_builtin_action_override
set_favorites                   :: godot.editor_settings_set_favorites
set_initial_value               :: godot.editor_settings_set_initial_value
set_project_metadata            :: godot.editor_settings_set_project_metadata
set_recent_dirs                 :: godot.editor_settings_set_recent_dirs
set_setting                     :: godot.editor_settings_set_setting
signal_settings_changed         :: godot.editor_settings_signal_settings_changed
