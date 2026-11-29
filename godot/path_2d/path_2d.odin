// Short names for the Path2D procs of package godot: `path_2d.get_curve(...)` is
// `godot.path2d_get_curve(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package path_2d

import "../../godot"

Path2D :: godot.Path2D

get_curve :: godot.path2d_get_curve
set_curve :: godot.path2d_set_curve
