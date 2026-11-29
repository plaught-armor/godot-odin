// Short names for the SceneReplicationConfig procs of package godot: `scene_replication_config.add_property(...)` is
// `godot.scene_replication_config_add_property(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package scene_replication_config

import "../../godot"

SceneReplicationConfig :: godot.SceneReplicationConfig

add_property                  :: godot.scene_replication_config_add_property
get_properties                :: godot.scene_replication_config_get_properties
has_property                  :: godot.scene_replication_config_has_property
property_get_index            :: godot.scene_replication_config_property_get_index
property_get_replication_mode :: godot.scene_replication_config_property_get_replication_mode
property_get_spawn            :: godot.scene_replication_config_property_get_spawn
property_get_sync             :: godot.scene_replication_config_property_get_sync
property_get_watch            :: godot.scene_replication_config_property_get_watch
property_set_replication_mode :: godot.scene_replication_config_property_set_replication_mode
property_set_spawn            :: godot.scene_replication_config_property_set_spawn
property_set_sync             :: godot.scene_replication_config_property_set_sync
property_set_watch            :: godot.scene_replication_config_property_set_watch
remove_property               :: godot.scene_replication_config_remove_property
