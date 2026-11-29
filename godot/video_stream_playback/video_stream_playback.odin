// Short names for the VideoStreamPlayback procs of package godot: `video_stream_playback.mix_audio(...)` is
// `godot.video_stream_playback_mix_audio(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package video_stream_playback

import "../../godot"

VideoStreamPlayback :: godot.VideoStreamPlayback

mix_audio :: godot.video_stream_playback_mix_audio
