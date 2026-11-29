// Short names for the HashingContext procs of package godot: `hashing_context.finish(...)` is
// `godot.hashing_context_finish(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package hashing_context

import "../../godot"

HashingContext :: godot.HashingContext

finish :: godot.hashing_context_finish
start  :: godot.hashing_context_start
update :: godot.hashing_context_update
