// Short names for the Vector4i procs of package godot: `Vector4i.abs(...)` is
// `godot.vector4i_abs(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package Vector4i

import "../../godot"

Vector4i :: godot.Vector4i

ZERO :: godot.Vector4i_ZERO
ONE  :: godot.Vector4i_ONE
MIN  :: godot.Vector4i_MIN
MAX  :: godot.Vector4i_MAX

// The constructors, picked by the argument types: (), (Vector4i), (Vector4) or (x, y, z, w: int).
new                 :: godot.vector4i_new

abs                 :: godot.vector4i_abs
clamp               :: godot.vector4i_clamp
clampi              :: godot.vector4i_clampi
distance_squared_to :: godot.vector4i_distance_squared_to
distance_to         :: godot.vector4i_distance_to
length              :: godot.vector4i_length
length_squared      :: godot.vector4i_length_squared
max                 :: godot.vector4i_max
max_axis_index      :: godot.vector4i_max_axis_index
maxi                :: godot.vector4i_maxi
min                 :: godot.vector4i_min
min_axis_index      :: godot.vector4i_min_axis_index
mini                :: godot.vector4i_mini
sign                :: godot.vector4i_sign
snapped             :: godot.vector4i_snapped
snappedi            :: godot.vector4i_snappedi
