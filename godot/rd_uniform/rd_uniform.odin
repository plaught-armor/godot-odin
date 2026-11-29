// Short names for the RDUniform procs of package godot: `rd_uniform.add_id(...)` is
// `godot.rd_uniform_add_id(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package rd_uniform

import "../../godot"

RDUniform :: godot.RDUniform

add_id           :: godot.rd_uniform_add_id
clear_ids        :: godot.rd_uniform_clear_ids
get_binding      :: godot.rd_uniform_get_binding
get_ids          :: godot.rd_uniform_get_ids
get_uniform_type :: godot.rd_uniform_get_uniform_type
set_binding      :: godot.rd_uniform_set_binding
set_uniform_type :: godot.rd_uniform_set_uniform_type
