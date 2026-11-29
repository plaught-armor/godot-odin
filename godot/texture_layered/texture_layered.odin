// Short names for the TextureLayered procs of package godot: `texture_layered.get_format(...)` is
// `godot.texture_layered_get_format(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package texture_layered

import "../../godot"

TextureLayered :: godot.TextureLayered

get_format       :: godot.texture_layered_get_format
get_height       :: godot.texture_layered_get_height
get_layer_data   :: godot.texture_layered_get_layer_data
get_layered_type :: godot.texture_layered_get_layered_type
get_layers       :: godot.texture_layered_get_layers
get_width        :: godot.texture_layered_get_width
has_mipmaps      :: godot.texture_layered_has_mipmaps
