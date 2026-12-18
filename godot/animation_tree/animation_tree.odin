// Short names for the AnimationTree procs of package godot: `animation_tree.get_advance_expression_base_node(...)` is
// `godot.animation_tree_get_advance_expression_base_node(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package animation_tree

import "../../godot"

AnimationTree :: godot.AnimationTree

get_advance_expression_base_node :: godot.animation_tree_get_advance_expression_base_node
get_animation_player             :: godot.animation_tree_get_animation_player
get_process_callback             :: godot.animation_tree_get_process_callback
get_tree_root                    :: godot.animation_tree_get_tree_root
set_advance_expression_base_node :: godot.animation_tree_set_advance_expression_base_node
set_animation_player             :: godot.animation_tree_set_animation_player
set_process_callback             :: godot.animation_tree_set_process_callback
set_tree_root                    :: godot.animation_tree_set_tree_root
signal_animation_player_changed  :: godot.animation_tree_signal_animation_player_changed
