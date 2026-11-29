// Short names for the Vector2i procs of package godot: `vector2i.abs(...)` is
// `godot.vector2i_abs(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package vector2i

import "../../godot"

Vector2i :: godot.Vector2i

// The constructors, picked by the argument types: (), (Vector2i), (Vector2) or (x, y: int).
new                 :: godot.vector2i_new

abs                 :: godot.vector2i_abs
aspect              :: godot.vector2i_aspect
clamp               :: godot.vector2i_clamp
clampi              :: godot.vector2i_clampi
distance_squared_to :: godot.vector2i_distance_squared_to
distance_to         :: godot.vector2i_distance_to
length              :: godot.vector2i_length
length_squared      :: godot.vector2i_length_squared
max                 :: godot.vector2i_max
max_axis_index      :: godot.vector2i_max_axis_index
maxi                :: godot.vector2i_maxi
min                 :: godot.vector2i_min
min_axis_index      :: godot.vector2i_min_axis_index
mini                :: godot.vector2i_mini
sign                :: godot.vector2i_sign
snapped             :: godot.vector2i_snapped
snappedi            :: godot.vector2i_snappedi
