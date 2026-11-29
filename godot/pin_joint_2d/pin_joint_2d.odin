// Short names for the PinJoint2D procs of package godot: `pin_joint_2d.get_angular_limit_lower(...)` is
// `godot.pin_joint2d_get_angular_limit_lower(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package pin_joint_2d

import "../../godot"

PinJoint2D :: godot.PinJoint2D

get_angular_limit_lower   :: godot.pin_joint2d_get_angular_limit_lower
get_angular_limit_upper   :: godot.pin_joint2d_get_angular_limit_upper
get_motor_target_velocity :: godot.pin_joint2d_get_motor_target_velocity
get_softness              :: godot.pin_joint2d_get_softness
is_angular_limit_enabled  :: godot.pin_joint2d_is_angular_limit_enabled
is_motor_enabled          :: godot.pin_joint2d_is_motor_enabled
set_angular_limit_enabled :: godot.pin_joint2d_set_angular_limit_enabled
set_angular_limit_lower   :: godot.pin_joint2d_set_angular_limit_lower
set_angular_limit_upper   :: godot.pin_joint2d_set_angular_limit_upper
set_motor_enabled         :: godot.pin_joint2d_set_motor_enabled
set_motor_target_velocity :: godot.pin_joint2d_set_motor_target_velocity
set_softness              :: godot.pin_joint2d_set_softness
