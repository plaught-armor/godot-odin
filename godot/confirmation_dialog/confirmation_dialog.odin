// Short names for the ConfirmationDialog procs of package godot: `confirmation_dialog.get_cancel_button(...)` is
// `godot.confirmation_dialog_get_cancel_button(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package confirmation_dialog

import "../../godot"

ConfirmationDialog :: godot.ConfirmationDialog

get_cancel_button      :: godot.confirmation_dialog_get_cancel_button
get_cancel_button_text :: godot.confirmation_dialog_get_cancel_button_text
set_cancel_button_text :: godot.confirmation_dialog_set_cancel_button_text
