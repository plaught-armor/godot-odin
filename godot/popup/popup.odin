// Short names for the Popup procs of package godot: `popup.signal_popup_hide(...)` is
// `godot.popup_signal_popup_hide(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package popup

import "../../godot"

Popup :: godot.Popup

signal_popup_hide :: godot.popup_signal_popup_hide
