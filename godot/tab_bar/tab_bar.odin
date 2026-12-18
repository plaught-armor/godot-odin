// Short names for the TabBar procs of package godot: `tab_bar.add_tab(...)` is
// `godot.tab_bar_add_tab(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package tab_bar

import "../../godot"

TabBar :: godot.TabBar

add_tab                       :: godot.tab_bar_add_tab
clear_tabs                    :: godot.tab_bar_clear_tabs
ensure_tab_visible            :: godot.tab_bar_ensure_tab_visible
get_clip_tabs                 :: godot.tab_bar_get_clip_tabs
get_close_with_middle_mouse   :: godot.tab_bar_get_close_with_middle_mouse
get_current_tab               :: godot.tab_bar_get_current_tab
get_deselect_enabled          :: godot.tab_bar_get_deselect_enabled
get_drag_to_rearrange_enabled :: godot.tab_bar_get_drag_to_rearrange_enabled
get_max_tab_width             :: godot.tab_bar_get_max_tab_width
get_offset_buttons_visible    :: godot.tab_bar_get_offset_buttons_visible
get_previous_tab              :: godot.tab_bar_get_previous_tab
get_scroll_to_selected        :: godot.tab_bar_get_scroll_to_selected
get_scrolling_enabled         :: godot.tab_bar_get_scrolling_enabled
get_select_with_rmb           :: godot.tab_bar_get_select_with_rmb
get_switch_on_drag_hover      :: godot.tab_bar_get_switch_on_drag_hover
get_tab_alignment             :: godot.tab_bar_get_tab_alignment
get_tab_button_icon           :: godot.tab_bar_get_tab_button_icon
get_tab_close_display_policy  :: godot.tab_bar_get_tab_close_display_policy
get_tab_count                 :: godot.tab_bar_get_tab_count
get_tab_icon                  :: godot.tab_bar_get_tab_icon
get_tab_icon_max_width        :: godot.tab_bar_get_tab_icon_max_width
get_tab_idx_at_point          :: godot.tab_bar_get_tab_idx_at_point
get_tab_language              :: godot.tab_bar_get_tab_language
get_tab_metadata              :: godot.tab_bar_get_tab_metadata
get_tab_offset                :: godot.tab_bar_get_tab_offset
get_tab_rect                  :: godot.tab_bar_get_tab_rect
get_tab_sizing                :: godot.tab_bar_get_tab_sizing
get_tab_text_direction        :: godot.tab_bar_get_tab_text_direction
get_tab_title                 :: godot.tab_bar_get_tab_title
get_tab_tooltip               :: godot.tab_bar_get_tab_tooltip
get_tabs_rearrange_group      :: godot.tab_bar_get_tabs_rearrange_group
is_tab_disabled               :: godot.tab_bar_is_tab_disabled
is_tab_hidden                 :: godot.tab_bar_is_tab_hidden
move_tab                      :: godot.tab_bar_move_tab
remove_tab                    :: godot.tab_bar_remove_tab
select_next_available         :: godot.tab_bar_select_next_available
select_previous_available     :: godot.tab_bar_select_previous_available
set_clip_tabs                 :: godot.tab_bar_set_clip_tabs
set_close_with_middle_mouse   :: godot.tab_bar_set_close_with_middle_mouse
set_current_tab               :: godot.tab_bar_set_current_tab
set_deselect_enabled          :: godot.tab_bar_set_deselect_enabled
set_drag_to_rearrange_enabled :: godot.tab_bar_set_drag_to_rearrange_enabled
set_max_tab_width             :: godot.tab_bar_set_max_tab_width
set_scroll_to_selected        :: godot.tab_bar_set_scroll_to_selected
set_scrolling_enabled         :: godot.tab_bar_set_scrolling_enabled
set_select_with_rmb           :: godot.tab_bar_set_select_with_rmb
set_switch_on_drag_hover      :: godot.tab_bar_set_switch_on_drag_hover
set_tab_alignment             :: godot.tab_bar_set_tab_alignment
set_tab_button_icon           :: godot.tab_bar_set_tab_button_icon
set_tab_close_display_policy  :: godot.tab_bar_set_tab_close_display_policy
set_tab_count                 :: godot.tab_bar_set_tab_count
set_tab_disabled              :: godot.tab_bar_set_tab_disabled
set_tab_hidden                :: godot.tab_bar_set_tab_hidden
set_tab_icon                  :: godot.tab_bar_set_tab_icon
set_tab_icon_max_width        :: godot.tab_bar_set_tab_icon_max_width
set_tab_language              :: godot.tab_bar_set_tab_language
set_tab_metadata              :: godot.tab_bar_set_tab_metadata
set_tab_sizing                :: godot.tab_bar_set_tab_sizing
set_tab_text_direction        :: godot.tab_bar_set_tab_text_direction
set_tab_title                 :: godot.tab_bar_set_tab_title
set_tab_tooltip               :: godot.tab_bar_set_tab_tooltip
set_tabs_rearrange_group      :: godot.tab_bar_set_tabs_rearrange_group
signal_active_tab_rearranged  :: godot.tab_bar_signal_active_tab_rearranged
signal_tab_button_pressed     :: godot.tab_bar_signal_tab_button_pressed
signal_tab_changed            :: godot.tab_bar_signal_tab_changed
signal_tab_clicked            :: godot.tab_bar_signal_tab_clicked
signal_tab_close_pressed      :: godot.tab_bar_signal_tab_close_pressed
signal_tab_hovered            :: godot.tab_bar_signal_tab_hovered
signal_tab_rmb_clicked        :: godot.tab_bar_signal_tab_rmb_clicked
signal_tab_selected           :: godot.tab_bar_signal_tab_selected
