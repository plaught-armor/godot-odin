// Short names for the ProjectSettings procs of package godot: `project_settings.add_property_info(...)` is
// `godot.project_settings_add_property_info(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package project_settings

import "../../godot"

ProjectSettings :: godot.ProjectSettings

singleton                                     :: godot.project_settings_singleton

add_property_info                             :: godot.project_settings_add_property_info
check_changed_settings_in_group               :: godot.project_settings_check_changed_settings_in_group
clear                                         :: godot.project_settings_clear
get_changed_settings                          :: godot.project_settings_get_changed_settings
get_global_class_list                         :: godot.project_settings_get_global_class_list
get_order                                     :: godot.project_settings_get_order
get_setting                                   :: godot.project_settings_get_setting
get_setting_with_override                     :: godot.project_settings_get_setting_with_override
get_setting_with_override_and_custom_features :: godot.project_settings_get_setting_with_override_and_custom_features
globalize_path                                :: godot.project_settings_globalize_path
has_setting                                   :: godot.project_settings_has_setting
load_resource_pack                            :: godot.project_settings_load_resource_pack
localize_path                                 :: godot.project_settings_localize_path
save                                          :: godot.project_settings_save
save_custom                                   :: godot.project_settings_save_custom
set_as_basic                                  :: godot.project_settings_set_as_basic
set_as_internal                               :: godot.project_settings_set_as_internal
set_initial_value                             :: godot.project_settings_set_initial_value
set_order                                     :: godot.project_settings_set_order
set_restart_if_changed                        :: godot.project_settings_set_restart_if_changed
set_setting                                   :: godot.project_settings_set_setting
signal_settings_changed                       :: godot.project_settings_signal_settings_changed
