// Short names for the Resource procs of package godot: `Resource.copy_from_resource(...)` is
// `godot.resource_copy_from_resource(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package Resource

import "../../godot"

Resource :: godot.Resource

copy_from_resource                    :: godot.resource_copy_from_resource
duplicate                             :: godot.resource_duplicate
duplicate_deep                        :: godot.resource_duplicate_deep
emit_changed                          :: godot.resource_emit_changed
generate_scene_unique_id              :: godot.resource_generate_scene_unique_id
get_id_for_path                       :: godot.resource_get_id_for_path
get_local_scene                       :: godot.resource_get_local_scene
get_name                              :: godot.resource_get_name
get_path                              :: godot.resource_get_path
get_rid                               :: godot.resource_get_rid
get_scene_unique_id                   :: godot.resource_get_scene_unique_id
is_built_in                           :: godot.resource_is_built_in
is_local_to_scene                     :: godot.resource_is_local_to_scene
reset_state                           :: godot.resource_reset_state
set_id_for_path                       :: godot.resource_set_id_for_path
set_local_to_scene                    :: godot.resource_set_local_to_scene
set_name                              :: godot.resource_set_name
set_path                              :: godot.resource_set_path
set_path_cache                        :: godot.resource_set_path_cache
set_scene_unique_id                   :: godot.resource_set_scene_unique_id
setup_local_to_scene                  :: godot.resource_setup_local_to_scene
signal_changed                        :: godot.resource_signal_changed
signal_setup_local_to_scene_requested :: godot.resource_signal_setup_local_to_scene_requested
take_over_path                        :: godot.resource_take_over_path
