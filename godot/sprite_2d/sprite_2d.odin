// Short names for the Sprite2D procs of package godot: `sprite_2d.get_frame(...)` is
// `godot.sprite2d_get_frame(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package sprite_2d

import "../../godot"

Sprite2D :: godot.Sprite2D

get_frame                      :: godot.sprite2d_get_frame
get_frame_coords               :: godot.sprite2d_get_frame_coords
get_hframes                    :: godot.sprite2d_get_hframes
get_offset                     :: godot.sprite2d_get_offset
get_rect                       :: godot.sprite2d_get_rect
get_region_rect                :: godot.sprite2d_get_region_rect
get_texture                    :: godot.sprite2d_get_texture
get_vframes                    :: godot.sprite2d_get_vframes
is_centered                    :: godot.sprite2d_is_centered
is_flipped_h                   :: godot.sprite2d_is_flipped_h
is_flipped_v                   :: godot.sprite2d_is_flipped_v
is_pixel_opaque                :: godot.sprite2d_is_pixel_opaque
is_region_enabled              :: godot.sprite2d_is_region_enabled
is_region_filter_clip_enabled  :: godot.sprite2d_is_region_filter_clip_enabled
set_centered                   :: godot.sprite2d_set_centered
set_flip_h                     :: godot.sprite2d_set_flip_h
set_flip_v                     :: godot.sprite2d_set_flip_v
set_frame                      :: godot.sprite2d_set_frame
set_frame_coords               :: godot.sprite2d_set_frame_coords
set_hframes                    :: godot.sprite2d_set_hframes
set_offset                     :: godot.sprite2d_set_offset
set_region_enabled             :: godot.sprite2d_set_region_enabled
set_region_filter_clip_enabled :: godot.sprite2d_set_region_filter_clip_enabled
set_region_rect                :: godot.sprite2d_set_region_rect
set_texture                    :: godot.sprite2d_set_texture
set_vframes                    :: godot.sprite2d_set_vframes
signal_frame_changed           :: godot.sprite2d_signal_frame_changed
signal_texture_changed         :: godot.sprite2d_signal_texture_changed
