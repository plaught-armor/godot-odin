// Short names for the Vector3i procs of package godot: `vector3i.abs(...)` is
// `godot.vector3i_abs(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package vector3i

import "../../godot"

Vector3i :: godot.Vector3i

// The constructors, picked by the argument types: (), (Vector3i), (Vector3) or (x, y, z: int).
new                 :: godot.vector3i_new

abs                 :: godot.vector3i_abs
clamp               :: godot.vector3i_clamp
clampi              :: godot.vector3i_clampi
distance_squared_to :: godot.vector3i_distance_squared_to
distance_to         :: godot.vector3i_distance_to
length              :: godot.vector3i_length
length_squared      :: godot.vector3i_length_squared
max                 :: godot.vector3i_max
max_axis_index      :: godot.vector3i_max_axis_index
maxi                :: godot.vector3i_maxi
min                 :: godot.vector3i_min
min_axis_index      :: godot.vector3i_min_axis_index
mini                :: godot.vector3i_mini
sign                :: godot.vector3i_sign
snapped             :: godot.vector3i_snapped
snappedi            :: godot.vector3i_snappedi
