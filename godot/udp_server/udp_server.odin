// Short names for the UDPServer procs of package godot: `udp_server.get_local_port(...)` is
// `godot.udp_server_get_local_port(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package udp_server

import "../../godot"

UDPServer :: godot.UDPServer

get_local_port              :: godot.udp_server_get_local_port
get_max_pending_connections :: godot.udp_server_get_max_pending_connections
is_connection_available     :: godot.udp_server_is_connection_available
is_listening                :: godot.udp_server_is_listening
listen                      :: godot.udp_server_listen
poll                        :: godot.udp_server_poll
set_max_pending_connections :: godot.udp_server_set_max_pending_connections
stop                        :: godot.udp_server_stop
take_connection             :: godot.udp_server_take_connection
