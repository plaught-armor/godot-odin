// Short names for the ImageTexture3D procs of package godot: `image_texture_3d.create(...)` is
// `godot.image_texture3d_create(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package image_texture_3d

import "../../godot"

ImageTexture3D :: godot.ImageTexture3D

create :: godot.image_texture3d_create
update :: godot.image_texture3d_update
