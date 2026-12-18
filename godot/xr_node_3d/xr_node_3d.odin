// Short names for the XRNode3D procs of package godot: `xr_node_3d.get_has_tracking_data(...)` is
// `godot.xr_node3d_get_has_tracking_data(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package xr_node_3d

import "../../godot"

XRNode3D :: godot.XRNode3D

get_has_tracking_data   :: godot.xr_node3d_get_has_tracking_data
get_is_active           :: godot.xr_node3d_get_is_active
get_pose                :: godot.xr_node3d_get_pose
get_pose_name           :: godot.xr_node3d_get_pose_name
get_show_when_tracked   :: godot.xr_node3d_get_show_when_tracked
get_tracker             :: godot.xr_node3d_get_tracker
set_pose_name           :: godot.xr_node3d_set_pose_name
set_show_when_tracked   :: godot.xr_node3d_set_show_when_tracked
set_tracker             :: godot.xr_node3d_set_tracker
signal_tracking_changed :: godot.xr_node3d_signal_tracking_changed
trigger_haptic_pulse    :: godot.xr_node3d_trigger_haptic_pulse
