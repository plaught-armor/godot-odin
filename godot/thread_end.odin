#+build linux
// Frees a thread's record when the thread ends: a script's `Thread`, a resource loader's, a pool
// thread at exit. The destructor of a pthread key does it.
package godot

import "base:runtime"
import "core:sys/posix"

@(private = "file")
end_key: posix.pthread_key_t
@(private = "file")
end_key_made: bool

// Makes the key, before the first class is registered, so before any thread joins.
@(private)
thread_end_open :: proc "contextless" () {
	if end_key_made { return }
	end_key_made = posix.pthread_key_create(&end_key, thread_end) == .NONE
	if !end_key_made {
		raw_error("odin: no pthread key is left: each thread that calls Odin and ends leaks its record", "thread_end_open", #file, #line, 1)
	}
}

// Deletes the key before the library unloads, since its destructor is this library's code. The
// threads alive then, the pool's, keep their records and signal stacks: a fixed amount.
@(private)
thread_end_close :: proc "contextless" () {
	if !end_key_made { return }
	end_key_made = false
	posix.pthread_key_delete(end_key)
}

// Has record `t` freed when this thread ends.
@(private)
thread_end_watch :: proc "contextless" (t: ^Call_Thread) {
	if end_key_made && posix.pthread_setspecific(end_key, t) != .NONE {
		raw_error("odin: this thread's record leaks when it ends: pthread_setspecific failed", "thread_end_watch", #file, #line, 1)
	}
}

// Runs on the ending thread. `this_call` goes first: the destructor of another key may call Odin after
// this one, and that call must make a new record. The join then sets the key again, and pthread runs
// the destructors again, at most four rounds. The context is `ctx` for its allocator, not the record's
// own, which is about to go; nothing here takes temp memory, which would be the main thread's.
@(private = "file")
thread_end :: proc "c" (value: rawptr) {
	this_call = nil
	context = ctx
	t := (^Call_Thread)(value)
	crash_stack_free(t.signal_stack)
	// Each call dropped its own texts as it returned, so only the list is left.
	delete(t.texts)
	iconv_close_all(t.iconv)
	runtime.default_temp_allocator_destroy(&t.temp)
	free(t)
}
