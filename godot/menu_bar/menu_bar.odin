// Short names for the MenuBar procs of package godot: `menu_bar.get_language(...)` is
// `godot.menu_bar_get_language(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package menu_bar

import "../../godot"

MenuBar :: godot.MenuBar

get_language           :: godot.menu_bar_get_language
get_menu_count         :: godot.menu_bar_get_menu_count
get_menu_popup         :: godot.menu_bar_get_menu_popup
get_menu_title         :: godot.menu_bar_get_menu_title
get_menu_tooltip       :: godot.menu_bar_get_menu_tooltip
get_start_index        :: godot.menu_bar_get_start_index
get_text_direction     :: godot.menu_bar_get_text_direction
is_flat                :: godot.menu_bar_is_flat
is_menu_disabled       :: godot.menu_bar_is_menu_disabled
is_menu_hidden         :: godot.menu_bar_is_menu_hidden
is_native_menu         :: godot.menu_bar_is_native_menu
is_prefer_global_menu  :: godot.menu_bar_is_prefer_global_menu
is_switch_on_hover     :: godot.menu_bar_is_switch_on_hover
set_disable_shortcuts  :: godot.menu_bar_set_disable_shortcuts
set_flat               :: godot.menu_bar_set_flat
set_language           :: godot.menu_bar_set_language
set_menu_disabled      :: godot.menu_bar_set_menu_disabled
set_menu_hidden        :: godot.menu_bar_set_menu_hidden
set_menu_title         :: godot.menu_bar_set_menu_title
set_menu_tooltip       :: godot.menu_bar_set_menu_tooltip
set_prefer_global_menu :: godot.menu_bar_set_prefer_global_menu
set_start_index        :: godot.menu_bar_set_start_index
set_switch_on_hover    :: godot.menu_bar_set_switch_on_hover
set_text_direction     :: godot.menu_bar_set_text_direction
