// Short names for the RenderData procs of package godot: `render_data.get_camera_attributes(...)` is
// `godot.render_data_get_camera_attributes(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package render_data

import "../../godot"

RenderData :: godot.RenderData

get_camera_attributes    :: godot.render_data_get_camera_attributes
get_environment          :: godot.render_data_get_environment
get_render_scene_buffers :: godot.render_data_get_render_scene_buffers
get_render_scene_data    :: godot.render_data_get_render_scene_data
