// Short names for the StreamPeerGZIP procs of package godot: `stream_peer_gzip.clear(...)` is
// `godot.stream_peer_gzip_clear(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package stream_peer_gzip

import "../../godot"

StreamPeerGZIP :: godot.StreamPeerGZIP

clear               :: godot.stream_peer_gzip_clear
finish              :: godot.stream_peer_gzip_finish
start_compression   :: godot.stream_peer_gzip_start_compression
start_decompression :: godot.stream_peer_gzip_start_decompression
