// Short names for the RayCast3D procs of package godot: `ray_cast_3d.add_exception(...)` is
// `godot.ray_cast3d_add_exception(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package ray_cast_3d

import "../../godot"

RayCast3D :: godot.RayCast3D

add_exception                  :: godot.ray_cast3d_add_exception
add_exception_rid              :: godot.ray_cast3d_add_exception_rid
clear_exceptions               :: godot.ray_cast3d_clear_exceptions
force_raycast_update           :: godot.ray_cast3d_force_raycast_update
get_collider                   :: godot.ray_cast3d_get_collider
get_collider_rid               :: godot.ray_cast3d_get_collider_rid
get_collider_shape             :: godot.ray_cast3d_get_collider_shape
get_collision_face_index       :: godot.ray_cast3d_get_collision_face_index
get_collision_mask             :: godot.ray_cast3d_get_collision_mask
get_collision_mask_value       :: godot.ray_cast3d_get_collision_mask_value
get_collision_normal           :: godot.ray_cast3d_get_collision_normal
get_collision_point            :: godot.ray_cast3d_get_collision_point
get_debug_shape_custom_color   :: godot.ray_cast3d_get_debug_shape_custom_color
get_debug_shape_thickness      :: godot.ray_cast3d_get_debug_shape_thickness
get_exclude_parent_body        :: godot.ray_cast3d_get_exclude_parent_body
get_target_position            :: godot.ray_cast3d_get_target_position
is_collide_with_areas_enabled  :: godot.ray_cast3d_is_collide_with_areas_enabled
is_collide_with_bodies_enabled :: godot.ray_cast3d_is_collide_with_bodies_enabled
is_colliding                   :: godot.ray_cast3d_is_colliding
is_enabled                     :: godot.ray_cast3d_is_enabled
is_hit_back_faces_enabled      :: godot.ray_cast3d_is_hit_back_faces_enabled
is_hit_from_inside_enabled     :: godot.ray_cast3d_is_hit_from_inside_enabled
remove_exception               :: godot.ray_cast3d_remove_exception
remove_exception_rid           :: godot.ray_cast3d_remove_exception_rid
set_collide_with_areas         :: godot.ray_cast3d_set_collide_with_areas
set_collide_with_bodies        :: godot.ray_cast3d_set_collide_with_bodies
set_collision_mask             :: godot.ray_cast3d_set_collision_mask
set_collision_mask_value       :: godot.ray_cast3d_set_collision_mask_value
set_debug_shape_custom_color   :: godot.ray_cast3d_set_debug_shape_custom_color
set_debug_shape_thickness      :: godot.ray_cast3d_set_debug_shape_thickness
set_enabled                    :: godot.ray_cast3d_set_enabled
set_exclude_parent_body        :: godot.ray_cast3d_set_exclude_parent_body
set_hit_back_faces             :: godot.ray_cast3d_set_hit_back_faces
set_hit_from_inside            :: godot.ray_cast3d_set_hit_from_inside
set_target_position            :: godot.ray_cast3d_set_target_position
