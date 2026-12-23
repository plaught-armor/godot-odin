// Short names for the Quaternion procs of package godot: `Quaternion.angle_to(...)` is
// `godot.quaternion_angle_to(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package Quaternion

import "../../godot"

Quaternion :: godot.Quaternion

IDENTITY :: godot.Quaternion_IDENTITY

// The constructors, picked by the argument types: (), (Quaternion), (Basis), (axis: Vector3, angle), (arc_from, arc_to: Vector3) or (x, y, z, w: float).
new                                 :: godot.quaternion_new

angle_to                            :: godot.quaternion_angle_to
dot                                 :: godot.quaternion_dot
exp                                 :: godot.quaternion_exp
from_euler                          :: godot.quaternion_from_euler
get_angle                           :: godot.quaternion_get_angle
get_axis                            :: godot.quaternion_get_axis
get_euler                           :: godot.quaternion_get_euler
inverse                             :: godot.quaternion_inverse
is_equal_approx                     :: godot.quaternion_is_equal_approx
is_finite                           :: godot.quaternion_is_finite
is_normalized                       :: godot.quaternion_is_normalized
length                              :: godot.quaternion_length
length_squared                      :: godot.quaternion_length_squared
log                                 :: godot.quaternion_log
mul_float                           :: godot.quaternion_mul_float
mul_quaternion                      :: godot.quaternion_mul_quaternion
mul_vector3                         :: godot.quaternion_mul_vector3
normalized                          :: godot.quaternion_normalized
slerp                               :: godot.quaternion_slerp
slerpni                             :: godot.quaternion_slerpni
spherical_cubic_interpolate         :: godot.quaternion_spherical_cubic_interpolate
spherical_cubic_interpolate_in_time :: godot.quaternion_spherical_cubic_interpolate_in_time
