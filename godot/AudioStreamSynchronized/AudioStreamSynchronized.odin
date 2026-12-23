// Short names for the AudioStreamSynchronized procs of package godot: `AudioStreamSynchronized.get_stream_count(...)` is
// `godot.audio_stream_synchronized_get_stream_count(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package AudioStreamSynchronized

import "../../godot"

AudioStreamSynchronized :: godot.AudioStreamSynchronized

MAX_STREAMS :: godot.AudioStreamSynchronized_MAX_STREAMS

get_stream_count       :: godot.audio_stream_synchronized_get_stream_count
get_sync_stream        :: godot.audio_stream_synchronized_get_sync_stream
get_sync_stream_volume :: godot.audio_stream_synchronized_get_sync_stream_volume
set_stream_count       :: godot.audio_stream_synchronized_set_stream_count
set_sync_stream        :: godot.audio_stream_synchronized_set_sync_stream
set_sync_stream_volume :: godot.audio_stream_synchronized_set_sync_stream_volume
