// Short names for the VoxelGIData procs of package godot: `voxel_gi_data.allocate(...)` is
// `godot.voxel_gi_data_allocate(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package voxel_gi_data

import "../../godot"

VoxelGIData :: godot.VoxelGIData

allocate             :: godot.voxel_gi_data_allocate
get_bias             :: godot.voxel_gi_data_get_bias
get_bounds           :: godot.voxel_gi_data_get_bounds
get_data_cells       :: godot.voxel_gi_data_get_data_cells
get_dynamic_range    :: godot.voxel_gi_data_get_dynamic_range
get_energy           :: godot.voxel_gi_data_get_energy
get_level_counts     :: godot.voxel_gi_data_get_level_counts
get_normal_bias      :: godot.voxel_gi_data_get_normal_bias
get_octree_cells     :: godot.voxel_gi_data_get_octree_cells
get_octree_size      :: godot.voxel_gi_data_get_octree_size
get_propagation      :: godot.voxel_gi_data_get_propagation
get_to_cell_xform    :: godot.voxel_gi_data_get_to_cell_xform
is_interior          :: godot.voxel_gi_data_is_interior
is_using_two_bounces :: godot.voxel_gi_data_is_using_two_bounces
set_bias             :: godot.voxel_gi_data_set_bias
set_dynamic_range    :: godot.voxel_gi_data_set_dynamic_range
set_energy           :: godot.voxel_gi_data_set_energy
set_interior         :: godot.voxel_gi_data_set_interior
set_normal_bias      :: godot.voxel_gi_data_set_normal_bias
set_propagation      :: godot.voxel_gi_data_set_propagation
set_use_two_bounces  :: godot.voxel_gi_data_set_use_two_bounces
