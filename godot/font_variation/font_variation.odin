// Short names for the FontVariation procs of package godot: `font_variation.get_base_font(...)` is
// `godot.font_variation_get_base_font(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package font_variation

import "../../godot"

FontVariation :: godot.FontVariation

get_base_font             :: godot.font_variation_get_base_font
get_baseline_offset       :: godot.font_variation_get_baseline_offset
get_palette_custom_colors :: godot.font_variation_get_palette_custom_colors
get_palette_index         :: godot.font_variation_get_palette_index
get_variation_embolden    :: godot.font_variation_get_variation_embolden
get_variation_face_index  :: godot.font_variation_get_variation_face_index
get_variation_opentype    :: godot.font_variation_get_variation_opentype
get_variation_transform   :: godot.font_variation_get_variation_transform
set_base_font             :: godot.font_variation_set_base_font
set_baseline_offset       :: godot.font_variation_set_baseline_offset
set_opentype_features     :: godot.font_variation_set_opentype_features
set_palette_custom_colors :: godot.font_variation_set_palette_custom_colors
set_palette_index         :: godot.font_variation_set_palette_index
set_spacing               :: godot.font_variation_set_spacing
set_variation_embolden    :: godot.font_variation_set_variation_embolden
set_variation_face_index  :: godot.font_variation_set_variation_face_index
set_variation_opentype    :: godot.font_variation_set_variation_opentype
set_variation_transform   :: godot.font_variation_set_variation_transform
