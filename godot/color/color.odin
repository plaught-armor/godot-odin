// Short names for the Color procs of package godot: `color.lerp(...)` is
// `godot.color_lerp(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package color

import "../../godot"

Color :: godot.Color

// The constructors, picked by the argument types: (), (Color), (Color, alpha: float), (r, g, b: float), (r, g, b, a: float), (String) or (String, alpha: float).
new             :: godot.color_new

blend           :: godot.color_blend
clamp           :: godot.color_clamp
darkened        :: godot.color_darkened
from_hsv        :: godot.color_from_hsv
from_ok_hsl     :: godot.color_from_ok_hsl
from_rgba8      :: godot.color_from_rgba8
from_rgbe9995   :: godot.color_from_rgbe9995
from_string     :: godot.color_from_string
get_luminance   :: godot.color_get_luminance
hex             :: godot.color_hex
hex64           :: godot.color_hex64
html            :: godot.color_html
html_is_valid   :: godot.color_html_is_valid
inverted        :: godot.color_inverted
is_equal_approx :: godot.color_is_equal_approx
lerp            :: godot.color_lerp
lightened       :: godot.color_lightened
linear_to_srgb  :: godot.color_linear_to_srgb
srgb_to_linear  :: godot.color_srgb_to_linear
to_abgr32       :: godot.color_to_abgr32
to_abgr64       :: godot.color_to_abgr64
to_argb32       :: godot.color_to_argb32
to_argb64       :: godot.color_to_argb64
to_html         :: godot.color_to_html
to_rgba32       :: godot.color_to_rgba32
to_rgba64       :: godot.color_to_rgba64
