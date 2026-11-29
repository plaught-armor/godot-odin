// Short names for the RegEx procs of package godot: `reg_ex.clear(...)` is
// `godot.reg_ex_clear(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package reg_ex

import "../../godot"

RegEx :: godot.RegEx

clear              :: godot.reg_ex_clear
compile            :: godot.reg_ex_compile
create_from_string :: godot.reg_ex_create_from_string
get_group_count    :: godot.reg_ex_get_group_count
get_names          :: godot.reg_ex_get_names
get_pattern        :: godot.reg_ex_get_pattern
is_valid           :: godot.reg_ex_is_valid
search             :: godot.reg_ex_search
search_all         :: godot.reg_ex_search_all
sub                :: godot.reg_ex_sub
