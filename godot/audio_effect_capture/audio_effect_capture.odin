// Short names for the AudioEffectCapture procs of package godot: `audio_effect_capture.can_get_buffer(...)` is
// `godot.audio_effect_capture_can_get_buffer(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package audio_effect_capture

import "../../godot"

AudioEffectCapture :: godot.AudioEffectCapture

can_get_buffer           :: godot.audio_effect_capture_can_get_buffer
clear_buffer             :: godot.audio_effect_capture_clear_buffer
get_buffer               :: godot.audio_effect_capture_get_buffer
get_buffer_length        :: godot.audio_effect_capture_get_buffer_length
get_buffer_length_frames :: godot.audio_effect_capture_get_buffer_length_frames
get_discarded_frames     :: godot.audio_effect_capture_get_discarded_frames
get_frames_available     :: godot.audio_effect_capture_get_frames_available
get_pushed_frames        :: godot.audio_effect_capture_get_pushed_frames
set_buffer_length        :: godot.audio_effect_capture_set_buffer_length
