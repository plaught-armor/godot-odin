// Short names for the AnimationNodeTransition procs of package godot: `animation_node_transition.get_xfade_curve(...)` is
// `godot.animation_node_transition_get_xfade_curve(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package animation_node_transition

import "../../godot"

AnimationNodeTransition :: godot.AnimationNodeTransition

get_xfade_curve              :: godot.animation_node_transition_get_xfade_curve
get_xfade_time               :: godot.animation_node_transition_get_xfade_time
is_allow_transition_to_self  :: godot.animation_node_transition_is_allow_transition_to_self
is_input_loop_broken_at_end  :: godot.animation_node_transition_is_input_loop_broken_at_end
is_input_reset               :: godot.animation_node_transition_is_input_reset
is_input_set_as_auto_advance :: godot.animation_node_transition_is_input_set_as_auto_advance
set_allow_transition_to_self :: godot.animation_node_transition_set_allow_transition_to_self
set_input_as_auto_advance    :: godot.animation_node_transition_set_input_as_auto_advance
set_input_break_loop_at_end  :: godot.animation_node_transition_set_input_break_loop_at_end
set_input_count              :: godot.animation_node_transition_set_input_count
set_input_reset              :: godot.animation_node_transition_set_input_reset
set_xfade_curve              :: godot.animation_node_transition_set_xfade_curve
set_xfade_time               :: godot.animation_node_transition_set_xfade_time
