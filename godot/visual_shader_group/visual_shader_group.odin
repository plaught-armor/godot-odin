// Short names for the VisualShaderGroup procs of package godot: `visual_shader_group.add_node(...)` is
// `godot.visual_shader_group_add_node(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package visual_shader_group

import "../../godot"

VisualShaderGroup :: godot.VisualShaderGroup

add_node               :: godot.visual_shader_group_add_node
attach_node_to_frame   :: godot.visual_shader_group_attach_node_to_frame
can_connect_nodes      :: godot.visual_shader_group_can_connect_nodes
connect_nodes          :: godot.visual_shader_group_connect_nodes
connect_nodes_forced   :: godot.visual_shader_group_connect_nodes_forced
detach_node_from_frame :: godot.visual_shader_group_detach_node_from_frame
disconnect_nodes       :: godot.visual_shader_group_disconnect_nodes
get_group_name         :: godot.visual_shader_group_get_group_name
get_input_port_count   :: godot.visual_shader_group_get_input_port_count
get_input_port_name    :: godot.visual_shader_group_get_input_port_name
get_input_port_type    :: godot.visual_shader_group_get_input_port_type
get_node               :: godot.visual_shader_group_get_node
get_node_connections   :: godot.visual_shader_group_get_node_connections
get_node_list          :: godot.visual_shader_group_get_node_list
get_node_position      :: godot.visual_shader_group_get_node_position
get_output_port_count  :: godot.visual_shader_group_get_output_port_count
get_output_port_name   :: godot.visual_shader_group_get_output_port_name
get_output_port_type   :: godot.visual_shader_group_get_output_port_type
get_valid_node_id      :: godot.visual_shader_group_get_valid_node_id
insert_input_port      :: godot.visual_shader_group_insert_input_port
insert_output_port     :: godot.visual_shader_group_insert_output_port
is_node_connection     :: godot.visual_shader_group_is_node_connection
move_input_port        :: godot.visual_shader_group_move_input_port
move_output_port       :: godot.visual_shader_group_move_output_port
remove_input_port      :: godot.visual_shader_group_remove_input_port
remove_node            :: godot.visual_shader_group_remove_node
remove_output_port     :: godot.visual_shader_group_remove_output_port
replace_node           :: godot.visual_shader_group_replace_node
set_group_name         :: godot.visual_shader_group_set_group_name
set_input_port_count   :: godot.visual_shader_group_set_input_port_count
set_input_port_name    :: godot.visual_shader_group_set_input_port_name
set_input_port_type    :: godot.visual_shader_group_set_input_port_type
set_node_position      :: godot.visual_shader_group_set_node_position
set_output_port_count  :: godot.visual_shader_group_set_output_port_count
set_output_port_name   :: godot.visual_shader_group_set_output_port_name
set_output_port_type   :: godot.visual_shader_group_set_output_port_type
