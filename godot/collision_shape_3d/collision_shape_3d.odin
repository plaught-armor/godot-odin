// Short names for the CollisionShape3D procs of package godot: `collision_shape_3d.set_shape(...)` is
// `godot.collision_shape3d_set_shape(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package collision_shape_3d

import "../../godot"

CollisionShape3D :: godot.CollisionShape3D

get_debug_color           :: godot.collision_shape3d_get_debug_color
get_enable_debug_fill     :: godot.collision_shape3d_get_enable_debug_fill
get_shape                 :: godot.collision_shape3d_get_shape
is_disabled               :: godot.collision_shape3d_is_disabled
make_convex_from_siblings :: godot.collision_shape3d_make_convex_from_siblings
resource_changed          :: godot.collision_shape3d_resource_changed
set_debug_color           :: godot.collision_shape3d_set_debug_color
set_disabled              :: godot.collision_shape3d_set_disabled
set_enable_debug_fill     :: godot.collision_shape3d_set_enable_debug_fill
set_shape                 :: godot.collision_shape3d_set_shape
