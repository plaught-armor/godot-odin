// Short names for the DPITexture procs of package godot: `dpi_texture.create_from_string(...)` is
// `godot.dpi_texture_create_from_string(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package dpi_texture

import "../../godot"

DPITexture :: godot.DPITexture

create_from_string   :: godot.dpi_texture_create_from_string
get_base_scale       :: godot.dpi_texture_get_base_scale
get_color_map        :: godot.dpi_texture_get_color_map
get_fix_alpha_border :: godot.dpi_texture_get_fix_alpha_border
get_premult_alpha    :: godot.dpi_texture_get_premult_alpha
get_saturation       :: godot.dpi_texture_get_saturation
get_scaled_rid       :: godot.dpi_texture_get_scaled_rid
get_source           :: godot.dpi_texture_get_source
set_base_scale       :: godot.dpi_texture_set_base_scale
set_color_map        :: godot.dpi_texture_set_color_map
set_fix_alpha_border :: godot.dpi_texture_set_fix_alpha_border
set_premult_alpha    :: godot.dpi_texture_set_premult_alpha
set_saturation       :: godot.dpi_texture_set_saturation
set_size_override    :: godot.dpi_texture_set_size_override
set_source           :: godot.dpi_texture_set_source
