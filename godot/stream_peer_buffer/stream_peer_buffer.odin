// Short names for the StreamPeerBuffer procs of package godot: `stream_peer_buffer.clear(...)` is
// `godot.stream_peer_buffer_clear(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package stream_peer_buffer

import "../../godot"

StreamPeerBuffer :: godot.StreamPeerBuffer

clear          :: godot.stream_peer_buffer_clear
duplicate      :: godot.stream_peer_buffer_duplicate
get_data_array :: godot.stream_peer_buffer_get_data_array
get_position   :: godot.stream_peer_buffer_get_position
get_size       :: godot.stream_peer_buffer_get_size
resize         :: godot.stream_peer_buffer_resize
seek           :: godot.stream_peer_buffer_seek
set_data_array :: godot.stream_peer_buffer_set_data_array
