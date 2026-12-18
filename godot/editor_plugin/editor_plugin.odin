// Short names for the EditorPlugin procs of package godot: `editor_plugin.add_autoload_singleton(...)` is
// `godot.editor_plugin_add_autoload_singleton(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package editor_plugin

import "../../godot"

EditorPlugin :: godot.EditorPlugin

add_autoload_singleton                    :: godot.editor_plugin_add_autoload_singleton
add_context_menu_plugin                   :: godot.editor_plugin_add_context_menu_plugin
add_control_to_bottom_panel               :: godot.editor_plugin_add_control_to_bottom_panel
add_control_to_container                  :: godot.editor_plugin_add_control_to_container
add_control_to_dock                       :: godot.editor_plugin_add_control_to_dock
add_custom_type                           :: godot.editor_plugin_add_custom_type
add_debugger_plugin                       :: godot.editor_plugin_add_debugger_plugin
add_dock                                  :: godot.editor_plugin_add_dock
add_export_platform                       :: godot.editor_plugin_add_export_platform
add_export_plugin                         :: godot.editor_plugin_add_export_plugin
add_import_plugin                         :: godot.editor_plugin_add_import_plugin
add_inspector_plugin                      :: godot.editor_plugin_add_inspector_plugin
add_node_3d_gizmo_plugin                  :: godot.editor_plugin_add_node_3d_gizmo_plugin
add_resource_conversion_plugin            :: godot.editor_plugin_add_resource_conversion_plugin
add_scene_format_importer_plugin          :: godot.editor_plugin_add_scene_format_importer_plugin
add_scene_post_import_plugin              :: godot.editor_plugin_add_scene_post_import_plugin
add_tool_menu_item                        :: godot.editor_plugin_add_tool_menu_item
add_tool_submenu_item                     :: godot.editor_plugin_add_tool_submenu_item
add_translation_parser_plugin             :: godot.editor_plugin_add_translation_parser_plugin
add_undo_redo_inspector_hook_callback     :: godot.editor_plugin_add_undo_redo_inspector_hook_callback
get_editor_interface                      :: godot.editor_plugin_get_editor_interface
get_export_as_menu                        :: godot.editor_plugin_get_export_as_menu
get_plugin_version                        :: godot.editor_plugin_get_plugin_version
get_script_create_dialog                  :: godot.editor_plugin_get_script_create_dialog
get_undo_redo                             :: godot.editor_plugin_get_undo_redo
hide_bottom_panel                         :: godot.editor_plugin_hide_bottom_panel
make_bottom_panel_item_visible            :: godot.editor_plugin_make_bottom_panel_item_visible
queue_save_layout                         :: godot.editor_plugin_queue_save_layout
remove_autoload_singleton                 :: godot.editor_plugin_remove_autoload_singleton
remove_context_menu_plugin                :: godot.editor_plugin_remove_context_menu_plugin
remove_control_from_bottom_panel          :: godot.editor_plugin_remove_control_from_bottom_panel
remove_control_from_container             :: godot.editor_plugin_remove_control_from_container
remove_control_from_docks                 :: godot.editor_plugin_remove_control_from_docks
remove_custom_type                        :: godot.editor_plugin_remove_custom_type
remove_debugger_plugin                    :: godot.editor_plugin_remove_debugger_plugin
remove_dock                               :: godot.editor_plugin_remove_dock
remove_export_platform                    :: godot.editor_plugin_remove_export_platform
remove_export_plugin                      :: godot.editor_plugin_remove_export_plugin
remove_import_plugin                      :: godot.editor_plugin_remove_import_plugin
remove_inspector_plugin                   :: godot.editor_plugin_remove_inspector_plugin
remove_node_3d_gizmo_plugin               :: godot.editor_plugin_remove_node_3d_gizmo_plugin
remove_resource_conversion_plugin         :: godot.editor_plugin_remove_resource_conversion_plugin
remove_scene_format_importer_plugin       :: godot.editor_plugin_remove_scene_format_importer_plugin
remove_scene_post_import_plugin           :: godot.editor_plugin_remove_scene_post_import_plugin
remove_tool_menu_item                     :: godot.editor_plugin_remove_tool_menu_item
remove_translation_parser_plugin          :: godot.editor_plugin_remove_translation_parser_plugin
remove_undo_redo_inspector_hook_callback  :: godot.editor_plugin_remove_undo_redo_inspector_hook_callback
set_dock_tab_icon                         :: godot.editor_plugin_set_dock_tab_icon
set_force_draw_over_forwarding_enabled    :: godot.editor_plugin_set_force_draw_over_forwarding_enabled
set_input_event_forwarding_always_enabled :: godot.editor_plugin_set_input_event_forwarding_always_enabled
signal_main_screen_changed                :: godot.editor_plugin_signal_main_screen_changed
signal_project_settings_changed           :: godot.editor_plugin_signal_project_settings_changed
signal_resource_saved                     :: godot.editor_plugin_signal_resource_saved
signal_scene_changed                      :: godot.editor_plugin_signal_scene_changed
signal_scene_closed                       :: godot.editor_plugin_signal_scene_closed
signal_scene_saved                        :: godot.editor_plugin_signal_scene_saved
update_overlays                           :: godot.editor_plugin_update_overlays
