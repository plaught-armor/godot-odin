// Short names for the AudioEffectFilter procs of package godot: `audio_effect_filter.get_cutoff(...)` is
// `godot.audio_effect_filter_get_cutoff(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package audio_effect_filter

import "../../godot"

AudioEffectFilter :: godot.AudioEffectFilter

get_cutoff    :: godot.audio_effect_filter_get_cutoff
get_db        :: godot.audio_effect_filter_get_db
get_gain      :: godot.audio_effect_filter_get_gain
get_resonance :: godot.audio_effect_filter_get_resonance
set_cutoff    :: godot.audio_effect_filter_set_cutoff
set_db        :: godot.audio_effect_filter_set_db
set_gain      :: godot.audio_effect_filter_set_gain
set_resonance :: godot.audio_effect_filter_set_resonance
