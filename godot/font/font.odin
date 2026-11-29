// Short names for the Font procs of package godot: `font.draw_char(...)` is
// `godot.font_draw_char(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package font

import "../../godot"

Font :: godot.Font

draw_char                     :: godot.font_draw_char
draw_char_outline             :: godot.font_draw_char_outline
draw_multiline_string         :: godot.font_draw_multiline_string
draw_multiline_string_outline :: godot.font_draw_multiline_string_outline
draw_string                   :: godot.font_draw_string
draw_string_outline           :: godot.font_draw_string_outline
find_variation                :: godot.font_find_variation
get_ascent                    :: godot.font_get_ascent
get_char_size                 :: godot.font_get_char_size
get_descent                   :: godot.font_get_descent
get_face_count                :: godot.font_get_face_count
get_fallbacks                 :: godot.font_get_fallbacks
get_font_name                 :: godot.font_get_font_name
get_font_stretch              :: godot.font_get_font_stretch
get_font_style                :: godot.font_get_font_style
get_font_style_name           :: godot.font_get_font_style_name
get_font_weight               :: godot.font_get_font_weight
get_height                    :: godot.font_get_height
get_multiline_string_size     :: godot.font_get_multiline_string_size
get_opentype_features         :: godot.font_get_opentype_features
get_ot_name_strings           :: godot.font_get_ot_name_strings
get_palette_colors            :: godot.font_get_palette_colors
get_palette_count             :: godot.font_get_palette_count
get_palette_name              :: godot.font_get_palette_name
get_rids                      :: godot.font_get_rids
get_spacing                   :: godot.font_get_spacing
get_string_size               :: godot.font_get_string_size
get_supported_chars           :: godot.font_get_supported_chars
get_supported_feature_list    :: godot.font_get_supported_feature_list
get_supported_variation_list  :: godot.font_get_supported_variation_list
get_underline_position        :: godot.font_get_underline_position
get_underline_thickness       :: godot.font_get_underline_thickness
has_char                      :: godot.font_has_char
is_language_supported         :: godot.font_is_language_supported
is_script_supported           :: godot.font_is_script_supported
set_cache_capacity            :: godot.font_set_cache_capacity
set_fallbacks                 :: godot.font_set_fallbacks
