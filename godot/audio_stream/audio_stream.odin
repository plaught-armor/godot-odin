// Short names for the AudioStream procs of package godot: `audio_stream.can_be_sampled(...)` is
// `godot.audio_stream_can_be_sampled(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package audio_stream

import "../../godot"

AudioStream :: godot.AudioStream

can_be_sampled                :: godot.audio_stream_can_be_sampled
generate_sample               :: godot.audio_stream_generate_sample
get_length                    :: godot.audio_stream_get_length
instantiate_playback          :: godot.audio_stream_instantiate_playback
is_meta_stream                :: godot.audio_stream_is_meta_stream
is_monophonic                 :: godot.audio_stream_is_monophonic
signal_parameter_list_changed :: godot.audio_stream_signal_parameter_list_changed
