// Short names for the AudioStreamGenerator procs of package godot: `audio_stream_generator.get_buffer_length(...)` is
// `godot.audio_stream_generator_get_buffer_length(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package audio_stream_generator

import "../../godot"

AudioStreamGenerator :: godot.AudioStreamGenerator

get_buffer_length :: godot.audio_stream_generator_get_buffer_length
get_mix_rate      :: godot.audio_stream_generator_get_mix_rate
get_mix_rate_mode :: godot.audio_stream_generator_get_mix_rate_mode
set_buffer_length :: godot.audio_stream_generator_set_buffer_length
set_mix_rate      :: godot.audio_stream_generator_set_mix_rate
set_mix_rate_mode :: godot.audio_stream_generator_set_mix_rate_mode
