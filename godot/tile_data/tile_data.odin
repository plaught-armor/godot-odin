// Short names for the TileData procs of package godot: `tile_data.add_collision_polygon(...)` is
// `godot.tile_data_add_collision_polygon(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package tile_data

import "../../godot"

TileData :: godot.TileData

add_collision_polygon                :: godot.tile_data_add_collision_polygon
add_occluder_polygon                 :: godot.tile_data_add_occluder_polygon
get_collision_polygon_one_way_margin :: godot.tile_data_get_collision_polygon_one_way_margin
get_collision_polygon_points         :: godot.tile_data_get_collision_polygon_points
get_collision_polygons_count         :: godot.tile_data_get_collision_polygons_count
get_constant_angular_velocity        :: godot.tile_data_get_constant_angular_velocity
get_constant_linear_velocity         :: godot.tile_data_get_constant_linear_velocity
get_custom_data                      :: godot.tile_data_get_custom_data
get_custom_data_by_layer_id          :: godot.tile_data_get_custom_data_by_layer_id
get_flip_h                           :: godot.tile_data_get_flip_h
get_flip_v                           :: godot.tile_data_get_flip_v
get_material                         :: godot.tile_data_get_material
get_modulate                         :: godot.tile_data_get_modulate
get_navigation_polygon               :: godot.tile_data_get_navigation_polygon
get_occluder                         :: godot.tile_data_get_occluder
get_occluder_polygon                 :: godot.tile_data_get_occluder_polygon
get_occluder_polygons_count          :: godot.tile_data_get_occluder_polygons_count
get_probability                      :: godot.tile_data_get_probability
get_terrain                          :: godot.tile_data_get_terrain
get_terrain_peering_bit              :: godot.tile_data_get_terrain_peering_bit
get_terrain_set                      :: godot.tile_data_get_terrain_set
get_texture_origin                   :: godot.tile_data_get_texture_origin
get_transpose                        :: godot.tile_data_get_transpose
get_y_sort_origin                    :: godot.tile_data_get_y_sort_origin
get_z_index                          :: godot.tile_data_get_z_index
has_custom_data                      :: godot.tile_data_has_custom_data
is_collision_polygon_one_way         :: godot.tile_data_is_collision_polygon_one_way
is_valid_terrain_peering_bit         :: godot.tile_data_is_valid_terrain_peering_bit
remove_collision_polygon             :: godot.tile_data_remove_collision_polygon
remove_occluder_polygon              :: godot.tile_data_remove_occluder_polygon
set_collision_polygon_one_way        :: godot.tile_data_set_collision_polygon_one_way
set_collision_polygon_one_way_margin :: godot.tile_data_set_collision_polygon_one_way_margin
set_collision_polygon_points         :: godot.tile_data_set_collision_polygon_points
set_collision_polygons_count         :: godot.tile_data_set_collision_polygons_count
set_constant_angular_velocity        :: godot.tile_data_set_constant_angular_velocity
set_constant_linear_velocity         :: godot.tile_data_set_constant_linear_velocity
set_custom_data                      :: godot.tile_data_set_custom_data
set_custom_data_by_layer_id          :: godot.tile_data_set_custom_data_by_layer_id
set_flip_h                           :: godot.tile_data_set_flip_h
set_flip_v                           :: godot.tile_data_set_flip_v
set_material                         :: godot.tile_data_set_material
set_modulate                         :: godot.tile_data_set_modulate
set_navigation_polygon               :: godot.tile_data_set_navigation_polygon
set_occluder                         :: godot.tile_data_set_occluder
set_occluder_polygon                 :: godot.tile_data_set_occluder_polygon
set_occluder_polygons_count          :: godot.tile_data_set_occluder_polygons_count
set_probability                      :: godot.tile_data_set_probability
set_terrain                          :: godot.tile_data_set_terrain
set_terrain_peering_bit              :: godot.tile_data_set_terrain_peering_bit
set_terrain_set                      :: godot.tile_data_set_terrain_set
set_texture_origin                   :: godot.tile_data_set_texture_origin
set_transpose                        :: godot.tile_data_set_transpose
set_y_sort_origin                    :: godot.tile_data_set_y_sort_origin
set_z_index                          :: godot.tile_data_set_z_index
signal_changed                       :: godot.tile_data_signal_changed
