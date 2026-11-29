// Short names for the NodePath procs of package godot: `node_path.destroy(...)` is
// `godot.node_path_destroy(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package node_path

import "../../godot"

NodePath :: godot.NodePath

// The constructors, picked by the argument types: (), (NodePath) or (String).
new                       :: godot.node_path_new

destroy                   :: godot.node_path_destroy
get_as_property_path      :: godot.node_path_get_as_property_path
get_concatenated_names    :: godot.node_path_get_concatenated_names
get_concatenated_subnames :: godot.node_path_get_concatenated_subnames
get_name                  :: godot.node_path_get_name
get_name_count            :: godot.node_path_get_name_count
get_subname               :: godot.node_path_get_subname
get_subname_count         :: godot.node_path_get_subname_count
hash                      :: godot.node_path_hash
is_absolute               :: godot.node_path_is_absolute
is_empty                  :: godot.node_path_is_empty
slice                     :: godot.node_path_slice
stored_absolute           :: godot.node_path_stored_absolute
stored_hash               :: godot.node_path_stored_hash
stored_name_count         :: godot.node_path_stored_name_count
stored_subname_count      :: godot.node_path_stored_subname_count
text                      :: godot.node_path_text
