// Short names for the AudioEffectRecord procs of package godot: `audio_effect_record.get_format(...)` is
// `godot.audio_effect_record_get_format(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package audio_effect_record

import "../../godot"

AudioEffectRecord :: godot.AudioEffectRecord

get_format           :: godot.audio_effect_record_get_format
get_recording        :: godot.audio_effect_record_get_recording
is_recording_active  :: godot.audio_effect_record_is_recording_active
set_format           :: godot.audio_effect_record_set_format
set_recording_active :: godot.audio_effect_record_set_recording_active
