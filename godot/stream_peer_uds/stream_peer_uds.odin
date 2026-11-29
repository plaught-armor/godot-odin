// Short names for the StreamPeerUDS procs of package godot: `stream_peer_uds.bind(...)` is
// `godot.stream_peer_uds_bind(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package stream_peer_uds

import "../../godot"

StreamPeerUDS :: godot.StreamPeerUDS

bind               :: godot.stream_peer_uds_bind
connect_to_host    :: godot.stream_peer_uds_connect_to_host
get_connected_path :: godot.stream_peer_uds_get_connected_path
