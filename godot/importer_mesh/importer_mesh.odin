// Short names for the ImporterMesh procs of package godot: `importer_mesh.add_blend_shape(...)` is
// `godot.importer_mesh_add_blend_shape(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package importer_mesh

import "../../godot"

ImporterMesh :: godot.ImporterMesh

add_blend_shape                :: godot.importer_mesh_add_blend_shape
add_surface                    :: godot.importer_mesh_add_surface
clear                          :: godot.importer_mesh_clear
from_mesh                      :: godot.importer_mesh_from_mesh
generate_lods                  :: godot.importer_mesh_generate_lods
get_blend_shape_count          :: godot.importer_mesh_get_blend_shape_count
get_blend_shape_mode           :: godot.importer_mesh_get_blend_shape_mode
get_blend_shape_name           :: godot.importer_mesh_get_blend_shape_name
get_lightmap_size_hint         :: godot.importer_mesh_get_lightmap_size_hint
get_mesh                       :: godot.importer_mesh_get_mesh
get_surface_arrays             :: godot.importer_mesh_get_surface_arrays
get_surface_blend_shape_arrays :: godot.importer_mesh_get_surface_blend_shape_arrays
get_surface_count              :: godot.importer_mesh_get_surface_count
get_surface_format             :: godot.importer_mesh_get_surface_format
get_surface_lod_count          :: godot.importer_mesh_get_surface_lod_count
get_surface_lod_indices        :: godot.importer_mesh_get_surface_lod_indices
get_surface_lod_size           :: godot.importer_mesh_get_surface_lod_size
get_surface_material           :: godot.importer_mesh_get_surface_material
get_surface_name               :: godot.importer_mesh_get_surface_name
get_surface_primitive_type     :: godot.importer_mesh_get_surface_primitive_type
merge_importer_meshes          :: godot.importer_mesh_merge_importer_meshes
set_blend_shape_mode           :: godot.importer_mesh_set_blend_shape_mode
set_lightmap_size_hint         :: godot.importer_mesh_set_lightmap_size_hint
set_surface_material           :: godot.importer_mesh_set_surface_material
set_surface_name               :: godot.importer_mesh_set_surface_name
