// Short names for the AESContext procs of package godot: `aes_context.finish(...)` is
// `godot.aes_context_finish(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package aes_context

import "../../godot"

AESContext :: godot.AESContext

finish       :: godot.aes_context_finish
get_iv_state :: godot.aes_context_get_iv_state
start        :: godot.aes_context_start
update       :: godot.aes_context_update
