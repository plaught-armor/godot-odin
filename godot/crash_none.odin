#+build !linux
// The fatal-signal report (crash.odin) is Linux-only: it reads POSIX signals and dladdr. Other
// targets get these no-ops, so the library builds and the engine's own crash handling applies.
package godot

// Read by the main loop callbacks (class.odin); never set here.
crash_watching: bool

crash_report_install :: proc() {}
crash_file_install :: proc() {}
crash_watch :: proc() {}
crash_report_uninstall :: proc "contextless" () {}
crash_stack_make :: proc "contextless" () -> rawptr { return nil }
crash_stack_free :: proc "contextless" (at: rawptr) {}
crash_stayed :: false
