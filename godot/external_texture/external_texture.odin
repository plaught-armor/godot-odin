// Short names for the ExternalTexture procs of package godot: `external_texture.get_external_texture_id(...)` is
// `godot.external_texture_get_external_texture_id(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package external_texture

import "../../godot"

ExternalTexture :: godot.ExternalTexture

get_external_texture_id :: godot.external_texture_get_external_texture_id
set_external_buffer_id  :: godot.external_texture_set_external_buffer_id
set_size                :: godot.external_texture_set_size
