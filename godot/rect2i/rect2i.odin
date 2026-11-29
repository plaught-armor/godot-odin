// Short names for the Rect2i procs of package godot: `rect2i.abs(...)` is
// `godot.rect2i_abs(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package rect2i

import "../../godot"

Rect2i :: godot.Rect2i

// The constructors, picked by the argument types: (), (Rect2i), (Rect2), (position, size: Vector2i) or (x, y, width, height: int).
new             :: godot.rect2i_new

abs             :: godot.rect2i_abs
encloses        :: godot.rect2i_encloses
expand          :: godot.rect2i_expand
get_area        :: godot.rect2i_get_area
get_center      :: godot.rect2i_get_center
grow            :: godot.rect2i_grow
grow_individual :: godot.rect2i_grow_individual
grow_side       :: godot.rect2i_grow_side
has_area        :: godot.rect2i_has_area
has_point       :: godot.rect2i_has_point
intersection    :: godot.rect2i_intersection
intersects      :: godot.rect2i_intersects
merge           :: godot.rect2i_merge
