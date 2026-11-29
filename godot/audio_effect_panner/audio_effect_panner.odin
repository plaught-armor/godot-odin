// Short names for the AudioEffectPanner procs of package godot: `audio_effect_panner.get_pan(...)` is
// `godot.audio_effect_panner_get_pan(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package audio_effect_panner

import "../../godot"

AudioEffectPanner :: godot.AudioEffectPanner

get_pan :: godot.audio_effect_panner_get_pan
set_pan :: godot.audio_effect_panner_set_pan
