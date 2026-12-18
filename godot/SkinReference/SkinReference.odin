// Short names for the SkinReference procs of package godot: `SkinReference.get_skeleton(...)` is
// `godot.skin_reference_get_skeleton(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package SkinReference

import "../../godot"

SkinReference :: godot.SkinReference

get_skeleton :: godot.skin_reference_get_skeleton
get_skin     :: godot.skin_reference_get_skin
