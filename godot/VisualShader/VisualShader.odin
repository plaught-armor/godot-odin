// Short names for the VisualShader procs of package godot: `VisualShader.add_node(...)` is
// `godot.visual_shader_add_node(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package VisualShader

import "../../godot"

VisualShader :: godot.VisualShader

NODE_ID_INVALID :: godot.VisualShader_NODE_ID_INVALID
NODE_ID_OUTPUT  :: godot.VisualShader_NODE_ID_OUTPUT

add_node               :: godot.visual_shader_add_node
add_varying            :: godot.visual_shader_add_varying
attach_node_to_frame   :: godot.visual_shader_attach_node_to_frame
can_connect_nodes      :: godot.visual_shader_can_connect_nodes
connect_nodes          :: godot.visual_shader_connect_nodes
connect_nodes_forced   :: godot.visual_shader_connect_nodes_forced
detach_node_from_frame :: godot.visual_shader_detach_node_from_frame
disconnect_nodes       :: godot.visual_shader_disconnect_nodes
get_graph_offset       :: godot.visual_shader_get_graph_offset
get_node               :: godot.visual_shader_get_node
get_node_connections   :: godot.visual_shader_get_node_connections
get_node_list          :: godot.visual_shader_get_node_list
get_node_position      :: godot.visual_shader_get_node_position
get_valid_node_id      :: godot.visual_shader_get_valid_node_id
has_varying            :: godot.visual_shader_has_varying
is_node_connection     :: godot.visual_shader_is_node_connection
remove_node            :: godot.visual_shader_remove_node
remove_varying         :: godot.visual_shader_remove_varying
replace_node           :: godot.visual_shader_replace_node
set_graph_offset       :: godot.visual_shader_set_graph_offset
set_mode               :: godot.visual_shader_set_mode
set_node_position      :: godot.visual_shader_set_node_position
