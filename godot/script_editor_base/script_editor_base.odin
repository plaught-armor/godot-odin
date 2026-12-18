// Short names for the ScriptEditorBase procs of package godot: `script_editor_base.add_syntax_highlighter(...)` is
// `godot.script_editor_base_add_syntax_highlighter(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package script_editor_base

import "../../godot"

ScriptEditorBase :: godot.ScriptEditorBase

add_syntax_highlighter             :: godot.script_editor_base_add_syntax_highlighter
get_base_editor                    :: godot.script_editor_base_get_base_editor
signal_edited_script_changed       :: godot.script_editor_base_signal_edited_script_changed
signal_go_to_help                  :: godot.script_editor_base_signal_go_to_help
signal_go_to_method                :: godot.script_editor_base_signal_go_to_method
signal_name_changed                :: godot.script_editor_base_signal_name_changed
signal_replace_in_files_requested  :: godot.script_editor_base_signal_replace_in_files_requested
signal_request_help                :: godot.script_editor_base_signal_request_help
signal_request_open_script_at_line :: godot.script_editor_base_signal_request_open_script_at_line
signal_request_save_history        :: godot.script_editor_base_signal_request_save_history
signal_request_save_previous_state :: godot.script_editor_base_signal_request_save_previous_state
signal_search_in_files_requested   :: godot.script_editor_base_signal_search_in_files_requested
