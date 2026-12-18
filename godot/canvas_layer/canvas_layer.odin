// Short names for the CanvasLayer procs of package godot: `canvas_layer.get_canvas(...)` is
// `godot.canvas_layer_get_canvas(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package canvas_layer

import "../../godot"

CanvasLayer :: godot.CanvasLayer

get_canvas                :: godot.canvas_layer_get_canvas
get_custom_viewport       :: godot.canvas_layer_get_custom_viewport
get_final_transform       :: godot.canvas_layer_get_final_transform
get_follow_viewport_scale :: godot.canvas_layer_get_follow_viewport_scale
get_layer                 :: godot.canvas_layer_get_layer
get_offset                :: godot.canvas_layer_get_offset
get_rotation              :: godot.canvas_layer_get_rotation
get_scale                 :: godot.canvas_layer_get_scale
get_transform             :: godot.canvas_layer_get_transform
hide                      :: godot.canvas_layer_hide
is_following_viewport     :: godot.canvas_layer_is_following_viewport
is_visible                :: godot.canvas_layer_is_visible
set_custom_viewport       :: godot.canvas_layer_set_custom_viewport
set_follow_viewport       :: godot.canvas_layer_set_follow_viewport
set_follow_viewport_scale :: godot.canvas_layer_set_follow_viewport_scale
set_layer                 :: godot.canvas_layer_set_layer
set_offset                :: godot.canvas_layer_set_offset
set_rotation              :: godot.canvas_layer_set_rotation
set_scale                 :: godot.canvas_layer_set_scale
set_transform             :: godot.canvas_layer_set_transform
set_visible               :: godot.canvas_layer_set_visible
show                      :: godot.canvas_layer_show
signal_visibility_changed :: godot.canvas_layer_signal_visibility_changed
