// Short names for the XRPositionalTracker procs of package godot: `xr_positional_tracker.get_input(...)` is
// `godot.xr_positional_tracker_get_input(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package xr_positional_tracker

import "../../godot"

XRPositionalTracker :: godot.XRPositionalTracker

get_input                    :: godot.xr_positional_tracker_get_input
get_pose                     :: godot.xr_positional_tracker_get_pose
get_tracker_hand             :: godot.xr_positional_tracker_get_tracker_hand
get_tracker_profile          :: godot.xr_positional_tracker_get_tracker_profile
has_pose                     :: godot.xr_positional_tracker_has_pose
invalidate_pose              :: godot.xr_positional_tracker_invalidate_pose
set_input                    :: godot.xr_positional_tracker_set_input
set_pose                     :: godot.xr_positional_tracker_set_pose
set_tracker_hand             :: godot.xr_positional_tracker_set_tracker_hand
set_tracker_profile          :: godot.xr_positional_tracker_set_tracker_profile
signal_button_pressed        :: godot.xr_positional_tracker_signal_button_pressed
signal_button_released       :: godot.xr_positional_tracker_signal_button_released
signal_input_float_changed   :: godot.xr_positional_tracker_signal_input_float_changed
signal_input_vector2_changed :: godot.xr_positional_tracker_signal_input_vector2_changed
signal_pose_changed          :: godot.xr_positional_tracker_signal_pose_changed
signal_pose_lost_tracking    :: godot.xr_positional_tracker_signal_pose_lost_tracking
signal_profile_changed       :: godot.xr_positional_tracker_signal_profile_changed
