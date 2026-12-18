// Short names for the XRController3D procs of package godot: `xr_controller_3d.get_float(...)` is
// `godot.xr_controller3d_get_float(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package xr_controller_3d

import "../../godot"

XRController3D :: godot.XRController3D

get_float                    :: godot.xr_controller3d_get_float
get_input                    :: godot.xr_controller3d_get_input
get_tracker_hand             :: godot.xr_controller3d_get_tracker_hand
get_vector2                  :: godot.xr_controller3d_get_vector2
is_button_pressed            :: godot.xr_controller3d_is_button_pressed
signal_button_pressed        :: godot.xr_controller3d_signal_button_pressed
signal_button_released       :: godot.xr_controller3d_signal_button_released
signal_input_float_changed   :: godot.xr_controller3d_signal_input_float_changed
signal_input_vector2_changed :: godot.xr_controller3d_signal_input_vector2_changed
signal_profile_changed       :: godot.xr_controller3d_signal_profile_changed
