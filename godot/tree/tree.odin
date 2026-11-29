// Short names for the Tree procs of package godot: `tree.are_column_titles_visible(...)` is
// `godot.tree_are_column_titles_visible(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package tree

import "../../godot"

Tree :: godot.Tree

are_column_titles_visible       :: godot.tree_are_column_titles_visible
clear                           :: godot.tree_clear
create_item                     :: godot.tree_create_item
deselect_all                    :: godot.tree_deselect_all
edit_selected                   :: godot.tree_edit_selected
ensure_cursor_is_visible        :: godot.tree_ensure_cursor_is_visible
get_allow_reselect              :: godot.tree_get_allow_reselect
get_allow_rmb_select            :: godot.tree_get_allow_rmb_select
get_allow_search                :: godot.tree_get_allow_search
get_button_id_at_position       :: godot.tree_get_button_id_at_position
get_column_at_position          :: godot.tree_get_column_at_position
get_column_expand_ratio         :: godot.tree_get_column_expand_ratio
get_column_title                :: godot.tree_get_column_title
get_column_title_alignment      :: godot.tree_get_column_title_alignment
get_column_title_direction      :: godot.tree_get_column_title_direction
get_column_title_language       :: godot.tree_get_column_title_language
get_column_title_tooltip_text   :: godot.tree_get_column_title_tooltip_text
get_column_width                :: godot.tree_get_column_width
get_columns                     :: godot.tree_get_columns
get_custom_drawing_canvas_item  :: godot.tree_get_custom_drawing_canvas_item
get_custom_popup_rect           :: godot.tree_get_custom_popup_rect
get_drop_mode_flags             :: godot.tree_get_drop_mode_flags
get_drop_section_at_position    :: godot.tree_get_drop_section_at_position
get_edited                      :: godot.tree_get_edited
get_edited_column               :: godot.tree_get_edited_column
get_item_area_rect              :: godot.tree_get_item_area_rect
get_item_at_position            :: godot.tree_get_item_at_position
get_next_selected               :: godot.tree_get_next_selected
get_pressed_button              :: godot.tree_get_pressed_button
get_root                        :: godot.tree_get_root
get_scroll                      :: godot.tree_get_scroll
get_scroll_hint_mode            :: godot.tree_get_scroll_hint_mode
get_select_mode                 :: godot.tree_get_select_mode
get_selected                    :: godot.tree_get_selected
get_selected_column             :: godot.tree_get_selected_column
is_auto_tooltip_enabled         :: godot.tree_is_auto_tooltip_enabled
is_column_clipping_content      :: godot.tree_is_column_clipping_content
is_column_expanding             :: godot.tree_is_column_expanding
is_drag_unfolding_enabled       :: godot.tree_is_drag_unfolding_enabled
is_folding_hidden               :: godot.tree_is_folding_hidden
is_h_scroll_enabled             :: godot.tree_is_h_scroll_enabled
is_recursive_folding_enabled    :: godot.tree_is_recursive_folding_enabled
is_root_hidden                  :: godot.tree_is_root_hidden
is_scroll_hint_tiled            :: godot.tree_is_scroll_hint_tiled
is_v_scroll_enabled             :: godot.tree_is_v_scroll_enabled
scroll_to_item                  :: godot.tree_scroll_to_item
set_allow_reselect              :: godot.tree_set_allow_reselect
set_allow_rmb_select            :: godot.tree_set_allow_rmb_select
set_allow_search                :: godot.tree_set_allow_search
set_auto_tooltip                :: godot.tree_set_auto_tooltip
set_column_clip_content         :: godot.tree_set_column_clip_content
set_column_custom_minimum_width :: godot.tree_set_column_custom_minimum_width
set_column_expand               :: godot.tree_set_column_expand
set_column_expand_ratio         :: godot.tree_set_column_expand_ratio
set_column_title                :: godot.tree_set_column_title
set_column_title_alignment      :: godot.tree_set_column_title_alignment
set_column_title_direction      :: godot.tree_set_column_title_direction
set_column_title_language       :: godot.tree_set_column_title_language
set_column_title_tooltip_text   :: godot.tree_set_column_title_tooltip_text
set_column_titles_visible       :: godot.tree_set_column_titles_visible
set_columns                     :: godot.tree_set_columns
set_drop_mode_flags             :: godot.tree_set_drop_mode_flags
set_enable_drag_unfolding       :: godot.tree_set_enable_drag_unfolding
set_enable_recursive_folding    :: godot.tree_set_enable_recursive_folding
set_h_scroll_enabled            :: godot.tree_set_h_scroll_enabled
set_hide_folding                :: godot.tree_set_hide_folding
set_hide_root                   :: godot.tree_set_hide_root
set_scroll_hint_mode            :: godot.tree_set_scroll_hint_mode
set_select_mode                 :: godot.tree_set_select_mode
set_selected                    :: godot.tree_set_selected
set_tile_scroll_hint            :: godot.tree_set_tile_scroll_hint
set_v_scroll_enabled            :: godot.tree_set_v_scroll_enabled
