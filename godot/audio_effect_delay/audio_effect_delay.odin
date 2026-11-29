// Short names for the AudioEffectDelay procs of package godot: `audio_effect_delay.get_dry(...)` is
// `godot.audio_effect_delay_get_dry(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package audio_effect_delay

import "../../godot"

AudioEffectDelay :: godot.AudioEffectDelay

get_dry               :: godot.audio_effect_delay_get_dry
get_feedback_delay_ms :: godot.audio_effect_delay_get_feedback_delay_ms
get_feedback_level_db :: godot.audio_effect_delay_get_feedback_level_db
get_feedback_lowpass  :: godot.audio_effect_delay_get_feedback_lowpass
get_tap1_delay_ms     :: godot.audio_effect_delay_get_tap1_delay_ms
get_tap1_level_db     :: godot.audio_effect_delay_get_tap1_level_db
get_tap1_pan          :: godot.audio_effect_delay_get_tap1_pan
get_tap2_delay_ms     :: godot.audio_effect_delay_get_tap2_delay_ms
get_tap2_level_db     :: godot.audio_effect_delay_get_tap2_level_db
get_tap2_pan          :: godot.audio_effect_delay_get_tap2_pan
is_feedback_active    :: godot.audio_effect_delay_is_feedback_active
is_tap1_active        :: godot.audio_effect_delay_is_tap1_active
is_tap2_active        :: godot.audio_effect_delay_is_tap2_active
set_dry               :: godot.audio_effect_delay_set_dry
set_feedback_active   :: godot.audio_effect_delay_set_feedback_active
set_feedback_delay_ms :: godot.audio_effect_delay_set_feedback_delay_ms
set_feedback_level_db :: godot.audio_effect_delay_set_feedback_level_db
set_feedback_lowpass  :: godot.audio_effect_delay_set_feedback_lowpass
set_tap1_active       :: godot.audio_effect_delay_set_tap1_active
set_tap1_delay_ms     :: godot.audio_effect_delay_set_tap1_delay_ms
set_tap1_level_db     :: godot.audio_effect_delay_set_tap1_level_db
set_tap1_pan          :: godot.audio_effect_delay_set_tap1_pan
set_tap2_active       :: godot.audio_effect_delay_set_tap2_active
set_tap2_delay_ms     :: godot.audio_effect_delay_set_tap2_delay_ms
set_tap2_level_db     :: godot.audio_effect_delay_set_tap2_level_db
set_tap2_pan          :: godot.audio_effect_delay_set_tap2_pan
