// Short names for the VisualShaderNodeInput procs of package godot: `visual_shader_node_input.get_input_name(...)` is
// `godot.visual_shader_node_input_get_input_name(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package visual_shader_node_input

import "../../godot"

VisualShaderNodeInput :: godot.VisualShaderNodeInput

get_input_name            :: godot.visual_shader_node_input_get_input_name
get_input_real_name       :: godot.visual_shader_node_input_get_input_real_name
set_input_name            :: godot.visual_shader_node_input_set_input_name
signal_input_type_changed :: godot.visual_shader_node_input_signal_input_type_changed
