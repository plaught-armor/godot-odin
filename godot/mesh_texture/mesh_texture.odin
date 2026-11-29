// Short names for the MeshTexture procs of package godot: `mesh_texture.get_base_texture(...)` is
// `godot.mesh_texture_get_base_texture(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package mesh_texture

import "../../godot"

MeshTexture :: godot.MeshTexture

get_base_texture :: godot.mesh_texture_get_base_texture
get_image_size   :: godot.mesh_texture_get_image_size
get_mesh         :: godot.mesh_texture_get_mesh
set_base_texture :: godot.mesh_texture_set_base_texture
set_image_size   :: godot.mesh_texture_set_image_size
set_mesh         :: godot.mesh_texture_set_mesh
