// Short names for the Array procs of package godot: `array.find(...)` is
// `godot.array_find(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
// `map`, an Odin keyword, takes a trailing underscore.
package array

import "../../godot"

Array :: godot.Array

// The constructors, picked by the argument types: (), (Array), (Array, type, class_name, script) for a typed copy, or any Packed*Array.
new                     :: godot.array_new

all                     :: godot.array_all
any                     :: godot.array_any
append                  :: godot.array_append
append_array            :: godot.array_append_array
assign                  :: godot.array_assign
at                      :: godot.array_at
back                    :: godot.array_back
bsearch                 :: godot.array_bsearch
bsearch_custom          :: godot.array_bsearch_custom
clear                   :: godot.array_clear
count                   :: godot.array_count
destroy                 :: godot.array_destroy
duplicate               :: godot.array_duplicate
duplicate_deep          :: godot.array_duplicate_deep
erase                   :: godot.array_erase
fill                    :: godot.array_fill
filter                  :: godot.array_filter
find                    :: godot.array_find
find_custom             :: godot.array_find_custom
front                   :: godot.array_front
get                     :: godot.array_get
get_typed_builtin       :: godot.array_get_typed_builtin
get_typed_class_name    :: godot.array_get_typed_class_name
get_typed_script        :: godot.array_get_typed_script
has                     :: godot.array_has
hash                    :: godot.array_hash
insert                  :: godot.array_insert
is_empty                :: godot.array_is_empty
is_read_only            :: godot.array_is_read_only
is_same_typed           :: godot.array_is_same_typed
is_typed                :: godot.array_is_typed
make_read_only          :: godot.array_make_read_only
map_                    :: godot.array_map
max                     :: godot.array_max
min                     :: godot.array_min
name_at                 :: godot.array_name_at
of                      :: godot.array_of
pick_random             :: godot.array_pick_random
pop_at                  :: godot.array_pop_at
pop_back                :: godot.array_pop_back
pop_front               :: godot.array_pop_front
push_back               :: godot.array_push_back
push_front              :: godot.array_push_front
read                    :: godot.array_read
reduce                  :: godot.array_reduce
remove_at               :: godot.array_remove_at
resize                  :: godot.array_resize
reverse                 :: godot.array_reverse
rfind                   :: godot.array_rfind
rfind_custom            :: godot.array_rfind_custom
set                     :: godot.array_set
shuffle                 :: godot.array_shuffle
size                    :: godot.array_size
slice                   :: godot.array_slice
sort                    :: godot.array_sort
sort_custom             :: godot.array_sort_custom
stored_append_array     :: godot.array_stored_append_array
stored_assign           :: godot.array_stored_assign
stored_back             :: godot.array_stored_back
stored_bsearch          :: godot.array_stored_bsearch
stored_capacity         :: godot.array_stored_capacity
stored_clear            :: godot.array_stored_clear
stored_count            :: godot.array_stored_count
stored_duplicate        :: godot.array_stored_duplicate
stored_erase            :: godot.array_stored_erase
stored_extreme          :: godot.array_stored_extreme
stored_fill             :: godot.array_stored_fill
stored_find             :: godot.array_stored_find
stored_front            :: godot.array_stored_front
stored_get              :: godot.array_stored_get
stored_has              :: godot.array_stored_has
stored_hash             :: godot.array_stored_hash
stored_insert           :: godot.array_stored_insert
stored_make_read_only   :: godot.array_stored_make_read_only
stored_pick_random      :: godot.array_stored_pick_random
stored_pop_at           :: godot.array_stored_pop_at
stored_push_back        :: godot.array_stored_push_back
stored_remove_at        :: godot.array_stored_remove_at
stored_resize           :: godot.array_stored_resize
stored_reverse          :: godot.array_stored_reverse
stored_rfind            :: godot.array_stored_rfind
stored_set              :: godot.array_stored_set
stored_size             :: godot.array_stored_size
stored_slice            :: godot.array_stored_slice
stored_sort             :: godot.array_stored_sort
stored_typed_class_name :: godot.array_stored_typed_class_name
stored_typed_script     :: godot.array_stored_typed_script
typed_of                :: godot.array_typed_of
write                   :: godot.array_write
write_typed             :: godot.array_write_typed
