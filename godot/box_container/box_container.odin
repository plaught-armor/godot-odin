// Short names for the BoxContainer procs of package godot: `box_container.add_spacer(...)` is
// `godot.box_container_add_spacer(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package box_container

import "../../godot"

BoxContainer :: godot.BoxContainer

add_spacer       :: godot.box_container_add_spacer
get_alignment    :: godot.box_container_get_alignment
is_reverse_sort  :: godot.box_container_is_reverse_sort
is_vertical      :: godot.box_container_is_vertical
set_alignment    :: godot.box_container_set_alignment
set_reverse_sort :: godot.box_container_set_reverse_sort
set_vertical     :: godot.box_container_set_vertical
