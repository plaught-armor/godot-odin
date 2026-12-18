// Short names for the Timer procs of package godot: `timer.get_time_left(...)` is
// `godot.timer_get_time_left(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package timer

import "../../godot"

Timer :: godot.Timer

get_time_left              :: godot.timer_get_time_left
get_timer_process_callback :: godot.timer_get_timer_process_callback
get_wait_time              :: godot.timer_get_wait_time
has_autostart              :: godot.timer_has_autostart
is_ignoring_time_scale     :: godot.timer_is_ignoring_time_scale
is_one_shot                :: godot.timer_is_one_shot
is_paused                  :: godot.timer_is_paused
is_stopped                 :: godot.timer_is_stopped
set_autostart              :: godot.timer_set_autostart
set_ignore_time_scale      :: godot.timer_set_ignore_time_scale
set_one_shot               :: godot.timer_set_one_shot
set_paused                 :: godot.timer_set_paused
set_timer_process_callback :: godot.timer_set_timer_process_callback
set_wait_time              :: godot.timer_set_wait_time
signal_timeout             :: godot.timer_signal_timeout
start                      :: godot.timer_start
stop                       :: godot.timer_stop
