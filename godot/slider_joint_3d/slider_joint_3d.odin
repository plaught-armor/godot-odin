// Short names for the SliderJoint3D procs of package godot: `slider_joint_3d.get_applied_force(...)` is
// `godot.slider_joint3d_get_applied_force(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package slider_joint_3d

import "../../godot"

SliderJoint3D :: godot.SliderJoint3D

get_applied_force  :: godot.slider_joint3d_get_applied_force
get_applied_torque :: godot.slider_joint3d_get_applied_torque
get_param          :: godot.slider_joint3d_get_param
set_param          :: godot.slider_joint3d_set_param
