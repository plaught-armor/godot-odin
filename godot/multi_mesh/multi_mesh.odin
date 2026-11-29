// Short names for the MultiMesh procs of package godot: `multi_mesh.set_instance_transform(...)` is
// `godot.multi_mesh_set_instance_transform(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package multi_mesh

import "../../godot"

MultiMesh :: godot.MultiMesh

get_aabb                              :: godot.multi_mesh_get_aabb
get_buffer                            :: godot.multi_mesh_get_buffer
get_custom_aabb                       :: godot.multi_mesh_get_custom_aabb
get_instance_color                    :: godot.multi_mesh_get_instance_color
get_instance_count                    :: godot.multi_mesh_get_instance_count
get_instance_custom_data              :: godot.multi_mesh_get_instance_custom_data
get_instance_transform                :: godot.multi_mesh_get_instance_transform
get_instance_transform_2d             :: godot.multi_mesh_get_instance_transform_2d
get_mesh                              :: godot.multi_mesh_get_mesh
get_physics_interpolation_quality     :: godot.multi_mesh_get_physics_interpolation_quality
get_transform_format                  :: godot.multi_mesh_get_transform_format
get_visible_instance_count            :: godot.multi_mesh_get_visible_instance_count
is_using_colors                       :: godot.multi_mesh_is_using_colors
is_using_custom_data                  :: godot.multi_mesh_is_using_custom_data
reset_instance_physics_interpolation  :: godot.multi_mesh_reset_instance_physics_interpolation
reset_instances_physics_interpolation :: godot.multi_mesh_reset_instances_physics_interpolation
set_buffer                            :: godot.multi_mesh_set_buffer
set_buffer_interpolated               :: godot.multi_mesh_set_buffer_interpolated
set_custom_aabb                       :: godot.multi_mesh_set_custom_aabb
set_instance_color                    :: godot.multi_mesh_set_instance_color
set_instance_count                    :: godot.multi_mesh_set_instance_count
set_instance_custom_data              :: godot.multi_mesh_set_instance_custom_data
set_instance_transform                :: godot.multi_mesh_set_instance_transform
set_instance_transform_2d             :: godot.multi_mesh_set_instance_transform_2d
set_mesh                              :: godot.multi_mesh_set_mesh
set_physics_interpolation_quality     :: godot.multi_mesh_set_physics_interpolation_quality
set_transform_format                  :: godot.multi_mesh_set_transform_format
set_use_colors                        :: godot.multi_mesh_set_use_colors
set_use_custom_data                   :: godot.multi_mesh_set_use_custom_data
set_visible_instance_count            :: godot.multi_mesh_set_visible_instance_count
