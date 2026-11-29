// Short names for the CanvasTexture procs of package godot: `canvas_texture.get_diffuse_texture(...)` is
// `godot.canvas_texture_get_diffuse_texture(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package canvas_texture

import "../../godot"

CanvasTexture :: godot.CanvasTexture

get_diffuse_texture    :: godot.canvas_texture_get_diffuse_texture
get_normal_texture     :: godot.canvas_texture_get_normal_texture
get_specular_color     :: godot.canvas_texture_get_specular_color
get_specular_shininess :: godot.canvas_texture_get_specular_shininess
get_specular_texture   :: godot.canvas_texture_get_specular_texture
get_texture_filter     :: godot.canvas_texture_get_texture_filter
get_texture_repeat     :: godot.canvas_texture_get_texture_repeat
set_diffuse_texture    :: godot.canvas_texture_set_diffuse_texture
set_normal_texture     :: godot.canvas_texture_set_normal_texture
set_specular_color     :: godot.canvas_texture_set_specular_color
set_specular_shininess :: godot.canvas_texture_set_specular_shininess
set_specular_texture   :: godot.canvas_texture_set_specular_texture
set_texture_filter     :: godot.canvas_texture_set_texture_filter
set_texture_repeat     :: godot.canvas_texture_set_texture_repeat
