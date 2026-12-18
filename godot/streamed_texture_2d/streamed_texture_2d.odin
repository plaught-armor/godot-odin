// Short names for the StreamedTexture2D procs of package godot: `streamed_texture_2d.get_load_path(...)` is
// `godot.streamed_texture2d_get_load_path(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package streamed_texture_2d

import "../../godot"

StreamedTexture2D :: godot.StreamedTexture2D

get_load_path        :: godot.streamed_texture2d_get_load_path
get_max_lod_override :: godot.streamed_texture2d_get_max_lod_override
get_min_lod_override :: godot.streamed_texture2d_get_min_lod_override
load                 :: godot.streamed_texture2d_load
set_max_lod_override :: godot.streamed_texture2d_set_max_lod_override
set_min_lod_override :: godot.streamed_texture2d_set_min_lod_override
