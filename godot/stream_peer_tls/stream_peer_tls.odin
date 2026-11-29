// Short names for the StreamPeerTLS procs of package godot: `stream_peer_tls.accept_stream(...)` is
// `godot.stream_peer_tls_accept_stream(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package stream_peer_tls

import "../../godot"

StreamPeerTLS :: godot.StreamPeerTLS

accept_stream          :: godot.stream_peer_tls_accept_stream
connect_to_stream      :: godot.stream_peer_tls_connect_to_stream
disconnect_from_stream :: godot.stream_peer_tls_disconnect_from_stream
get_status             :: godot.stream_peer_tls_get_status
get_stream             :: godot.stream_peer_tls_get_stream
poll                   :: godot.stream_peer_tls_poll
