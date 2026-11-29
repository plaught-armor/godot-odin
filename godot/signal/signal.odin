// Short names for the Signal procs of package godot: `signal.connect(...)` is
// `godot.signal_connect(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package signal

import "../../godot"

Signal :: godot.Signal

// The constructors, picked by the argument types: (), (Signal) or (object, signal: StringName).
new             :: godot.signal_new

connect         :: godot.signal_connect
destroy         :: godot.signal_destroy
disconnect      :: godot.signal_disconnect
emit            :: godot.signal_emit
get_connections :: godot.signal_get_connections
get_name        :: godot.signal_get_name
get_object      :: godot.signal_get_object
get_object_id   :: godot.signal_get_object_id
has_connections :: godot.signal_has_connections
is_connected    :: godot.signal_is_connected
is_null         :: godot.signal_is_null
