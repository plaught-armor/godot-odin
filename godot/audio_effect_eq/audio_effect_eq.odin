// Short names for the AudioEffectEQ procs of package godot: `audio_effect_eq.get_band_count(...)` is
// `godot.audio_effect_eq_get_band_count(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package audio_effect_eq

import "../../godot"

AudioEffectEQ :: godot.AudioEffectEQ

get_band_count   :: godot.audio_effect_eq_get_band_count
get_band_gain_db :: godot.audio_effect_eq_get_band_gain_db
set_band_gain_db :: godot.audio_effect_eq_set_band_gain_db
