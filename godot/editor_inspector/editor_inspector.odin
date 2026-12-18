// Short names for the EditorInspector procs of package godot: `editor_inspector.collapse_all_folding(...)` is
// `godot.editor_inspector_collapse_all_folding(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package editor_inspector

import "../../godot"

EditorInspector :: godot.EditorInspector

collapse_all_folding         :: godot.editor_inspector_collapse_all_folding
create_default_inspector     :: godot.editor_inspector_create_default_inspector
edit                         :: godot.editor_inspector_edit
expand_all_folding           :: godot.editor_inspector_expand_all_folding
expand_revertable            :: godot.editor_inspector_expand_revertable
get_edited_object            :: godot.editor_inspector_get_edited_object
get_property_clipboard       :: godot.editor_inspector_get_property_clipboard
get_selected_path            :: godot.editor_inspector_get_selected_path
instantiate_property_editor  :: godot.editor_inspector_instantiate_property_editor
set_property_clipboard       :: godot.editor_inspector_set_property_clipboard
signal_edited_object_changed :: godot.editor_inspector_signal_edited_object_changed
signal_object_id_selected    :: godot.editor_inspector_signal_object_id_selected
signal_property_deleted      :: godot.editor_inspector_signal_property_deleted
signal_property_edited       :: godot.editor_inspector_signal_property_edited
signal_property_keyed        :: godot.editor_inspector_signal_property_keyed
signal_property_selected     :: godot.editor_inspector_signal_property_selected
signal_property_toggled      :: godot.editor_inspector_signal_property_toggled
signal_resource_selected     :: godot.editor_inspector_signal_resource_selected
signal_restart_requested     :: godot.editor_inspector_signal_restart_requested
