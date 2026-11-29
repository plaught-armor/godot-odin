// Short names for the SpringArm3D procs of package godot: `spring_arm_3d.set_shape(...)` is
// `godot.spring_arm3d_set_shape(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package spring_arm_3d

import "../../godot"

SpringArm3D :: godot.SpringArm3D

add_excluded_object    :: godot.spring_arm3d_add_excluded_object
clear_excluded_objects :: godot.spring_arm3d_clear_excluded_objects
get_collision_mask     :: godot.spring_arm3d_get_collision_mask
get_hit_length         :: godot.spring_arm3d_get_hit_length
get_length             :: godot.spring_arm3d_get_length
get_margin             :: godot.spring_arm3d_get_margin
get_shape              :: godot.spring_arm3d_get_shape
remove_excluded_object :: godot.spring_arm3d_remove_excluded_object
set_collision_mask     :: godot.spring_arm3d_set_collision_mask
set_length             :: godot.spring_arm3d_set_length
set_margin             :: godot.spring_arm3d_set_margin
set_shape              :: godot.spring_arm3d_set_shape
