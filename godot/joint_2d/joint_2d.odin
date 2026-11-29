// Short names for the Joint2D procs of package godot: `joint_2d.get_bias(...)` is
// `godot.joint2d_get_bias(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package joint_2d

import "../../godot"

Joint2D :: godot.Joint2D

get_bias                         :: godot.joint2d_get_bias
get_exclude_nodes_from_collision :: godot.joint2d_get_exclude_nodes_from_collision
get_node_a                       :: godot.joint2d_get_node_a
get_node_b                       :: godot.joint2d_get_node_b
get_rid                          :: godot.joint2d_get_rid
set_bias                         :: godot.joint2d_set_bias
set_exclude_nodes_from_collision :: godot.joint2d_set_exclude_nodes_from_collision
set_node_a                       :: godot.joint2d_set_node_a
set_node_b                       :: godot.joint2d_set_node_b
