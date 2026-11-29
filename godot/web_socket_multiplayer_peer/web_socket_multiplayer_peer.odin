// Short names for the WebSocketMultiplayerPeer procs of package godot: `web_socket_multiplayer_peer.create_client(...)` is
// `godot.web_socket_multiplayer_peer_create_client(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package web_socket_multiplayer_peer

import "../../godot"

WebSocketMultiplayerPeer :: godot.WebSocketMultiplayerPeer

create_client            :: godot.web_socket_multiplayer_peer_create_client
create_server            :: godot.web_socket_multiplayer_peer_create_server
get_handshake_headers    :: godot.web_socket_multiplayer_peer_get_handshake_headers
get_handshake_timeout    :: godot.web_socket_multiplayer_peer_get_handshake_timeout
get_inbound_buffer_size  :: godot.web_socket_multiplayer_peer_get_inbound_buffer_size
get_max_queued_packets   :: godot.web_socket_multiplayer_peer_get_max_queued_packets
get_outbound_buffer_size :: godot.web_socket_multiplayer_peer_get_outbound_buffer_size
get_peer                 :: godot.web_socket_multiplayer_peer_get_peer
get_peer_address         :: godot.web_socket_multiplayer_peer_get_peer_address
get_peer_port            :: godot.web_socket_multiplayer_peer_get_peer_port
get_supported_protocols  :: godot.web_socket_multiplayer_peer_get_supported_protocols
set_handshake_headers    :: godot.web_socket_multiplayer_peer_set_handshake_headers
set_handshake_timeout    :: godot.web_socket_multiplayer_peer_set_handshake_timeout
set_inbound_buffer_size  :: godot.web_socket_multiplayer_peer_set_inbound_buffer_size
set_max_queued_packets   :: godot.web_socket_multiplayer_peer_set_max_queued_packets
set_outbound_buffer_size :: godot.web_socket_multiplayer_peer_set_outbound_buffer_size
set_supported_protocols  :: godot.web_socket_multiplayer_peer_set_supported_protocols
