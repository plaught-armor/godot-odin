// Short names for the VoxelGI procs of package godot: `VoxelGI.bake(...)` is
// `godot.voxel_gi_bake(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package VoxelGI

import "../../godot"

VoxelGI :: godot.VoxelGI

bake                  :: godot.voxel_gi_bake
debug_bake            :: godot.voxel_gi_debug_bake
get_camera_attributes :: godot.voxel_gi_get_camera_attributes
get_probe_data        :: godot.voxel_gi_get_probe_data
get_size              :: godot.voxel_gi_get_size
get_subdiv            :: godot.voxel_gi_get_subdiv
set_camera_attributes :: godot.voxel_gi_set_camera_attributes
set_probe_data        :: godot.voxel_gi_set_probe_data
set_size              :: godot.voxel_gi_set_size
set_subdiv            :: godot.voxel_gi_set_subdiv
