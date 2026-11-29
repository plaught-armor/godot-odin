// Short names for the Cubemap procs of package godot: `cubemap.create_placeholder(...)` is
// `godot.cubemap_create_placeholder(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package cubemap

import "../../godot"

Cubemap :: godot.Cubemap

create_placeholder :: godot.cubemap_create_placeholder
