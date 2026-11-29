// Short names for the EngineDebugger procs of package godot: `engine_debugger.clear_breakpoints(...)` is
// `godot.engine_debugger_clear_breakpoints(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package engine_debugger

import "../../godot"

EngineDebugger :: godot.EngineDebugger

singleton                  :: godot.engine_debugger_singleton

clear_breakpoints          :: godot.engine_debugger_clear_breakpoints
debug                      :: godot.engine_debugger_debug
get_depth                  :: godot.engine_debugger_get_depth
get_lines_left             :: godot.engine_debugger_get_lines_left
has_capture                :: godot.engine_debugger_has_capture
has_profiler               :: godot.engine_debugger_has_profiler
insert_breakpoint          :: godot.engine_debugger_insert_breakpoint
is_active                  :: godot.engine_debugger_is_active
is_breakpoint              :: godot.engine_debugger_is_breakpoint
is_profiling               :: godot.engine_debugger_is_profiling
is_skipping_breakpoints    :: godot.engine_debugger_is_skipping_breakpoints
line_poll                  :: godot.engine_debugger_line_poll
profiler_add_frame_data    :: godot.engine_debugger_profiler_add_frame_data
profiler_enable            :: godot.engine_debugger_profiler_enable
register_message_capture   :: godot.engine_debugger_register_message_capture
register_profiler          :: godot.engine_debugger_register_profiler
remove_breakpoint          :: godot.engine_debugger_remove_breakpoint
script_debug               :: godot.engine_debugger_script_debug
send_message               :: godot.engine_debugger_send_message
set_depth                  :: godot.engine_debugger_set_depth
set_lines_left             :: godot.engine_debugger_set_lines_left
unregister_message_capture :: godot.engine_debugger_unregister_message_capture
unregister_profiler        :: godot.engine_debugger_unregister_profiler
