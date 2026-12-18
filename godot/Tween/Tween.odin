// Short names for the Tween procs of package godot: `Tween.bind_node(...)` is
// `godot.tween_bind_node(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package Tween

import "../../godot"

Tween :: godot.Tween

bind_node              :: godot.tween_bind_node
chain                  :: godot.tween_chain
custom_step            :: godot.tween_custom_step
get_loops_left         :: godot.tween_get_loops_left
get_total_elapsed_time :: godot.tween_get_total_elapsed_time
has_tweeners           :: godot.tween_has_tweeners
interpolate_value      :: godot.tween_interpolate_value
is_running             :: godot.tween_is_running
is_valid               :: godot.tween_is_valid
kill                   :: godot.tween_kill
parallel               :: godot.tween_parallel
pause                  :: godot.tween_pause
play                   :: godot.tween_play
set_ease               :: godot.tween_set_ease
set_ignore_time_scale  :: godot.tween_set_ignore_time_scale
set_loops              :: godot.tween_set_loops
set_parallel           :: godot.tween_set_parallel
set_pause_mode         :: godot.tween_set_pause_mode
set_process_mode       :: godot.tween_set_process_mode
set_speed_scale        :: godot.tween_set_speed_scale
set_trans              :: godot.tween_set_trans
signal_finished        :: godot.tween_signal_finished
signal_loop_finished   :: godot.tween_signal_loop_finished
signal_step_finished   :: godot.tween_signal_step_finished
stop                   :: godot.tween_stop
tween_await            :: godot.tween_tween_await
tween_callback         :: godot.tween_tween_callback
tween_interval         :: godot.tween_tween_interval
tween_method           :: godot.tween_tween_method
tween_property         :: godot.tween_tween_property
tween_subtween         :: godot.tween_tween_subtween
