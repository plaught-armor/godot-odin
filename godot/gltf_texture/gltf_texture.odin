// Short names for the GLTFTexture procs of package godot: `gltf_texture.get_sampler(...)` is
// `godot.gltf_texture_get_sampler(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package gltf_texture

import "../../godot"

GLTFTexture :: godot.GLTFTexture

get_sampler   :: godot.gltf_texture_get_sampler
get_src_image :: godot.gltf_texture_get_src_image
set_sampler   :: godot.gltf_texture_set_sampler
set_src_image :: godot.gltf_texture_set_src_image
