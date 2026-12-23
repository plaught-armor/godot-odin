// Short names for the PackedVector3Array procs of package godot: `PackedVector3Array.find(...)` is
// `godot.packed_vector3_array_find(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package PackedVector3Array

import "../../godot"

PackedVector3Array :: godot.PackedVector3Array

// The constructors, picked by the argument types: (), (PackedVector3Array) or (Array).
new             :: godot.packed_vector3_array_new

append          :: godot.packed_vector3_array_append
append_array    :: godot.packed_vector3_array_append_array
bsearch         :: godot.packed_vector3_array_bsearch
clear           :: godot.packed_vector3_array_clear
count           :: godot.packed_vector3_array_count
destroy         :: godot.packed_vector3_array_destroy
duplicate       :: godot.packed_vector3_array_duplicate
erase           :: godot.packed_vector3_array_erase
fill            :: godot.packed_vector3_array_fill
find            :: godot.packed_vector3_array_find
get             :: godot.packed_vector3_array_get
has             :: godot.packed_vector3_array_has
insert          :: godot.packed_vector3_array_insert
is_empty        :: godot.packed_vector3_array_is_empty
mul_transform3d :: godot.packed_vector3_array_mul_transform3d
push_back       :: godot.packed_vector3_array_push_back
remove_at       :: godot.packed_vector3_array_remove_at
resize          :: godot.packed_vector3_array_resize
reverse         :: godot.packed_vector3_array_reverse
rfind           :: godot.packed_vector3_array_rfind
set             :: godot.packed_vector3_array_set
size            :: godot.packed_vector3_array_size
slice           :: godot.packed_vector3_array_slice
sort            :: godot.packed_vector3_array_sort
to_byte_array   :: godot.packed_vector3_array_to_byte_array
