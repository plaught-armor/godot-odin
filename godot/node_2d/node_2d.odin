// Short names for the Node2D procs of package godot: `node_2d.apply_scale(...)` is
// `godot.node2d_apply_scale(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package node_2d

import "../../godot"

Node2D :: godot.Node2D

apply_scale                      :: godot.node2d_apply_scale
get_angle_to                     :: godot.node2d_get_angle_to
get_global_position              :: godot.node2d_get_global_position
get_global_rotation              :: godot.node2d_get_global_rotation
get_global_rotation_degrees      :: godot.node2d_get_global_rotation_degrees
get_global_scale                 :: godot.node2d_get_global_scale
get_global_skew                  :: godot.node2d_get_global_skew
get_position                     :: godot.node2d_get_position
get_relative_transform_to_parent :: godot.node2d_get_relative_transform_to_parent
get_rotation                     :: godot.node2d_get_rotation
get_rotation_degrees             :: godot.node2d_get_rotation_degrees
get_scale                        :: godot.node2d_get_scale
get_skew                         :: godot.node2d_get_skew
global_translate                 :: godot.node2d_global_translate
look_at                          :: godot.node2d_look_at
move_local_x                     :: godot.node2d_move_local_x
move_local_y                     :: godot.node2d_move_local_y
rotate                           :: godot.node2d_rotate
set_global_position              :: godot.node2d_set_global_position
set_global_rotation              :: godot.node2d_set_global_rotation
set_global_rotation_degrees      :: godot.node2d_set_global_rotation_degrees
set_global_scale                 :: godot.node2d_set_global_scale
set_global_skew                  :: godot.node2d_set_global_skew
set_global_transform             :: godot.node2d_set_global_transform
set_position                     :: godot.node2d_set_position
set_rotation                     :: godot.node2d_set_rotation
set_rotation_degrees             :: godot.node2d_set_rotation_degrees
set_scale                        :: godot.node2d_set_scale
set_skew                         :: godot.node2d_set_skew
set_transform                    :: godot.node2d_set_transform
to_global                        :: godot.node2d_to_global
to_local                         :: godot.node2d_to_local
translate                        :: godot.node2d_translate
