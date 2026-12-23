// Short names for the Vector3 procs of package godot: `Vector3.length(...)` is
// `godot.vector3_length(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package Vector3

import "../../godot"

Vector3 :: godot.Vector3

ZERO         :: godot.Vector3_ZERO
ONE          :: godot.Vector3_ONE
INF          :: godot.Vector3_INF
LEFT         :: godot.Vector3_LEFT
RIGHT        :: godot.Vector3_RIGHT
UP           :: godot.Vector3_UP
DOWN         :: godot.Vector3_DOWN
FORWARD      :: godot.Vector3_FORWARD
BACK         :: godot.Vector3_BACK
MODEL_LEFT   :: godot.Vector3_MODEL_LEFT
MODEL_RIGHT  :: godot.Vector3_MODEL_RIGHT
MODEL_TOP    :: godot.Vector3_MODEL_TOP
MODEL_BOTTOM :: godot.Vector3_MODEL_BOTTOM
MODEL_FRONT  :: godot.Vector3_MODEL_FRONT
MODEL_REAR   :: godot.Vector3_MODEL_REAR

// The constructors, picked by the argument types: (), (Vector3), (Vector3i) or (x, y, z: float).
new                       :: godot.vector3_new

abs                       :: godot.vector3_abs
angle_to                  :: godot.vector3_angle_to
bezier_derivative         :: godot.vector3_bezier_derivative
bezier_interpolate        :: godot.vector3_bezier_interpolate
bounce                    :: godot.vector3_bounce
ceil                      :: godot.vector3_ceil
clamp                     :: godot.vector3_clamp
clampf                    :: godot.vector3_clampf
cross                     :: godot.vector3_cross
cubic_interpolate         :: godot.vector3_cubic_interpolate
cubic_interpolate_in_time :: godot.vector3_cubic_interpolate_in_time
direction_to              :: godot.vector3_direction_to
distance_squared_to       :: godot.vector3_distance_squared_to
distance_to               :: godot.vector3_distance_to
dot                       :: godot.vector3_dot
floor                     :: godot.vector3_floor
inverse                   :: godot.vector3_inverse
is_equal_approx           :: godot.vector3_is_equal_approx
is_finite                 :: godot.vector3_is_finite
is_normalized             :: godot.vector3_is_normalized
is_zero_approx            :: godot.vector3_is_zero_approx
length                    :: godot.vector3_length
length_squared            :: godot.vector3_length_squared
lerp                      :: godot.vector3_lerp
limit_length              :: godot.vector3_limit_length
max                       :: godot.vector3_max
max_axis_index            :: godot.vector3_max_axis_index
maxf                      :: godot.vector3_maxf
min                       :: godot.vector3_min
min_axis_index            :: godot.vector3_min_axis_index
minf                      :: godot.vector3_minf
move_toward               :: godot.vector3_move_toward
mul_basis                 :: godot.vector3_mul_basis
mul_quaternion            :: godot.vector3_mul_quaternion
mul_transform3d           :: godot.vector3_mul_transform3d
normalized                :: godot.vector3_normalized
octahedron_decode         :: godot.vector3_octahedron_decode
octahedron_encode         :: godot.vector3_octahedron_encode
outer                     :: godot.vector3_outer
posmod                    :: godot.vector3_posmod
posmodv                   :: godot.vector3_posmodv
project                   :: godot.vector3_project
reflect                   :: godot.vector3_reflect
rotated                   :: godot.vector3_rotated
round                     :: godot.vector3_round
sign                      :: godot.vector3_sign
signed_angle_to           :: godot.vector3_signed_angle_to
slerp                     :: godot.vector3_slerp
slide                     :: godot.vector3_slide
snapped                   :: godot.vector3_snapped
snappedf                  :: godot.vector3_snappedf
