// Short names for the PacketPeer procs of package godot: `packet_peer.get_available_packet_count(...)` is
// `godot.packet_peer_get_available_packet_count(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package packet_peer

import "../../godot"

PacketPeer :: godot.PacketPeer

get_available_packet_count :: godot.packet_peer_get_available_packet_count
get_encode_buffer_max_size :: godot.packet_peer_get_encode_buffer_max_size
get_packet                 :: godot.packet_peer_get_packet
get_packet_error           :: godot.packet_peer_get_packet_error
get_var                    :: godot.packet_peer_get_var
put_packet                 :: godot.packet_peer_put_packet
put_var                    :: godot.packet_peer_put_var
set_encode_buffer_max_size :: godot.packet_peer_set_encode_buffer_max_size
