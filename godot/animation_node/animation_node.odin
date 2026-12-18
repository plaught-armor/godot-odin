// Short names for the AnimationNode procs of package godot: `animation_node.add_input(...)` is
// `godot.animation_node_add_input(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package animation_node

import "../../godot"

AnimationNode :: godot.AnimationNode

add_input                                 :: godot.animation_node_add_input
blend_animation                           :: godot.animation_node_blend_animation
blend_input                               :: godot.animation_node_blend_input
blend_node                                :: godot.animation_node_blend_node
find_input                                :: godot.animation_node_find_input
get_input_count                           :: godot.animation_node_get_input_count
get_input_name                            :: godot.animation_node_get_input_name
get_parameter                             :: godot.animation_node_get_parameter
get_processing_animation_tree_instance_id :: godot.animation_node_get_processing_animation_tree_instance_id
is_filter_enabled                         :: godot.animation_node_is_filter_enabled
is_path_filtered                          :: godot.animation_node_is_path_filtered
is_process_testing                        :: godot.animation_node_is_process_testing
remove_input                              :: godot.animation_node_remove_input
set_filter_enabled                        :: godot.animation_node_set_filter_enabled
set_filter_path                           :: godot.animation_node_set_filter_path
set_input_name                            :: godot.animation_node_set_input_name
set_parameter                             :: godot.animation_node_set_parameter
signal_animation_node_removed             :: godot.animation_node_signal_animation_node_removed
signal_animation_node_renamed             :: godot.animation_node_signal_animation_node_renamed
signal_node_updated                       :: godot.animation_node_signal_node_updated
signal_tree_changed                       :: godot.animation_node_signal_tree_changed
