// Short names for the AnimationNodeStateMachine procs of package godot: `animation_node_state_machine.add_node(...)` is
// `godot.animation_node_state_machine_add_node(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package animation_node_state_machine

import "../../godot"

AnimationNodeStateMachine :: godot.AnimationNodeStateMachine

add_node                     :: godot.animation_node_state_machine_add_node
add_transition               :: godot.animation_node_state_machine_add_transition
are_ends_reset               :: godot.animation_node_state_machine_are_ends_reset
get_graph_offset             :: godot.animation_node_state_machine_get_graph_offset
get_node                     :: godot.animation_node_state_machine_get_node
get_node_list                :: godot.animation_node_state_machine_get_node_list
get_node_name                :: godot.animation_node_state_machine_get_node_name
get_node_position            :: godot.animation_node_state_machine_get_node_position
get_state_machine_type       :: godot.animation_node_state_machine_get_state_machine_type
get_transition               :: godot.animation_node_state_machine_get_transition
get_transition_count         :: godot.animation_node_state_machine_get_transition_count
get_transition_from          :: godot.animation_node_state_machine_get_transition_from
get_transition_to            :: godot.animation_node_state_machine_get_transition_to
has_node                     :: godot.animation_node_state_machine_has_node
has_transition               :: godot.animation_node_state_machine_has_transition
is_allow_transition_to_self  :: godot.animation_node_state_machine_is_allow_transition_to_self
remove_node                  :: godot.animation_node_state_machine_remove_node
remove_transition            :: godot.animation_node_state_machine_remove_transition
remove_transition_by_index   :: godot.animation_node_state_machine_remove_transition_by_index
rename_node                  :: godot.animation_node_state_machine_rename_node
replace_node                 :: godot.animation_node_state_machine_replace_node
set_allow_transition_to_self :: godot.animation_node_state_machine_set_allow_transition_to_self
set_graph_offset             :: godot.animation_node_state_machine_set_graph_offset
set_node_position            :: godot.animation_node_state_machine_set_node_position
set_reset_ends               :: godot.animation_node_state_machine_set_reset_ends
set_state_machine_type       :: godot.animation_node_state_machine_set_state_machine_type
