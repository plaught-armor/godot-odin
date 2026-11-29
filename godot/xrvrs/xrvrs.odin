// Short names for the XRVRS procs of package godot: `xrvrs.get_vrs_min_radius(...)` is
// `godot.xrvrs_get_vrs_min_radius(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package xrvrs

import "../../godot"

XRVRS :: godot.XRVRS

get_vrs_min_radius    :: godot.xrvrs_get_vrs_min_radius
get_vrs_render_region :: godot.xrvrs_get_vrs_render_region
get_vrs_strength      :: godot.xrvrs_get_vrs_strength
make_vrs_texture      :: godot.xrvrs_make_vrs_texture
set_vrs_min_radius    :: godot.xrvrs_set_vrs_min_radius
set_vrs_render_region :: godot.xrvrs_set_vrs_render_region
set_vrs_strength      :: godot.xrvrs_set_vrs_strength
