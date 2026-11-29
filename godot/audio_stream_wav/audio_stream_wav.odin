// Short names for the AudioStreamWAV procs of package godot: `audio_stream_wav.get_data(...)` is
// `godot.audio_stream_wav_get_data(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package audio_stream_wav

import "../../godot"

AudioStreamWAV :: godot.AudioStreamWAV

get_data         :: godot.audio_stream_wav_get_data
get_format       :: godot.audio_stream_wav_get_format
get_loop_begin   :: godot.audio_stream_wav_get_loop_begin
get_loop_end     :: godot.audio_stream_wav_get_loop_end
get_loop_mode    :: godot.audio_stream_wav_get_loop_mode
get_mix_rate     :: godot.audio_stream_wav_get_mix_rate
get_tags         :: godot.audio_stream_wav_get_tags
is_stereo        :: godot.audio_stream_wav_is_stereo
load_from_buffer :: godot.audio_stream_wav_load_from_buffer
load_from_file   :: godot.audio_stream_wav_load_from_file
save_to_wav      :: godot.audio_stream_wav_save_to_wav
set_data         :: godot.audio_stream_wav_set_data
set_format       :: godot.audio_stream_wav_set_format
set_loop_begin   :: godot.audio_stream_wav_set_loop_begin
set_loop_end     :: godot.audio_stream_wav_set_loop_end
set_loop_mode    :: godot.audio_stream_wav_set_loop_mode
set_mix_rate     :: godot.audio_stream_wav_set_mix_rate
set_stereo       :: godot.audio_stream_wav_set_stereo
set_tags         :: godot.audio_stream_wav_set_tags
