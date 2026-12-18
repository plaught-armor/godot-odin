// Short names for the GraphNode procs of package godot: `graph_node.clear_all_slots(...)` is
// `godot.graph_node_clear_all_slots(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package graph_node

import "../../godot"

GraphNode :: godot.GraphNode

clear_all_slots                    :: godot.graph_node_clear_all_slots
clear_slot                         :: godot.graph_node_clear_slot
get_input_port_color               :: godot.graph_node_get_input_port_color
get_input_port_count               :: godot.graph_node_get_input_port_count
get_input_port_position            :: godot.graph_node_get_input_port_position
get_input_port_slot                :: godot.graph_node_get_input_port_slot
get_input_port_type                :: godot.graph_node_get_input_port_type
get_output_port_color              :: godot.graph_node_get_output_port_color
get_output_port_count              :: godot.graph_node_get_output_port_count
get_output_port_position           :: godot.graph_node_get_output_port_position
get_output_port_slot               :: godot.graph_node_get_output_port_slot
get_output_port_type               :: godot.graph_node_get_output_port_type
get_slot_color_left                :: godot.graph_node_get_slot_color_left
get_slot_color_right               :: godot.graph_node_get_slot_color_right
get_slot_custom_icon_left          :: godot.graph_node_get_slot_custom_icon_left
get_slot_custom_icon_right         :: godot.graph_node_get_slot_custom_icon_right
get_slot_metadata_left             :: godot.graph_node_get_slot_metadata_left
get_slot_metadata_right            :: godot.graph_node_get_slot_metadata_right
get_slot_type_left                 :: godot.graph_node_get_slot_type_left
get_slot_type_right                :: godot.graph_node_get_slot_type_right
get_slots_focus_mode               :: godot.graph_node_get_slots_focus_mode
get_title                          :: godot.graph_node_get_title
get_titlebar_hbox                  :: godot.graph_node_get_titlebar_hbox
is_ignoring_valid_connection_type  :: godot.graph_node_is_ignoring_valid_connection_type
is_slot_draw_stylebox              :: godot.graph_node_is_slot_draw_stylebox
is_slot_enabled_left               :: godot.graph_node_is_slot_enabled_left
is_slot_enabled_right              :: godot.graph_node_is_slot_enabled_right
set_ignore_invalid_connection_type :: godot.graph_node_set_ignore_invalid_connection_type
set_slot                           :: godot.graph_node_set_slot
set_slot_color_left                :: godot.graph_node_set_slot_color_left
set_slot_color_right               :: godot.graph_node_set_slot_color_right
set_slot_custom_icon_left          :: godot.graph_node_set_slot_custom_icon_left
set_slot_custom_icon_right         :: godot.graph_node_set_slot_custom_icon_right
set_slot_draw_stylebox             :: godot.graph_node_set_slot_draw_stylebox
set_slot_enabled_left              :: godot.graph_node_set_slot_enabled_left
set_slot_enabled_right             :: godot.graph_node_set_slot_enabled_right
set_slot_metadata_left             :: godot.graph_node_set_slot_metadata_left
set_slot_metadata_right            :: godot.graph_node_set_slot_metadata_right
set_slot_type_left                 :: godot.graph_node_set_slot_type_left
set_slot_type_right                :: godot.graph_node_set_slot_type_right
set_slots_focus_mode               :: godot.graph_node_set_slots_focus_mode
set_title                          :: godot.graph_node_set_title
signal_slot_sizes_changed          :: godot.graph_node_signal_slot_sizes_changed
signal_slot_updated                :: godot.graph_node_signal_slot_updated
