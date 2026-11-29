// Short names for the PortableCompressedTexture2D procs of package godot: `portable_compressed_texture_2d.create_from_image(...)` is
// `godot.portable_compressed_texture2d_create_from_image(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package portable_compressed_texture_2d

import "../../godot"

PortableCompressedTexture2D :: godot.PortableCompressedTexture2D

create_from_image                 :: godot.portable_compressed_texture2d_create_from_image
get_compression_mode              :: godot.portable_compressed_texture2d_get_compression_mode
get_size_override                 :: godot.portable_compressed_texture2d_get_size_override
is_keeping_all_compressed_buffers :: godot.portable_compressed_texture2d_is_keeping_all_compressed_buffers
is_keeping_compressed_buffer      :: godot.portable_compressed_texture2d_is_keeping_compressed_buffer
set_basisu_compressor_params      :: godot.portable_compressed_texture2d_set_basisu_compressor_params
set_keep_all_compressed_buffers   :: godot.portable_compressed_texture2d_set_keep_all_compressed_buffers
set_keep_compressed_buffer        :: godot.portable_compressed_texture2d_set_keep_compressed_buffer
set_size_override                 :: godot.portable_compressed_texture2d_set_size_override
