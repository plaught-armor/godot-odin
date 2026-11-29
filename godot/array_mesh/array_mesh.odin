// Short names for the ArrayMesh procs of package godot: `array_mesh.add_blend_shape(...)` is
// `godot.array_mesh_add_blend_shape(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package array_mesh

import "../../godot"

ArrayMesh :: godot.ArrayMesh

add_blend_shape                 :: godot.array_mesh_add_blend_shape
add_surface_from_arrays         :: godot.array_mesh_add_surface_from_arrays
clear_blend_shapes              :: godot.array_mesh_clear_blend_shapes
clear_surfaces                  :: godot.array_mesh_clear_surfaces
get_blend_shape_count           :: godot.array_mesh_get_blend_shape_count
get_blend_shape_mode            :: godot.array_mesh_get_blend_shape_mode
get_blend_shape_name            :: godot.array_mesh_get_blend_shape_name
get_custom_aabb                 :: godot.array_mesh_get_custom_aabb
get_shadow_mesh                 :: godot.array_mesh_get_shadow_mesh
lightmap_unwrap                 :: godot.array_mesh_lightmap_unwrap
regen_normal_maps               :: godot.array_mesh_regen_normal_maps
set_blend_shape_mode            :: godot.array_mesh_set_blend_shape_mode
set_blend_shape_name            :: godot.array_mesh_set_blend_shape_name
set_custom_aabb                 :: godot.array_mesh_set_custom_aabb
set_shadow_mesh                 :: godot.array_mesh_set_shadow_mesh
surface_find_by_name            :: godot.array_mesh_surface_find_by_name
surface_get_array_index_len     :: godot.array_mesh_surface_get_array_index_len
surface_get_array_len           :: godot.array_mesh_surface_get_array_len
surface_get_format              :: godot.array_mesh_surface_get_format
surface_get_name                :: godot.array_mesh_surface_get_name
surface_get_primitive_type      :: godot.array_mesh_surface_get_primitive_type
surface_remove                  :: godot.array_mesh_surface_remove
surface_set_name                :: godot.array_mesh_surface_set_name
surface_update_attribute_region :: godot.array_mesh_surface_update_attribute_region
surface_update_skin_region      :: godot.array_mesh_surface_update_skin_region
surface_update_vertex_region    :: godot.array_mesh_surface_update_vertex_region
