#+build !linux
// The pthread key that frees an ended thread's record (thread_end.odin) is Linux-only so far. On other
// targets each thread that calls Odin and ends leaks its record.
package godot

@(private)
thread_end_open :: proc "contextless" () {}
@(private)
thread_end_close :: proc "contextless" () {}
@(private)
thread_end_watch :: proc "contextless" (t: ^Call_Thread) {}
