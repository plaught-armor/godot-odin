// Short names for the CallbackTweener procs of package godot: `callback_tweener.set_delay(...)` is
// `godot.callback_tweener_set_delay(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package callback_tweener

import "../../godot"

CallbackTweener :: godot.CallbackTweener

set_delay :: godot.callback_tweener_set_delay
