// Short names for the PacketPeerUDP procs of package godot: `packet_peer_udp.bind(...)` is
// `godot.packet_peer_udp_bind(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package packet_peer_udp

import "../../godot"

PacketPeerUDP :: godot.PacketPeerUDP

bind                  :: godot.packet_peer_udp_bind
close                 :: godot.packet_peer_udp_close
connect_to_host       :: godot.packet_peer_udp_connect_to_host
get_local_port        :: godot.packet_peer_udp_get_local_port
get_packet_ip         :: godot.packet_peer_udp_get_packet_ip
get_packet_port       :: godot.packet_peer_udp_get_packet_port
is_bound              :: godot.packet_peer_udp_is_bound
is_socket_connected   :: godot.packet_peer_udp_is_socket_connected
join_multicast_group  :: godot.packet_peer_udp_join_multicast_group
leave_multicast_group :: godot.packet_peer_udp_leave_multicast_group
set_broadcast_enabled :: godot.packet_peer_udp_set_broadcast_enabled
set_dest_address      :: godot.packet_peer_udp_set_dest_address
wait                  :: godot.packet_peer_udp_wait
