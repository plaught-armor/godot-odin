// Short names for the NativeMenu procs of package godot: `native_menu.add_check_item(...)` is
// `godot.native_menu_add_check_item(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package native_menu

import "../../godot"

NativeMenu :: godot.NativeMenu

singleton                    :: godot.native_menu_singleton

add_check_item               :: godot.native_menu_add_check_item
add_icon_check_item          :: godot.native_menu_add_icon_check_item
add_icon_item                :: godot.native_menu_add_icon_item
add_icon_radio_check_item    :: godot.native_menu_add_icon_radio_check_item
add_item                     :: godot.native_menu_add_item
add_multistate_item          :: godot.native_menu_add_multistate_item
add_radio_check_item         :: godot.native_menu_add_radio_check_item
add_separator                :: godot.native_menu_add_separator
add_submenu_item             :: godot.native_menu_add_submenu_item
clear                        :: godot.native_menu_clear
create_menu                  :: godot.native_menu_create_menu
find_item_index_with_submenu :: godot.native_menu_find_item_index_with_submenu
find_item_index_with_tag     :: godot.native_menu_find_item_index_with_tag
find_item_index_with_text    :: godot.native_menu_find_item_index_with_text
free_menu                    :: godot.native_menu_free_menu
get_item_accelerator         :: godot.native_menu_get_item_accelerator
get_item_callback            :: godot.native_menu_get_item_callback
get_item_count               :: godot.native_menu_get_item_count
get_item_icon                :: godot.native_menu_get_item_icon
get_item_indentation_level   :: godot.native_menu_get_item_indentation_level
get_item_key_callback        :: godot.native_menu_get_item_key_callback
get_item_max_states          :: godot.native_menu_get_item_max_states
get_item_state               :: godot.native_menu_get_item_state
get_item_submenu             :: godot.native_menu_get_item_submenu
get_item_tag                 :: godot.native_menu_get_item_tag
get_item_text                :: godot.native_menu_get_item_text
get_item_tooltip             :: godot.native_menu_get_item_tooltip
get_minimum_width            :: godot.native_menu_get_minimum_width
get_popup_close_callback     :: godot.native_menu_get_popup_close_callback
get_popup_open_callback      :: godot.native_menu_get_popup_open_callback
get_size                     :: godot.native_menu_get_size
get_system_menu              :: godot.native_menu_get_system_menu
get_system_menu_name         :: godot.native_menu_get_system_menu_name
get_system_menu_text         :: godot.native_menu_get_system_menu_text
has_feature                  :: godot.native_menu_has_feature
has_menu                     :: godot.native_menu_has_menu
has_system_menu              :: godot.native_menu_has_system_menu
is_item_checkable            :: godot.native_menu_is_item_checkable
is_item_checked              :: godot.native_menu_is_item_checked
is_item_disabled             :: godot.native_menu_is_item_disabled
is_item_hidden               :: godot.native_menu_is_item_hidden
is_item_indeterminate        :: godot.native_menu_is_item_indeterminate
is_item_radio_checkable      :: godot.native_menu_is_item_radio_checkable
is_opened                    :: godot.native_menu_is_opened
is_system_menu               :: godot.native_menu_is_system_menu
popup                        :: godot.native_menu_popup
remove_item                  :: godot.native_menu_remove_item
set_interface_direction      :: godot.native_menu_set_interface_direction
set_item_accelerator         :: godot.native_menu_set_item_accelerator
set_item_callback            :: godot.native_menu_set_item_callback
set_item_checkable           :: godot.native_menu_set_item_checkable
set_item_checked             :: godot.native_menu_set_item_checked
set_item_disabled            :: godot.native_menu_set_item_disabled
set_item_hidden              :: godot.native_menu_set_item_hidden
set_item_hover_callbacks     :: godot.native_menu_set_item_hover_callbacks
set_item_icon                :: godot.native_menu_set_item_icon
set_item_indentation_level   :: godot.native_menu_set_item_indentation_level
set_item_indeterminate       :: godot.native_menu_set_item_indeterminate
set_item_index               :: godot.native_menu_set_item_index
set_item_key_callback        :: godot.native_menu_set_item_key_callback
set_item_max_states          :: godot.native_menu_set_item_max_states
set_item_radio_checkable     :: godot.native_menu_set_item_radio_checkable
set_item_state               :: godot.native_menu_set_item_state
set_item_submenu             :: godot.native_menu_set_item_submenu
set_item_tag                 :: godot.native_menu_set_item_tag
set_item_text                :: godot.native_menu_set_item_text
set_item_tooltip             :: godot.native_menu_set_item_tooltip
set_minimum_width            :: godot.native_menu_set_minimum_width
set_popup_close_callback     :: godot.native_menu_set_popup_close_callback
set_popup_open_callback      :: godot.native_menu_set_popup_open_callback
set_system_menu_text         :: godot.native_menu_set_system_menu_text
