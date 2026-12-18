// Short names for the EditorDebuggerSession procs of package godot: `editor_debugger_session.add_session_tab(...)` is
// `godot.editor_debugger_session_add_session_tab(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package editor_debugger_session

import "../../godot"

EditorDebuggerSession :: godot.EditorDebuggerSession

add_session_tab    :: godot.editor_debugger_session_add_session_tab
is_active          :: godot.editor_debugger_session_is_active
is_breaked         :: godot.editor_debugger_session_is_breaked
is_debuggable      :: godot.editor_debugger_session_is_debuggable
remove_session_tab :: godot.editor_debugger_session_remove_session_tab
send_message       :: godot.editor_debugger_session_send_message
set_breakpoint     :: godot.editor_debugger_session_set_breakpoint
signal_breaked     :: godot.editor_debugger_session_signal_breaked
signal_continued   :: godot.editor_debugger_session_signal_continued
signal_started     :: godot.editor_debugger_session_signal_started
signal_stopped     :: godot.editor_debugger_session_signal_stopped
toggle_profiler    :: godot.editor_debugger_session_toggle_profiler
