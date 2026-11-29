// Short names for the Thread procs of package godot: `Thread.get_id(...)` is
// `godot.thread_get_id(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package Thread

import "../../godot"

Thread :: godot.Thread

get_id                           :: godot.thread_get_id
is_alive                         :: godot.thread_is_alive
is_main_thread                   :: godot.thread_is_main_thread
is_started                       :: godot.thread_is_started
set_thread_safety_checks_enabled :: godot.thread_set_thread_safety_checks_enabled
start                            :: godot.thread_start
wait_to_finish                   :: godot.thread_wait_to_finish
