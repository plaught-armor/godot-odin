// Short names for the CameraFeed procs of package godot: `camera_feed.get_datatype(...)` is
// `godot.camera_feed_get_datatype(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package camera_feed

import "../../godot"

CameraFeed :: godot.CameraFeed

get_datatype          :: godot.camera_feed_get_datatype
get_formats           :: godot.camera_feed_get_formats
get_id                :: godot.camera_feed_get_id
get_name              :: godot.camera_feed_get_name
get_position          :: godot.camera_feed_get_position
get_texture_tex_id    :: godot.camera_feed_get_texture_tex_id
get_transform         :: godot.camera_feed_get_transform
is_active             :: godot.camera_feed_is_active
set_active            :: godot.camera_feed_set_active
set_external          :: godot.camera_feed_set_external
set_format            :: godot.camera_feed_set_format
set_name              :: godot.camera_feed_set_name
set_position          :: godot.camera_feed_set_position
set_rgb_image         :: godot.camera_feed_set_rgb_image
set_transform         :: godot.camera_feed_set_transform
set_ycbcr_image       :: godot.camera_feed_set_ycbcr_image
set_ycbcr_images      :: godot.camera_feed_set_ycbcr_images
signal_format_changed :: godot.camera_feed_signal_format_changed
signal_frame_changed  :: godot.camera_feed_signal_frame_changed
