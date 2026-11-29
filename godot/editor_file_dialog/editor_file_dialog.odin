// Short names for the EditorFileDialog procs of package godot: `editor_file_dialog.add_side_menu(...)` is
// `godot.editor_file_dialog_add_side_menu(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package editor_file_dialog

import "../../godot"

EditorFileDialog :: godot.EditorFileDialog

add_side_menu                 :: godot.editor_file_dialog_add_side_menu
is_overwrite_warning_disabled :: godot.editor_file_dialog_is_overwrite_warning_disabled
set_disable_overwrite_warning :: godot.editor_file_dialog_set_disable_overwrite_warning
