// Short names for the StreamPeerSocket procs of package godot: `stream_peer_socket.disconnect_from_host(...)` is
// `godot.stream_peer_socket_disconnect_from_host(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package stream_peer_socket

import "../../godot"

StreamPeerSocket :: godot.StreamPeerSocket

disconnect_from_host :: godot.stream_peer_socket_disconnect_from_host
get_status           :: godot.stream_peer_socket_get_status
poll                 :: godot.stream_peer_socket_poll
