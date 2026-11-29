// Short names for the StaticBody2D procs of package godot: `static_body_2d.get_constant_angular_velocity(...)` is
// `godot.static_body2d_get_constant_angular_velocity(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package static_body_2d

import "../../godot"

StaticBody2D :: godot.StaticBody2D

get_constant_angular_velocity :: godot.static_body2d_get_constant_angular_velocity
get_constant_linear_velocity  :: godot.static_body2d_get_constant_linear_velocity
get_physics_material_override :: godot.static_body2d_get_physics_material_override
set_constant_angular_velocity :: godot.static_body2d_set_constant_angular_velocity
set_constant_linear_velocity  :: godot.static_body2d_set_constant_linear_velocity
set_physics_material_override :: godot.static_body2d_set_physics_material_override
