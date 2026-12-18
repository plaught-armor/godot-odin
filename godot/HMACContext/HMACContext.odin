// Short names for the HMACContext procs of package godot: `HMACContext.finish(...)` is
// `godot.hmac_context_finish(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package HMACContext

import "../../godot"

HMACContext :: godot.HMACContext

finish :: godot.hmac_context_finish
start  :: godot.hmac_context_start
update :: godot.hmac_context_update
