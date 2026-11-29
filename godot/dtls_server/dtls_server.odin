// Short names for the DTLSServer procs of package godot: `dtls_server.setup(...)` is
// `godot.dtls_server_setup(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package dtls_server

import "../../godot"

DTLSServer :: godot.DTLSServer

setup           :: godot.dtls_server_setup
take_connection :: godot.dtls_server_take_connection
