// Short names for the WeakRef procs of package godot: `weak_ref.get_ref(...)` is
// `godot.weak_ref_get_ref(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package weak_ref

import "../../godot"

WeakRef :: godot.WeakRef

get_ref :: godot.weak_ref_get_ref
