// Short names for the UDSServer procs of package godot: `uds_server.listen(...)` is
// `godot.uds_server_listen(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package uds_server

import "../../godot"

UDSServer :: godot.UDSServer

listen          :: godot.uds_server_listen
take_connection :: godot.uds_server_take_connection
