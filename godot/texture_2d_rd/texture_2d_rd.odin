// Short names for the Texture2DRD procs of package godot: `texture_2d_rd.get_texture_rd_rid(...)` is
// `godot.texture2drd_get_texture_rd_rid(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package texture_2d_rd

import "../../godot"

Texture2DRD :: godot.Texture2DRD

get_texture_rd_rid :: godot.texture2drd_get_texture_rd_rid
set_texture_rd_rid :: godot.texture2drd_set_texture_rd_rid
