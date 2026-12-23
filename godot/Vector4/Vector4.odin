// Short names for the Vector4 procs of package godot: `Vector4.length(...)` is
// `godot.vector4_length(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package Vector4

import "../../godot"

Vector4 :: godot.Vector4

ZERO :: godot.Vector4_ZERO
ONE  :: godot.Vector4_ONE
INF  :: godot.Vector4_INF

// The constructors, picked by the argument types: (), (Vector4), (Vector4i) or (x, y, z, w: float).
new                       :: godot.vector4_new

abs                       :: godot.vector4_abs
ceil                      :: godot.vector4_ceil
clamp                     :: godot.vector4_clamp
clampf                    :: godot.vector4_clampf
cubic_interpolate         :: godot.vector4_cubic_interpolate
cubic_interpolate_in_time :: godot.vector4_cubic_interpolate_in_time
direction_to              :: godot.vector4_direction_to
distance_squared_to       :: godot.vector4_distance_squared_to
distance_to               :: godot.vector4_distance_to
dot                       :: godot.vector4_dot
floor                     :: godot.vector4_floor
inverse                   :: godot.vector4_inverse
is_equal_approx           :: godot.vector4_is_equal_approx
is_finite                 :: godot.vector4_is_finite
is_normalized             :: godot.vector4_is_normalized
is_zero_approx            :: godot.vector4_is_zero_approx
length                    :: godot.vector4_length
length_squared            :: godot.vector4_length_squared
lerp                      :: godot.vector4_lerp
max                       :: godot.vector4_max
max_axis_index            :: godot.vector4_max_axis_index
maxf                      :: godot.vector4_maxf
min                       :: godot.vector4_min
min_axis_index            :: godot.vector4_min_axis_index
minf                      :: godot.vector4_minf
mul_projection            :: godot.vector4_mul_projection
normalized                :: godot.vector4_normalized
posmod                    :: godot.vector4_posmod
posmodv                   :: godot.vector4_posmodv
round                     :: godot.vector4_round
sign                      :: godot.vector4_sign
snapped                   :: godot.vector4_snapped
snappedf                  :: godot.vector4_snappedf
