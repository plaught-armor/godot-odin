// Short names for the HingeJoint3D procs of package godot: `hinge_joint_3d.get_applied_force(...)` is
// `godot.hinge_joint3d_get_applied_force(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package hinge_joint_3d

import "../../godot"

HingeJoint3D :: godot.HingeJoint3D

get_applied_force  :: godot.hinge_joint3d_get_applied_force
get_applied_torque :: godot.hinge_joint3d_get_applied_torque
get_flag           :: godot.hinge_joint3d_get_flag
get_param          :: godot.hinge_joint3d_get_param
set_flag           :: godot.hinge_joint3d_set_flag
set_param          :: godot.hinge_joint3d_set_param
