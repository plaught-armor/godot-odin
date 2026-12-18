// Short names for the SceneTree procs of package godot: `scene_tree.call_group(...)` is
// `godot.scene_tree_call_group(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package scene_tree

import "../../godot"

SceneTree :: godot.SceneTree

call_group                                :: godot.scene_tree_call_group
call_group_flags                          :: godot.scene_tree_call_group_flags
change_scene_to_file                      :: godot.scene_tree_change_scene_to_file
change_scene_to_node                      :: godot.scene_tree_change_scene_to_node
change_scene_to_packed                    :: godot.scene_tree_change_scene_to_packed
create_timer                              :: godot.scene_tree_create_timer
create_tween                              :: godot.scene_tree_create_tween
get_current_scene                         :: godot.scene_tree_get_current_scene
get_edited_scene_root                     :: godot.scene_tree_get_edited_scene_root
get_first_node_in_group                   :: godot.scene_tree_get_first_node_in_group
get_frame                                 :: godot.scene_tree_get_frame
get_multiplayer                           :: godot.scene_tree_get_multiplayer
get_node_count                            :: godot.scene_tree_get_node_count
get_node_count_in_group                   :: godot.scene_tree_get_node_count_in_group
get_nodes_in_group                        :: godot.scene_tree_get_nodes_in_group
get_processed_tweens                      :: godot.scene_tree_get_processed_tweens
get_root                                  :: godot.scene_tree_get_root
has_group                                 :: godot.scene_tree_has_group
is_accessibility_enabled                  :: godot.scene_tree_is_accessibility_enabled
is_accessibility_supported                :: godot.scene_tree_is_accessibility_supported
is_auto_accept_quit                       :: godot.scene_tree_is_auto_accept_quit
is_debugging_collisions_hint              :: godot.scene_tree_is_debugging_collisions_hint
is_debugging_navigation_hint              :: godot.scene_tree_is_debugging_navigation_hint
is_debugging_paths_hint                   :: godot.scene_tree_is_debugging_paths_hint
is_multiplayer_poll_enabled               :: godot.scene_tree_is_multiplayer_poll_enabled
is_paused                                 :: godot.scene_tree_is_paused
is_physics_interpolation_enabled          :: godot.scene_tree_is_physics_interpolation_enabled
is_quit_on_go_back                        :: godot.scene_tree_is_quit_on_go_back
notify_group                              :: godot.scene_tree_notify_group
notify_group_flags                        :: godot.scene_tree_notify_group_flags
queue_delete                              :: godot.scene_tree_queue_delete
quit                                      :: godot.scene_tree_quit
reload_current_scene                      :: godot.scene_tree_reload_current_scene
set_auto_accept_quit                      :: godot.scene_tree_set_auto_accept_quit
set_current_scene                         :: godot.scene_tree_set_current_scene
set_debug_collisions_hint                 :: godot.scene_tree_set_debug_collisions_hint
set_debug_navigation_hint                 :: godot.scene_tree_set_debug_navigation_hint
set_debug_paths_hint                      :: godot.scene_tree_set_debug_paths_hint
set_edited_scene_root                     :: godot.scene_tree_set_edited_scene_root
set_group                                 :: godot.scene_tree_set_group
set_group_flags                           :: godot.scene_tree_set_group_flags
set_multiplayer                           :: godot.scene_tree_set_multiplayer
set_multiplayer_poll_enabled              :: godot.scene_tree_set_multiplayer_poll_enabled
set_pause                                 :: godot.scene_tree_set_pause
set_physics_interpolation_enabled         :: godot.scene_tree_set_physics_interpolation_enabled
set_quit_on_go_back                       :: godot.scene_tree_set_quit_on_go_back
signal_node_added                         :: godot.scene_tree_signal_node_added
signal_node_configuration_warning_changed :: godot.scene_tree_signal_node_configuration_warning_changed
signal_node_removed                       :: godot.scene_tree_signal_node_removed
signal_node_renamed                       :: godot.scene_tree_signal_node_renamed
signal_physics_frame                      :: godot.scene_tree_signal_physics_frame
signal_process_frame                      :: godot.scene_tree_signal_process_frame
signal_scene_changed                      :: godot.scene_tree_signal_scene_changed
signal_tree_changed                       :: godot.scene_tree_signal_tree_changed
signal_tree_process_mode_changed          :: godot.scene_tree_signal_tree_process_mode_changed
unload_current_scene                      :: godot.scene_tree_unload_current_scene
