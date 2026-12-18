// Short names for the CollisionShape2D procs of package godot: `CollisionShape2D.set_shape(...)` is
// `godot.collision_shape2d_set_shape(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package CollisionShape2D

import "../../godot"

CollisionShape2D :: godot.CollisionShape2D

get_debug_color                 :: godot.collision_shape2d_get_debug_color
get_one_way_collision_direction :: godot.collision_shape2d_get_one_way_collision_direction
get_one_way_collision_margin    :: godot.collision_shape2d_get_one_way_collision_margin
get_shape                       :: godot.collision_shape2d_get_shape
is_disabled                     :: godot.collision_shape2d_is_disabled
is_one_way_collision_enabled    :: godot.collision_shape2d_is_one_way_collision_enabled
set_debug_color                 :: godot.collision_shape2d_set_debug_color
set_disabled                    :: godot.collision_shape2d_set_disabled
set_one_way_collision           :: godot.collision_shape2d_set_one_way_collision
set_one_way_collision_direction :: godot.collision_shape2d_set_one_way_collision_direction
set_one_way_collision_margin    :: godot.collision_shape2d_set_one_way_collision_margin
set_shape                       :: godot.collision_shape2d_set_shape
