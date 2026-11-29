// Short names for the Translation procs of package godot: `translation.add_message(...)` is
// `godot.translation_add_message(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package translation

import "../../godot"

Translation :: godot.Translation

add_message                 :: godot.translation_add_message
add_plural_message          :: godot.translation_add_plural_message
erase_message               :: godot.translation_erase_message
get_locale                  :: godot.translation_get_locale
get_message                 :: godot.translation_get_message
get_message_count           :: godot.translation_get_message_count
get_message_list            :: godot.translation_get_message_list
get_plural_message          :: godot.translation_get_plural_message
get_plural_rules_override   :: godot.translation_get_plural_rules_override
get_translated_message_list :: godot.translation_get_translated_message_list
set_locale                  :: godot.translation_set_locale
set_plural_rules_override   :: godot.translation_set_plural_rules_override
