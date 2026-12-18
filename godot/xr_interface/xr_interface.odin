// Short names for the XRInterface procs of package godot: `xr_interface.get_anchor_detection_is_enabled(...)` is
// `godot.xr_interface_get_anchor_detection_is_enabled(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package xr_interface

import "../../godot"

XRInterface :: godot.XRInterface

get_anchor_detection_is_enabled       :: godot.xr_interface_get_anchor_detection_is_enabled
get_camera_feed_id                    :: godot.xr_interface_get_camera_feed_id
get_camera_offsets                    :: godot.xr_interface_get_camera_offsets
get_camera_projections                :: godot.xr_interface_get_camera_projections
get_capabilities                      :: godot.xr_interface_get_capabilities
get_environment_blend_mode            :: godot.xr_interface_get_environment_blend_mode
get_name                              :: godot.xr_interface_get_name
get_play_area                         :: godot.xr_interface_get_play_area
get_play_area_mode                    :: godot.xr_interface_get_play_area_mode
get_projection_for_view               :: godot.xr_interface_get_projection_for_view
get_render_target_size                :: godot.xr_interface_get_render_target_size
get_supported_environment_blend_modes :: godot.xr_interface_get_supported_environment_blend_modes
get_system_info                       :: godot.xr_interface_get_system_info
get_tracking_status                   :: godot.xr_interface_get_tracking_status
get_transform_for_view                :: godot.xr_interface_get_transform_for_view
get_view_count                        :: godot.xr_interface_get_view_count
initialize                            :: godot.xr_interface_initialize
is_initialized                        :: godot.xr_interface_is_initialized
is_passthrough_enabled                :: godot.xr_interface_is_passthrough_enabled
is_passthrough_supported              :: godot.xr_interface_is_passthrough_supported
is_primary                            :: godot.xr_interface_is_primary
set_anchor_detection_is_enabled       :: godot.xr_interface_set_anchor_detection_is_enabled
set_environment_blend_mode            :: godot.xr_interface_set_environment_blend_mode
set_play_area_mode                    :: godot.xr_interface_set_play_area_mode
set_primary                           :: godot.xr_interface_set_primary
signal_play_area_changed              :: godot.xr_interface_signal_play_area_changed
start_passthrough                     :: godot.xr_interface_start_passthrough
stop_passthrough                      :: godot.xr_interface_stop_passthrough
supports_play_area_mode               :: godot.xr_interface_supports_play_area_mode
trigger_haptic_pulse                  :: godot.xr_interface_trigger_haptic_pulse
uninitialize                          :: godot.xr_interface_uninitialize
