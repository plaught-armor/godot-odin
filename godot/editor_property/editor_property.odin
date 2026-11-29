// Short names for the EditorProperty procs of package godot: `editor_property.add_focusable(...)` is
// `godot.editor_property_add_focusable(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package editor_property

import "../../godot"

EditorProperty :: godot.EditorProperty

add_focusable           :: godot.editor_property_add_focusable
deselect                :: godot.editor_property_deselect
emit_changed            :: godot.editor_property_emit_changed
get_edited_object       :: godot.editor_property_get_edited_object
get_edited_property     :: godot.editor_property_get_edited_property
get_label               :: godot.editor_property_get_label
get_name_split_ratio    :: godot.editor_property_get_name_split_ratio
is_checkable            :: godot.editor_property_is_checkable
is_checked              :: godot.editor_property_is_checked
is_deletable            :: godot.editor_property_is_deletable
is_draw_background      :: godot.editor_property_is_draw_background
is_draw_label           :: godot.editor_property_is_draw_label
is_draw_warning         :: godot.editor_property_is_draw_warning
is_keying               :: godot.editor_property_is_keying
is_read_only            :: godot.editor_property_is_read_only
is_selectable           :: godot.editor_property_is_selectable
is_selected             :: godot.editor_property_is_selected
is_using_folding        :: godot.editor_property_is_using_folding
select                  :: godot.editor_property_select
set_bottom_editor       :: godot.editor_property_set_bottom_editor
set_checkable           :: godot.editor_property_set_checkable
set_checked             :: godot.editor_property_set_checked
set_deletable           :: godot.editor_property_set_deletable
set_draw_background     :: godot.editor_property_set_draw_background
set_draw_label          :: godot.editor_property_set_draw_label
set_draw_warning        :: godot.editor_property_set_draw_warning
set_keying              :: godot.editor_property_set_keying
set_label               :: godot.editor_property_set_label
set_label_reference     :: godot.editor_property_set_label_reference
set_name_split_ratio    :: godot.editor_property_set_name_split_ratio
set_object_and_property :: godot.editor_property_set_object_and_property
set_read_only           :: godot.editor_property_set_read_only
set_selectable          :: godot.editor_property_set_selectable
set_use_folding         :: godot.editor_property_set_use_folding
update_property         :: godot.editor_property_update_property
