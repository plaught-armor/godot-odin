// Short names for the PrimitiveMesh procs of package godot: `primitive_mesh.get_add_uv2(...)` is
// `godot.primitive_mesh_get_add_uv2(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package primitive_mesh

import "../../godot"

PrimitiveMesh :: godot.PrimitiveMesh

get_add_uv2     :: godot.primitive_mesh_get_add_uv2
get_custom_aabb :: godot.primitive_mesh_get_custom_aabb
get_flip_faces  :: godot.primitive_mesh_get_flip_faces
get_material    :: godot.primitive_mesh_get_material
get_mesh_arrays :: godot.primitive_mesh_get_mesh_arrays
get_uv2_padding :: godot.primitive_mesh_get_uv2_padding
request_update  :: godot.primitive_mesh_request_update
set_add_uv2     :: godot.primitive_mesh_set_add_uv2
set_custom_aabb :: godot.primitive_mesh_set_custom_aabb
set_flip_faces  :: godot.primitive_mesh_set_flip_faces
set_material    :: godot.primitive_mesh_set_material
set_uv2_padding :: godot.primitive_mesh_set_uv2_padding
