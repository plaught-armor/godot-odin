// Short names for the SceneState procs of package godot: `scene_state.get_base_scene_state(...)` is
// `godot.scene_state_get_base_scene_state(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package scene_state

import "../../godot"

SceneState :: godot.SceneState

get_base_scene_state          :: godot.scene_state_get_base_scene_state
get_connection_binds          :: godot.scene_state_get_connection_binds
get_connection_count          :: godot.scene_state_get_connection_count
get_connection_flags          :: godot.scene_state_get_connection_flags
get_connection_method         :: godot.scene_state_get_connection_method
get_connection_signal         :: godot.scene_state_get_connection_signal
get_connection_source         :: godot.scene_state_get_connection_source
get_connection_target         :: godot.scene_state_get_connection_target
get_connection_unbinds        :: godot.scene_state_get_connection_unbinds
get_node_count                :: godot.scene_state_get_node_count
get_node_groups               :: godot.scene_state_get_node_groups
get_node_index                :: godot.scene_state_get_node_index
get_node_instance             :: godot.scene_state_get_node_instance
get_node_instance_placeholder :: godot.scene_state_get_node_instance_placeholder
get_node_name                 :: godot.scene_state_get_node_name
get_node_owner_path           :: godot.scene_state_get_node_owner_path
get_node_path                 :: godot.scene_state_get_node_path
get_node_property_count       :: godot.scene_state_get_node_property_count
get_node_property_name        :: godot.scene_state_get_node_property_name
get_node_property_value       :: godot.scene_state_get_node_property_value
get_node_type                 :: godot.scene_state_get_node_type
get_path                      :: godot.scene_state_get_path
is_node_instance_placeholder  :: godot.scene_state_is_node_instance_placeholder
