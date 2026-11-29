// Short names for the CurveTexture procs of package godot: `curve_texture.get_curve(...)` is
// `godot.curve_texture_get_curve(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package curve_texture

import "../../godot"

CurveTexture :: godot.CurveTexture

get_curve        :: godot.curve_texture_get_curve
get_texture_mode :: godot.curve_texture_get_texture_mode
set_curve        :: godot.curve_texture_set_curve
set_texture_mode :: godot.curve_texture_set_texture_mode
set_width        :: godot.curve_texture_set_width
