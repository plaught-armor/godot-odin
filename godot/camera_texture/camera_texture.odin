// Short names for the CameraTexture procs of package godot: `camera_texture.get_camera_active(...)` is
// `godot.camera_texture_get_camera_active(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package camera_texture

import "../../godot"

CameraTexture :: godot.CameraTexture

get_camera_active  :: godot.camera_texture_get_camera_active
get_camera_feed_id :: godot.camera_texture_get_camera_feed_id
get_which_feed     :: godot.camera_texture_get_which_feed
set_camera_active  :: godot.camera_texture_set_camera_active
set_camera_feed_id :: godot.camera_texture_set_camera_feed_id
set_which_feed     :: godot.camera_texture_set_which_feed
