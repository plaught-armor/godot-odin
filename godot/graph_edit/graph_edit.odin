// Short names for the GraphEdit procs of package godot: `graph_edit.add_valid_connection_type(...)` is
// `godot.graph_edit_add_valid_connection_type(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package graph_edit

import "../../godot"

GraphEdit :: godot.GraphEdit

add_valid_connection_type              :: godot.graph_edit_add_valid_connection_type
add_valid_left_disconnect_type         :: godot.graph_edit_add_valid_left_disconnect_type
add_valid_right_disconnect_type        :: godot.graph_edit_add_valid_right_disconnect_type
arrange_nodes                          :: godot.graph_edit_arrange_nodes
attach_graph_element_to_frame          :: godot.graph_edit_attach_graph_element_to_frame
clear_connections                      :: godot.graph_edit_clear_connections
connect_node                           :: godot.graph_edit_connect_node
detach_graph_element_from_frame        :: godot.graph_edit_detach_graph_element_from_frame
disconnect_node                        :: godot.graph_edit_disconnect_node
force_connection_drag_end              :: godot.graph_edit_force_connection_drag_end
get_attached_nodes_of_frame            :: godot.graph_edit_get_attached_nodes_of_frame
get_closest_connection_at_point        :: godot.graph_edit_get_closest_connection_at_point
get_connection_count                   :: godot.graph_edit_get_connection_count
get_connection_line                    :: godot.graph_edit_get_connection_line
get_connection_lines_curvature         :: godot.graph_edit_get_connection_lines_curvature
get_connection_lines_thickness         :: godot.graph_edit_get_connection_lines_thickness
get_connection_list                    :: godot.graph_edit_get_connection_list
get_connection_list_from_node          :: godot.graph_edit_get_connection_list_from_node
get_connections_intersecting_with_rect :: godot.graph_edit_get_connections_intersecting_with_rect
get_element_frame                      :: godot.graph_edit_get_element_frame
get_grid_pattern                       :: godot.graph_edit_get_grid_pattern
get_menu_hbox                          :: godot.graph_edit_get_menu_hbox
get_minimap_opacity                    :: godot.graph_edit_get_minimap_opacity
get_minimap_size                       :: godot.graph_edit_get_minimap_size
get_panning_scheme                     :: godot.graph_edit_get_panning_scheme
get_scroll_offset                      :: godot.graph_edit_get_scroll_offset
get_snapping_distance                  :: godot.graph_edit_get_snapping_distance
get_type_names                         :: godot.graph_edit_get_type_names
get_zoom                               :: godot.graph_edit_get_zoom
get_zoom_max                           :: godot.graph_edit_get_zoom_max
get_zoom_min                           :: godot.graph_edit_get_zoom_min
get_zoom_step                          :: godot.graph_edit_get_zoom_step
is_connection_lines_antialiased        :: godot.graph_edit_is_connection_lines_antialiased
is_minimap_enabled                     :: godot.graph_edit_is_minimap_enabled
is_node_connected                      :: godot.graph_edit_is_node_connected
is_right_disconnects_enabled           :: godot.graph_edit_is_right_disconnects_enabled
is_showing_arrange_button              :: godot.graph_edit_is_showing_arrange_button
is_showing_grid                        :: godot.graph_edit_is_showing_grid
is_showing_grid_buttons                :: godot.graph_edit_is_showing_grid_buttons
is_showing_menu                        :: godot.graph_edit_is_showing_menu
is_showing_minimap_button              :: godot.graph_edit_is_showing_minimap_button
is_showing_zoom_buttons                :: godot.graph_edit_is_showing_zoom_buttons
is_showing_zoom_label                  :: godot.graph_edit_is_showing_zoom_label
is_snapping_enabled                    :: godot.graph_edit_is_snapping_enabled
is_valid_connection_type               :: godot.graph_edit_is_valid_connection_type
remove_valid_connection_type           :: godot.graph_edit_remove_valid_connection_type
remove_valid_left_disconnect_type      :: godot.graph_edit_remove_valid_left_disconnect_type
remove_valid_right_disconnect_type     :: godot.graph_edit_remove_valid_right_disconnect_type
set_connection_activity                :: godot.graph_edit_set_connection_activity
set_connection_lines_antialiased       :: godot.graph_edit_set_connection_lines_antialiased
set_connection_lines_curvature         :: godot.graph_edit_set_connection_lines_curvature
set_connection_lines_thickness         :: godot.graph_edit_set_connection_lines_thickness
set_connections                        :: godot.graph_edit_set_connections
set_grid_pattern                       :: godot.graph_edit_set_grid_pattern
set_minimap_enabled                    :: godot.graph_edit_set_minimap_enabled
set_minimap_opacity                    :: godot.graph_edit_set_minimap_opacity
set_minimap_size                       :: godot.graph_edit_set_minimap_size
set_panning_scheme                     :: godot.graph_edit_set_panning_scheme
set_right_disconnects                  :: godot.graph_edit_set_right_disconnects
set_scroll_offset                      :: godot.graph_edit_set_scroll_offset
set_selected                           :: godot.graph_edit_set_selected
set_show_arrange_button                :: godot.graph_edit_set_show_arrange_button
set_show_grid                          :: godot.graph_edit_set_show_grid
set_show_grid_buttons                  :: godot.graph_edit_set_show_grid_buttons
set_show_menu                          :: godot.graph_edit_set_show_menu
set_show_minimap_button                :: godot.graph_edit_set_show_minimap_button
set_show_zoom_buttons                  :: godot.graph_edit_set_show_zoom_buttons
set_show_zoom_label                    :: godot.graph_edit_set_show_zoom_label
set_snapping_distance                  :: godot.graph_edit_set_snapping_distance
set_snapping_enabled                   :: godot.graph_edit_set_snapping_enabled
set_type_names                         :: godot.graph_edit_set_type_names
set_zoom                               :: godot.graph_edit_set_zoom
set_zoom_max                           :: godot.graph_edit_set_zoom_max
set_zoom_min                           :: godot.graph_edit_set_zoom_min
set_zoom_step                          :: godot.graph_edit_set_zoom_step
