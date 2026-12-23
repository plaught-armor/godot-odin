// Short names for the Vector2 procs of package godot: `Vector2.length(...)` is
// `godot.vector2_length(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package Vector2

import "../../godot"

Vector2 :: godot.Vector2

ZERO  :: godot.Vector2_ZERO
ONE   :: godot.Vector2_ONE
INF   :: godot.Vector2_INF
LEFT  :: godot.Vector2_LEFT
RIGHT :: godot.Vector2_RIGHT
UP    :: godot.Vector2_UP
DOWN  :: godot.Vector2_DOWN

// The constructors, picked by the argument types: (), (Vector2), (Vector2i) or (x, y: float).
new                       :: godot.vector2_new

abs                       :: godot.vector2_abs
angle                     :: godot.vector2_angle
angle_to                  :: godot.vector2_angle_to
angle_to_point            :: godot.vector2_angle_to_point
aspect                    :: godot.vector2_aspect
bezier_derivative         :: godot.vector2_bezier_derivative
bezier_interpolate        :: godot.vector2_bezier_interpolate
bounce                    :: godot.vector2_bounce
ceil                      :: godot.vector2_ceil
clamp                     :: godot.vector2_clamp
clampf                    :: godot.vector2_clampf
cross                     :: godot.vector2_cross
cubic_interpolate         :: godot.vector2_cubic_interpolate
cubic_interpolate_in_time :: godot.vector2_cubic_interpolate_in_time
direction_to              :: godot.vector2_direction_to
distance_squared_to       :: godot.vector2_distance_squared_to
distance_to               :: godot.vector2_distance_to
dot                       :: godot.vector2_dot
floor                     :: godot.vector2_floor
from_angle                :: godot.vector2_from_angle
inverse                   :: godot.vector2_inverse
is_equal_approx           :: godot.vector2_is_equal_approx
is_finite                 :: godot.vector2_is_finite
is_normalized             :: godot.vector2_is_normalized
is_zero_approx            :: godot.vector2_is_zero_approx
length                    :: godot.vector2_length
length_squared            :: godot.vector2_length_squared
lerp                      :: godot.vector2_lerp
limit_length              :: godot.vector2_limit_length
max                       :: godot.vector2_max
max_axis_index            :: godot.vector2_max_axis_index
maxf                      :: godot.vector2_maxf
min                       :: godot.vector2_min
min_axis_index            :: godot.vector2_min_axis_index
minf                      :: godot.vector2_minf
move_toward               :: godot.vector2_move_toward
mul_transform2d           :: godot.vector2_mul_transform2d
normalized                :: godot.vector2_normalized
orthogonal                :: godot.vector2_orthogonal
posmod                    :: godot.vector2_posmod
posmodv                   :: godot.vector2_posmodv
project                   :: godot.vector2_project
reflect                   :: godot.vector2_reflect
rotated                   :: godot.vector2_rotated
round                     :: godot.vector2_round
sign                      :: godot.vector2_sign
slerp                     :: godot.vector2_slerp
slide                     :: godot.vector2_slide
snapped                   :: godot.vector2_snapped
snappedf                  :: godot.vector2_snappedf
