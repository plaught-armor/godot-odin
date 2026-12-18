// Short names for the Sprite3D procs of package godot: `sprite_3d.get_frame(...)` is
// `godot.sprite3d_get_frame(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package sprite_3d

import "../../godot"

Sprite3D :: godot.Sprite3D

get_frame              :: godot.sprite3d_get_frame
get_frame_coords       :: godot.sprite3d_get_frame_coords
get_hframes            :: godot.sprite3d_get_hframes
get_region_rect        :: godot.sprite3d_get_region_rect
get_texture            :: godot.sprite3d_get_texture
get_vframes            :: godot.sprite3d_get_vframes
is_region_enabled      :: godot.sprite3d_is_region_enabled
set_frame              :: godot.sprite3d_set_frame
set_frame_coords       :: godot.sprite3d_set_frame_coords
set_hframes            :: godot.sprite3d_set_hframes
set_region_enabled     :: godot.sprite3d_set_region_enabled
set_region_rect        :: godot.sprite3d_set_region_rect
set_texture            :: godot.sprite3d_set_texture
set_vframes            :: godot.sprite3d_set_vframes
signal_frame_changed   :: godot.sprite3d_signal_frame_changed
signal_texture_changed :: godot.sprite3d_signal_texture_changed
