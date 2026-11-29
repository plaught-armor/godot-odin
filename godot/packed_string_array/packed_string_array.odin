// Short names for the PackedStringArray procs of package godot: `packed_string_array.find(...)` is
// `godot.packed_string_array_find(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package packed_string_array

import "../../godot"

PackedStringArray :: godot.PackedStringArray

// The constructors, picked by the argument types: (), (PackedStringArray) or (Array).
new           :: godot.packed_string_array_new

append        :: godot.packed_string_array_append
append_array  :: godot.packed_string_array_append_array
bsearch       :: godot.packed_string_array_bsearch
clear         :: godot.packed_string_array_clear
count         :: godot.packed_string_array_count
destroy       :: godot.packed_string_array_destroy
duplicate     :: godot.packed_string_array_duplicate
erase         :: godot.packed_string_array_erase
fill          :: godot.packed_string_array_fill
find          :: godot.packed_string_array_find
get           :: godot.packed_string_array_get
has           :: godot.packed_string_array_has
insert        :: godot.packed_string_array_insert
is_empty      :: godot.packed_string_array_is_empty
push_back     :: godot.packed_string_array_push_back
remove_at     :: godot.packed_string_array_remove_at
resize        :: godot.packed_string_array_resize
reverse       :: godot.packed_string_array_reverse
rfind         :: godot.packed_string_array_rfind
set           :: godot.packed_string_array_set
size          :: godot.packed_string_array_size
slice         :: godot.packed_string_array_slice
sort          :: godot.packed_string_array_sort
to_byte_array :: godot.packed_string_array_to_byte_array
