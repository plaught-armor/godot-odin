// Short names for the ViewportTexture procs of package godot: `viewport_texture.get_viewport_path_in_scene(...)` is
// `godot.viewport_texture_get_viewport_path_in_scene(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package viewport_texture

import "../../godot"

ViewportTexture :: godot.ViewportTexture

get_viewport_path_in_scene :: godot.viewport_texture_get_viewport_path_in_scene
set_viewport_path_in_scene :: godot.viewport_texture_set_viewport_path_in_scene
