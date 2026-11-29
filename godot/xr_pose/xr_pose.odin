// Short names for the XRPose procs of package godot: `xr_pose.get_adjusted_transform(...)` is
// `godot.xr_pose_get_adjusted_transform(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package xr_pose

import "../../godot"

XRPose :: godot.XRPose

get_adjusted_transform  :: godot.xr_pose_get_adjusted_transform
get_angular_velocity    :: godot.xr_pose_get_angular_velocity
get_has_tracking_data   :: godot.xr_pose_get_has_tracking_data
get_linear_velocity     :: godot.xr_pose_get_linear_velocity
get_name                :: godot.xr_pose_get_name
get_tracking_confidence :: godot.xr_pose_get_tracking_confidence
get_transform           :: godot.xr_pose_get_transform
set_angular_velocity    :: godot.xr_pose_set_angular_velocity
set_has_tracking_data   :: godot.xr_pose_set_has_tracking_data
set_linear_velocity     :: godot.xr_pose_set_linear_velocity
set_name                :: godot.xr_pose_set_name
set_tracking_confidence :: godot.xr_pose_set_tracking_confidence
set_transform           :: godot.xr_pose_set_transform
