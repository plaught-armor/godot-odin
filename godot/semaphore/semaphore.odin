// Short names for the Semaphore procs of package godot: `semaphore.post(...)` is
// `godot.semaphore_post(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package semaphore

import "../../godot"

Semaphore :: godot.Semaphore

post     :: godot.semaphore_post
try_wait :: godot.semaphore_try_wait
wait     :: godot.semaphore_wait
