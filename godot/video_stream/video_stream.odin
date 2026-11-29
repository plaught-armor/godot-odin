// Short names for the VideoStream procs of package godot: `video_stream.get_file(...)` is
// `godot.video_stream_get_file(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package video_stream

import "../../godot"

VideoStream :: godot.VideoStream

get_file :: godot.video_stream_get_file
set_file :: godot.video_stream_set_file
