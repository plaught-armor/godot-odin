// Short names for the AABB procs of package godot: `AABB.get_center(&box)` is
// `godot.aabb_get_center(&box)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package AABB

import "../../godot"

AABB :: godot.AABB

// The constructors, picked by the argument types: (), (AABB) or (position, size: Vector3).
new                     :: godot.aabb_new

abs                     :: godot.aabb_abs
encloses                :: godot.aabb_encloses
expand                  :: godot.aabb_expand
get_center              :: godot.aabb_get_center
get_endpoint            :: godot.aabb_get_endpoint
get_longest_axis        :: godot.aabb_get_longest_axis
get_longest_axis_index  :: godot.aabb_get_longest_axis_index
get_longest_axis_size   :: godot.aabb_get_longest_axis_size
get_shortest_axis       :: godot.aabb_get_shortest_axis
get_shortest_axis_index :: godot.aabb_get_shortest_axis_index
get_shortest_axis_size  :: godot.aabb_get_shortest_axis_size
get_support             :: godot.aabb_get_support
get_volume              :: godot.aabb_get_volume
grow                    :: godot.aabb_grow
has_point               :: godot.aabb_has_point
has_surface             :: godot.aabb_has_surface
has_volume              :: godot.aabb_has_volume
intersection            :: godot.aabb_intersection
intersects              :: godot.aabb_intersects
intersects_plane        :: godot.aabb_intersects_plane
intersects_ray          :: godot.aabb_intersects_ray
intersects_segment      :: godot.aabb_intersects_segment
is_equal_approx         :: godot.aabb_is_equal_approx
is_finite               :: godot.aabb_is_finite
merge                   :: godot.aabb_merge
mul_transform3d         :: godot.aabb_mul_transform3d
