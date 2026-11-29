// Short names for the Mesh procs of package godot: `mesh.create_convex_shape(...)` is
// `godot.mesh_create_convex_shape(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package mesh

import "../../godot"

Mesh :: godot.Mesh

create_convex_shape            :: godot.mesh_create_convex_shape
create_outline                 :: godot.mesh_create_outline
create_placeholder             :: godot.mesh_create_placeholder
create_trimesh_shape           :: godot.mesh_create_trimesh_shape
generate_triangle_mesh         :: godot.mesh_generate_triangle_mesh
get_aabb                       :: godot.mesh_get_aabb
get_faces                      :: godot.mesh_get_faces
get_lightmap_size_hint         :: godot.mesh_get_lightmap_size_hint
get_surface_count              :: godot.mesh_get_surface_count
set_lightmap_size_hint         :: godot.mesh_set_lightmap_size_hint
surface_get_arrays             :: godot.mesh_surface_get_arrays
surface_get_blend_shape_arrays :: godot.mesh_surface_get_blend_shape_arrays
surface_get_material           :: godot.mesh_surface_get_material
surface_set_material           :: godot.mesh_surface_set_material
