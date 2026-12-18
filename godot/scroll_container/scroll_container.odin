// Short names for the ScrollContainer procs of package godot: `scroll_container.ensure_control_visible(...)` is
// `godot.scroll_container_ensure_control_visible(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package scroll_container

import "../../godot"

ScrollContainer :: godot.ScrollContainer

ensure_control_visible           :: godot.scroll_container_ensure_control_visible
get_deadzone                     :: godot.scroll_container_get_deadzone
get_draw_focus_border            :: godot.scroll_container_get_draw_focus_border
get_h_scroll                     :: godot.scroll_container_get_h_scroll
get_h_scroll_bar                 :: godot.scroll_container_get_h_scroll_bar
get_horizontal_custom_step       :: godot.scroll_container_get_horizontal_custom_step
get_horizontal_scroll_mode       :: godot.scroll_container_get_horizontal_scroll_mode
get_scroll_hint_mode             :: godot.scroll_container_get_scroll_hint_mode
get_v_scroll                     :: godot.scroll_container_get_v_scroll
get_v_scroll_bar                 :: godot.scroll_container_get_v_scroll_bar
get_vertical_custom_step         :: godot.scroll_container_get_vertical_custom_step
get_vertical_scroll_mode         :: godot.scroll_container_get_vertical_scroll_mode
is_following_focus               :: godot.scroll_container_is_following_focus
is_scroll_hint_tiled             :: godot.scroll_container_is_scroll_hint_tiled
is_scroll_horizontal_by_default  :: godot.scroll_container_is_scroll_horizontal_by_default
set_deadzone                     :: godot.scroll_container_set_deadzone
set_draw_focus_border            :: godot.scroll_container_set_draw_focus_border
set_follow_focus                 :: godot.scroll_container_set_follow_focus
set_h_scroll                     :: godot.scroll_container_set_h_scroll
set_horizontal_custom_step       :: godot.scroll_container_set_horizontal_custom_step
set_horizontal_scroll_mode       :: godot.scroll_container_set_horizontal_scroll_mode
set_scroll_hint_mode             :: godot.scroll_container_set_scroll_hint_mode
set_scroll_horizontal_by_default :: godot.scroll_container_set_scroll_horizontal_by_default
set_tile_scroll_hint             :: godot.scroll_container_set_tile_scroll_hint
set_v_scroll                     :: godot.scroll_container_set_v_scroll
set_vertical_custom_step         :: godot.scroll_container_set_vertical_custom_step
set_vertical_scroll_mode         :: godot.scroll_container_set_vertical_scroll_mode
signal_scroll_ended              :: godot.scroll_container_signal_scroll_ended
signal_scroll_started            :: godot.scroll_container_signal_scroll_started
