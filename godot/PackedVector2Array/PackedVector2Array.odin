// Short names for the PackedVector2Array procs of package godot: `PackedVector2Array.find(...)` is
// `godot.packed_vector2_array_find(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package PackedVector2Array

import "../../godot"

PackedVector2Array :: godot.PackedVector2Array

// The constructors, picked by the argument types: (), (PackedVector2Array) or (Array).
new             :: godot.packed_vector2_array_new

append          :: godot.packed_vector2_array_append
append_array    :: godot.packed_vector2_array_append_array
bsearch         :: godot.packed_vector2_array_bsearch
clear           :: godot.packed_vector2_array_clear
count           :: godot.packed_vector2_array_count
destroy         :: godot.packed_vector2_array_destroy
duplicate       :: godot.packed_vector2_array_duplicate
erase           :: godot.packed_vector2_array_erase
fill            :: godot.packed_vector2_array_fill
find            :: godot.packed_vector2_array_find
get             :: godot.packed_vector2_array_get
has             :: godot.packed_vector2_array_has
insert          :: godot.packed_vector2_array_insert
is_empty        :: godot.packed_vector2_array_is_empty
mul_transform2d :: godot.packed_vector2_array_mul_transform2d
push_back       :: godot.packed_vector2_array_push_back
remove_at       :: godot.packed_vector2_array_remove_at
resize          :: godot.packed_vector2_array_resize
reverse         :: godot.packed_vector2_array_reverse
rfind           :: godot.packed_vector2_array_rfind
set             :: godot.packed_vector2_array_set
size            :: godot.packed_vector2_array_size
slice           :: godot.packed_vector2_array_slice
sort            :: godot.packed_vector2_array_sort
to_byte_array   :: godot.packed_vector2_array_to_byte_array
