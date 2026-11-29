// Short names for the CSGBox3D procs of package godot: `csg_box_3d.get_material(...)` is
// `godot.csg_box3d_get_material(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package csg_box_3d

import "../../godot"

CSGBox3D :: godot.CSGBox3D

get_material :: godot.csg_box3d_get_material
get_size     :: godot.csg_box3d_get_size
set_material :: godot.csg_box3d_set_material
set_size     :: godot.csg_box3d_set_size
