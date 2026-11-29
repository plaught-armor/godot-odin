// Short names for the SpriteFrames procs of package godot: `sprite_frames.add_animation(...)` is
// `godot.sprite_frames_add_animation(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package sprite_frames

import "../../godot"

SpriteFrames :: godot.SpriteFrames

add_animation           :: godot.sprite_frames_add_animation
add_frame               :: godot.sprite_frames_add_frame
clear                   :: godot.sprite_frames_clear
clear_all               :: godot.sprite_frames_clear_all
duplicate_animation     :: godot.sprite_frames_duplicate_animation
get_animation_loop      :: godot.sprite_frames_get_animation_loop
get_animation_loop_mode :: godot.sprite_frames_get_animation_loop_mode
get_animation_names     :: godot.sprite_frames_get_animation_names
get_animation_speed     :: godot.sprite_frames_get_animation_speed
get_frame_count         :: godot.sprite_frames_get_frame_count
get_frame_duration      :: godot.sprite_frames_get_frame_duration
get_frame_texture       :: godot.sprite_frames_get_frame_texture
has_animation           :: godot.sprite_frames_has_animation
remove_animation        :: godot.sprite_frames_remove_animation
remove_frame            :: godot.sprite_frames_remove_frame
rename_animation        :: godot.sprite_frames_rename_animation
set_animation_loop      :: godot.sprite_frames_set_animation_loop
set_animation_loop_mode :: godot.sprite_frames_set_animation_loop_mode
set_animation_speed     :: godot.sprite_frames_set_animation_speed
set_frame               :: godot.sprite_frames_set_frame
