// Short names for the Rect2 procs of package godot: `Rect2.abs(...)` is
// `godot.rect2_abs(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package Rect2

import "../../godot"

Rect2 :: godot.Rect2

// The constructors, picked by the argument types: (), (Rect2), (Rect2i), (position, size: Vector2) or (x, y, width, height: float).
new             :: godot.rect2_new

abs             :: godot.rect2_abs
encloses        :: godot.rect2_encloses
expand          :: godot.rect2_expand
get_area        :: godot.rect2_get_area
get_center      :: godot.rect2_get_center
get_support     :: godot.rect2_get_support
grow            :: godot.rect2_grow
grow_individual :: godot.rect2_grow_individual
grow_side       :: godot.rect2_grow_side
has_area        :: godot.rect2_has_area
has_point       :: godot.rect2_has_point
intersection    :: godot.rect2_intersection
intersects      :: godot.rect2_intersects
is_equal_approx :: godot.rect2_is_equal_approx
is_finite       :: godot.rect2_is_finite
merge           :: godot.rect2_merge
mul_transform2d :: godot.rect2_mul_transform2d
