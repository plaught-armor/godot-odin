// Short names for the MultiplayerPeer procs of package godot: `MultiplayerPeer.close(...)` is
// `godot.multiplayer_peer_close(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package MultiplayerPeer

import "../../godot"

MultiplayerPeer :: godot.MultiplayerPeer

TARGET_PEER_BROADCAST :: godot.MultiplayerPeer_TARGET_PEER_BROADCAST
TARGET_PEER_SERVER    :: godot.MultiplayerPeer_TARGET_PEER_SERVER

close                       :: godot.multiplayer_peer_close
disconnect_peer             :: godot.multiplayer_peer_disconnect_peer
generate_unique_id          :: godot.multiplayer_peer_generate_unique_id
get_connection_status       :: godot.multiplayer_peer_get_connection_status
get_packet_channel          :: godot.multiplayer_peer_get_packet_channel
get_packet_mode             :: godot.multiplayer_peer_get_packet_mode
get_packet_peer             :: godot.multiplayer_peer_get_packet_peer
get_transfer_channel        :: godot.multiplayer_peer_get_transfer_channel
get_transfer_mode           :: godot.multiplayer_peer_get_transfer_mode
get_unique_id               :: godot.multiplayer_peer_get_unique_id
is_refusing_new_connections :: godot.multiplayer_peer_is_refusing_new_connections
is_server_relay_supported   :: godot.multiplayer_peer_is_server_relay_supported
poll                        :: godot.multiplayer_peer_poll
set_refuse_new_connections  :: godot.multiplayer_peer_set_refuse_new_connections
set_target_peer             :: godot.multiplayer_peer_set_target_peer
set_transfer_channel        :: godot.multiplayer_peer_set_transfer_channel
set_transfer_mode           :: godot.multiplayer_peer_set_transfer_mode
signal_peer_connected       :: godot.multiplayer_peer_signal_peer_connected
signal_peer_disconnected    :: godot.multiplayer_peer_signal_peer_disconnected
