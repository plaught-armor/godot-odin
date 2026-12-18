// Short names for the Path3D procs of package godot: `path_3d.get_curve(...)` is
// `godot.path3d_get_curve(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package path_3d

import "../../godot"

Path3D :: godot.Path3D

get_curve                  :: godot.path3d_get_curve
get_debug_custom_color     :: godot.path3d_get_debug_custom_color
set_curve                  :: godot.path3d_set_curve
set_debug_custom_color     :: godot.path3d_set_debug_custom_color
signal_curve_changed       :: godot.path3d_signal_curve_changed
signal_debug_color_changed :: godot.path3d_signal_debug_color_changed
