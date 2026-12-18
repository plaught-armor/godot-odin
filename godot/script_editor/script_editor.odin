// Short names for the ScriptEditor procs of package godot: `script_editor.clear_docs_from_script(...)` is
// `godot.script_editor_clear_docs_from_script(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package script_editor

import "../../godot"

ScriptEditor :: godot.ScriptEditor

clear_docs_from_script        :: godot.script_editor_clear_docs_from_script
close_file                    :: godot.script_editor_close_file
get_breakpoints               :: godot.script_editor_get_breakpoints
get_current_editor            :: godot.script_editor_get_current_editor
get_current_script            :: godot.script_editor_get_current_script
get_open_script_editors       :: godot.script_editor_get_open_script_editors
get_open_scripts              :: godot.script_editor_get_open_scripts
get_unsaved_files             :: godot.script_editor_get_unsaved_files
goto_help                     :: godot.script_editor_goto_help
goto_line                     :: godot.script_editor_goto_line
open_script_create_dialog     :: godot.script_editor_open_script_create_dialog
register_syntax_highlighter   :: godot.script_editor_register_syntax_highlighter
reload_open_files             :: godot.script_editor_reload_open_files
save_all_scripts              :: godot.script_editor_save_all_scripts
signal_editor_script_changed  :: godot.script_editor_signal_editor_script_changed
signal_script_close           :: godot.script_editor_signal_script_close
unregister_syntax_highlighter :: godot.script_editor_unregister_syntax_highlighter
update_docs_from_script       :: godot.script_editor_update_docs_from_script
