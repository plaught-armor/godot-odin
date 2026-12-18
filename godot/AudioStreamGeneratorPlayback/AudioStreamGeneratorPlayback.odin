// Short names for the AudioStreamGeneratorPlayback procs of package godot: `AudioStreamGeneratorPlayback.can_push_buffer(...)` is
// `godot.audio_stream_generator_playback_can_push_buffer(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package AudioStreamGeneratorPlayback

import "../../godot"

AudioStreamGeneratorPlayback :: godot.AudioStreamGeneratorPlayback

can_push_buffer      :: godot.audio_stream_generator_playback_can_push_buffer
clear_buffer         :: godot.audio_stream_generator_playback_clear_buffer
get_frames_available :: godot.audio_stream_generator_playback_get_frames_available
get_skips            :: godot.audio_stream_generator_playback_get_skips
push_buffer          :: godot.audio_stream_generator_playback_push_buffer
push_frame           :: godot.audio_stream_generator_playback_push_frame
