// Short names for the EditorScriptPicker procs of package godot: `editor_script_picker.get_script_owner(...)` is
// `godot.editor_script_picker_get_script_owner(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package editor_script_picker

import "../../godot"

EditorScriptPicker :: godot.EditorScriptPicker

get_script_owner :: godot.editor_script_picker_get_script_owner
set_script_owner :: godot.editor_script_picker_set_script_owner
