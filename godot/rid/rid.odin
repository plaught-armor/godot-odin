// Short names for the RID procs of package godot: `rid.get_id(...)` is
// `godot.rid_get_id(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package rid

import "../../godot"

RID :: godot.RID

// The constructors, picked by the argument types: () or (RID).
new      :: godot.rid_new

get_id   :: godot.rid_get_id
is_valid :: godot.rid_is_valid
