// Short names for the InputEventShortcut procs of package godot: `input_event_shortcut.get_shortcut(...)` is
// `godot.input_event_shortcut_get_shortcut(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package input_event_shortcut

import "../../godot"

InputEventShortcut :: godot.InputEventShortcut

get_shortcut :: godot.input_event_shortcut_get_shortcut
set_shortcut :: godot.input_event_shortcut_set_shortcut
