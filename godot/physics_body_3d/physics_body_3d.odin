// Short names for the PhysicsBody3D procs of package godot: `physics_body_3d.add_collision_exception_with(...)` is
// `godot.physics_body3d_add_collision_exception_with(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package physics_body_3d

import "../../godot"

PhysicsBody3D :: godot.PhysicsBody3D

add_collision_exception_with    :: godot.physics_body3d_add_collision_exception_with
get_axis_lock                   :: godot.physics_body3d_get_axis_lock
get_collision_exceptions        :: godot.physics_body3d_get_collision_exceptions
get_gravity                     :: godot.physics_body3d_get_gravity
move_and_collide                :: godot.physics_body3d_move_and_collide
remove_collision_exception_with :: godot.physics_body3d_remove_collision_exception_with
set_axis_lock                   :: godot.physics_body3d_set_axis_lock
test_move                       :: godot.physics_body3d_test_move
