// Short names for the AudioEffectLimiter procs of package godot: `audio_effect_limiter.get_ceiling_db(...)` is
// `godot.audio_effect_limiter_get_ceiling_db(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package audio_effect_limiter

import "../../godot"

AudioEffectLimiter :: godot.AudioEffectLimiter

get_ceiling_db      :: godot.audio_effect_limiter_get_ceiling_db
get_soft_clip_db    :: godot.audio_effect_limiter_get_soft_clip_db
get_soft_clip_ratio :: godot.audio_effect_limiter_get_soft_clip_ratio
get_threshold_db    :: godot.audio_effect_limiter_get_threshold_db
set_ceiling_db      :: godot.audio_effect_limiter_set_ceiling_db
set_soft_clip_db    :: godot.audio_effect_limiter_set_soft_clip_db
set_soft_clip_ratio :: godot.audio_effect_limiter_set_soft_clip_ratio
set_threshold_db    :: godot.audio_effect_limiter_set_threshold_db
