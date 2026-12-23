// Short names for the Plane procs of package godot: `Plane.distance_to(...)` is
// `godot.plane_distance_to(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package Plane

import "../../godot"

Plane :: godot.Plane

PLANE_YZ :: godot.Plane_PLANE_YZ
PLANE_XZ :: godot.Plane_PLANE_XZ
PLANE_XY :: godot.Plane_PLANE_XY

// The constructors, picked by the argument types: (), (Plane), (normal: Vector3), (normal, d), (normal, point), (a, b, c: Vector3) or (a, b, c, d: float).
new                :: godot.plane_new

distance_to        :: godot.plane_distance_to
get_center         :: godot.plane_get_center
has_point          :: godot.plane_has_point
intersect_3        :: godot.plane_intersect_3
intersects_ray     :: godot.plane_intersects_ray
intersects_segment :: godot.plane_intersects_segment
is_equal_approx    :: godot.plane_is_equal_approx
is_finite          :: godot.plane_is_finite
is_point_over      :: godot.plane_is_point_over
mul_transform3d    :: godot.plane_mul_transform3d
normalized         :: godot.plane_normalized
project            :: godot.plane_project
