// Short names for the Texture2DArray procs of package godot: `texture_2d_array.create_placeholder(...)` is
// `godot.texture2d_array_create_placeholder(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package texture_2d_array

import "../../godot"

Texture2DArray :: godot.Texture2DArray

create_placeholder :: godot.texture2d_array_create_placeholder
