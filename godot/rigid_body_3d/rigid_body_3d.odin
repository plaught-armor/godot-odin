// Short names for the RigidBody3D procs of package godot: `rigid_body_3d.add_constant_central_force(...)` is
// `godot.rigid_body3d_add_constant_central_force(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package rigid_body_3d

import "../../godot"

RigidBody3D :: godot.RigidBody3D

add_constant_central_force              :: godot.rigid_body3d_add_constant_central_force
add_constant_force                      :: godot.rigid_body3d_add_constant_force
add_constant_torque                     :: godot.rigid_body3d_add_constant_torque
apply_central_force                     :: godot.rigid_body3d_apply_central_force
apply_central_impulse                   :: godot.rigid_body3d_apply_central_impulse
apply_force                             :: godot.rigid_body3d_apply_force
apply_impulse                           :: godot.rigid_body3d_apply_impulse
apply_torque                            :: godot.rigid_body3d_apply_torque
apply_torque_impulse                    :: godot.rigid_body3d_apply_torque_impulse
get_angular_damp                        :: godot.rigid_body3d_get_angular_damp
get_angular_damp_mode                   :: godot.rigid_body3d_get_angular_damp_mode
get_angular_velocity                    :: godot.rigid_body3d_get_angular_velocity
get_center_of_mass                      :: godot.rigid_body3d_get_center_of_mass
get_center_of_mass_mode                 :: godot.rigid_body3d_get_center_of_mass_mode
get_colliding_bodies                    :: godot.rigid_body3d_get_colliding_bodies
get_constant_force                      :: godot.rigid_body3d_get_constant_force
get_constant_torque                     :: godot.rigid_body3d_get_constant_torque
get_contact_count                       :: godot.rigid_body3d_get_contact_count
get_freeze_mode                         :: godot.rigid_body3d_get_freeze_mode
get_gravity_scale                       :: godot.rigid_body3d_get_gravity_scale
get_inertia                             :: godot.rigid_body3d_get_inertia
get_inverse_inertia_tensor              :: godot.rigid_body3d_get_inverse_inertia_tensor
get_linear_damp                         :: godot.rigid_body3d_get_linear_damp
get_linear_damp_mode                    :: godot.rigid_body3d_get_linear_damp_mode
get_linear_velocity                     :: godot.rigid_body3d_get_linear_velocity
get_mass                                :: godot.rigid_body3d_get_mass
get_max_contacts_reported               :: godot.rigid_body3d_get_max_contacts_reported
get_physics_material_override           :: godot.rigid_body3d_get_physics_material_override
get_velocity_at_local_position          :: godot.rigid_body3d_get_velocity_at_local_position
get_velocity_at_position                :: godot.rigid_body3d_get_velocity_at_position
is_able_to_sleep                        :: godot.rigid_body3d_is_able_to_sleep
is_contact_monitor_enabled              :: godot.rigid_body3d_is_contact_monitor_enabled
is_freeze_enabled                       :: godot.rigid_body3d_is_freeze_enabled
is_lock_rotation_enabled                :: godot.rigid_body3d_is_lock_rotation_enabled
is_sleeping                             :: godot.rigid_body3d_is_sleeping
is_using_continuous_collision_detection :: godot.rigid_body3d_is_using_continuous_collision_detection
is_using_custom_integrator              :: godot.rigid_body3d_is_using_custom_integrator
set_angular_damp                        :: godot.rigid_body3d_set_angular_damp
set_angular_damp_mode                   :: godot.rigid_body3d_set_angular_damp_mode
set_angular_velocity                    :: godot.rigid_body3d_set_angular_velocity
set_axis_velocity                       :: godot.rigid_body3d_set_axis_velocity
set_can_sleep                           :: godot.rigid_body3d_set_can_sleep
set_center_of_mass                      :: godot.rigid_body3d_set_center_of_mass
set_center_of_mass_mode                 :: godot.rigid_body3d_set_center_of_mass_mode
set_constant_force                      :: godot.rigid_body3d_set_constant_force
set_constant_torque                     :: godot.rigid_body3d_set_constant_torque
set_contact_monitor                     :: godot.rigid_body3d_set_contact_monitor
set_freeze_enabled                      :: godot.rigid_body3d_set_freeze_enabled
set_freeze_mode                         :: godot.rigid_body3d_set_freeze_mode
set_gravity_scale                       :: godot.rigid_body3d_set_gravity_scale
set_inertia                             :: godot.rigid_body3d_set_inertia
set_linear_damp                         :: godot.rigid_body3d_set_linear_damp
set_linear_damp_mode                    :: godot.rigid_body3d_set_linear_damp_mode
set_linear_velocity                     :: godot.rigid_body3d_set_linear_velocity
set_lock_rotation_enabled               :: godot.rigid_body3d_set_lock_rotation_enabled
set_mass                                :: godot.rigid_body3d_set_mass
set_max_contacts_reported               :: godot.rigid_body3d_set_max_contacts_reported
set_physics_material_override           :: godot.rigid_body3d_set_physics_material_override
set_sleeping                            :: godot.rigid_body3d_set_sleeping
set_use_continuous_collision_detection  :: godot.rigid_body3d_set_use_continuous_collision_detection
set_use_custom_integrator               :: godot.rigid_body3d_set_use_custom_integrator
signal_body_entered                     :: godot.rigid_body3d_signal_body_entered
signal_body_exited                      :: godot.rigid_body3d_signal_body_exited
signal_body_shape_entered               :: godot.rigid_body3d_signal_body_shape_entered
signal_body_shape_exited                :: godot.rigid_body3d_signal_body_shape_exited
signal_sleeping_state_changed           :: godot.rigid_body3d_signal_sleeping_state_changed
