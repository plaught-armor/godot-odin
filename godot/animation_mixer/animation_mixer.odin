// Short names for the AnimationMixer procs of package godot: `animation_mixer.add_animation_library(...)` is
// `godot.animation_mixer_add_animation_library(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package animation_mixer

import "../../godot"

AnimationMixer :: godot.AnimationMixer

add_animation_library                :: godot.animation_mixer_add_animation_library
advance                              :: godot.animation_mixer_advance
capture                              :: godot.animation_mixer_capture
clear_caches                         :: godot.animation_mixer_clear_caches
find_animation                       :: godot.animation_mixer_find_animation
find_animation_library               :: godot.animation_mixer_find_animation_library
get_animation                        :: godot.animation_mixer_get_animation
get_animation_library                :: godot.animation_mixer_get_animation_library
get_animation_library_list           :: godot.animation_mixer_get_animation_library_list
get_animation_list                   :: godot.animation_mixer_get_animation_list
get_audio_max_polyphony              :: godot.animation_mixer_get_audio_max_polyphony
get_callback_mode_discrete           :: godot.animation_mixer_get_callback_mode_discrete
get_callback_mode_method             :: godot.animation_mixer_get_callback_mode_method
get_callback_mode_process            :: godot.animation_mixer_get_callback_mode_process
get_root_motion_position             :: godot.animation_mixer_get_root_motion_position
get_root_motion_position_accumulator :: godot.animation_mixer_get_root_motion_position_accumulator
get_root_motion_rotation             :: godot.animation_mixer_get_root_motion_rotation
get_root_motion_rotation_accumulator :: godot.animation_mixer_get_root_motion_rotation_accumulator
get_root_motion_scale                :: godot.animation_mixer_get_root_motion_scale
get_root_motion_scale_accumulator    :: godot.animation_mixer_get_root_motion_scale_accumulator
get_root_motion_track                :: godot.animation_mixer_get_root_motion_track
get_root_node                        :: godot.animation_mixer_get_root_node
has_animation                        :: godot.animation_mixer_has_animation
has_animation_library                :: godot.animation_mixer_has_animation_library
is_active                            :: godot.animation_mixer_is_active
is_deterministic                     :: godot.animation_mixer_is_deterministic
is_reset_on_save_enabled             :: godot.animation_mixer_is_reset_on_save_enabled
is_root_motion_local                 :: godot.animation_mixer_is_root_motion_local
remove_animation_library             :: godot.animation_mixer_remove_animation_library
rename_animation_library             :: godot.animation_mixer_rename_animation_library
set_active                           :: godot.animation_mixer_set_active
set_audio_max_polyphony              :: godot.animation_mixer_set_audio_max_polyphony
set_callback_mode_discrete           :: godot.animation_mixer_set_callback_mode_discrete
set_callback_mode_method             :: godot.animation_mixer_set_callback_mode_method
set_callback_mode_process            :: godot.animation_mixer_set_callback_mode_process
set_deterministic                    :: godot.animation_mixer_set_deterministic
set_reset_on_save_enabled            :: godot.animation_mixer_set_reset_on_save_enabled
set_root_motion_local                :: godot.animation_mixer_set_root_motion_local
set_root_motion_track                :: godot.animation_mixer_set_root_motion_track
set_root_node                        :: godot.animation_mixer_set_root_node
signal_animation_finished            :: godot.animation_mixer_signal_animation_finished
signal_animation_libraries_updated   :: godot.animation_mixer_signal_animation_libraries_updated
signal_animation_list_changed        :: godot.animation_mixer_signal_animation_list_changed
signal_animation_started             :: godot.animation_mixer_signal_animation_started
signal_caches_cleared                :: godot.animation_mixer_signal_caches_cleared
signal_mixer_applied                 :: godot.animation_mixer_signal_mixer_applied
signal_mixer_updated                 :: godot.animation_mixer_signal_mixer_updated
