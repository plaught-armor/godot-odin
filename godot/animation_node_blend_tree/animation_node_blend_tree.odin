// Short names for the AnimationNodeBlendTree procs of package godot: `animation_node_blend_tree.add_node(...)` is
// `godot.animation_node_blend_tree_add_node(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package animation_node_blend_tree

import "../../godot"

AnimationNodeBlendTree :: godot.AnimationNodeBlendTree

add_node            :: godot.animation_node_blend_tree_add_node
connect_node        :: godot.animation_node_blend_tree_connect_node
disconnect_node     :: godot.animation_node_blend_tree_disconnect_node
get_graph_offset    :: godot.animation_node_blend_tree_get_graph_offset
get_node            :: godot.animation_node_blend_tree_get_node
get_node_list       :: godot.animation_node_blend_tree_get_node_list
get_node_position   :: godot.animation_node_blend_tree_get_node_position
has_node            :: godot.animation_node_blend_tree_has_node
remove_node         :: godot.animation_node_blend_tree_remove_node
rename_node         :: godot.animation_node_blend_tree_rename_node
set_graph_offset    :: godot.animation_node_blend_tree_set_graph_offset
set_node_position   :: godot.animation_node_blend_tree_set_node_position
signal_node_changed :: godot.animation_node_blend_tree_signal_node_changed
