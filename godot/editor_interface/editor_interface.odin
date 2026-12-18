// Short names for the EditorInterface procs of package godot: `editor_interface.add_root_node(...)` is
// `godot.editor_interface_add_root_node(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package editor_interface

import "../../godot"

EditorInterface :: godot.EditorInterface

singleton                        :: godot.editor_interface_singleton

add_root_node                    :: godot.editor_interface_add_root_node
close_scene                      :: godot.editor_interface_close_scene
edit_node                        :: godot.editor_interface_edit_node
edit_resource                    :: godot.editor_interface_edit_resource
edit_script                      :: godot.editor_interface_edit_script
get_base_control                 :: godot.editor_interface_get_base_control
get_class_icon                   :: godot.editor_interface_get_class_icon
get_command_palette              :: godot.editor_interface_get_command_palette
get_current_directory            :: godot.editor_interface_get_current_directory
get_current_feature_profile      :: godot.editor_interface_get_current_feature_profile
get_current_path                 :: godot.editor_interface_get_current_path
get_dock_by_name                 :: godot.editor_interface_get_dock_by_name
get_edited_scene_root            :: godot.editor_interface_get_edited_scene_root
get_editor_language              :: godot.editor_interface_get_editor_language
get_editor_main_screen           :: godot.editor_interface_get_editor_main_screen
get_editor_paths                 :: godot.editor_interface_get_editor_paths
get_editor_scale                 :: godot.editor_interface_get_editor_scale
get_editor_settings              :: godot.editor_interface_get_editor_settings
get_editor_theme                 :: godot.editor_interface_get_editor_theme
get_editor_toaster               :: godot.editor_interface_get_editor_toaster
get_editor_undo_redo             :: godot.editor_interface_get_editor_undo_redo
get_editor_viewport_2d           :: godot.editor_interface_get_editor_viewport_2d
get_editor_viewport_3d           :: godot.editor_interface_get_editor_viewport_3d
get_file_system_dock             :: godot.editor_interface_get_file_system_dock
get_inspector                    :: godot.editor_interface_get_inspector
get_node_3d_rotate_snap          :: godot.editor_interface_get_node_3d_rotate_snap
get_node_3d_scale_snap           :: godot.editor_interface_get_node_3d_scale_snap
get_node_3d_translate_snap       :: godot.editor_interface_get_node_3d_translate_snap
get_object_icon                  :: godot.editor_interface_get_object_icon
get_open_scene_roots             :: godot.editor_interface_get_open_scene_roots
get_open_scenes                  :: godot.editor_interface_get_open_scenes
get_playing_scene                :: godot.editor_interface_get_playing_scene
get_resource_filesystem          :: godot.editor_interface_get_resource_filesystem
get_resource_previewer           :: godot.editor_interface_get_resource_previewer
get_scene_paint_2d               :: godot.editor_interface_get_scene_paint_2d
get_script_editor                :: godot.editor_interface_get_script_editor
get_selected_paths               :: godot.editor_interface_get_selected_paths
get_selection                    :: godot.editor_interface_get_selection
get_unsaved_scenes               :: godot.editor_interface_get_unsaved_scenes
inspect_object                   :: godot.editor_interface_inspect_object
is_distraction_free_mode_enabled :: godot.editor_interface_is_distraction_free_mode_enabled
is_exiting                       :: godot.editor_interface_is_exiting
is_movie_maker_enabled           :: godot.editor_interface_is_movie_maker_enabled
is_multi_window_enabled          :: godot.editor_interface_is_multi_window_enabled
is_node_3d_snap_enabled          :: godot.editor_interface_is_node_3d_snap_enabled
is_object_edited                 :: godot.editor_interface_is_object_edited
is_playing_scene                 :: godot.editor_interface_is_playing_scene
is_plugin_enabled                :: godot.editor_interface_is_plugin_enabled
make_mesh_previews               :: godot.editor_interface_make_mesh_previews
mark_scene_as_unsaved            :: godot.editor_interface_mark_scene_as_unsaved
open_scene_from_path             :: godot.editor_interface_open_scene_from_path
play_current_scene               :: godot.editor_interface_play_current_scene
play_custom_scene                :: godot.editor_interface_play_custom_scene
play_main_scene                  :: godot.editor_interface_play_main_scene
popup_create_dialog              :: godot.editor_interface_popup_create_dialog
popup_dialog                     :: godot.editor_interface_popup_dialog
popup_dialog_centered            :: godot.editor_interface_popup_dialog_centered
popup_dialog_centered_clamped    :: godot.editor_interface_popup_dialog_centered_clamped
popup_dialog_centered_ratio      :: godot.editor_interface_popup_dialog_centered_ratio
popup_method_selector            :: godot.editor_interface_popup_method_selector
popup_node_selector              :: godot.editor_interface_popup_node_selector
popup_property_selector          :: godot.editor_interface_popup_property_selector
popup_quick_open                 :: godot.editor_interface_popup_quick_open
reload_scene_from_path           :: godot.editor_interface_reload_scene_from_path
restart_editor                   :: godot.editor_interface_restart_editor
save_all_scenes                  :: godot.editor_interface_save_all_scenes
save_scene                       :: godot.editor_interface_save_scene
save_scene_as                    :: godot.editor_interface_save_scene_as
select_file                      :: godot.editor_interface_select_file
set_current_feature_profile      :: godot.editor_interface_set_current_feature_profile
set_distraction_free_mode        :: godot.editor_interface_set_distraction_free_mode
set_main_screen_editor           :: godot.editor_interface_set_main_screen_editor
set_movie_maker_enabled          :: godot.editor_interface_set_movie_maker_enabled
set_object_edited                :: godot.editor_interface_set_object_edited
set_plugin_enabled               :: godot.editor_interface_set_plugin_enabled
stop_playing_scene               :: godot.editor_interface_stop_playing_scene
