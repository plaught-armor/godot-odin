// Short names for the WebSocketPeer procs of package godot: `web_socket_peer.accept_stream(...)` is
// `godot.web_socket_peer_accept_stream(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package web_socket_peer

import "../../godot"

WebSocketPeer :: godot.WebSocketPeer

accept_stream                        :: godot.web_socket_peer_accept_stream
close                                :: godot.web_socket_peer_close
connect_to_url                       :: godot.web_socket_peer_connect_to_url
get_close_code                       :: godot.web_socket_peer_get_close_code
get_close_reason                     :: godot.web_socket_peer_get_close_reason
get_connected_host                   :: godot.web_socket_peer_get_connected_host
get_connected_port                   :: godot.web_socket_peer_get_connected_port
get_current_outbound_buffered_amount :: godot.web_socket_peer_get_current_outbound_buffered_amount
get_handshake_headers                :: godot.web_socket_peer_get_handshake_headers
get_heartbeat_interval               :: godot.web_socket_peer_get_heartbeat_interval
get_inbound_buffer_size              :: godot.web_socket_peer_get_inbound_buffer_size
get_max_queued_packets               :: godot.web_socket_peer_get_max_queued_packets
get_outbound_buffer_size             :: godot.web_socket_peer_get_outbound_buffer_size
get_ready_state                      :: godot.web_socket_peer_get_ready_state
get_requested_url                    :: godot.web_socket_peer_get_requested_url
get_selected_protocol                :: godot.web_socket_peer_get_selected_protocol
get_supported_protocols              :: godot.web_socket_peer_get_supported_protocols
poll                                 :: godot.web_socket_peer_poll
send                                 :: godot.web_socket_peer_send
send_text                            :: godot.web_socket_peer_send_text
set_handshake_headers                :: godot.web_socket_peer_set_handshake_headers
set_heartbeat_interval               :: godot.web_socket_peer_set_heartbeat_interval
set_inbound_buffer_size              :: godot.web_socket_peer_set_inbound_buffer_size
set_max_queued_packets               :: godot.web_socket_peer_set_max_queued_packets
set_no_delay                         :: godot.web_socket_peer_set_no_delay
set_outbound_buffer_size             :: godot.web_socket_peer_set_outbound_buffer_size
set_supported_protocols              :: godot.web_socket_peer_set_supported_protocols
was_string_packet                    :: godot.web_socket_peer_was_string_packet
