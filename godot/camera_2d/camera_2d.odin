// Short names for the Camera2D procs of package godot: `camera_2d.align(...)` is
// `godot.camera2d_align(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package camera_2d

import "../../godot"

Camera2D :: godot.Camera2D

align                          :: godot.camera2d_align
force_update_scroll            :: godot.camera2d_force_update_scroll
get_anchor_mode                :: godot.camera2d_get_anchor_mode
get_custom_viewport            :: godot.camera2d_get_custom_viewport
get_drag_horizontal_offset     :: godot.camera2d_get_drag_horizontal_offset
get_drag_margin                :: godot.camera2d_get_drag_margin
get_drag_vertical_offset       :: godot.camera2d_get_drag_vertical_offset
get_limit                      :: godot.camera2d_get_limit
get_offset                     :: godot.camera2d_get_offset
get_position_smoothing_speed   :: godot.camera2d_get_position_smoothing_speed
get_process_callback           :: godot.camera2d_get_process_callback
get_rotation_smoothing_speed   :: godot.camera2d_get_rotation_smoothing_speed
get_screen_center_position     :: godot.camera2d_get_screen_center_position
get_screen_rotation            :: godot.camera2d_get_screen_rotation
get_target_position            :: godot.camera2d_get_target_position
get_zoom                       :: godot.camera2d_get_zoom
is_current                     :: godot.camera2d_is_current
is_drag_horizontal_enabled     :: godot.camera2d_is_drag_horizontal_enabled
is_drag_vertical_enabled       :: godot.camera2d_is_drag_vertical_enabled
is_enabled                     :: godot.camera2d_is_enabled
is_ignoring_rotation           :: godot.camera2d_is_ignoring_rotation
is_limit_drawing_enabled       :: godot.camera2d_is_limit_drawing_enabled
is_limit_enabled               :: godot.camera2d_is_limit_enabled
is_limit_smoothing_enabled     :: godot.camera2d_is_limit_smoothing_enabled
is_margin_drawing_enabled      :: godot.camera2d_is_margin_drawing_enabled
is_position_smoothing_enabled  :: godot.camera2d_is_position_smoothing_enabled
is_rotation_smoothing_enabled  :: godot.camera2d_is_rotation_smoothing_enabled
is_screen_drawing_enabled      :: godot.camera2d_is_screen_drawing_enabled
make_current                   :: godot.camera2d_make_current
reset_smoothing                :: godot.camera2d_reset_smoothing
set_anchor_mode                :: godot.camera2d_set_anchor_mode
set_custom_viewport            :: godot.camera2d_set_custom_viewport
set_drag_horizontal_enabled    :: godot.camera2d_set_drag_horizontal_enabled
set_drag_horizontal_offset     :: godot.camera2d_set_drag_horizontal_offset
set_drag_margin                :: godot.camera2d_set_drag_margin
set_drag_vertical_enabled      :: godot.camera2d_set_drag_vertical_enabled
set_drag_vertical_offset       :: godot.camera2d_set_drag_vertical_offset
set_enabled                    :: godot.camera2d_set_enabled
set_ignore_rotation            :: godot.camera2d_set_ignore_rotation
set_limit                      :: godot.camera2d_set_limit
set_limit_drawing_enabled      :: godot.camera2d_set_limit_drawing_enabled
set_limit_enabled              :: godot.camera2d_set_limit_enabled
set_limit_smoothing_enabled    :: godot.camera2d_set_limit_smoothing_enabled
set_margin_drawing_enabled     :: godot.camera2d_set_margin_drawing_enabled
set_offset                     :: godot.camera2d_set_offset
set_position_smoothing_enabled :: godot.camera2d_set_position_smoothing_enabled
set_position_smoothing_speed   :: godot.camera2d_set_position_smoothing_speed
set_process_callback           :: godot.camera2d_set_process_callback
set_rotation_smoothing_enabled :: godot.camera2d_set_rotation_smoothing_enabled
set_rotation_smoothing_speed   :: godot.camera2d_set_rotation_smoothing_speed
set_screen_drawing_enabled     :: godot.camera2d_set_screen_drawing_enabled
set_zoom                       :: godot.camera2d_set_zoom
