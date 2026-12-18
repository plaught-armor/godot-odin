// Short names for the SplitContainer procs of package godot: `split_container.clamp_split_offset(...)` is
// `godot.split_container_clamp_split_offset(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package split_container

import "../../godot"

SplitContainer :: godot.SplitContainer

clamp_split_offset                       :: godot.split_container_clamp_split_offset
get_drag_area_control                    :: godot.split_container_get_drag_area_control
get_drag_area_controls                   :: godot.split_container_get_drag_area_controls
get_drag_area_margin_begin               :: godot.split_container_get_drag_area_margin_begin
get_drag_area_margin_end                 :: godot.split_container_get_drag_area_margin_end
get_drag_area_offset                     :: godot.split_container_get_drag_area_offset
get_dragger_visibility                   :: godot.split_container_get_dragger_visibility
get_split_offset                         :: godot.split_container_get_split_offset
get_split_offsets                        :: godot.split_container_get_split_offsets
is_collapsed                             :: godot.split_container_is_collapsed
is_drag_area_highlight_in_editor_enabled :: godot.split_container_is_drag_area_highlight_in_editor_enabled
is_dragging_enabled                      :: godot.split_container_is_dragging_enabled
is_dragging_nested_intersections         :: godot.split_container_is_dragging_nested_intersections
is_touch_dragger_enabled                 :: godot.split_container_is_touch_dragger_enabled
is_vertical                              :: godot.split_container_is_vertical
set_collapsed                            :: godot.split_container_set_collapsed
set_drag_area_highlight_in_editor        :: godot.split_container_set_drag_area_highlight_in_editor
set_drag_area_margin_begin               :: godot.split_container_set_drag_area_margin_begin
set_drag_area_margin_end                 :: godot.split_container_set_drag_area_margin_end
set_drag_area_offset                     :: godot.split_container_set_drag_area_offset
set_drag_nested_intersections            :: godot.split_container_set_drag_nested_intersections
set_dragger_visibility                   :: godot.split_container_set_dragger_visibility
set_dragging_enabled                     :: godot.split_container_set_dragging_enabled
set_split_offset                         :: godot.split_container_set_split_offset
set_split_offsets                        :: godot.split_container_set_split_offsets
set_touch_dragger_enabled                :: godot.split_container_set_touch_dragger_enabled
set_vertical                             :: godot.split_container_set_vertical
signal_drag_ended                        :: godot.split_container_signal_drag_ended
signal_drag_started                      :: godot.split_container_signal_drag_started
signal_dragged                           :: godot.split_container_signal_dragged
