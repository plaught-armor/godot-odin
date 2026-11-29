// Short names for the Engine procs of package godot: `engine.capture_script_backtraces(...)` is
// `godot.engine_capture_script_backtraces(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package engine

import "../../godot"

Engine :: godot.Engine

singleton                          :: godot.engine_singleton

capture_script_backtraces          :: godot.engine_capture_script_backtraces
get_architecture_name              :: godot.engine_get_architecture_name
get_author_info                    :: godot.engine_get_author_info
get_copyright_info                 :: godot.engine_get_copyright_info
get_donor_info                     :: godot.engine_get_donor_info
get_frames_drawn                   :: godot.engine_get_frames_drawn
get_frames_per_second              :: godot.engine_get_frames_per_second
get_license_info                   :: godot.engine_get_license_info
get_license_text                   :: godot.engine_get_license_text
get_main_loop                      :: godot.engine_get_main_loop
get_max_fps                        :: godot.engine_get_max_fps
get_max_physics_steps_per_frame    :: godot.engine_get_max_physics_steps_per_frame
get_physics_frames                 :: godot.engine_get_physics_frames
get_physics_interpolation_fraction :: godot.engine_get_physics_interpolation_fraction
get_physics_jitter_fix             :: godot.engine_get_physics_jitter_fix
get_physics_ticks_per_second       :: godot.engine_get_physics_ticks_per_second
get_process_frames                 :: godot.engine_get_process_frames
get_script_language                :: godot.engine_get_script_language
get_script_language_count          :: godot.engine_get_script_language_count
get_singleton                      :: godot.engine_get_singleton
get_singleton_list                 :: godot.engine_get_singleton_list
get_time_scale                     :: godot.engine_get_time_scale
get_version_info                   :: godot.engine_get_version_info
get_write_movie_path               :: godot.engine_get_write_movie_path
has_singleton                      :: godot.engine_has_singleton
is_editor_hint                     :: godot.engine_is_editor_hint
is_embedded_in_editor              :: godot.engine_is_embedded_in_editor
is_in_physics_frame                :: godot.engine_is_in_physics_frame
is_printing_error_messages         :: godot.engine_is_printing_error_messages
is_printing_to_stdout              :: godot.engine_is_printing_to_stdout
register_script_language           :: godot.engine_register_script_language
register_singleton                 :: godot.engine_register_singleton
set_max_fps                        :: godot.engine_set_max_fps
set_max_physics_steps_per_frame    :: godot.engine_set_max_physics_steps_per_frame
set_physics_jitter_fix             :: godot.engine_set_physics_jitter_fix
set_physics_ticks_per_second       :: godot.engine_set_physics_ticks_per_second
set_print_error_messages           :: godot.engine_set_print_error_messages
set_print_to_stdout                :: godot.engine_set_print_to_stdout
set_time_scale                     :: godot.engine_set_time_scale
unregister_script_language         :: godot.engine_unregister_script_language
unregister_singleton               :: godot.engine_unregister_singleton
