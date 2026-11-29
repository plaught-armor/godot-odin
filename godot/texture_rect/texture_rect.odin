// Short names for the TextureRect procs of package godot: `texture_rect.get_expand_mode(...)` is
// `godot.texture_rect_get_expand_mode(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package texture_rect

import "../../godot"

TextureRect :: godot.TextureRect

get_expand_mode  :: godot.texture_rect_get_expand_mode
get_stretch_mode :: godot.texture_rect_get_stretch_mode
get_texture      :: godot.texture_rect_get_texture
is_flipped_h     :: godot.texture_rect_is_flipped_h
is_flipped_v     :: godot.texture_rect_is_flipped_v
set_expand_mode  :: godot.texture_rect_set_expand_mode
set_flip_h       :: godot.texture_rect_set_flip_h
set_flip_v       :: godot.texture_rect_set_flip_v
set_stretch_mode :: godot.texture_rect_set_stretch_mode
set_texture      :: godot.texture_rect_set_texture
