// Short names for the XROrigin3D procs of package godot: `xr_origin_3d.get_world_scale(...)` is
// `godot.xr_origin3d_get_world_scale(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package xr_origin_3d

import "../../godot"

XROrigin3D :: godot.XROrigin3D

get_world_scale :: godot.xr_origin3d_get_world_scale
is_current      :: godot.xr_origin3d_is_current
set_current     :: godot.xr_origin3d_set_current
set_world_scale :: godot.xr_origin3d_set_world_scale
