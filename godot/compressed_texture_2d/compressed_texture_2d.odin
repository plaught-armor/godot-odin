// Short names for the CompressedTexture2D procs of package godot: `compressed_texture_2d.get_load_path(...)` is
// `godot.compressed_texture2d_get_load_path(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package compressed_texture_2d

import "../../godot"

CompressedTexture2D :: godot.CompressedTexture2D

get_load_path :: godot.compressed_texture2d_get_load_path
load          :: godot.compressed_texture2d_load
