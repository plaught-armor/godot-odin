// Short names for the Area2D procs of package godot: `area_2d.get_angular_damp(...)` is
// `godot.area2d_get_angular_damp(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package area_2d

import "../../godot"

Area2D :: godot.Area2D

get_angular_damp                     :: godot.area2d_get_angular_damp
get_angular_damp_space_override_mode :: godot.area2d_get_angular_damp_space_override_mode
get_audio_bus_name                   :: godot.area2d_get_audio_bus_name
get_gravity                          :: godot.area2d_get_gravity
get_gravity_direction                :: godot.area2d_get_gravity_direction
get_gravity_point_center             :: godot.area2d_get_gravity_point_center
get_gravity_point_unit_distance      :: godot.area2d_get_gravity_point_unit_distance
get_gravity_space_override_mode      :: godot.area2d_get_gravity_space_override_mode
get_linear_damp                      :: godot.area2d_get_linear_damp
get_linear_damp_space_override_mode  :: godot.area2d_get_linear_damp_space_override_mode
get_overlapping_areas                :: godot.area2d_get_overlapping_areas
get_overlapping_bodies               :: godot.area2d_get_overlapping_bodies
get_priority                         :: godot.area2d_get_priority
has_overlapping_areas                :: godot.area2d_has_overlapping_areas
has_overlapping_bodies               :: godot.area2d_has_overlapping_bodies
is_gravity_a_point                   :: godot.area2d_is_gravity_a_point
is_monitorable                       :: godot.area2d_is_monitorable
is_monitoring                        :: godot.area2d_is_monitoring
is_overriding_audio_bus              :: godot.area2d_is_overriding_audio_bus
overlaps_area                        :: godot.area2d_overlaps_area
overlaps_body                        :: godot.area2d_overlaps_body
set_angular_damp                     :: godot.area2d_set_angular_damp
set_angular_damp_space_override_mode :: godot.area2d_set_angular_damp_space_override_mode
set_audio_bus_name                   :: godot.area2d_set_audio_bus_name
set_audio_bus_override               :: godot.area2d_set_audio_bus_override
set_gravity                          :: godot.area2d_set_gravity
set_gravity_direction                :: godot.area2d_set_gravity_direction
set_gravity_is_point                 :: godot.area2d_set_gravity_is_point
set_gravity_point_center             :: godot.area2d_set_gravity_point_center
set_gravity_point_unit_distance      :: godot.area2d_set_gravity_point_unit_distance
set_gravity_space_override_mode      :: godot.area2d_set_gravity_space_override_mode
set_linear_damp                      :: godot.area2d_set_linear_damp
set_linear_damp_space_override_mode  :: godot.area2d_set_linear_damp_space_override_mode
set_monitorable                      :: godot.area2d_set_monitorable
set_monitoring                       :: godot.area2d_set_monitoring
set_priority                         :: godot.area2d_set_priority
signal_area_entered                  :: godot.area2d_signal_area_entered
signal_area_exited                   :: godot.area2d_signal_area_exited
signal_area_shape_entered            :: godot.area2d_signal_area_shape_entered
signal_area_shape_exited             :: godot.area2d_signal_area_shape_exited
signal_body_entered                  :: godot.area2d_signal_body_entered
signal_body_exited                   :: godot.area2d_signal_body_exited
signal_body_shape_entered            :: godot.area2d_signal_body_shape_entered
signal_body_shape_exited             :: godot.area2d_signal_body_shape_exited
