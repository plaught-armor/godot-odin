// Short names for the Tweener procs of package godot: `Tweener.signal_finished(...)` is
// `godot.tweener_signal_finished(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package Tweener

import "../../godot"

Tweener :: godot.Tweener

signal_finished :: godot.tweener_signal_finished
