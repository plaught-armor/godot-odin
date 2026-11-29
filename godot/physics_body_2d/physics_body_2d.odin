// Short names for the PhysicsBody2D procs of package godot: `physics_body_2d.add_collision_exception_with(...)` is
// `godot.physics_body2d_add_collision_exception_with(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package physics_body_2d

import "../../godot"

PhysicsBody2D :: godot.PhysicsBody2D

add_collision_exception_with    :: godot.physics_body2d_add_collision_exception_with
get_collision_exceptions        :: godot.physics_body2d_get_collision_exceptions
get_gravity                     :: godot.physics_body2d_get_gravity
move_and_collide                :: godot.physics_body2d_move_and_collide
remove_collision_exception_with :: godot.physics_body2d_remove_collision_exception_with
test_move                       :: godot.physics_body2d_test_move
