// Short names for the Expression procs of package godot: `expression.execute(...)` is
// `godot.expression_execute(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package expression

import "../../godot"

Expression :: godot.Expression

execute            :: godot.expression_execute
get_error_text     :: godot.expression_get_error_text
has_execute_failed :: godot.expression_has_execute_failed
parse              :: godot.expression_parse
