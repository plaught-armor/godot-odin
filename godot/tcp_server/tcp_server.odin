// Short names for the TCPServer procs of package godot: `tcp_server.get_local_port(...)` is
// `godot.tcp_server_get_local_port(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package tcp_server

import "../../godot"

TCPServer :: godot.TCPServer

get_local_port  :: godot.tcp_server_get_local_port
listen          :: godot.tcp_server_listen
take_connection :: godot.tcp_server_take_connection
