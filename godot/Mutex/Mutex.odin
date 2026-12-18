// Short names for the Mutex procs of package godot: `Mutex.lock(...)` is
// `godot.mutex_lock(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package Mutex

import "../../godot"

Mutex :: godot.Mutex

lock     :: godot.mutex_lock
try_lock :: godot.mutex_try_lock
unlock   :: godot.mutex_unlock
