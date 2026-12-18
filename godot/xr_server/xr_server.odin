// Short names for the XRServer procs of package godot: `xr_server.add_interface(...)` is
// `godot.xr_server_add_interface(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package xr_server

import "../../godot"

XRServer :: godot.XRServer

singleton                      :: godot.xr_server_singleton

add_interface                  :: godot.xr_server_add_interface
add_tracker                    :: godot.xr_server_add_tracker
center_on_hmd                  :: godot.xr_server_center_on_hmd
clear_reference_frame          :: godot.xr_server_clear_reference_frame
find_interface                 :: godot.xr_server_find_interface
get_camera_offsets             :: godot.xr_server_get_camera_offsets
get_camera_projections         :: godot.xr_server_get_camera_projections
get_hmd_transform              :: godot.xr_server_get_hmd_transform
get_interface                  :: godot.xr_server_get_interface
get_interface_count            :: godot.xr_server_get_interface_count
get_interfaces                 :: godot.xr_server_get_interfaces
get_primary_interface          :: godot.xr_server_get_primary_interface
get_reference_frame            :: godot.xr_server_get_reference_frame
get_tracker                    :: godot.xr_server_get_tracker
get_trackers                   :: godot.xr_server_get_trackers
get_world_origin               :: godot.xr_server_get_world_origin
get_world_scale                :: godot.xr_server_get_world_scale
is_camera_locked_to_origin     :: godot.xr_server_is_camera_locked_to_origin
remove_interface               :: godot.xr_server_remove_interface
remove_tracker                 :: godot.xr_server_remove_tracker
set_camera_locked_to_origin    :: godot.xr_server_set_camera_locked_to_origin
set_primary_interface          :: godot.xr_server_set_primary_interface
set_world_origin               :: godot.xr_server_set_world_origin
set_world_scale                :: godot.xr_server_set_world_scale
signal_interface_added         :: godot.xr_server_signal_interface_added
signal_interface_removed       :: godot.xr_server_signal_interface_removed
signal_reference_frame_changed :: godot.xr_server_signal_reference_frame_changed
signal_tracker_added           :: godot.xr_server_signal_tracker_added
signal_tracker_removed         :: godot.xr_server_signal_tracker_removed
signal_tracker_updated         :: godot.xr_server_signal_tracker_updated
signal_world_origin_changed    :: godot.xr_server_signal_world_origin_changed
