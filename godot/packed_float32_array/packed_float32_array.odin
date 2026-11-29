// Short names for the PackedFloat32Array procs of package godot: `packed_float32_array.find(...)` is
// `godot.packed_float32_array_find(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package packed_float32_array

import "../../godot"

PackedFloat32Array :: godot.PackedFloat32Array

// The constructors, picked by the argument types: (), (PackedFloat32Array) or (Array).
new           :: godot.packed_float32_array_new

append        :: godot.packed_float32_array_append
append_array  :: godot.packed_float32_array_append_array
bsearch       :: godot.packed_float32_array_bsearch
clear         :: godot.packed_float32_array_clear
count         :: godot.packed_float32_array_count
destroy       :: godot.packed_float32_array_destroy
duplicate     :: godot.packed_float32_array_duplicate
erase         :: godot.packed_float32_array_erase
fill          :: godot.packed_float32_array_fill
find          :: godot.packed_float32_array_find
get           :: godot.packed_float32_array_get
has           :: godot.packed_float32_array_has
insert        :: godot.packed_float32_array_insert
is_empty      :: godot.packed_float32_array_is_empty
push_back     :: godot.packed_float32_array_push_back
remove_at     :: godot.packed_float32_array_remove_at
resize        :: godot.packed_float32_array_resize
reverse       :: godot.packed_float32_array_reverse
rfind         :: godot.packed_float32_array_rfind
set           :: godot.packed_float32_array_set
size          :: godot.packed_float32_array_size
slice         :: godot.packed_float32_array_slice
sort          :: godot.packed_float32_array_sort
to_byte_array :: godot.packed_float32_array_to_byte_array
