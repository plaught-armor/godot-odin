// Short names for the CollisionPolygon2D procs of package godot: `collision_polygon_2d.get_build_mode(...)` is
// `godot.collision_polygon2d_get_build_mode(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package collision_polygon_2d

import "../../godot"

CollisionPolygon2D :: godot.CollisionPolygon2D

get_build_mode                  :: godot.collision_polygon2d_get_build_mode
get_one_way_collision_direction :: godot.collision_polygon2d_get_one_way_collision_direction
get_one_way_collision_margin    :: godot.collision_polygon2d_get_one_way_collision_margin
get_polygon                     :: godot.collision_polygon2d_get_polygon
is_disabled                     :: godot.collision_polygon2d_is_disabled
is_one_way_collision_enabled    :: godot.collision_polygon2d_is_one_way_collision_enabled
set_build_mode                  :: godot.collision_polygon2d_set_build_mode
set_disabled                    :: godot.collision_polygon2d_set_disabled
set_one_way_collision           :: godot.collision_polygon2d_set_one_way_collision
set_one_way_collision_direction :: godot.collision_polygon2d_set_one_way_collision_direction
set_one_way_collision_margin    :: godot.collision_polygon2d_set_one_way_collision_margin
set_polygon                     :: godot.collision_polygon2d_set_polygon
