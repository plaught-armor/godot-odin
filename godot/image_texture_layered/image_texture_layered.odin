// Short names for the ImageTextureLayered procs of package godot: `image_texture_layered.create_from_images(...)` is
// `godot.image_texture_layered_create_from_images(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package image_texture_layered

import "../../godot"

ImageTextureLayered :: godot.ImageTextureLayered

create_from_images :: godot.image_texture_layered_create_from_images
update_layer       :: godot.image_texture_layered_update_layer
