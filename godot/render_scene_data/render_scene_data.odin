// Short names for the RenderSceneData procs of package godot: `render_scene_data.get_cam_projection(...)` is
// `godot.render_scene_data_get_cam_projection(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package render_scene_data

import "../../godot"

RenderSceneData :: godot.RenderSceneData

get_cam_projection  :: godot.render_scene_data_get_cam_projection
get_cam_transform   :: godot.render_scene_data_get_cam_transform
get_uniform_buffer  :: godot.render_scene_data_get_uniform_buffer
get_view_count      :: godot.render_scene_data_get_view_count
get_view_eye_offset :: godot.render_scene_data_get_view_eye_offset
get_view_projection :: godot.render_scene_data_get_view_projection
