// Short names for the ColorPalette procs of package godot: `ColorPalette.get_colors(...)` is
// `godot.color_palette_get_colors(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package ColorPalette

import "../../godot"

ColorPalette :: godot.ColorPalette

get_colors :: godot.color_palette_get_colors
set_colors :: godot.color_palette_set_colors
