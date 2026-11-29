// Short names for the TranslationDomain procs of package godot: `translation_domain.add_translation(...)` is
// `godot.translation_domain_add_translation(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package translation_domain

import "../../godot"

TranslationDomain :: godot.TranslationDomain

add_translation                                  :: godot.translation_domain_add_translation
clear                                            :: godot.translation_domain_clear
find_translations                                :: godot.translation_domain_find_translations
get_locale_override                              :: godot.translation_domain_get_locale_override
get_pseudolocalization_expansion_ratio           :: godot.translation_domain_get_pseudolocalization_expansion_ratio
get_pseudolocalization_prefix                    :: godot.translation_domain_get_pseudolocalization_prefix
get_pseudolocalization_suffix                    :: godot.translation_domain_get_pseudolocalization_suffix
get_translation_object                           :: godot.translation_domain_get_translation_object
get_translations                                 :: godot.translation_domain_get_translations
has_translation                                  :: godot.translation_domain_has_translation
has_translation_for_locale                       :: godot.translation_domain_has_translation_for_locale
is_enabled                                       :: godot.translation_domain_is_enabled
is_pseudolocalization_accents_enabled            :: godot.translation_domain_is_pseudolocalization_accents_enabled
is_pseudolocalization_double_vowels_enabled      :: godot.translation_domain_is_pseudolocalization_double_vowels_enabled
is_pseudolocalization_enabled                    :: godot.translation_domain_is_pseudolocalization_enabled
is_pseudolocalization_fake_bidi_enabled          :: godot.translation_domain_is_pseudolocalization_fake_bidi_enabled
is_pseudolocalization_override_enabled           :: godot.translation_domain_is_pseudolocalization_override_enabled
is_pseudolocalization_skip_placeholders_enabled  :: godot.translation_domain_is_pseudolocalization_skip_placeholders_enabled
pseudolocalize                                   :: godot.translation_domain_pseudolocalize
remove_translation                               :: godot.translation_domain_remove_translation
set_enabled                                      :: godot.translation_domain_set_enabled
set_locale_override                              :: godot.translation_domain_set_locale_override
set_pseudolocalization_accents_enabled           :: godot.translation_domain_set_pseudolocalization_accents_enabled
set_pseudolocalization_double_vowels_enabled     :: godot.translation_domain_set_pseudolocalization_double_vowels_enabled
set_pseudolocalization_enabled                   :: godot.translation_domain_set_pseudolocalization_enabled
set_pseudolocalization_expansion_ratio           :: godot.translation_domain_set_pseudolocalization_expansion_ratio
set_pseudolocalization_fake_bidi_enabled         :: godot.translation_domain_set_pseudolocalization_fake_bidi_enabled
set_pseudolocalization_override_enabled          :: godot.translation_domain_set_pseudolocalization_override_enabled
set_pseudolocalization_prefix                    :: godot.translation_domain_set_pseudolocalization_prefix
set_pseudolocalization_skip_placeholders_enabled :: godot.translation_domain_set_pseudolocalization_skip_placeholders_enabled
set_pseudolocalization_suffix                    :: godot.translation_domain_set_pseudolocalization_suffix
translate                                        :: godot.translation_domain_translate
translate_plural                                 :: godot.translation_domain_translate_plural
