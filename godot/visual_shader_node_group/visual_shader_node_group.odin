// Short names for the VisualShaderNodeGroup procs of package godot: `visual_shader_node_group.get_group(...)` is
// `godot.visual_shader_node_group_get_group(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package visual_shader_node_group

import "../../godot"

VisualShaderNodeGroup :: godot.VisualShaderNodeGroup

get_group :: godot.visual_shader_node_group_get_group
set_group :: godot.visual_shader_node_group_set_group
