// Short names for the TileMapLayer procs of package godot: `tile_map_layer.clear(...)` is
// `godot.tile_map_layer_clear(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package tile_map_layer

import "../../godot"

TileMapLayer :: godot.TileMapLayer

clear                           :: godot.tile_map_layer_clear
erase_cell                      :: godot.tile_map_layer_erase_cell
fix_invalid_tiles               :: godot.tile_map_layer_fix_invalid_tiles
get_cell_alternative_tile       :: godot.tile_map_layer_get_cell_alternative_tile
get_cell_atlas_coords           :: godot.tile_map_layer_get_cell_atlas_coords
get_cell_source_id              :: godot.tile_map_layer_get_cell_source_id
get_cell_tile_data              :: godot.tile_map_layer_get_cell_tile_data
get_collision_visibility_mode   :: godot.tile_map_layer_get_collision_visibility_mode
get_coords_for_body_rid         :: godot.tile_map_layer_get_coords_for_body_rid
get_navigation_map              :: godot.tile_map_layer_get_navigation_map
get_navigation_visibility_mode  :: godot.tile_map_layer_get_navigation_visibility_mode
get_neighbor_cell               :: godot.tile_map_layer_get_neighbor_cell
get_pattern                     :: godot.tile_map_layer_get_pattern
get_physics_quadrant_size       :: godot.tile_map_layer_get_physics_quadrant_size
get_rendering_quadrant_size     :: godot.tile_map_layer_get_rendering_quadrant_size
get_surrounding_cells           :: godot.tile_map_layer_get_surrounding_cells
get_tile_map_data_as_array      :: godot.tile_map_layer_get_tile_map_data_as_array
get_tile_set                    :: godot.tile_map_layer_get_tile_set
get_used_cells                  :: godot.tile_map_layer_get_used_cells
get_used_cells_by_id            :: godot.tile_map_layer_get_used_cells_by_id
get_used_rect                   :: godot.tile_map_layer_get_used_rect
get_y_sort_origin               :: godot.tile_map_layer_get_y_sort_origin
has_body_rid                    :: godot.tile_map_layer_has_body_rid
is_cell_flipped_h               :: godot.tile_map_layer_is_cell_flipped_h
is_cell_flipped_v               :: godot.tile_map_layer_is_cell_flipped_v
is_cell_transposed              :: godot.tile_map_layer_is_cell_transposed
is_collision_enabled            :: godot.tile_map_layer_is_collision_enabled
is_enabled                      :: godot.tile_map_layer_is_enabled
is_navigation_enabled           :: godot.tile_map_layer_is_navigation_enabled
is_occlusion_enabled            :: godot.tile_map_layer_is_occlusion_enabled
is_using_kinematic_bodies       :: godot.tile_map_layer_is_using_kinematic_bodies
is_x_draw_order_reversed        :: godot.tile_map_layer_is_x_draw_order_reversed
local_to_map                    :: godot.tile_map_layer_local_to_map
map_pattern                     :: godot.tile_map_layer_map_pattern
map_to_local                    :: godot.tile_map_layer_map_to_local
notify_runtime_tile_data_update :: godot.tile_map_layer_notify_runtime_tile_data_update
set_cell                        :: godot.tile_map_layer_set_cell
set_cells_terrain_connect       :: godot.tile_map_layer_set_cells_terrain_connect
set_cells_terrain_path          :: godot.tile_map_layer_set_cells_terrain_path
set_collision_enabled           :: godot.tile_map_layer_set_collision_enabled
set_collision_visibility_mode   :: godot.tile_map_layer_set_collision_visibility_mode
set_enabled                     :: godot.tile_map_layer_set_enabled
set_navigation_enabled          :: godot.tile_map_layer_set_navigation_enabled
set_navigation_map              :: godot.tile_map_layer_set_navigation_map
set_navigation_visibility_mode  :: godot.tile_map_layer_set_navigation_visibility_mode
set_occlusion_enabled           :: godot.tile_map_layer_set_occlusion_enabled
set_pattern                     :: godot.tile_map_layer_set_pattern
set_physics_quadrant_size       :: godot.tile_map_layer_set_physics_quadrant_size
set_rendering_quadrant_size     :: godot.tile_map_layer_set_rendering_quadrant_size
set_tile_map_data_from_array    :: godot.tile_map_layer_set_tile_map_data_from_array
set_tile_set                    :: godot.tile_map_layer_set_tile_set
set_use_kinematic_bodies        :: godot.tile_map_layer_set_use_kinematic_bodies
set_x_draw_order_reversed       :: godot.tile_map_layer_set_x_draw_order_reversed
set_y_sort_origin               :: godot.tile_map_layer_set_y_sort_origin
signal_changed                  :: godot.tile_map_layer_signal_changed
update_internals                :: godot.tile_map_layer_update_internals
