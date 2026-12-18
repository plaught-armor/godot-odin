// Short names for the AcceptDialog procs of package godot: `accept_dialog.add_button(...)` is
// `godot.accept_dialog_add_button(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package accept_dialog

import "../../godot"

AcceptDialog :: godot.AcceptDialog

add_button           :: godot.accept_dialog_add_button
add_cancel_button    :: godot.accept_dialog_add_cancel_button
get_close_on_escape  :: godot.accept_dialog_get_close_on_escape
get_hide_on_ok       :: godot.accept_dialog_get_hide_on_ok
get_label            :: godot.accept_dialog_get_label
get_ok_button        :: godot.accept_dialog_get_ok_button
get_ok_button_text   :: godot.accept_dialog_get_ok_button_text
get_text             :: godot.accept_dialog_get_text
has_autowrap         :: godot.accept_dialog_has_autowrap
register_text_enter  :: godot.accept_dialog_register_text_enter
remove_button        :: godot.accept_dialog_remove_button
set_autowrap         :: godot.accept_dialog_set_autowrap
set_close_on_escape  :: godot.accept_dialog_set_close_on_escape
set_hide_on_ok       :: godot.accept_dialog_set_hide_on_ok
set_ok_button_text   :: godot.accept_dialog_set_ok_button_text
set_text             :: godot.accept_dialog_set_text
signal_canceled      :: godot.accept_dialog_signal_canceled
signal_confirmed     :: godot.accept_dialog_signal_confirmed
signal_custom_action :: godot.accept_dialog_signal_custom_action
