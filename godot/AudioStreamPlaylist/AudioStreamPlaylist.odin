// Short names for the AudioStreamPlaylist procs of package godot: `AudioStreamPlaylist.get_bpm(...)` is
// `godot.audio_stream_playlist_get_bpm(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package AudioStreamPlaylist

import "../../godot"

AudioStreamPlaylist :: godot.AudioStreamPlaylist

MAX_STREAMS :: godot.AudioStreamPlaylist_MAX_STREAMS

get_bpm          :: godot.audio_stream_playlist_get_bpm
get_fade_time    :: godot.audio_stream_playlist_get_fade_time
get_list_stream  :: godot.audio_stream_playlist_get_list_stream
get_shuffle      :: godot.audio_stream_playlist_get_shuffle
get_stream_count :: godot.audio_stream_playlist_get_stream_count
has_loop         :: godot.audio_stream_playlist_has_loop
set_fade_time    :: godot.audio_stream_playlist_set_fade_time
set_list_stream  :: godot.audio_stream_playlist_set_list_stream
set_loop         :: godot.audio_stream_playlist_set_loop
set_shuffle      :: godot.audio_stream_playlist_set_shuffle
set_stream_count :: godot.audio_stream_playlist_set_stream_count
