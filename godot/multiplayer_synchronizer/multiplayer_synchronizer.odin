// Short names for the MultiplayerSynchronizer procs of package godot: `multiplayer_synchronizer.add_visibility_filter(...)` is
// `godot.multiplayer_synchronizer_add_visibility_filter(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package multiplayer_synchronizer

import "../../godot"

MultiplayerSynchronizer :: godot.MultiplayerSynchronizer

add_visibility_filter      :: godot.multiplayer_synchronizer_add_visibility_filter
get_delta_interval         :: godot.multiplayer_synchronizer_get_delta_interval
get_replication_config     :: godot.multiplayer_synchronizer_get_replication_config
get_replication_interval   :: godot.multiplayer_synchronizer_get_replication_interval
get_root_path              :: godot.multiplayer_synchronizer_get_root_path
get_visibility_for         :: godot.multiplayer_synchronizer_get_visibility_for
get_visibility_update_mode :: godot.multiplayer_synchronizer_get_visibility_update_mode
is_visibility_public       :: godot.multiplayer_synchronizer_is_visibility_public
remove_visibility_filter   :: godot.multiplayer_synchronizer_remove_visibility_filter
set_delta_interval         :: godot.multiplayer_synchronizer_set_delta_interval
set_replication_config     :: godot.multiplayer_synchronizer_set_replication_config
set_replication_interval   :: godot.multiplayer_synchronizer_set_replication_interval
set_root_path              :: godot.multiplayer_synchronizer_set_root_path
set_visibility_for         :: godot.multiplayer_synchronizer_set_visibility_for
set_visibility_public      :: godot.multiplayer_synchronizer_set_visibility_public
set_visibility_update_mode :: godot.multiplayer_synchronizer_set_visibility_update_mode
signal_delta_synchronized  :: godot.multiplayer_synchronizer_signal_delta_synchronized
signal_synchronized        :: godot.multiplayer_synchronizer_signal_synchronized
signal_visibility_changed  :: godot.multiplayer_synchronizer_signal_visibility_changed
update_visibility          :: godot.multiplayer_synchronizer_update_visibility
