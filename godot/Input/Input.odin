// Short names for the Input procs of package godot: `Input.action_press(...)` is
// `godot.input_action_press(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package Input

import "../../godot"

Input :: godot.Input

singleton                                       :: godot.input_singleton

action_press                                    :: godot.input_action_press
action_release                                  :: godot.input_action_release
add_joy_mapping                                 :: godot.input_add_joy_mapping
clear_joy_motion_sensors_calibration            :: godot.input_clear_joy_motion_sensors_calibration
flush_buffered_events                           :: godot.input_flush_buffered_events
get_accelerometer                               :: godot.input_get_accelerometer
get_action_raw_strength                         :: godot.input_get_action_raw_strength
get_action_strength                             :: godot.input_get_action_strength
get_axis                                        :: godot.input_get_axis
get_connected_joypads                           :: godot.input_get_connected_joypads
get_current_cursor_shape                        :: godot.input_get_current_cursor_shape
get_device_orientation                          :: godot.input_get_device_orientation
get_gravity                                     :: godot.input_get_gravity
get_gyroscope                                   :: godot.input_get_gyroscope
get_joy_accelerometer                           :: godot.input_get_joy_accelerometer
get_joy_axis                                    :: godot.input_get_joy_axis
get_joy_gravity                                 :: godot.input_get_joy_gravity
get_joy_guid                                    :: godot.input_get_joy_guid
get_joy_gyroscope                               :: godot.input_get_joy_gyroscope
get_joy_info                                    :: godot.input_get_joy_info
get_joy_motion_sensors_calibration              :: godot.input_get_joy_motion_sensors_calibration
get_joy_motion_sensors_rate                     :: godot.input_get_joy_motion_sensors_rate
get_joy_name                                    :: godot.input_get_joy_name
get_joy_num_touchpads                           :: godot.input_get_joy_num_touchpads
get_joy_touchpad_finger_position                :: godot.input_get_joy_touchpad_finger_position
get_joy_touchpad_finger_pressure                :: godot.input_get_joy_touchpad_finger_pressure
get_joy_touchpad_fingers                        :: godot.input_get_joy_touchpad_fingers
get_joy_vibration_duration                      :: godot.input_get_joy_vibration_duration
get_joy_vibration_remaining_duration            :: godot.input_get_joy_vibration_remaining_duration
get_joy_vibration_strength                      :: godot.input_get_joy_vibration_strength
get_last_mouse_screen_velocity                  :: godot.input_get_last_mouse_screen_velocity
get_last_mouse_velocity                         :: godot.input_get_last_mouse_velocity
get_magnetometer                                :: godot.input_get_magnetometer
get_mouse_button_mask                           :: godot.input_get_mouse_button_mask
get_mouse_mode                                  :: godot.input_get_mouse_mode
get_vector                                      :: godot.input_get_vector
has_joy_light                                   :: godot.input_has_joy_light
has_joy_motion_sensors                          :: godot.input_has_joy_motion_sensors
has_joy_vibration                               :: godot.input_has_joy_vibration
is_action_just_pressed                          :: godot.input_is_action_just_pressed
is_action_just_pressed_by_event                 :: godot.input_is_action_just_pressed_by_event
is_action_just_released                         :: godot.input_is_action_just_released
is_action_just_released_by_event                :: godot.input_is_action_just_released_by_event
is_action_pressed                               :: godot.input_is_action_pressed
is_anything_pressed                             :: godot.input_is_anything_pressed
is_emulating_mouse_from_touch                   :: godot.input_is_emulating_mouse_from_touch
is_emulating_touch_from_mouse                   :: godot.input_is_emulating_touch_from_mouse
is_ignoring_joypad_on_unfocused_application     :: godot.input_is_ignoring_joypad_on_unfocused_application
is_joy_button_pressed                           :: godot.input_is_joy_button_pressed
is_joy_known                                    :: godot.input_is_joy_known
is_joy_motion_sensors_auto_calibration_enabled  :: godot.input_is_joy_motion_sensors_auto_calibration_enabled
is_joy_motion_sensors_calibrated                :: godot.input_is_joy_motion_sensors_calibrated
is_joy_motion_sensors_calibrating               :: godot.input_is_joy_motion_sensors_calibrating
is_joy_motion_sensors_enabled                   :: godot.input_is_joy_motion_sensors_enabled
is_joy_vibrating                                :: godot.input_is_joy_vibrating
is_key_label_pressed                            :: godot.input_is_key_label_pressed
is_key_pressed                                  :: godot.input_is_key_pressed
is_mouse_button_pressed                         :: godot.input_is_mouse_button_pressed
is_physical_key_pressed                         :: godot.input_is_physical_key_pressed
is_using_accumulated_input                      :: godot.input_is_using_accumulated_input
parse_input_event                               :: godot.input_parse_input_event
remove_joy_mapping                              :: godot.input_remove_joy_mapping
set_accelerometer                               :: godot.input_set_accelerometer
set_custom_mouse_cursor                         :: godot.input_set_custom_mouse_cursor
set_default_cursor_shape                        :: godot.input_set_default_cursor_shape
set_device_orientation                          :: godot.input_set_device_orientation
set_emulate_mouse_from_touch                    :: godot.input_set_emulate_mouse_from_touch
set_emulate_touch_from_mouse                    :: godot.input_set_emulate_touch_from_mouse
set_gravity                                     :: godot.input_set_gravity
set_gyroscope                                   :: godot.input_set_gyroscope
set_ignore_joypad_on_unfocused_application      :: godot.input_set_ignore_joypad_on_unfocused_application
set_joy_light                                   :: godot.input_set_joy_light
set_joy_motion_sensors_auto_calibration_enabled :: godot.input_set_joy_motion_sensors_auto_calibration_enabled
set_joy_motion_sensors_calibration              :: godot.input_set_joy_motion_sensors_calibration
set_joy_motion_sensors_enabled                  :: godot.input_set_joy_motion_sensors_enabled
set_magnetometer                                :: godot.input_set_magnetometer
set_mouse_mode                                  :: godot.input_set_mouse_mode
set_use_accumulated_input                       :: godot.input_set_use_accumulated_input
should_ignore_device                            :: godot.input_should_ignore_device
signal_joy_connection_changed                   :: godot.input_signal_joy_connection_changed
start_joy_motion_sensors_calibration            :: godot.input_start_joy_motion_sensors_calibration
start_joy_vibration                             :: godot.input_start_joy_vibration
stop_joy_motion_sensors_calibration             :: godot.input_stop_joy_motion_sensors_calibration
stop_joy_vibration                              :: godot.input_stop_joy_vibration
vibrate_handheld                                :: godot.input_vibrate_handheld
warp_mouse                                      :: godot.input_warp_mouse
