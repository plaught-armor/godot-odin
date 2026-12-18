// Short names for the AnimationPlayer procs of package godot: `animation_player.animation_get_next(...)` is
// `godot.animation_player_animation_get_next(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package animation_player

import "../../godot"

AnimationPlayer :: godot.AnimationPlayer

animation_get_next                  :: godot.animation_player_animation_get_next
animation_set_next                  :: godot.animation_player_animation_set_next
clear_queue                         :: godot.animation_player_clear_queue
get_assigned_animation              :: godot.animation_player_get_assigned_animation
get_auto_capture_duration           :: godot.animation_player_get_auto_capture_duration
get_auto_capture_ease_type          :: godot.animation_player_get_auto_capture_ease_type
get_auto_capture_transition_type    :: godot.animation_player_get_auto_capture_transition_type
get_autoplay                        :: godot.animation_player_get_autoplay
get_blend_time                      :: godot.animation_player_get_blend_time
get_current_animation               :: godot.animation_player_get_current_animation
get_current_animation_length        :: godot.animation_player_get_current_animation_length
get_current_animation_position      :: godot.animation_player_get_current_animation_position
get_default_blend_time              :: godot.animation_player_get_default_blend_time
get_method_call_mode                :: godot.animation_player_get_method_call_mode
get_playing_speed                   :: godot.animation_player_get_playing_speed
get_process_callback                :: godot.animation_player_get_process_callback
get_queue                           :: godot.animation_player_get_queue
get_root                            :: godot.animation_player_get_root
get_section_end_time                :: godot.animation_player_get_section_end_time
get_section_start_time              :: godot.animation_player_get_section_start_time
get_speed_scale                     :: godot.animation_player_get_speed_scale
has_section                         :: godot.animation_player_has_section
is_animation_active                 :: godot.animation_player_is_animation_active
is_auto_capture                     :: godot.animation_player_is_auto_capture
is_clear_cache_on_stop_enabled      :: godot.animation_player_is_clear_cache_on_stop_enabled
is_movie_quit_on_finish_enabled     :: godot.animation_player_is_movie_quit_on_finish_enabled
is_playing                          :: godot.animation_player_is_playing
pause                               :: godot.animation_player_pause
play                                :: godot.animation_player_play
play_backwards                      :: godot.animation_player_play_backwards
play_section                        :: godot.animation_player_play_section
play_section_backwards              :: godot.animation_player_play_section_backwards
play_section_with_markers           :: godot.animation_player_play_section_with_markers
play_section_with_markers_backwards :: godot.animation_player_play_section_with_markers_backwards
play_with_capture                   :: godot.animation_player_play_with_capture
queue                               :: godot.animation_player_queue
reset_section                       :: godot.animation_player_reset_section
seek                                :: godot.animation_player_seek
set_assigned_animation              :: godot.animation_player_set_assigned_animation
set_auto_capture                    :: godot.animation_player_set_auto_capture
set_auto_capture_duration           :: godot.animation_player_set_auto_capture_duration
set_auto_capture_ease_type          :: godot.animation_player_set_auto_capture_ease_type
set_auto_capture_transition_type    :: godot.animation_player_set_auto_capture_transition_type
set_autoplay                        :: godot.animation_player_set_autoplay
set_blend_time                      :: godot.animation_player_set_blend_time
set_clear_cache_on_stop_enabled     :: godot.animation_player_set_clear_cache_on_stop_enabled
set_current_animation               :: godot.animation_player_set_current_animation
set_default_blend_time              :: godot.animation_player_set_default_blend_time
set_method_call_mode                :: godot.animation_player_set_method_call_mode
set_movie_quit_on_finish_enabled    :: godot.animation_player_set_movie_quit_on_finish_enabled
set_process_callback                :: godot.animation_player_set_process_callback
set_root                            :: godot.animation_player_set_root
set_section                         :: godot.animation_player_set_section
set_section_with_markers            :: godot.animation_player_set_section_with_markers
set_speed_scale                     :: godot.animation_player_set_speed_scale
signal_animation_changed            :: godot.animation_player_signal_animation_changed
signal_current_animation_changed    :: godot.animation_player_signal_current_animation_changed
stop                                :: godot.animation_player_stop
