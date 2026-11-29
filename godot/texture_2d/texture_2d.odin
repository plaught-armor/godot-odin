// Short names for the Texture2D procs of package godot: `texture_2d.create_placeholder(...)` is
// `godot.texture2d_create_placeholder(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package texture_2d

import "../../godot"

Texture2D :: godot.Texture2D

create_placeholder :: godot.texture2d_create_placeholder
draw               :: godot.texture2d_draw
draw_rect          :: godot.texture2d_draw_rect
draw_rect_region   :: godot.texture2d_draw_rect_region
get_format         :: godot.texture2d_get_format
get_height         :: godot.texture2d_get_height
get_image          :: godot.texture2d_get_image
get_mipmap_count   :: godot.texture2d_get_mipmap_count
get_size           :: godot.texture2d_get_size
get_width          :: godot.texture2d_get_width
has_alpha          :: godot.texture2d_has_alpha
has_mipmaps        :: godot.texture2d_has_mipmaps
