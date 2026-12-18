// Short names for the OpenXRInterface procs of package godot: `open_xr_interface.get_action_sets(...)` is
// `godot.open_xr_interface_get_action_sets(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package open_xr_interface

import "../../godot"

OpenXRInterface :: godot.OpenXRInterface

get_action_sets                      :: godot.open_xr_interface_get_action_sets
get_active_view_configuration        :: godot.open_xr_interface_get_active_view_configuration
get_available_display_refresh_rates  :: godot.open_xr_interface_get_available_display_refresh_rates
get_display_refresh_rate             :: godot.open_xr_interface_get_display_refresh_rate
get_foveation_dynamic                :: godot.open_xr_interface_get_foveation_dynamic
get_foveation_level                  :: godot.open_xr_interface_get_foveation_level
get_foveation_with_subsampled_images :: godot.open_xr_interface_get_foveation_with_subsampled_images
get_hand_joint_angular_velocity      :: godot.open_xr_interface_get_hand_joint_angular_velocity
get_hand_joint_flags                 :: godot.open_xr_interface_get_hand_joint_flags
get_hand_joint_linear_velocity       :: godot.open_xr_interface_get_hand_joint_linear_velocity
get_hand_joint_position              :: godot.open_xr_interface_get_hand_joint_position
get_hand_joint_radius                :: godot.open_xr_interface_get_hand_joint_radius
get_hand_joint_rotation              :: godot.open_xr_interface_get_hand_joint_rotation
get_hand_tracking_source             :: godot.open_xr_interface_get_hand_tracking_source
get_motion_range                     :: godot.open_xr_interface_get_motion_range
get_recommended_target_size          :: godot.open_xr_interface_get_recommended_target_size
get_render_target_size_multiplier    :: godot.open_xr_interface_get_render_target_size_multiplier
get_session_state                    :: godot.open_xr_interface_get_session_state
get_vrs_min_radius                   :: godot.open_xr_interface_get_vrs_min_radius
get_vrs_strength                     :: godot.open_xr_interface_get_vrs_strength
is_action_set_active                 :: godot.open_xr_interface_is_action_set_active
is_eye_gaze_interaction_supported    :: godot.open_xr_interface_is_eye_gaze_interaction_supported
is_foveation_supported               :: godot.open_xr_interface_is_foveation_supported
is_hand_interaction_supported        :: godot.open_xr_interface_is_hand_interaction_supported
is_hand_tracking_supported           :: godot.open_xr_interface_is_hand_tracking_supported
is_user_presence_supported           :: godot.open_xr_interface_is_user_presence_supported
is_user_present                      :: godot.open_xr_interface_is_user_present
set_action_set_active                :: godot.open_xr_interface_set_action_set_active
set_cpu_level                        :: godot.open_xr_interface_set_cpu_level
set_display_refresh_rate             :: godot.open_xr_interface_set_display_refresh_rate
set_foveation_dynamic                :: godot.open_xr_interface_set_foveation_dynamic
set_foveation_level                  :: godot.open_xr_interface_set_foveation_level
set_foveation_with_subsampled_images :: godot.open_xr_interface_set_foveation_with_subsampled_images
set_gpu_level                        :: godot.open_xr_interface_set_gpu_level
set_motion_range                     :: godot.open_xr_interface_set_motion_range
set_render_target_size_multiplier    :: godot.open_xr_interface_set_render_target_size_multiplier
set_vrs_min_radius                   :: godot.open_xr_interface_set_vrs_min_radius
set_vrs_strength                     :: godot.open_xr_interface_set_vrs_strength
signal_cpu_level_changed             :: godot.open_xr_interface_signal_cpu_level_changed
signal_gpu_level_changed             :: godot.open_xr_interface_signal_gpu_level_changed
signal_instance_exiting              :: godot.open_xr_interface_signal_instance_exiting
signal_pose_recentered               :: godot.open_xr_interface_signal_pose_recentered
signal_refresh_rate_changed          :: godot.open_xr_interface_signal_refresh_rate_changed
signal_session_begun                 :: godot.open_xr_interface_signal_session_begun
signal_session_focussed              :: godot.open_xr_interface_signal_session_focussed
signal_session_loss_pending          :: godot.open_xr_interface_signal_session_loss_pending
signal_session_stopping              :: godot.open_xr_interface_signal_session_stopping
signal_session_synchronized          :: godot.open_xr_interface_signal_session_synchronized
signal_session_visible               :: godot.open_xr_interface_signal_session_visible
signal_user_presence_changed         :: godot.open_xr_interface_signal_user_presence_changed
