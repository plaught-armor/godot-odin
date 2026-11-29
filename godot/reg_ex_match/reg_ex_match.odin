// Short names for the RegExMatch procs of package godot: `reg_ex_match.get_end(...)` is
// `godot.reg_ex_match_get_end(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package reg_ex_match

import "../../godot"

RegExMatch :: godot.RegExMatch

get_end         :: godot.reg_ex_match_get_end
get_group_count :: godot.reg_ex_match_get_group_count
get_names       :: godot.reg_ex_match_get_names
get_start       :: godot.reg_ex_match_get_start
get_string      :: godot.reg_ex_match_get_string
get_strings     :: godot.reg_ex_match_get_strings
get_subject     :: godot.reg_ex_match_get_subject
