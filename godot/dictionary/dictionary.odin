// Short names for the Dictionary procs of package godot: `dictionary.size(...)` is
// `godot.dictionary_size(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package dictionary

import "../../godot"

Dictionary :: godot.Dictionary

// The constructors, picked by the argument types: (), (Dictionary) or (Dictionary, key_type, key_class_name, key_script, value_type, value_class_name, value_script) for a typed copy.
new                        :: godot.dictionary_new

assign                     :: godot.dictionary_assign
clear                      :: godot.dictionary_clear
destroy                    :: godot.dictionary_destroy
duplicate                  :: godot.dictionary_duplicate
duplicate_deep             :: godot.dictionary_duplicate_deep
erase                      :: godot.dictionary_erase
find_key                   :: godot.dictionary_find_key
get                        :: godot.dictionary_get
get_or_add                 :: godot.dictionary_get_or_add
get_typed_key_builtin      :: godot.dictionary_get_typed_key_builtin
get_typed_key_class_name   :: godot.dictionary_get_typed_key_class_name
get_typed_key_script       :: godot.dictionary_get_typed_key_script
get_typed_value_builtin    :: godot.dictionary_get_typed_value_builtin
get_typed_value_class_name :: godot.dictionary_get_typed_value_class_name
get_typed_value_script     :: godot.dictionary_get_typed_value_script
has                        :: godot.dictionary_has
has_all                    :: godot.dictionary_has_all
hash                       :: godot.dictionary_hash
is_empty                   :: godot.dictionary_is_empty
is_read_only               :: godot.dictionary_is_read_only
is_same_typed              :: godot.dictionary_is_same_typed
is_same_typed_key          :: godot.dictionary_is_same_typed_key
is_same_typed_value        :: godot.dictionary_is_same_typed_value
is_typed                   :: godot.dictionary_is_typed
is_typed_key               :: godot.dictionary_is_typed_key
is_typed_value             :: godot.dictionary_is_typed_value
keys                       :: godot.dictionary_keys
make_read_only             :: godot.dictionary_make_read_only
merge                      :: godot.dictionary_merge
merged                     :: godot.dictionary_merged
recursive_equal            :: godot.dictionary_recursive_equal
set                        :: godot.dictionary_set
size                       :: godot.dictionary_size
sort                       :: godot.dictionary_sort
stored_capacity            :: godot.dictionary_stored_capacity
values                     :: godot.dictionary_values
