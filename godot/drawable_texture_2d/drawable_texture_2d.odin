// Short names for the DrawableTexture2D procs of package godot: `drawable_texture_2d.blit_rect(...)` is
// `godot.drawable_texture2d_blit_rect(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package drawable_texture_2d

import "../../godot"

DrawableTexture2D :: godot.DrawableTexture2D

blit_rect        :: godot.drawable_texture2d_blit_rect
blit_rect_multi  :: godot.drawable_texture2d_blit_rect_multi
generate_mipmaps :: godot.drawable_texture2d_generate_mipmaps
get_use_mipmaps  :: godot.drawable_texture2d_get_use_mipmaps
set_format       :: godot.drawable_texture2d_set_format
set_use_mipmaps  :: godot.drawable_texture2d_set_use_mipmaps
setup            :: godot.drawable_texture2d_setup
