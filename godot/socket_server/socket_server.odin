// Short names for the SocketServer procs of package godot: `socket_server.is_connection_available(...)` is
// `godot.socket_server_is_connection_available(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package socket_server

import "../../godot"

SocketServer :: godot.SocketServer

is_connection_available :: godot.socket_server_is_connection_available
is_listening            :: godot.socket_server_is_listening
stop                    :: godot.socket_server_stop
take_socket_connection  :: godot.socket_server_take_socket_connection
