// Short names for the Joint3D procs of package godot: `joint_3d.get_exclude_nodes_from_collision(...)` is
// `godot.joint3d_get_exclude_nodes_from_collision(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package joint_3d

import "../../godot"

Joint3D :: godot.Joint3D

get_exclude_nodes_from_collision :: godot.joint3d_get_exclude_nodes_from_collision
get_node_a                       :: godot.joint3d_get_node_a
get_node_b                       :: godot.joint3d_get_node_b
get_rid                          :: godot.joint3d_get_rid
get_solver_priority              :: godot.joint3d_get_solver_priority
set_exclude_nodes_from_collision :: godot.joint3d_set_exclude_nodes_from_collision
set_node_a                       :: godot.joint3d_set_node_a
set_node_b                       :: godot.joint3d_set_node_b
set_solver_priority              :: godot.joint3d_set_solver_priority
