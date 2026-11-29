// Short names for the BoxShape3D procs of package godot: `box_shape_3d.get_size(...)` is
// `godot.box_shape3d_get_size(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package box_shape_3d

import "../../godot"

BoxShape3D :: godot.BoxShape3D

get_size :: godot.box_shape3d_get_size
set_size :: godot.box_shape3d_set_size
