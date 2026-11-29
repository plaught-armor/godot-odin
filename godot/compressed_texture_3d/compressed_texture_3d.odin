// Short names for the CompressedTexture3D procs of package godot: `compressed_texture_3d.get_load_path(...)` is
// `godot.compressed_texture3d_get_load_path(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package compressed_texture_3d

import "../../godot"

CompressedTexture3D :: godot.CompressedTexture3D

get_load_path :: godot.compressed_texture3d_get_load_path
load          :: godot.compressed_texture3d_load
