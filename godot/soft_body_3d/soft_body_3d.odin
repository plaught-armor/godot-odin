// Short names for the SoftBody3D procs of package godot: `soft_body_3d.add_collision_exception_with(...)` is
// `godot.soft_body3d_add_collision_exception_with(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package soft_body_3d

import "../../godot"

SoftBody3D :: godot.SoftBody3D

add_collision_exception_with    :: godot.soft_body3d_add_collision_exception_with
apply_central_force             :: godot.soft_body3d_apply_central_force
apply_central_impulse           :: godot.soft_body3d_apply_central_impulse
apply_force                     :: godot.soft_body3d_apply_force
apply_impulse                   :: godot.soft_body3d_apply_impulse
get_collision_exceptions        :: godot.soft_body3d_get_collision_exceptions
get_collision_layer             :: godot.soft_body3d_get_collision_layer
get_collision_layer_value       :: godot.soft_body3d_get_collision_layer_value
get_collision_mask              :: godot.soft_body3d_get_collision_mask
get_collision_mask_value        :: godot.soft_body3d_get_collision_mask_value
get_damping_coefficient         :: godot.soft_body3d_get_damping_coefficient
get_disable_mode                :: godot.soft_body3d_get_disable_mode
get_drag_coefficient            :: godot.soft_body3d_get_drag_coefficient
get_linear_stiffness            :: godot.soft_body3d_get_linear_stiffness
get_parent_collision_ignore     :: godot.soft_body3d_get_parent_collision_ignore
get_physics_rid                 :: godot.soft_body3d_get_physics_rid
get_point_count                 :: godot.soft_body3d_get_point_count
get_point_transform             :: godot.soft_body3d_get_point_transform
get_pressure_coefficient        :: godot.soft_body3d_get_pressure_coefficient
get_shrinking_factor            :: godot.soft_body3d_get_shrinking_factor
get_simulation_precision        :: godot.soft_body3d_get_simulation_precision
get_total_mass                  :: godot.soft_body3d_get_total_mass
is_point_pinned                 :: godot.soft_body3d_is_point_pinned
is_ray_pickable                 :: godot.soft_body3d_is_ray_pickable
remove_collision_exception_with :: godot.soft_body3d_remove_collision_exception_with
set_collision_layer             :: godot.soft_body3d_set_collision_layer
set_collision_layer_value       :: godot.soft_body3d_set_collision_layer_value
set_collision_mask              :: godot.soft_body3d_set_collision_mask
set_collision_mask_value        :: godot.soft_body3d_set_collision_mask_value
set_damping_coefficient         :: godot.soft_body3d_set_damping_coefficient
set_disable_mode                :: godot.soft_body3d_set_disable_mode
set_drag_coefficient            :: godot.soft_body3d_set_drag_coefficient
set_linear_stiffness            :: godot.soft_body3d_set_linear_stiffness
set_parent_collision_ignore     :: godot.soft_body3d_set_parent_collision_ignore
set_point_pinned                :: godot.soft_body3d_set_point_pinned
set_pressure_coefficient        :: godot.soft_body3d_set_pressure_coefficient
set_ray_pickable                :: godot.soft_body3d_set_ray_pickable
set_shrinking_factor            :: godot.soft_body3d_set_shrinking_factor
set_simulation_precision        :: godot.soft_body3d_set_simulation_precision
set_total_mass                  :: godot.soft_body3d_set_total_mass
