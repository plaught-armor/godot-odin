// Short names for the CameraServer procs of package godot: `camera_server.add_feed(...)` is
// `godot.camera_server_add_feed(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package camera_server

import "../../godot"

CameraServer :: godot.CameraServer

singleton                   :: godot.camera_server_singleton

add_feed                    :: godot.camera_server_add_feed
feeds                       :: godot.camera_server_feeds
get_feed                    :: godot.camera_server_get_feed
get_feed_count              :: godot.camera_server_get_feed_count
is_monitoring_feeds         :: godot.camera_server_is_monitoring_feeds
remove_feed                 :: godot.camera_server_remove_feed
set_monitoring_feeds        :: godot.camera_server_set_monitoring_feeds
signal_camera_feed_added    :: godot.camera_server_signal_camera_feed_added
signal_camera_feed_removed  :: godot.camera_server_signal_camera_feed_removed
signal_camera_feeds_updated :: godot.camera_server_signal_camera_feeds_updated
