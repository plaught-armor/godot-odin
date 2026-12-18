// Short names for the TileMap procs of package godot: `tile_map.add_layer(...)` is
// `godot.tile_map_add_layer(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package tile_map

import "../../godot"

TileMap :: godot.TileMap

add_layer                       :: godot.tile_map_add_layer
clear                           :: godot.tile_map_clear
clear_layer                     :: godot.tile_map_clear_layer
erase_cell                      :: godot.tile_map_erase_cell
fix_invalid_tiles               :: godot.tile_map_fix_invalid_tiles
force_update                    :: godot.tile_map_force_update
get_cell_alternative_tile       :: godot.tile_map_get_cell_alternative_tile
get_cell_atlas_coords           :: godot.tile_map_get_cell_atlas_coords
get_cell_source_id              :: godot.tile_map_get_cell_source_id
get_cell_tile_data              :: godot.tile_map_get_cell_tile_data
get_collision_visibility_mode   :: godot.tile_map_get_collision_visibility_mode
get_coords_for_body_rid         :: godot.tile_map_get_coords_for_body_rid
get_layer_for_body_rid          :: godot.tile_map_get_layer_for_body_rid
get_layer_modulate              :: godot.tile_map_get_layer_modulate
get_layer_name                  :: godot.tile_map_get_layer_name
get_layer_navigation_map        :: godot.tile_map_get_layer_navigation_map
get_layer_y_sort_origin         :: godot.tile_map_get_layer_y_sort_origin
get_layer_z_index               :: godot.tile_map_get_layer_z_index
get_layers_count                :: godot.tile_map_get_layers_count
get_navigation_map              :: godot.tile_map_get_navigation_map
get_navigation_visibility_mode  :: godot.tile_map_get_navigation_visibility_mode
get_neighbor_cell               :: godot.tile_map_get_neighbor_cell
get_pattern                     :: godot.tile_map_get_pattern
get_rendering_quadrant_size     :: godot.tile_map_get_rendering_quadrant_size
get_surrounding_cells           :: godot.tile_map_get_surrounding_cells
get_tileset                     :: godot.tile_map_get_tileset
get_used_cells                  :: godot.tile_map_get_used_cells
get_used_cells_by_id            :: godot.tile_map_get_used_cells_by_id
get_used_rect                   :: godot.tile_map_get_used_rect
is_cell_flipped_h               :: godot.tile_map_is_cell_flipped_h
is_cell_flipped_v               :: godot.tile_map_is_cell_flipped_v
is_cell_transposed              :: godot.tile_map_is_cell_transposed
is_collision_animatable         :: godot.tile_map_is_collision_animatable
is_layer_enabled                :: godot.tile_map_is_layer_enabled
is_layer_navigation_enabled     :: godot.tile_map_is_layer_navigation_enabled
is_layer_y_sort_enabled         :: godot.tile_map_is_layer_y_sort_enabled
local_to_map                    :: godot.tile_map_local_to_map
map_pattern                     :: godot.tile_map_map_pattern
map_to_local                    :: godot.tile_map_map_to_local
move_layer                      :: godot.tile_map_move_layer
notify_runtime_tile_data_update :: godot.tile_map_notify_runtime_tile_data_update
remove_layer                    :: godot.tile_map_remove_layer
set_cell                        :: godot.tile_map_set_cell
set_cells_terrain_connect       :: godot.tile_map_set_cells_terrain_connect
set_cells_terrain_path          :: godot.tile_map_set_cells_terrain_path
set_collision_animatable        :: godot.tile_map_set_collision_animatable
set_collision_visibility_mode   :: godot.tile_map_set_collision_visibility_mode
set_layer_enabled               :: godot.tile_map_set_layer_enabled
set_layer_modulate              :: godot.tile_map_set_layer_modulate
set_layer_name                  :: godot.tile_map_set_layer_name
set_layer_navigation_enabled    :: godot.tile_map_set_layer_navigation_enabled
set_layer_navigation_map        :: godot.tile_map_set_layer_navigation_map
set_layer_y_sort_enabled        :: godot.tile_map_set_layer_y_sort_enabled
set_layer_y_sort_origin         :: godot.tile_map_set_layer_y_sort_origin
set_layer_z_index               :: godot.tile_map_set_layer_z_index
set_navigation_map              :: godot.tile_map_set_navigation_map
set_navigation_visibility_mode  :: godot.tile_map_set_navigation_visibility_mode
set_pattern                     :: godot.tile_map_set_pattern
set_rendering_quadrant_size     :: godot.tile_map_set_rendering_quadrant_size
set_tileset                     :: godot.tile_map_set_tileset
signal_changed                  :: godot.tile_map_signal_changed
update_internals                :: godot.tile_map_update_internals
