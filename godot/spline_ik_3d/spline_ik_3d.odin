// Short names for the SplineIK3D procs of package godot: `spline_ik_3d.get_path_3d(...)` is
// `godot.spline_ik3d_get_path_3d(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package spline_ik_3d

import "../../godot"

SplineIK3D :: godot.SplineIK3D

get_path_3d       :: godot.spline_ik3d_get_path_3d
get_tilt_fade_in  :: godot.spline_ik3d_get_tilt_fade_in
get_tilt_fade_out :: godot.spline_ik3d_get_tilt_fade_out
is_tilt_enabled   :: godot.spline_ik3d_is_tilt_enabled
set_path_3d       :: godot.spline_ik3d_set_path_3d
set_tilt_enabled  :: godot.spline_ik3d_set_tilt_enabled
set_tilt_fade_in  :: godot.spline_ik3d_set_tilt_fade_in
set_tilt_fade_out :: godot.spline_ik3d_set_tilt_fade_out
