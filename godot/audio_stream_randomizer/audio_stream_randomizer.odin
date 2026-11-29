// Short names for the AudioStreamRandomizer procs of package godot: `audio_stream_randomizer.add_stream(...)` is
// `godot.audio_stream_randomizer_add_stream(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package audio_stream_randomizer

import "../../godot"

AudioStreamRandomizer :: godot.AudioStreamRandomizer

add_stream                    :: godot.audio_stream_randomizer_add_stream
get_playback_mode             :: godot.audio_stream_randomizer_get_playback_mode
get_random_pitch              :: godot.audio_stream_randomizer_get_random_pitch
get_random_pitch_semitones    :: godot.audio_stream_randomizer_get_random_pitch_semitones
get_random_volume_offset_db   :: godot.audio_stream_randomizer_get_random_volume_offset_db
get_stream                    :: godot.audio_stream_randomizer_get_stream
get_stream_probability_weight :: godot.audio_stream_randomizer_get_stream_probability_weight
get_streams_count             :: godot.audio_stream_randomizer_get_streams_count
move_stream                   :: godot.audio_stream_randomizer_move_stream
remove_stream                 :: godot.audio_stream_randomizer_remove_stream
set_playback_mode             :: godot.audio_stream_randomizer_set_playback_mode
set_random_pitch              :: godot.audio_stream_randomizer_set_random_pitch
set_random_pitch_semitones    :: godot.audio_stream_randomizer_set_random_pitch_semitones
set_random_volume_offset_db   :: godot.audio_stream_randomizer_set_random_volume_offset_db
set_stream                    :: godot.audio_stream_randomizer_set_stream
set_stream_probability_weight :: godot.audio_stream_randomizer_set_stream_probability_weight
set_streams_count             :: godot.audio_stream_randomizer_set_streams_count
