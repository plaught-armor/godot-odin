// Short names for the Shortcut procs of package godot: `shortcut.get_as_text(...)` is
// `godot.shortcut_get_as_text(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package shortcut

import "../../godot"

Shortcut :: godot.Shortcut

get_as_text     :: godot.shortcut_get_as_text
get_events      :: godot.shortcut_get_events
has_valid_event :: godot.shortcut_has_valid_event
matches_event   :: godot.shortcut_matches_event
set_events      :: godot.shortcut_set_events
