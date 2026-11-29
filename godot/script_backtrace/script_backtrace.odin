// Short names for the ScriptBacktrace procs of package godot: `script_backtrace.format(...)` is
// `godot.script_backtrace_format(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package script_backtrace

import "../../godot"

ScriptBacktrace :: godot.ScriptBacktrace

format                    :: godot.script_backtrace_format
get_frame_count           :: godot.script_backtrace_get_frame_count
get_frame_file            :: godot.script_backtrace_get_frame_file
get_frame_function        :: godot.script_backtrace_get_frame_function
get_frame_line            :: godot.script_backtrace_get_frame_line
get_global_variable_count :: godot.script_backtrace_get_global_variable_count
get_global_variable_name  :: godot.script_backtrace_get_global_variable_name
get_global_variable_value :: godot.script_backtrace_get_global_variable_value
get_language_name         :: godot.script_backtrace_get_language_name
get_local_variable_count  :: godot.script_backtrace_get_local_variable_count
get_local_variable_name   :: godot.script_backtrace_get_local_variable_name
get_local_variable_value  :: godot.script_backtrace_get_local_variable_value
get_member_variable_count :: godot.script_backtrace_get_member_variable_count
get_member_variable_name  :: godot.script_backtrace_get_member_variable_name
get_member_variable_value :: godot.script_backtrace_get_member_variable_value
is_empty                  :: godot.script_backtrace_is_empty
