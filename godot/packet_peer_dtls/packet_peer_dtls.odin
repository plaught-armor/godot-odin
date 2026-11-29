// Short names for the PacketPeerDTLS procs of package godot: `packet_peer_dtls.connect_to_peer(...)` is
// `godot.packet_peer_dtls_connect_to_peer(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package packet_peer_dtls

import "../../godot"

PacketPeerDTLS :: godot.PacketPeerDTLS

connect_to_peer      :: godot.packet_peer_dtls_connect_to_peer
disconnect_from_peer :: godot.packet_peer_dtls_disconnect_from_peer
get_status           :: godot.packet_peer_dtls_get_status
poll                 :: godot.packet_peer_dtls_poll
