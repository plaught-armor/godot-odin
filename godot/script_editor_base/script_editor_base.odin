// Short names for the ScriptEditorBase procs of package godot: `script_editor_base.add_syntax_highlighter(...)` is
// `godot.script_editor_base_add_syntax_highlighter(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package script_editor_base

import "../../godot"

ScriptEditorBase :: godot.ScriptEditorBase

add_syntax_highlighter :: godot.script_editor_base_add_syntax_highlighter
get_base_editor        :: godot.script_editor_base_get_base_editor
