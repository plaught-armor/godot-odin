// Short names for the MainLoop procs of package godot: `main_loop.signal_on_request_permissions_result(...)` is
// `godot.main_loop_signal_on_request_permissions_result(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package main_loop

import "../../godot"

MainLoop :: godot.MainLoop

signal_on_request_permissions_result :: godot.main_loop_signal_on_request_permissions_result
