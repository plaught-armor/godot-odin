// Short names for the PackedColorArray procs of package godot: `packed_color_array.find(...)` is
// `godot.packed_color_array_find(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package packed_color_array

import "../../godot"

PackedColorArray :: godot.PackedColorArray

// The constructors, picked by the argument types: (), (PackedColorArray) or (Array).
new           :: godot.packed_color_array_new

append        :: godot.packed_color_array_append
append_array  :: godot.packed_color_array_append_array
bsearch       :: godot.packed_color_array_bsearch
clear         :: godot.packed_color_array_clear
count         :: godot.packed_color_array_count
destroy       :: godot.packed_color_array_destroy
duplicate     :: godot.packed_color_array_duplicate
erase         :: godot.packed_color_array_erase
fill          :: godot.packed_color_array_fill
find          :: godot.packed_color_array_find
get           :: godot.packed_color_array_get
has           :: godot.packed_color_array_has
insert        :: godot.packed_color_array_insert
is_empty      :: godot.packed_color_array_is_empty
push_back     :: godot.packed_color_array_push_back
remove_at     :: godot.packed_color_array_remove_at
resize        :: godot.packed_color_array_resize
reverse       :: godot.packed_color_array_reverse
rfind         :: godot.packed_color_array_rfind
set           :: godot.packed_color_array_set
size          :: godot.packed_color_array_size
slice         :: godot.packed_color_array_slice
sort          :: godot.packed_color_array_sort
to_byte_array :: godot.packed_color_array_to_byte_array
