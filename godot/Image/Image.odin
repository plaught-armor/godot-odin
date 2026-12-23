// Short names for the Image procs of package godot: `Image.create(...)` is
// `godot.image_create(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package Image

import "../../godot"

Image :: godot.Image

MAX_WIDTH  :: godot.Image_MAX_WIDTH
MAX_HEIGHT :: godot.Image_MAX_HEIGHT

adjust_bcs             :: godot.image_adjust_bcs
blend_rect             :: godot.image_blend_rect
blend_rect_mask        :: godot.image_blend_rect_mask
blit_rect              :: godot.image_blit_rect
blit_rect_mask         :: godot.image_blit_rect_mask
bump_map_to_normal_map :: godot.image_bump_map_to_normal_map
clear_mipmaps          :: godot.image_clear_mipmaps
compress               :: godot.image_compress
compress_from_channels :: godot.image_compress_from_channels
compute_image_metrics  :: godot.image_compute_image_metrics
convert                :: godot.image_convert
copy_from              :: godot.image_copy_from
create                 :: godot.image_create
create_empty           :: godot.image_create_empty
create_from_data       :: godot.image_create_from_data
crop                   :: godot.image_crop
decompress             :: godot.image_decompress
detect_alpha           :: godot.image_detect_alpha
detect_used_channels   :: godot.image_detect_used_channels
fill                   :: godot.image_fill
fill_rect              :: godot.image_fill_rect
fix_alpha_edges        :: godot.image_fix_alpha_edges
flip_x                 :: godot.image_flip_x
flip_y                 :: godot.image_flip_y
generate_mipmaps       :: godot.image_generate_mipmaps
get_data               :: godot.image_get_data
get_data_size          :: godot.image_get_data_size
get_format             :: godot.image_get_format
get_height             :: godot.image_get_height
get_mipmap_count       :: godot.image_get_mipmap_count
get_mipmap_offset      :: godot.image_get_mipmap_offset
get_pixel              :: godot.image_get_pixel
get_pixelv             :: godot.image_get_pixelv
get_region             :: godot.image_get_region
get_size               :: godot.image_get_size
get_used_rect          :: godot.image_get_used_rect
get_width              :: godot.image_get_width
has_mipmaps            :: godot.image_has_mipmaps
is_compressed          :: godot.image_is_compressed
is_empty               :: godot.image_is_empty
is_invisible           :: godot.image_is_invisible
linear_to_srgb         :: godot.image_linear_to_srgb
load                   :: godot.image_load
load_bmp_from_buffer   :: godot.image_load_bmp_from_buffer
load_dds_from_buffer   :: godot.image_load_dds_from_buffer
load_exr_from_buffer   :: godot.image_load_exr_from_buffer
load_from_file         :: godot.image_load_from_file
load_jpg_from_buffer   :: godot.image_load_jpg_from_buffer
load_ktx_from_buffer   :: godot.image_load_ktx_from_buffer
load_png_from_buffer   :: godot.image_load_png_from_buffer
load_svg_from_buffer   :: godot.image_load_svg_from_buffer
load_svg_from_string   :: godot.image_load_svg_from_string
load_tga_from_buffer   :: godot.image_load_tga_from_buffer
load_webp_from_buffer  :: godot.image_load_webp_from_buffer
normal_map_to_xy       :: godot.image_normal_map_to_xy
premultiply_alpha      :: godot.image_premultiply_alpha
resize                 :: godot.image_resize
resize_to_po2          :: godot.image_resize_to_po2
rgbe_to_srgb           :: godot.image_rgbe_to_srgb
rotate_180             :: godot.image_rotate_180
rotate_90              :: godot.image_rotate_90
save_dds               :: godot.image_save_dds
save_dds_to_buffer     :: godot.image_save_dds_to_buffer
save_exr               :: godot.image_save_exr
save_exr_to_buffer     :: godot.image_save_exr_to_buffer
save_jpg               :: godot.image_save_jpg
save_jpg_to_buffer     :: godot.image_save_jpg_to_buffer
save_png               :: godot.image_save_png
save_png_to_buffer     :: godot.image_save_png_to_buffer
save_webp              :: godot.image_save_webp
save_webp_to_buffer    :: godot.image_save_webp_to_buffer
set_data               :: godot.image_set_data
set_pixel              :: godot.image_set_pixel
set_pixelv             :: godot.image_set_pixelv
shrink_x2              :: godot.image_shrink_x2
srgb_to_linear         :: godot.image_srgb_to_linear
