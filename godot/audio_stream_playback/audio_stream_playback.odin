// Short names for the AudioStreamPlayback procs of package godot: `audio_stream_playback.get_loop_count(...)` is
// `godot.audio_stream_playback_get_loop_count(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package audio_stream_playback

import "../../godot"

AudioStreamPlayback :: godot.AudioStreamPlayback

get_loop_count        :: godot.audio_stream_playback_get_loop_count
get_playback_position :: godot.audio_stream_playback_get_playback_position
get_sample_playback   :: godot.audio_stream_playback_get_sample_playback
is_playing            :: godot.audio_stream_playback_is_playing
mix_audio             :: godot.audio_stream_playback_mix_audio
seek                  :: godot.audio_stream_playback_seek
set_sample_playback   :: godot.audio_stream_playback_set_sample_playback
start                 :: godot.audio_stream_playback_start
stop                  :: godot.audio_stream_playback_stop
