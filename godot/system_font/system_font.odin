// Short names for the SystemFont procs of package godot: `system_font.get_antialiasing(...)` is
// `godot.system_font_get_antialiasing(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package system_font

import "../../godot"

SystemFont :: godot.SystemFont

get_antialiasing                       :: godot.system_font_get_antialiasing
get_disable_embedded_bitmaps           :: godot.system_font_get_disable_embedded_bitmaps
get_font_italic                        :: godot.system_font_get_font_italic
get_font_names                         :: godot.system_font_get_font_names
get_generate_mipmaps                   :: godot.system_font_get_generate_mipmaps
get_hinting                            :: godot.system_font_get_hinting
get_keep_rounding_remainders           :: godot.system_font_get_keep_rounding_remainders
get_msdf_pixel_range                   :: godot.system_font_get_msdf_pixel_range
get_msdf_size                          :: godot.system_font_get_msdf_size
get_oversampling                       :: godot.system_font_get_oversampling
get_subpixel_positioning               :: godot.system_font_get_subpixel_positioning
get_use_missing_glyph                  :: godot.system_font_get_use_missing_glyph
is_allow_system_fallback               :: godot.system_font_is_allow_system_fallback
is_force_autohinter                    :: godot.system_font_is_force_autohinter
is_modulate_color_glyphs               :: godot.system_font_is_modulate_color_glyphs
is_multichannel_signed_distance_field  :: godot.system_font_is_multichannel_signed_distance_field
set_allow_system_fallback              :: godot.system_font_set_allow_system_fallback
set_antialiasing                       :: godot.system_font_set_antialiasing
set_disable_embedded_bitmaps           :: godot.system_font_set_disable_embedded_bitmaps
set_font_italic                        :: godot.system_font_set_font_italic
set_font_names                         :: godot.system_font_set_font_names
set_font_stretch                       :: godot.system_font_set_font_stretch
set_font_weight                        :: godot.system_font_set_font_weight
set_force_autohinter                   :: godot.system_font_set_force_autohinter
set_generate_mipmaps                   :: godot.system_font_set_generate_mipmaps
set_hinting                            :: godot.system_font_set_hinting
set_keep_rounding_remainders           :: godot.system_font_set_keep_rounding_remainders
set_modulate_color_glyphs              :: godot.system_font_set_modulate_color_glyphs
set_msdf_pixel_range                   :: godot.system_font_set_msdf_pixel_range
set_msdf_size                          :: godot.system_font_set_msdf_size
set_multichannel_signed_distance_field :: godot.system_font_set_multichannel_signed_distance_field
set_oversampling                       :: godot.system_font_set_oversampling
set_subpixel_positioning               :: godot.system_font_set_subpixel_positioning
set_use_missing_glyph                  :: godot.system_font_set_use_missing_glyph
