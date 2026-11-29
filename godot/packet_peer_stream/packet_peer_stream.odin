// Short names for the PacketPeerStream procs of package godot: `packet_peer_stream.get_input_buffer_max_size(...)` is
// `godot.packet_peer_stream_get_input_buffer_max_size(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package packet_peer_stream

import "../../godot"

PacketPeerStream :: godot.PacketPeerStream

get_input_buffer_max_size  :: godot.packet_peer_stream_get_input_buffer_max_size
get_output_buffer_max_size :: godot.packet_peer_stream_get_output_buffer_max_size
get_stream_peer            :: godot.packet_peer_stream_get_stream_peer
set_input_buffer_max_size  :: godot.packet_peer_stream_set_input_buffer_max_size
set_output_buffer_max_size :: godot.packet_peer_stream_set_output_buffer_max_size
set_stream_peer            :: godot.packet_peer_stream_set_stream_peer
