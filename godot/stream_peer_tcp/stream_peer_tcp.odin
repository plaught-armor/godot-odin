// Short names for the StreamPeerTCP procs of package godot: `stream_peer_tcp.bind(...)` is
// `godot.stream_peer_tcp_bind(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package stream_peer_tcp

import "../../godot"

StreamPeerTCP :: godot.StreamPeerTCP

bind               :: godot.stream_peer_tcp_bind
connect_to_host    :: godot.stream_peer_tcp_connect_to_host
get_connected_host :: godot.stream_peer_tcp_get_connected_host
get_connected_port :: godot.stream_peer_tcp_get_connected_port
get_local_port     :: godot.stream_peer_tcp_get_local_port
set_no_delay       :: godot.stream_peer_tcp_set_no_delay
