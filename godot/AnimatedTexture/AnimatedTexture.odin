// Short names for the AnimatedTexture procs of package godot: `AnimatedTexture.get_current_frame(...)` is
// `godot.animated_texture_get_current_frame(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package AnimatedTexture

import "../../godot"

AnimatedTexture :: godot.AnimatedTexture

MAX_FRAMES :: godot.AnimatedTexture_MAX_FRAMES

get_current_frame  :: godot.animated_texture_get_current_frame
get_frame_duration :: godot.animated_texture_get_frame_duration
get_frame_texture  :: godot.animated_texture_get_frame_texture
get_frames         :: godot.animated_texture_get_frames
get_one_shot       :: godot.animated_texture_get_one_shot
get_pause          :: godot.animated_texture_get_pause
get_speed_scale    :: godot.animated_texture_get_speed_scale
set_current_frame  :: godot.animated_texture_set_current_frame
set_frame_duration :: godot.animated_texture_set_frame_duration
set_frame_texture  :: godot.animated_texture_set_frame_texture
set_frames         :: godot.animated_texture_set_frames
set_one_shot       :: godot.animated_texture_set_one_shot
set_pause          :: godot.animated_texture_set_pause
set_speed_scale    :: godot.animated_texture_set_speed_scale
