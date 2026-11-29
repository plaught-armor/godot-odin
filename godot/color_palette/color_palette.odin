// Short names for the ColorPalette procs of package godot: `color_palette.get_colors(...)` is
// `godot.color_palette_get_colors(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package color_palette

import "../../godot"

ColorPalette :: godot.ColorPalette

get_colors :: godot.color_palette_get_colors
set_colors :: godot.color_palette_set_colors
