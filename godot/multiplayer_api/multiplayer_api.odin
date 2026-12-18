// Short names for the MultiplayerAPI procs of package godot: `multiplayer_api.create_default_interface(...)` is
// `godot.multiplayer_api_create_default_interface(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package multiplayer_api

import "../../godot"

MultiplayerAPI :: godot.MultiplayerAPI

create_default_interface    :: godot.multiplayer_api_create_default_interface
get_default_interface       :: godot.multiplayer_api_get_default_interface
get_multiplayer_peer        :: godot.multiplayer_api_get_multiplayer_peer
get_peers                   :: godot.multiplayer_api_get_peers
get_remote_sender_id        :: godot.multiplayer_api_get_remote_sender_id
get_unique_id               :: godot.multiplayer_api_get_unique_id
has_multiplayer_peer        :: godot.multiplayer_api_has_multiplayer_peer
is_server                   :: godot.multiplayer_api_is_server
object_configuration_add    :: godot.multiplayer_api_object_configuration_add
object_configuration_remove :: godot.multiplayer_api_object_configuration_remove
poll                        :: godot.multiplayer_api_poll
rpc                         :: godot.multiplayer_api_rpc
set_default_interface       :: godot.multiplayer_api_set_default_interface
set_multiplayer_peer        :: godot.multiplayer_api_set_multiplayer_peer
signal_connected_to_server  :: godot.multiplayer_api_signal_connected_to_server
signal_connection_failed    :: godot.multiplayer_api_signal_connection_failed
signal_peer_connected       :: godot.multiplayer_api_signal_peer_connected
signal_peer_disconnected    :: godot.multiplayer_api_signal_peer_disconnected
signal_server_disconnected  :: godot.multiplayer_api_signal_server_disconnected
