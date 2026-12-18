// Short names for the MenuButton procs of package godot: `menu_button.get_item_count(...)` is
// `godot.menu_button_get_item_count(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package menu_button

import "../../godot"

MenuButton :: godot.MenuButton

get_item_count        :: godot.menu_button_get_item_count
get_popup             :: godot.menu_button_get_popup
is_switch_on_hover    :: godot.menu_button_is_switch_on_hover
set_disable_shortcuts :: godot.menu_button_set_disable_shortcuts
set_item_count        :: godot.menu_button_set_item_count
set_switch_on_hover   :: godot.menu_button_set_switch_on_hover
show_popup            :: godot.menu_button_show_popup
signal_about_to_popup :: godot.menu_button_signal_about_to_popup
