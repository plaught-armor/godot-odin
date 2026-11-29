// Short names for the NavigationPolygon procs of package godot: `navigation_polygon.get_vertices(...)` is
// `godot.navigation_polygon_get_vertices(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package navigation_polygon

import "../../godot"

NavigationPolygon :: godot.NavigationPolygon

add_outline                     :: godot.navigation_polygon_add_outline
add_outline_at_index            :: godot.navigation_polygon_add_outline_at_index
add_polygon                     :: godot.navigation_polygon_add_polygon
clear                           :: godot.navigation_polygon_clear
clear_outlines                  :: godot.navigation_polygon_clear_outlines
clear_polygons                  :: godot.navigation_polygon_clear_polygons
get_agent_radius                :: godot.navigation_polygon_get_agent_radius
get_baking_rect                 :: godot.navigation_polygon_get_baking_rect
get_baking_rect_offset          :: godot.navigation_polygon_get_baking_rect_offset
get_border_size                 :: godot.navigation_polygon_get_border_size
get_cell_size                   :: godot.navigation_polygon_get_cell_size
get_navigation_mesh             :: godot.navigation_polygon_get_navigation_mesh
get_outline                     :: godot.navigation_polygon_get_outline
get_outline_count               :: godot.navigation_polygon_get_outline_count
get_parsed_collision_mask       :: godot.navigation_polygon_get_parsed_collision_mask
get_parsed_collision_mask_value :: godot.navigation_polygon_get_parsed_collision_mask_value
get_parsed_geometry_type        :: godot.navigation_polygon_get_parsed_geometry_type
get_polygon                     :: godot.navigation_polygon_get_polygon
get_polygon_count               :: godot.navigation_polygon_get_polygon_count
get_sample_partition_type       :: godot.navigation_polygon_get_sample_partition_type
get_source_geometry_group_name  :: godot.navigation_polygon_get_source_geometry_group_name
get_source_geometry_mode        :: godot.navigation_polygon_get_source_geometry_mode
get_vertices                    :: godot.navigation_polygon_get_vertices
make_polygons_from_outlines     :: godot.navigation_polygon_make_polygons_from_outlines
remove_outline                  :: godot.navigation_polygon_remove_outline
set_agent_radius                :: godot.navigation_polygon_set_agent_radius
set_baking_rect                 :: godot.navigation_polygon_set_baking_rect
set_baking_rect_offset          :: godot.navigation_polygon_set_baking_rect_offset
set_border_size                 :: godot.navigation_polygon_set_border_size
set_cell_size                   :: godot.navigation_polygon_set_cell_size
set_outline                     :: godot.navigation_polygon_set_outline
set_parsed_collision_mask       :: godot.navigation_polygon_set_parsed_collision_mask
set_parsed_collision_mask_value :: godot.navigation_polygon_set_parsed_collision_mask_value
set_parsed_geometry_type        :: godot.navigation_polygon_set_parsed_geometry_type
set_sample_partition_type       :: godot.navigation_polygon_set_sample_partition_type
set_source_geometry_group_name  :: godot.navigation_polygon_set_source_geometry_group_name
set_source_geometry_mode        :: godot.navigation_polygon_set_source_geometry_mode
set_vertices                    :: godot.navigation_polygon_set_vertices
