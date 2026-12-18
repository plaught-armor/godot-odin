// Short names for the VideoStreamPlayer procs of package godot: `video_stream_player.get_audio_track(...)` is
// `godot.video_stream_player_get_audio_track(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package video_stream_player

import "../../godot"

VideoStreamPlayer :: godot.VideoStreamPlayer

get_audio_track     :: godot.video_stream_player_get_audio_track
get_buffering_msec  :: godot.video_stream_player_get_buffering_msec
get_bus             :: godot.video_stream_player_get_bus
get_speed_scale     :: godot.video_stream_player_get_speed_scale
get_stream          :: godot.video_stream_player_get_stream
get_stream_length   :: godot.video_stream_player_get_stream_length
get_stream_name     :: godot.video_stream_player_get_stream_name
get_stream_position :: godot.video_stream_player_get_stream_position
get_video_texture   :: godot.video_stream_player_get_video_texture
get_volume          :: godot.video_stream_player_get_volume
get_volume_db       :: godot.video_stream_player_get_volume_db
has_autoplay        :: godot.video_stream_player_has_autoplay
has_expand          :: godot.video_stream_player_has_expand
has_loop            :: godot.video_stream_player_has_loop
is_paused           :: godot.video_stream_player_is_paused
is_playing          :: godot.video_stream_player_is_playing
play                :: godot.video_stream_player_play
set_audio_track     :: godot.video_stream_player_set_audio_track
set_autoplay        :: godot.video_stream_player_set_autoplay
set_buffering_msec  :: godot.video_stream_player_set_buffering_msec
set_bus             :: godot.video_stream_player_set_bus
set_expand          :: godot.video_stream_player_set_expand
set_loop            :: godot.video_stream_player_set_loop
set_paused          :: godot.video_stream_player_set_paused
set_speed_scale     :: godot.video_stream_player_set_speed_scale
set_stream          :: godot.video_stream_player_set_stream
set_stream_position :: godot.video_stream_player_set_stream_position
set_volume          :: godot.video_stream_player_set_volume
set_volume_db       :: godot.video_stream_player_set_volume_db
signal_finished     :: godot.video_stream_player_signal_finished
stop                :: godot.video_stream_player_stop
