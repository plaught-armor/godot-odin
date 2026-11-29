// Short names for the PackedVector4Array procs of package godot: `packed_vector4_array.find(...)` is
// `godot.packed_vector4_array_find(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package packed_vector4_array

import "../../godot"

PackedVector4Array :: godot.PackedVector4Array

// The constructors, picked by the argument types: (), (PackedVector4Array) or (Array).
new           :: godot.packed_vector4_array_new

append        :: godot.packed_vector4_array_append
append_array  :: godot.packed_vector4_array_append_array
bsearch       :: godot.packed_vector4_array_bsearch
clear         :: godot.packed_vector4_array_clear
count         :: godot.packed_vector4_array_count
destroy       :: godot.packed_vector4_array_destroy
duplicate     :: godot.packed_vector4_array_duplicate
erase         :: godot.packed_vector4_array_erase
fill          :: godot.packed_vector4_array_fill
find          :: godot.packed_vector4_array_find
get           :: godot.packed_vector4_array_get
has           :: godot.packed_vector4_array_has
insert        :: godot.packed_vector4_array_insert
is_empty      :: godot.packed_vector4_array_is_empty
push_back     :: godot.packed_vector4_array_push_back
remove_at     :: godot.packed_vector4_array_remove_at
resize        :: godot.packed_vector4_array_resize
reverse       :: godot.packed_vector4_array_reverse
rfind         :: godot.packed_vector4_array_rfind
set           :: godot.packed_vector4_array_set
size          :: godot.packed_vector4_array_size
slice         :: godot.packed_vector4_array_slice
sort          :: godot.packed_vector4_array_sort
to_byte_array :: godot.packed_vector4_array_to_byte_array
