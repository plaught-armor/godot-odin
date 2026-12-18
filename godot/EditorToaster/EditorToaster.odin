// Short names for the EditorToaster procs of package godot: `EditorToaster.push_toast(...)` is
// `godot.editor_toaster_push_toast(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package EditorToaster

import "../../godot"

EditorToaster :: godot.EditorToaster

push_toast :: godot.editor_toaster_push_toast
