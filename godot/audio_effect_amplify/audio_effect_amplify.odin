// Short names for the AudioEffectAmplify procs of package godot: `audio_effect_amplify.get_volume_db(...)` is
// `godot.audio_effect_amplify_get_volume_db(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package audio_effect_amplify

import "../../godot"

AudioEffectAmplify :: godot.AudioEffectAmplify

get_volume_db     :: godot.audio_effect_amplify_get_volume_db
get_volume_linear :: godot.audio_effect_amplify_get_volume_linear
set_volume_db     :: godot.audio_effect_amplify_set_volume_db
set_volume_linear :: godot.audio_effect_amplify_set_volume_linear
