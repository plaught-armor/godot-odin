// Short names for the OptionButton procs of package godot: `option_button.add_icon_item(...)` is
// `godot.option_button_add_icon_item(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package option_button

import "../../godot"

OptionButton :: godot.OptionButton

add_icon_item                          :: godot.option_button_add_icon_item
add_item                               :: godot.option_button_add_item
add_separator                          :: godot.option_button_add_separator
clear                                  :: godot.option_button_clear
get_allow_reselect                     :: godot.option_button_get_allow_reselect
get_item_auto_translate_mode           :: godot.option_button_get_item_auto_translate_mode
get_item_count                         :: godot.option_button_get_item_count
get_item_icon                          :: godot.option_button_get_item_icon
get_item_id                            :: godot.option_button_get_item_id
get_item_index                         :: godot.option_button_get_item_index
get_item_metadata                      :: godot.option_button_get_item_metadata
get_item_text                          :: godot.option_button_get_item_text
get_item_tooltip                       :: godot.option_button_get_item_tooltip
get_popup                              :: godot.option_button_get_popup
get_search_bar_fuzzy_search_max_misses :: godot.option_button_get_search_bar_fuzzy_search_max_misses
get_search_bar_min_item_count          :: godot.option_button_get_search_bar_min_item_count
get_selectable_item                    :: godot.option_button_get_selectable_item
get_selected                           :: godot.option_button_get_selected
get_selected_id                        :: godot.option_button_get_selected_id
get_selected_metadata                  :: godot.option_button_get_selected_metadata
has_selectable_items                   :: godot.option_button_has_selectable_items
is_fit_to_longest_item                 :: godot.option_button_is_fit_to_longest_item
is_item_disabled                       :: godot.option_button_is_item_disabled
is_item_separator                      :: godot.option_button_is_item_separator
is_search_bar_enabled                  :: godot.option_button_is_search_bar_enabled
is_search_bar_fuzzy_search_enabled     :: godot.option_button_is_search_bar_fuzzy_search_enabled
remove_item                            :: godot.option_button_remove_item
select                                 :: godot.option_button_select
set_allow_reselect                     :: godot.option_button_set_allow_reselect
set_disable_shortcuts                  :: godot.option_button_set_disable_shortcuts
set_fit_to_longest_item                :: godot.option_button_set_fit_to_longest_item
set_item_auto_translate_mode           :: godot.option_button_set_item_auto_translate_mode
set_item_count                         :: godot.option_button_set_item_count
set_item_disabled                      :: godot.option_button_set_item_disabled
set_item_icon                          :: godot.option_button_set_item_icon
set_item_id                            :: godot.option_button_set_item_id
set_item_metadata                      :: godot.option_button_set_item_metadata
set_item_text                          :: godot.option_button_set_item_text
set_item_tooltip                       :: godot.option_button_set_item_tooltip
set_search_bar_enabled                 :: godot.option_button_set_search_bar_enabled
set_search_bar_fuzzy_search_enabled    :: godot.option_button_set_search_bar_fuzzy_search_enabled
set_search_bar_fuzzy_search_max_misses :: godot.option_button_set_search_bar_fuzzy_search_max_misses
set_search_bar_min_item_count          :: godot.option_button_set_search_bar_min_item_count
show_popup                             :: godot.option_button_show_popup
signal_item_focused                    :: godot.option_button_signal_item_focused
signal_item_selected                   :: godot.option_button_signal_item_selected
