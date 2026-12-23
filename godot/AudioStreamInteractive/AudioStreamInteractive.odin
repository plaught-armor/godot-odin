// Short names for the AudioStreamInteractive procs of package godot: `AudioStreamInteractive.add_transition(...)` is
// `godot.audio_stream_interactive_add_transition(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package AudioStreamInteractive

import "../../godot"

AudioStreamInteractive :: godot.AudioStreamInteractive

CLIP_ANY :: godot.AudioStreamInteractive_CLIP_ANY

add_transition                  :: godot.audio_stream_interactive_add_transition
erase_transition                :: godot.audio_stream_interactive_erase_transition
get_clip_auto_advance           :: godot.audio_stream_interactive_get_clip_auto_advance
get_clip_auto_advance_next_clip :: godot.audio_stream_interactive_get_clip_auto_advance_next_clip
get_clip_count                  :: godot.audio_stream_interactive_get_clip_count
get_clip_name                   :: godot.audio_stream_interactive_get_clip_name
get_clip_stream                 :: godot.audio_stream_interactive_get_clip_stream
get_initial_clip                :: godot.audio_stream_interactive_get_initial_clip
get_transition_fade_beats       :: godot.audio_stream_interactive_get_transition_fade_beats
get_transition_fade_mode        :: godot.audio_stream_interactive_get_transition_fade_mode
get_transition_filler_clip      :: godot.audio_stream_interactive_get_transition_filler_clip
get_transition_from_time        :: godot.audio_stream_interactive_get_transition_from_time
get_transition_list             :: godot.audio_stream_interactive_get_transition_list
get_transition_to_time          :: godot.audio_stream_interactive_get_transition_to_time
has_transition                  :: godot.audio_stream_interactive_has_transition
is_transition_holding_previous  :: godot.audio_stream_interactive_is_transition_holding_previous
is_transition_using_filler_clip :: godot.audio_stream_interactive_is_transition_using_filler_clip
set_clip_auto_advance           :: godot.audio_stream_interactive_set_clip_auto_advance
set_clip_auto_advance_next_clip :: godot.audio_stream_interactive_set_clip_auto_advance_next_clip
set_clip_count                  :: godot.audio_stream_interactive_set_clip_count
set_clip_name                   :: godot.audio_stream_interactive_set_clip_name
set_clip_stream                 :: godot.audio_stream_interactive_set_clip_stream
set_initial_clip                :: godot.audio_stream_interactive_set_initial_clip
