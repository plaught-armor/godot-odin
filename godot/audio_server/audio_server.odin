// Short names for the AudioServer procs of package godot: `audio_server.add_bus(...)` is
// `godot.audio_server_add_bus(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package audio_server

import "../../godot"

AudioServer :: godot.AudioServer

singleton                             :: godot.audio_server_singleton

add_bus                               :: godot.audio_server_add_bus
add_bus_effect                        :: godot.audio_server_add_bus_effect
generate_bus_layout                   :: godot.audio_server_generate_bus_layout
get_bus_channels                      :: godot.audio_server_get_bus_channels
get_bus_count                         :: godot.audio_server_get_bus_count
get_bus_effect                        :: godot.audio_server_get_bus_effect
get_bus_effect_count                  :: godot.audio_server_get_bus_effect_count
get_bus_effect_instance               :: godot.audio_server_get_bus_effect_instance
get_bus_index                         :: godot.audio_server_get_bus_index
get_bus_name                          :: godot.audio_server_get_bus_name
get_bus_peak_volume_left_db           :: godot.audio_server_get_bus_peak_volume_left_db
get_bus_peak_volume_right_db          :: godot.audio_server_get_bus_peak_volume_right_db
get_bus_send                          :: godot.audio_server_get_bus_send
get_bus_volume_db                     :: godot.audio_server_get_bus_volume_db
get_bus_volume_linear                 :: godot.audio_server_get_bus_volume_linear
get_driver_name                       :: godot.audio_server_get_driver_name
get_input_buffer_length_frames        :: godot.audio_server_get_input_buffer_length_frames
get_input_device                      :: godot.audio_server_get_input_device
get_input_device_list                 :: godot.audio_server_get_input_device_list
get_input_frames                      :: godot.audio_server_get_input_frames
get_input_frames_available            :: godot.audio_server_get_input_frames_available
get_input_mix_rate                    :: godot.audio_server_get_input_mix_rate
get_mix_rate                          :: godot.audio_server_get_mix_rate
get_output_device                     :: godot.audio_server_get_output_device
get_output_device_list                :: godot.audio_server_get_output_device_list
get_output_latency                    :: godot.audio_server_get_output_latency
get_playback_speed_scale              :: godot.audio_server_get_playback_speed_scale
get_speaker_mode                      :: godot.audio_server_get_speaker_mode
get_time_since_last_mix               :: godot.audio_server_get_time_since_last_mix
get_time_to_next_mix                  :: godot.audio_server_get_time_to_next_mix
is_bus_bypassing_effects              :: godot.audio_server_is_bus_bypassing_effects
is_bus_effect_enabled                 :: godot.audio_server_is_bus_effect_enabled
is_bus_mute                           :: godot.audio_server_is_bus_mute
is_bus_solo                           :: godot.audio_server_is_bus_solo
is_stream_registered_as_sample        :: godot.audio_server_is_stream_registered_as_sample
lock                                  :: godot.audio_server_lock
move_bus                              :: godot.audio_server_move_bus
register_stream_as_sample             :: godot.audio_server_register_stream_as_sample
remove_bus                            :: godot.audio_server_remove_bus
remove_bus_effect                     :: godot.audio_server_remove_bus_effect
set_bus_bypass_effects                :: godot.audio_server_set_bus_bypass_effects
set_bus_count                         :: godot.audio_server_set_bus_count
set_bus_effect_enabled                :: godot.audio_server_set_bus_effect_enabled
set_bus_layout                        :: godot.audio_server_set_bus_layout
set_bus_mute                          :: godot.audio_server_set_bus_mute
set_bus_name                          :: godot.audio_server_set_bus_name
set_bus_send                          :: godot.audio_server_set_bus_send
set_bus_solo                          :: godot.audio_server_set_bus_solo
set_bus_volume_db                     :: godot.audio_server_set_bus_volume_db
set_bus_volume_linear                 :: godot.audio_server_set_bus_volume_linear
set_enable_tagging_used_audio_streams :: godot.audio_server_set_enable_tagging_used_audio_streams
set_input_device                      :: godot.audio_server_set_input_device
set_input_device_active               :: godot.audio_server_set_input_device_active
set_output_device                     :: godot.audio_server_set_output_device
set_playback_speed_scale              :: godot.audio_server_set_playback_speed_scale
signal_bus_layout_changed             :: godot.audio_server_signal_bus_layout_changed
signal_bus_renamed                    :: godot.audio_server_signal_bus_renamed
swap_bus_effects                      :: godot.audio_server_swap_bus_effects
unlock                                :: godot.audio_server_unlock
