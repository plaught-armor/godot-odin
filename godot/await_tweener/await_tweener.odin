// Short names for the AwaitTweener procs of package godot: `await_tweener.set_timeout(...)` is
// `godot.await_tweener_set_timeout(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package await_tweener

import "../../godot"

AwaitTweener :: godot.AwaitTweener

set_timeout :: godot.await_tweener_set_timeout
