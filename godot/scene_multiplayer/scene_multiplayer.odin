// Short names for the SceneMultiplayer procs of package godot: `scene_multiplayer.clear(...)` is
// `godot.scene_multiplayer_clear(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package scene_multiplayer

import "../../godot"

SceneMultiplayer :: godot.SceneMultiplayer

clear                             :: godot.scene_multiplayer_clear
complete_auth                     :: godot.scene_multiplayer_complete_auth
disconnect_peer                   :: godot.scene_multiplayer_disconnect_peer
get_auth_callback                 :: godot.scene_multiplayer_get_auth_callback
get_auth_timeout                  :: godot.scene_multiplayer_get_auth_timeout
get_authenticating_peers          :: godot.scene_multiplayer_get_authenticating_peers
get_max_delta_packet_size         :: godot.scene_multiplayer_get_max_delta_packet_size
get_max_sync_packet_size          :: godot.scene_multiplayer_get_max_sync_packet_size
get_root_path                     :: godot.scene_multiplayer_get_root_path
is_object_decoding_allowed        :: godot.scene_multiplayer_is_object_decoding_allowed
is_refusing_new_connections       :: godot.scene_multiplayer_is_refusing_new_connections
is_server_relay_enabled           :: godot.scene_multiplayer_is_server_relay_enabled
send_auth                         :: godot.scene_multiplayer_send_auth
send_bytes                        :: godot.scene_multiplayer_send_bytes
set_allow_object_decoding         :: godot.scene_multiplayer_set_allow_object_decoding
set_auth_callback                 :: godot.scene_multiplayer_set_auth_callback
set_auth_timeout                  :: godot.scene_multiplayer_set_auth_timeout
set_max_delta_packet_size         :: godot.scene_multiplayer_set_max_delta_packet_size
set_max_sync_packet_size          :: godot.scene_multiplayer_set_max_sync_packet_size
set_refuse_new_connections        :: godot.scene_multiplayer_set_refuse_new_connections
set_root_path                     :: godot.scene_multiplayer_set_root_path
set_server_relay_enabled          :: godot.scene_multiplayer_set_server_relay_enabled
signal_peer_authenticating        :: godot.scene_multiplayer_signal_peer_authenticating
signal_peer_authentication_failed :: godot.scene_multiplayer_signal_peer_authentication_failed
signal_peer_packet                :: godot.scene_multiplayer_signal_peer_packet
