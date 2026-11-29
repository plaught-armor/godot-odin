// Short names for the NavigationMesh procs of package godot: `navigation_mesh.get_vertices(...)` is
// `godot.navigation_mesh_get_vertices(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package navigation_mesh

import "../../godot"

NavigationMesh :: godot.NavigationMesh

add_polygon                          :: godot.navigation_mesh_add_polygon
clear                                :: godot.navigation_mesh_clear
clear_polygons                       :: godot.navigation_mesh_clear_polygons
create_from_mesh                     :: godot.navigation_mesh_create_from_mesh
get_agent_height                     :: godot.navigation_mesh_get_agent_height
get_agent_max_climb                  :: godot.navigation_mesh_get_agent_max_climb
get_agent_max_slope                  :: godot.navigation_mesh_get_agent_max_slope
get_agent_radius                     :: godot.navigation_mesh_get_agent_radius
get_border_size                      :: godot.navigation_mesh_get_border_size
get_cell_height                      :: godot.navigation_mesh_get_cell_height
get_cell_size                        :: godot.navigation_mesh_get_cell_size
get_collision_mask                   :: godot.navigation_mesh_get_collision_mask
get_collision_mask_value             :: godot.navigation_mesh_get_collision_mask_value
get_detail_sample_distance           :: godot.navigation_mesh_get_detail_sample_distance
get_detail_sample_max_error          :: godot.navigation_mesh_get_detail_sample_max_error
get_edge_max_error                   :: godot.navigation_mesh_get_edge_max_error
get_edge_max_length                  :: godot.navigation_mesh_get_edge_max_length
get_filter_baking_aabb               :: godot.navigation_mesh_get_filter_baking_aabb
get_filter_baking_aabb_offset        :: godot.navigation_mesh_get_filter_baking_aabb_offset
get_filter_ledge_spans               :: godot.navigation_mesh_get_filter_ledge_spans
get_filter_low_hanging_obstacles     :: godot.navigation_mesh_get_filter_low_hanging_obstacles
get_filter_walkable_low_height_spans :: godot.navigation_mesh_get_filter_walkable_low_height_spans
get_parsed_geometry_type             :: godot.navigation_mesh_get_parsed_geometry_type
get_polygon                          :: godot.navigation_mesh_get_polygon
get_polygon_count                    :: godot.navigation_mesh_get_polygon_count
get_region_merge_size                :: godot.navigation_mesh_get_region_merge_size
get_region_min_size                  :: godot.navigation_mesh_get_region_min_size
get_sample_partition_type            :: godot.navigation_mesh_get_sample_partition_type
get_source_geometry_mode             :: godot.navigation_mesh_get_source_geometry_mode
get_source_group_name                :: godot.navigation_mesh_get_source_group_name
get_vertices                         :: godot.navigation_mesh_get_vertices
get_vertices_per_polygon             :: godot.navigation_mesh_get_vertices_per_polygon
set_agent_height                     :: godot.navigation_mesh_set_agent_height
set_agent_max_climb                  :: godot.navigation_mesh_set_agent_max_climb
set_agent_max_slope                  :: godot.navigation_mesh_set_agent_max_slope
set_agent_radius                     :: godot.navigation_mesh_set_agent_radius
set_border_size                      :: godot.navigation_mesh_set_border_size
set_cell_height                      :: godot.navigation_mesh_set_cell_height
set_cell_size                        :: godot.navigation_mesh_set_cell_size
set_collision_mask                   :: godot.navigation_mesh_set_collision_mask
set_collision_mask_value             :: godot.navigation_mesh_set_collision_mask_value
set_detail_sample_distance           :: godot.navigation_mesh_set_detail_sample_distance
set_detail_sample_max_error          :: godot.navigation_mesh_set_detail_sample_max_error
set_edge_max_error                   :: godot.navigation_mesh_set_edge_max_error
set_edge_max_length                  :: godot.navigation_mesh_set_edge_max_length
set_filter_baking_aabb               :: godot.navigation_mesh_set_filter_baking_aabb
set_filter_baking_aabb_offset        :: godot.navigation_mesh_set_filter_baking_aabb_offset
set_filter_ledge_spans               :: godot.navigation_mesh_set_filter_ledge_spans
set_filter_low_hanging_obstacles     :: godot.navigation_mesh_set_filter_low_hanging_obstacles
set_filter_walkable_low_height_spans :: godot.navigation_mesh_set_filter_walkable_low_height_spans
set_parsed_geometry_type             :: godot.navigation_mesh_set_parsed_geometry_type
set_region_merge_size                :: godot.navigation_mesh_set_region_merge_size
set_region_min_size                  :: godot.navigation_mesh_set_region_min_size
set_sample_partition_type            :: godot.navigation_mesh_set_sample_partition_type
set_source_geometry_mode             :: godot.navigation_mesh_set_source_geometry_mode
set_source_group_name                :: godot.navigation_mesh_set_source_group_name
set_vertices                         :: godot.navigation_mesh_set_vertices
set_vertices_per_polygon             :: godot.navigation_mesh_set_vertices_per_polygon
