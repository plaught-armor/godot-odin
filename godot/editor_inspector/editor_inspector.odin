// Short names for the EditorInspector procs of package godot: `editor_inspector.collapse_all_folding(...)` is
// `godot.editor_inspector_collapse_all_folding(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package editor_inspector

import "../../godot"

EditorInspector :: godot.EditorInspector

collapse_all_folding        :: godot.editor_inspector_collapse_all_folding
create_default_inspector    :: godot.editor_inspector_create_default_inspector
edit                        :: godot.editor_inspector_edit
expand_all_folding          :: godot.editor_inspector_expand_all_folding
expand_revertable           :: godot.editor_inspector_expand_revertable
get_edited_object           :: godot.editor_inspector_get_edited_object
get_property_clipboard      :: godot.editor_inspector_get_property_clipboard
get_selected_path           :: godot.editor_inspector_get_selected_path
instantiate_property_editor :: godot.editor_inspector_instantiate_property_editor
set_property_clipboard      :: godot.editor_inspector_set_property_clipboard
