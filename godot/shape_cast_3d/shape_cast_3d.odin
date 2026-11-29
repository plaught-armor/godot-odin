// Short names for the ShapeCast3D procs of package godot: `shape_cast_3d.set_shape(...)` is
// `godot.shape_cast3d_set_shape(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package shape_cast_3d

import "../../godot"

ShapeCast3D :: godot.ShapeCast3D

add_exception                         :: godot.shape_cast3d_add_exception
add_exception_rid                     :: godot.shape_cast3d_add_exception_rid
clear_exceptions                      :: godot.shape_cast3d_clear_exceptions
force_shapecast_update                :: godot.shape_cast3d_force_shapecast_update
get_closest_collision_safe_fraction   :: godot.shape_cast3d_get_closest_collision_safe_fraction
get_closest_collision_unsafe_fraction :: godot.shape_cast3d_get_closest_collision_unsafe_fraction
get_collider                          :: godot.shape_cast3d_get_collider
get_collider_rid                      :: godot.shape_cast3d_get_collider_rid
get_collider_shape                    :: godot.shape_cast3d_get_collider_shape
get_collision_count                   :: godot.shape_cast3d_get_collision_count
get_collision_mask                    :: godot.shape_cast3d_get_collision_mask
get_collision_mask_value              :: godot.shape_cast3d_get_collision_mask_value
get_collision_normal                  :: godot.shape_cast3d_get_collision_normal
get_collision_point                   :: godot.shape_cast3d_get_collision_point
get_collision_result                  :: godot.shape_cast3d_get_collision_result
get_debug_shape_custom_color          :: godot.shape_cast3d_get_debug_shape_custom_color
get_exclude_parent_body               :: godot.shape_cast3d_get_exclude_parent_body
get_margin                            :: godot.shape_cast3d_get_margin
get_max_results                       :: godot.shape_cast3d_get_max_results
get_shape                             :: godot.shape_cast3d_get_shape
get_target_position                   :: godot.shape_cast3d_get_target_position
is_collide_with_areas_enabled         :: godot.shape_cast3d_is_collide_with_areas_enabled
is_collide_with_bodies_enabled        :: godot.shape_cast3d_is_collide_with_bodies_enabled
is_colliding                          :: godot.shape_cast3d_is_colliding
is_enabled                            :: godot.shape_cast3d_is_enabled
remove_exception                      :: godot.shape_cast3d_remove_exception
remove_exception_rid                  :: godot.shape_cast3d_remove_exception_rid
resource_changed                      :: godot.shape_cast3d_resource_changed
set_collide_with_areas                :: godot.shape_cast3d_set_collide_with_areas
set_collide_with_bodies               :: godot.shape_cast3d_set_collide_with_bodies
set_collision_mask                    :: godot.shape_cast3d_set_collision_mask
set_collision_mask_value              :: godot.shape_cast3d_set_collision_mask_value
set_debug_shape_custom_color          :: godot.shape_cast3d_set_debug_shape_custom_color
set_enabled                           :: godot.shape_cast3d_set_enabled
set_exclude_parent_body               :: godot.shape_cast3d_set_exclude_parent_body
set_margin                            :: godot.shape_cast3d_set_margin
set_max_results                       :: godot.shape_cast3d_set_max_results
set_shape                             :: godot.shape_cast3d_set_shape
set_target_position                   :: godot.shape_cast3d_set_target_position
