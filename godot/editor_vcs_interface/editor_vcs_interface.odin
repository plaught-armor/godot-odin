// Short names for the EditorVCSInterface procs of package godot: `editor_vcs_interface.add_diff_hunks_into_diff_file(...)` is
// `godot.editor_vcs_interface_add_diff_hunks_into_diff_file(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package editor_vcs_interface

import "../../godot"

EditorVCSInterface :: godot.EditorVCSInterface

add_diff_hunks_into_diff_file :: godot.editor_vcs_interface_add_diff_hunks_into_diff_file
add_line_diffs_into_diff_hunk :: godot.editor_vcs_interface_add_line_diffs_into_diff_hunk
create_commit                 :: godot.editor_vcs_interface_create_commit
create_diff_file              :: godot.editor_vcs_interface_create_diff_file
create_diff_hunk              :: godot.editor_vcs_interface_create_diff_hunk
create_diff_line              :: godot.editor_vcs_interface_create_diff_line
create_status_file            :: godot.editor_vcs_interface_create_status_file
popup_error                   :: godot.editor_vcs_interface_popup_error
