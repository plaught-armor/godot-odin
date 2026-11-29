// Short names for the EditorToaster procs of package godot: `editor_toaster.push_toast(...)` is
// `godot.editor_toaster_push_toast(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package editor_toaster

import "../../godot"

EditorToaster :: godot.EditorToaster

push_toast :: godot.editor_toaster_push_toast
