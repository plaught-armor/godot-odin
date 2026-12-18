// Short names for the AudioStreamPlayer procs of package godot: `audio_stream_player.get_bus(...)` is
// `godot.audio_stream_player_get_bus(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package audio_stream_player

import "../../godot"

AudioStreamPlayer :: godot.AudioStreamPlayer

get_bus               :: godot.audio_stream_player_get_bus
get_max_polyphony     :: godot.audio_stream_player_get_max_polyphony
get_mix_target        :: godot.audio_stream_player_get_mix_target
get_pitch_scale       :: godot.audio_stream_player_get_pitch_scale
get_playback_position :: godot.audio_stream_player_get_playback_position
get_playback_type     :: godot.audio_stream_player_get_playback_type
get_stream            :: godot.audio_stream_player_get_stream
get_stream_paused     :: godot.audio_stream_player_get_stream_paused
get_stream_playback   :: godot.audio_stream_player_get_stream_playback
get_volume_db         :: godot.audio_stream_player_get_volume_db
get_volume_linear     :: godot.audio_stream_player_get_volume_linear
has_stream_playback   :: godot.audio_stream_player_has_stream_playback
is_autoplay_enabled   :: godot.audio_stream_player_is_autoplay_enabled
is_playing            :: godot.audio_stream_player_is_playing
play                  :: godot.audio_stream_player_play
seek                  :: godot.audio_stream_player_seek
set_autoplay          :: godot.audio_stream_player_set_autoplay
set_bus               :: godot.audio_stream_player_set_bus
set_max_polyphony     :: godot.audio_stream_player_set_max_polyphony
set_mix_target        :: godot.audio_stream_player_set_mix_target
set_pitch_scale       :: godot.audio_stream_player_set_pitch_scale
set_playback_type     :: godot.audio_stream_player_set_playback_type
set_playing           :: godot.audio_stream_player_set_playing
set_stream            :: godot.audio_stream_player_set_stream
set_stream_paused     :: godot.audio_stream_player_set_stream_paused
set_volume_db         :: godot.audio_stream_player_set_volume_db
set_volume_linear     :: godot.audio_stream_player_set_volume_linear
signal_finished       :: godot.audio_stream_player_signal_finished
stop                  :: godot.audio_stream_player_stop
