// Short names for the JSONRPC procs of package godot: `jsonrpc.make_notification(...)` is
// `godot.jsonrpc_make_notification(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package jsonrpc

import "../../godot"

JSONRPC :: godot.JSONRPC

make_notification   :: godot.jsonrpc_make_notification
make_request        :: godot.jsonrpc_make_request
make_response       :: godot.jsonrpc_make_response
make_response_error :: godot.jsonrpc_make_response_error
process_action      :: godot.jsonrpc_process_action
process_string      :: godot.jsonrpc_process_string
set_method          :: godot.jsonrpc_set_method
