// Short names for the SphereShape3D procs of package godot: `sphere_shape_3d.get_radius(...)` is
// `godot.sphere_shape3d_get_radius(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package sphere_shape_3d

import "../../godot"

SphereShape3D :: godot.SphereShape3D

get_radius :: godot.sphere_shape3d_get_radius
set_radius :: godot.sphere_shape3d_set_radius
