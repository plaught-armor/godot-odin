// Short names for the EditorDebuggerPlugin procs of package godot: `editor_debugger_plugin.get_session(...)` is
// `godot.editor_debugger_plugin_get_session(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package editor_debugger_plugin

import "../../godot"

EditorDebuggerPlugin :: godot.EditorDebuggerPlugin

get_session  :: godot.editor_debugger_plugin_get_session
get_sessions :: godot.editor_debugger_plugin_get_sessions
