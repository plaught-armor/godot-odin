// Short names for the PinJoint3D procs of package godot: `PinJoint3D.get_applied_force(...)` is
// `godot.pin_joint3d_get_applied_force(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package PinJoint3D

import "../../godot"

PinJoint3D :: godot.PinJoint3D

get_applied_force :: godot.pin_joint3d_get_applied_force
get_param         :: godot.pin_joint3d_get_param
set_param         :: godot.pin_joint3d_set_param
