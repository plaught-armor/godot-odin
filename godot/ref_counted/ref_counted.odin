// Short names for the RefCounted procs of package godot: `ref_counted.get_reference_count(...)` is
// `godot.ref_counted_get_reference_count(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package ref_counted

import "../../godot"

RefCounted :: godot.RefCounted

get_reference_count :: godot.ref_counted_get_reference_count
init_ref            :: godot.ref_counted_init_ref
reference           :: godot.ref_counted_reference
unreference         :: godot.ref_counted_unreference
