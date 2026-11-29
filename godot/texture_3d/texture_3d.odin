// Short names for the Texture3D procs of package godot: `texture_3d.create_placeholder(...)` is
// `godot.texture3d_create_placeholder(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package texture_3d

import "../../godot"

Texture3D :: godot.Texture3D

create_placeholder :: godot.texture3d_create_placeholder
get_data           :: godot.texture3d_get_data
get_depth          :: godot.texture3d_get_depth
get_format         :: godot.texture3d_get_format
get_height         :: godot.texture3d_get_height
get_width          :: godot.texture3d_get_width
has_mipmaps        :: godot.texture3d_has_mipmaps
