// Short names for the MethodTweener procs of package godot: `method_tweener.set_delay(...)` is
// `godot.method_tweener_set_delay(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package method_tweener

import "../../godot"

MethodTweener :: godot.MethodTweener

set_delay :: godot.method_tweener_set_delay
set_ease  :: godot.method_tweener_set_ease
set_trans :: godot.method_tweener_set_trans
