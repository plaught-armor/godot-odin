// Short names for the TranslationServer procs of package godot: `translation_server.add_translation(...)` is
// `godot.translation_server_add_translation(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package translation_server

import "../../godot"

TranslationServer :: godot.TranslationServer

singleton                      :: godot.translation_server_singleton

add_translation                :: godot.translation_server_add_translation
clear                          :: godot.translation_server_clear
compare_locales                :: godot.translation_server_compare_locales
find_translations              :: godot.translation_server_find_translations
format_number                  :: godot.translation_server_format_number
get_all_countries              :: godot.translation_server_get_all_countries
get_all_languages              :: godot.translation_server_get_all_languages
get_all_scripts                :: godot.translation_server_get_all_scripts
get_country_name               :: godot.translation_server_get_country_name
get_language_name              :: godot.translation_server_get_language_name
get_loaded_locales             :: godot.translation_server_get_loaded_locales
get_locale                     :: godot.translation_server_get_locale
get_locale_name                :: godot.translation_server_get_locale_name
get_or_add_domain              :: godot.translation_server_get_or_add_domain
get_percent_sign               :: godot.translation_server_get_percent_sign
get_plural_rules               :: godot.translation_server_get_plural_rules
get_script_name                :: godot.translation_server_get_script_name
get_tool_locale                :: godot.translation_server_get_tool_locale
get_translation_object         :: godot.translation_server_get_translation_object
get_translations               :: godot.translation_server_get_translations
has_domain                     :: godot.translation_server_has_domain
has_translation                :: godot.translation_server_has_translation
has_translation_for_locale     :: godot.translation_server_has_translation_for_locale
is_pseudolocalization_enabled  :: godot.translation_server_is_pseudolocalization_enabled
parse_number                   :: godot.translation_server_parse_number
pseudolocalize                 :: godot.translation_server_pseudolocalize
reload_pseudolocalization      :: godot.translation_server_reload_pseudolocalization
remove_domain                  :: godot.translation_server_remove_domain
remove_translation             :: godot.translation_server_remove_translation
set_locale                     :: godot.translation_server_set_locale
set_pseudolocalization_enabled :: godot.translation_server_set_pseudolocalization_enabled
standardize_locale             :: godot.translation_server_standardize_locale
translate                      :: godot.translation_server_translate
translate_plural               :: godot.translation_server_translate_plural
