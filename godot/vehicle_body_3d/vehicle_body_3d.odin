// Short names for the VehicleBody3D procs of package godot: `vehicle_body_3d.get_brake(...)` is
// `godot.vehicle_body3d_get_brake(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package vehicle_body_3d

import "../../godot"

VehicleBody3D :: godot.VehicleBody3D

get_brake        :: godot.vehicle_body3d_get_brake
get_engine_force :: godot.vehicle_body3d_get_engine_force
get_steering     :: godot.vehicle_body3d_get_steering
set_brake        :: godot.vehicle_body3d_set_brake
set_engine_force :: godot.vehicle_body3d_set_engine_force
set_steering     :: godot.vehicle_body3d_set_steering
