// Short names for the EditorUndoRedoManager procs of package godot: `editor_undo_redo_manager.add_do_method(...)` is
// `godot.editor_undo_redo_manager_add_do_method(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package editor_undo_redo_manager

import "../../godot"

EditorUndoRedoManager :: godot.EditorUndoRedoManager

add_do_method          :: godot.editor_undo_redo_manager_add_do_method
add_do_property        :: godot.editor_undo_redo_manager_add_do_property
add_do_reference       :: godot.editor_undo_redo_manager_add_do_reference
add_undo_method        :: godot.editor_undo_redo_manager_add_undo_method
add_undo_property      :: godot.editor_undo_redo_manager_add_undo_property
add_undo_reference     :: godot.editor_undo_redo_manager_add_undo_reference
clear_history          :: godot.editor_undo_redo_manager_clear_history
commit_action          :: godot.editor_undo_redo_manager_commit_action
create_action          :: godot.editor_undo_redo_manager_create_action
force_fixed_history    :: godot.editor_undo_redo_manager_force_fixed_history
get_history_undo_redo  :: godot.editor_undo_redo_manager_get_history_undo_redo
get_object_history_id  :: godot.editor_undo_redo_manager_get_object_history_id
is_committing_action   :: godot.editor_undo_redo_manager_is_committing_action
signal_history_changed :: godot.editor_undo_redo_manager_signal_history_changed
signal_version_changed :: godot.editor_undo_redo_manager_signal_version_changed
