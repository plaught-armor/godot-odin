// Short names for the RDHitGroup procs of package godot: `rd_hit_group.get_any_hit_shader(...)` is
// `godot.rd_hit_group_get_any_hit_shader(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package rd_hit_group

import "../../godot"

RDHitGroup :: godot.RDHitGroup

get_any_hit_shader      :: godot.rd_hit_group_get_any_hit_shader
get_closest_hit_shader  :: godot.rd_hit_group_get_closest_hit_shader
get_intersection_shader :: godot.rd_hit_group_get_intersection_shader
set_any_hit_shader      :: godot.rd_hit_group_set_any_hit_shader
set_closest_hit_shader  :: godot.rd_hit_group_set_closest_hit_shader
set_intersection_shader :: godot.rd_hit_group_set_intersection_shader
