// Short names for the UndoRedo procs of package godot: `undo_redo.add_do_method(...)` is
// `godot.undo_redo_add_do_method(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package undo_redo

import "../../godot"

UndoRedo :: godot.UndoRedo

add_do_method                  :: godot.undo_redo_add_do_method
add_do_property                :: godot.undo_redo_add_do_property
add_do_reference               :: godot.undo_redo_add_do_reference
add_undo_method                :: godot.undo_redo_add_undo_method
add_undo_property              :: godot.undo_redo_add_undo_property
add_undo_reference             :: godot.undo_redo_add_undo_reference
clear_history                  :: godot.undo_redo_clear_history
commit_action                  :: godot.undo_redo_commit_action
create_action                  :: godot.undo_redo_create_action
end_force_keep_in_merge_ends   :: godot.undo_redo_end_force_keep_in_merge_ends
get_action_name                :: godot.undo_redo_get_action_name
get_current_action             :: godot.undo_redo_get_current_action
get_current_action_name        :: godot.undo_redo_get_current_action_name
get_history_count              :: godot.undo_redo_get_history_count
get_max_steps                  :: godot.undo_redo_get_max_steps
get_version                    :: godot.undo_redo_get_version
has_redo                       :: godot.undo_redo_has_redo
has_undo                       :: godot.undo_redo_has_undo
is_committing_action           :: godot.undo_redo_is_committing_action
redo                           :: godot.undo_redo_redo
set_max_steps                  :: godot.undo_redo_set_max_steps
signal_version_changed         :: godot.undo_redo_signal_version_changed
start_force_keep_in_merge_ends :: godot.undo_redo_start_force_keep_in_merge_ends
undo                           :: godot.undo_redo_undo
