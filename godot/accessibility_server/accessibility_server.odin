// Short names for the AccessibilityServer procs of package godot: `accessibility_server.create_element(...)` is
// `godot.accessibility_server_create_element(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package accessibility_server

import "../../godot"

AccessibilityServer :: godot.AccessibilityServer

singleton                           :: godot.accessibility_server_singleton

create_element                      :: godot.accessibility_server_create_element
create_sub_element                  :: godot.accessibility_server_create_sub_element
create_sub_text_edit_elements       :: godot.accessibility_server_create_sub_text_edit_elements
element_get_meta                    :: godot.accessibility_server_element_get_meta
element_set_meta                    :: godot.accessibility_server_element_set_meta
free_element                        :: godot.accessibility_server_free_element
get_window_root                     :: godot.accessibility_server_get_window_root
has_element                         :: godot.accessibility_server_has_element
is_supported                        :: godot.accessibility_server_is_supported
set_window_focused                  :: godot.accessibility_server_set_window_focused
set_window_rect                     :: godot.accessibility_server_set_window_rect
update_add_action                   :: godot.accessibility_server_update_add_action
update_add_child                    :: godot.accessibility_server_update_add_child
update_add_custom_action            :: godot.accessibility_server_update_add_custom_action
update_add_related_controls         :: godot.accessibility_server_update_add_related_controls
update_add_related_described_by     :: godot.accessibility_server_update_add_related_described_by
update_add_related_details          :: godot.accessibility_server_update_add_related_details
update_add_related_flow_to          :: godot.accessibility_server_update_add_related_flow_to
update_add_related_labeled_by       :: godot.accessibility_server_update_add_related_labeled_by
update_add_related_radio_group      :: godot.accessibility_server_update_add_related_radio_group
update_set_active_descendant        :: godot.accessibility_server_update_set_active_descendant
update_set_background_color         :: godot.accessibility_server_update_set_background_color
update_set_bounds                   :: godot.accessibility_server_update_set_bounds
update_set_braille_label            :: godot.accessibility_server_update_set_braille_label
update_set_braille_role_description :: godot.accessibility_server_update_set_braille_role_description
update_set_checked                  :: godot.accessibility_server_update_set_checked
update_set_classname                :: godot.accessibility_server_update_set_classname
update_set_color_value              :: godot.accessibility_server_update_set_color_value
update_set_description              :: godot.accessibility_server_update_set_description
update_set_error_message            :: godot.accessibility_server_update_set_error_message
update_set_extra_info               :: godot.accessibility_server_update_set_extra_info
update_set_flag                     :: godot.accessibility_server_update_set_flag
update_set_focus                    :: godot.accessibility_server_update_set_focus
update_set_foreground_color         :: godot.accessibility_server_update_set_foreground_color
update_set_in_page_link_target      :: godot.accessibility_server_update_set_in_page_link_target
update_set_language                 :: godot.accessibility_server_update_set_language
update_set_list_item_count          :: godot.accessibility_server_update_set_list_item_count
update_set_list_item_expanded       :: godot.accessibility_server_update_set_list_item_expanded
update_set_list_item_index          :: godot.accessibility_server_update_set_list_item_index
update_set_list_item_level          :: godot.accessibility_server_update_set_list_item_level
update_set_list_item_selected       :: godot.accessibility_server_update_set_list_item_selected
update_set_list_orientation         :: godot.accessibility_server_update_set_list_orientation
update_set_live                     :: godot.accessibility_server_update_set_live
update_set_member_of                :: godot.accessibility_server_update_set_member_of
update_set_name                     :: godot.accessibility_server_update_set_name
update_set_next_on_line             :: godot.accessibility_server_update_set_next_on_line
update_set_num_jump                 :: godot.accessibility_server_update_set_num_jump
update_set_num_range                :: godot.accessibility_server_update_set_num_range
update_set_num_step                 :: godot.accessibility_server_update_set_num_step
update_set_num_value                :: godot.accessibility_server_update_set_num_value
update_set_placeholder              :: godot.accessibility_server_update_set_placeholder
update_set_popup_type               :: godot.accessibility_server_update_set_popup_type
update_set_previous_on_line         :: godot.accessibility_server_update_set_previous_on_line
update_set_role                     :: godot.accessibility_server_update_set_role
update_set_role_description         :: godot.accessibility_server_update_set_role_description
update_set_scroll_x                 :: godot.accessibility_server_update_set_scroll_x
update_set_scroll_x_range           :: godot.accessibility_server_update_set_scroll_x_range
update_set_scroll_y                 :: godot.accessibility_server_update_set_scroll_y
update_set_scroll_y_range           :: godot.accessibility_server_update_set_scroll_y_range
update_set_shortcut                 :: godot.accessibility_server_update_set_shortcut
update_set_state_description        :: godot.accessibility_server_update_set_state_description
update_set_table_cell_position      :: godot.accessibility_server_update_set_table_cell_position
update_set_table_cell_span          :: godot.accessibility_server_update_set_table_cell_span
update_set_table_column_count       :: godot.accessibility_server_update_set_table_column_count
update_set_table_column_index       :: godot.accessibility_server_update_set_table_column_index
update_set_table_row_count          :: godot.accessibility_server_update_set_table_row_count
update_set_table_row_index          :: godot.accessibility_server_update_set_table_row_index
update_set_text_align               :: godot.accessibility_server_update_set_text_align
update_set_text_decorations         :: godot.accessibility_server_update_set_text_decorations
update_set_text_orientation         :: godot.accessibility_server_update_set_text_orientation
update_set_text_selection           :: godot.accessibility_server_update_set_text_selection
update_set_tooltip                  :: godot.accessibility_server_update_set_tooltip
update_set_transform                :: godot.accessibility_server_update_set_transform
update_set_url                      :: godot.accessibility_server_update_set_url
update_set_value                    :: godot.accessibility_server_update_set_value
