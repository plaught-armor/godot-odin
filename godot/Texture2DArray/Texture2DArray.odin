// Short names for the Texture2DArray procs of package godot: `Texture2DArray.create_placeholder(...)` is
// `godot.texture2d_array_create_placeholder(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package Texture2DArray

import "../../godot"

Texture2DArray :: godot.Texture2DArray

create_placeholder :: godot.texture2d_array_create_placeholder
