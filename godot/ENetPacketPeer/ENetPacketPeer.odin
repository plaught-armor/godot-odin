// Short names for the ENetPacketPeer procs of package godot: `ENetPacketPeer.get_channels(...)` is
// `godot.e_net_packet_peer_get_channels(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package ENetPacketPeer

import "../../godot"

ENetPacketPeer :: godot.ENetPacketPeer

PACKET_LOSS_SCALE        :: godot.ENetPacketPeer_PACKET_LOSS_SCALE
PACKET_THROTTLE_SCALE    :: godot.ENetPacketPeer_PACKET_THROTTLE_SCALE
FLAG_RELIABLE            :: godot.ENetPacketPeer_FLAG_RELIABLE
FLAG_UNSEQUENCED         :: godot.ENetPacketPeer_FLAG_UNSEQUENCED
FLAG_UNRELIABLE_FRAGMENT :: godot.ENetPacketPeer_FLAG_UNRELIABLE_FRAGMENT

get_channels          :: godot.e_net_packet_peer_get_channels
get_packet_flags      :: godot.e_net_packet_peer_get_packet_flags
get_remote_address    :: godot.e_net_packet_peer_get_remote_address
get_remote_port       :: godot.e_net_packet_peer_get_remote_port
get_state             :: godot.e_net_packet_peer_get_state
get_statistic         :: godot.e_net_packet_peer_get_statistic
is_active             :: godot.e_net_packet_peer_is_active
peer_disconnect       :: godot.e_net_packet_peer_peer_disconnect
peer_disconnect_later :: godot.e_net_packet_peer_peer_disconnect_later
peer_disconnect_now   :: godot.e_net_packet_peer_peer_disconnect_now
ping                  :: godot.e_net_packet_peer_ping
ping_interval         :: godot.e_net_packet_peer_ping_interval
reset                 :: godot.e_net_packet_peer_reset
send                  :: godot.e_net_packet_peer_send
set_timeout           :: godot.e_net_packet_peer_set_timeout
throttle_configure    :: godot.e_net_packet_peer_throttle_configure
