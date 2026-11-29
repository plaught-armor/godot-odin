// Short names for the InputEventKey procs of package godot: `input_event_key.as_text_key_label(...)` is
// `godot.input_event_key_as_text_key_label(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package input_event_key

import "../../godot"

InputEventKey :: godot.InputEventKey

as_text_key_label                   :: godot.input_event_key_as_text_key_label
as_text_keycode                     :: godot.input_event_key_as_text_keycode
as_text_location                    :: godot.input_event_key_as_text_location
as_text_physical_keycode            :: godot.input_event_key_as_text_physical_keycode
get_key_label                       :: godot.input_event_key_get_key_label
get_key_label_with_modifiers        :: godot.input_event_key_get_key_label_with_modifiers
get_keycode                         :: godot.input_event_key_get_keycode
get_keycode_with_modifiers          :: godot.input_event_key_get_keycode_with_modifiers
get_location                        :: godot.input_event_key_get_location
get_physical_keycode                :: godot.input_event_key_get_physical_keycode
get_physical_keycode_with_modifiers :: godot.input_event_key_get_physical_keycode_with_modifiers
get_unicode                         :: godot.input_event_key_get_unicode
set_echo                            :: godot.input_event_key_set_echo
set_key_label                       :: godot.input_event_key_set_key_label
set_keycode                         :: godot.input_event_key_set_keycode
set_location                        :: godot.input_event_key_set_location
set_physical_keycode                :: godot.input_event_key_set_physical_keycode
set_pressed                         :: godot.input_event_key_set_pressed
set_unicode                         :: godot.input_event_key_set_unicode
