// Short names for the PointLight2D procs of package godot: `point_light_2d.get_texture(...)` is
// `godot.point_light2d_get_texture(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package point_light_2d

import "../../godot"

PointLight2D :: godot.PointLight2D

get_texture        :: godot.point_light2d_get_texture
get_texture_offset :: godot.point_light2d_get_texture_offset
get_texture_scale  :: godot.point_light2d_get_texture_scale
set_texture        :: godot.point_light2d_set_texture
set_texture_offset :: godot.point_light2d_set_texture_offset
set_texture_scale  :: godot.point_light2d_set_texture_scale
