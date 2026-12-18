// Short names for the EditorResourcePicker procs of package godot: `editor_resource_picker.get_allowed_types(...)` is
// `godot.editor_resource_picker_get_allowed_types(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package editor_resource_picker

import "../../godot"

EditorResourcePicker :: godot.EditorResourcePicker

get_allowed_types        :: godot.editor_resource_picker_get_allowed_types
get_base_type            :: godot.editor_resource_picker_get_base_type
get_edited_resource      :: godot.editor_resource_picker_get_edited_resource
is_editable              :: godot.editor_resource_picker_is_editable
is_toggle_mode           :: godot.editor_resource_picker_is_toggle_mode
set_base_type            :: godot.editor_resource_picker_set_base_type
set_editable             :: godot.editor_resource_picker_set_editable
set_edited_resource      :: godot.editor_resource_picker_set_edited_resource
set_toggle_mode          :: godot.editor_resource_picker_set_toggle_mode
set_toggle_pressed       :: godot.editor_resource_picker_set_toggle_pressed
signal_resource_changed  :: godot.editor_resource_picker_signal_resource_changed
signal_resource_selected :: godot.editor_resource_picker_signal_resource_selected
