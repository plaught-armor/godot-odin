// Short names for the ImageTexture procs of package godot: `image_texture.create_from_image(...)` is
// `godot.image_texture_create_from_image(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package image_texture

import "../../godot"

ImageTexture :: godot.ImageTexture

create_from_image :: godot.image_texture_create_from_image
set_image         :: godot.image_texture_set_image
set_size_override :: godot.image_texture_set_size_override
update            :: godot.image_texture_update
