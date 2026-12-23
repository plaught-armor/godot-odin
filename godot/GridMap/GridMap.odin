// Short names for the GridMap procs of package godot: `GridMap.clear(...)` is
// `godot.grid_map_clear(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package GridMap

import "../../godot"

GridMap :: godot.GridMap

INVALID_CELL_ITEM :: godot.GridMap_INVALID_CELL_ITEM

clear                              :: godot.grid_map_clear
clear_baked_meshes                 :: godot.grid_map_clear_baked_meshes
get_bake_mesh_instance             :: godot.grid_map_get_bake_mesh_instance
get_bake_meshes                    :: godot.grid_map_get_bake_meshes
get_basis_with_orthogonal_index    :: godot.grid_map_get_basis_with_orthogonal_index
get_cell_item                      :: godot.grid_map_get_cell_item
get_cell_item_basis                :: godot.grid_map_get_cell_item_basis
get_cell_item_orientation          :: godot.grid_map_get_cell_item_orientation
get_cell_scale                     :: godot.grid_map_get_cell_scale
get_cell_size                      :: godot.grid_map_get_cell_size
get_center_x                       :: godot.grid_map_get_center_x
get_center_y                       :: godot.grid_map_get_center_y
get_center_z                       :: godot.grid_map_get_center_z
get_collision_layer                :: godot.grid_map_get_collision_layer
get_collision_layer_value          :: godot.grid_map_get_collision_layer_value
get_collision_mask                 :: godot.grid_map_get_collision_mask
get_collision_mask_value           :: godot.grid_map_get_collision_mask_value
get_collision_priority             :: godot.grid_map_get_collision_priority
get_collision_visibility_mode      :: godot.grid_map_get_collision_visibility_mode
get_debug_octant_color             :: godot.grid_map_get_debug_octant_color
get_debug_show_octants             :: godot.grid_map_get_debug_show_octants
get_mesh_library                   :: godot.grid_map_get_mesh_library
get_meshes                         :: godot.grid_map_get_meshes
get_navigation_map                 :: godot.grid_map_get_navigation_map
get_octant_coords_from_cell_coords :: godot.grid_map_get_octant_coords_from_cell_coords
get_octant_size                    :: godot.grid_map_get_octant_size
get_octants_in_bounds              :: godot.grid_map_get_octants_in_bounds
get_orthogonal_index_from_basis    :: godot.grid_map_get_orthogonal_index_from_basis
get_physics_material               :: godot.grid_map_get_physics_material
get_used_cells                     :: godot.grid_map_get_used_cells
get_used_cells_by_item             :: godot.grid_map_get_used_cells_by_item
get_used_cells_in_octant           :: godot.grid_map_get_used_cells_in_octant
get_used_cells_in_octant_by_item   :: godot.grid_map_get_used_cells_in_octant_by_item
get_used_octants                   :: godot.grid_map_get_used_octants
get_used_octants_by_item           :: godot.grid_map_get_used_octants_by_item
get_used_octants_in_bounds         :: godot.grid_map_get_used_octants_in_bounds
is_baking_navigation               :: godot.grid_map_is_baking_navigation
local_to_map                       :: godot.grid_map_local_to_map
make_baked_meshes                  :: godot.grid_map_make_baked_meshes
map_to_local                       :: godot.grid_map_map_to_local
resource_changed                   :: godot.grid_map_resource_changed
set_bake_navigation                :: godot.grid_map_set_bake_navigation
set_cell_item                      :: godot.grid_map_set_cell_item
set_cell_scale                     :: godot.grid_map_set_cell_scale
set_cell_size                      :: godot.grid_map_set_cell_size
set_center_x                       :: godot.grid_map_set_center_x
set_center_y                       :: godot.grid_map_set_center_y
set_center_z                       :: godot.grid_map_set_center_z
set_collision_layer                :: godot.grid_map_set_collision_layer
set_collision_layer_value          :: godot.grid_map_set_collision_layer_value
set_collision_mask                 :: godot.grid_map_set_collision_mask
set_collision_mask_value           :: godot.grid_map_set_collision_mask_value
set_collision_priority             :: godot.grid_map_set_collision_priority
set_collision_visibility_mode      :: godot.grid_map_set_collision_visibility_mode
set_debug_octant_color             :: godot.grid_map_set_debug_octant_color
set_debug_show_octants             :: godot.grid_map_set_debug_show_octants
set_mesh_library                   :: godot.grid_map_set_mesh_library
set_navigation_map                 :: godot.grid_map_set_navigation_map
set_octant_size                    :: godot.grid_map_set_octant_size
set_physics_material               :: godot.grid_map_set_physics_material
signal_cell_size_changed           :: godot.grid_map_signal_cell_size_changed
signal_changed                     :: godot.grid_map_signal_changed
