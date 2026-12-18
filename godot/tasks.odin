// Odin procs run on the engine's WorkerThreadPool, without a Callable.
package godot

import "base:intrinsics"
import "base:runtime"
import gde "../gdextension"

// Runs `f(data)` once on one of the engine's worker threads and returns the task's id, which
// `wait_task` takes. `f` must be a compile-time constant proc taking `^D`.
//
// `f` runs off the main thread, in a context of its own: the core's allocator, and the worker
// thread's own temp allocator, rolled back when `f` returns and emptied, down to at most one
// default block, once the thread's outermost call has returned. It may make, call and free Odin
// class instances, as a GDScript task may; coroutines, hot reload, editor plugins and the `ready`
// wiring stop the process off the main thread. It must not touch what the main thread is changing,
// and every engine call it makes must be one the engine allows off the main thread.
// `data` must outlive the task: wait for it before freeing `data` or unloading.
run_task :: proc($f: $P, data: ^$D, high_priority := false, description := "") -> i64 where intrinsics.type_is_proc(P) {
	run :: proc "c" (userdata: rawptr) {
		// This thread's context, with its own temp arena, marked before the call and rolled
		// back after it.
		context = here()
		temp := runtime.arena_temp_begin(&this_call.arena)
		f((^D)(userdata))
		worker_done(temp)
	}
	return add_task(run, data, high_priority, description)
}

// Runs `f(data, i)` for every `i` in `0 ..< count`, spread over up to `tasks` worker threads (-1 for
// the engine's choice), and returns the group's id, which `wait_group` takes. Each `i` gets its
// own context and temp memory, as in `run_task`, whose rules apply. `f` is called once per index, so
// give it work in chunks rather than one tiny step each.
run_group :: proc($f: $P, data: ^$D, count: int, tasks := -1, high_priority := false, description := "") -> i64 where intrinsics.type_is_proc(P) {
	run :: proc "c" (userdata: rawptr, i: u32) {
		// This thread's context, with its own temp arena, marked before the call and rolled
		// back after it.
		context = here()
		temp := runtime.arena_temp_begin(&this_call.arena)
		f((^D)(userdata), int(i))
		worker_done(temp)
	}
	assert(count >= 0 && count <= int(max(i32)), "godot_odin: run_group count out of range")
	return add_group(run, data, count, tasks, high_priority, description)
}

// Runs `f(data, begin, end)` over `0 ..< count` in chunks of `chunk` items, the last one shorter,
// spread over up to `tasks` worker threads (-1 for the engine's choice), and returns once every
// chunk is done. Each call covers `begin ..< end` alone, so calls that write only their own range of
// a slice, or of an `#soa` slice's fields, never overlap. Pick `chunk` so one call does several
// microseconds of work: a few thousand light items. `f` follows `run_task`'s rules, including on
// the one-chunk path, which calls `f` on this thread with no pool round trip.
parallel_for :: proc($f: $P, data: ^$D, count, chunk: int, tasks := -1, high_priority := false, description := "") where intrinsics.type_is_proc(P) {
	run :: proc(c: ^Chunks, k: int) {
		begin := k * c.chunk
		f((^D)(c.data), begin, min(begin + c.chunk, c.count))
	}
	assert(count >= 0 && chunk > 0, "godot_odin: parallel_for count or chunk out of range")
	chunks := (count + chunk - 1) / chunk
	if chunks == 0 { return }
	c := Chunks{data = data, count = count, chunk = chunk}
	if chunks == 1 {
		run(&c, 0)
		return
	}
	wait_group(run_group(run, &c, chunks, tasks, high_priority, description))
}

// The split `parallel_for` hands each group call.
@(private)
Chunks :: struct {
	data:         rawptr,
	count, chunk: int,
}

// Waits until task `id` from `run_task` has finished.
wait_task :: proc "contextless" (id: i64) {
	worker_thread_pool_wait_for_task_completion(worker_thread_pool_singleton(), id)
}

// Waits until every call of group `id` from `run_group` has finished.
wait_group :: proc "contextless" (id: i64) {
	worker_thread_pool_wait_for_group_task_completion(worker_thread_pool_singleton(), id)
}

// Rolls this thread's temp arena back to `temp`, the mark taken before a worker call, dropping the
// `temp_text` Strings the call made. Once the outermost call on the thread has returned the arena
// is emptied, as `empty_arena` does. A call that runs inside another, on a thread that waits, or on
// the main thread inside an engine call, leaves the outer marks alone.
@(private)
worker_done :: proc(temp: runtime.Arena_Temp) {
	t := this_call
	if len(t.texts) > 0 { drop_temp_texts(t, temp.arena.temp_count) }
	runtime.arena_temp_end(temp)
	if temp.arena.temp_count == 0 { empty_arena(temp.arena) }
}

// Empties arena `a`, which no call has marked: down to one block of the default size, with the
// bytes the first call took still marked used, or to none when a call needed a bigger one, so one
// large call does not hold its memory for the life of the thread.
@(private)
empty_arena :: proc "contextless" (a: ^runtime.Arena) {
	context = here()
	if a.total_capacity > runtime.DEFAULT_ARENA_GROWING_MINIMUM_BLOCK_SIZE {
		runtime.arena_destroy(a)
	} else {
		runtime.arena_free_all(a)
	}
}

// Queues `run(data)` on the pool. The engine reads `description` before this returns.
@(private)
add_task :: proc "contextless" (run: gde.WorkerThreadPoolTask, data: rawptr, high_priority: bool, description: string) -> i64 {
	text := string_of(description)
	defer destroy[.STRING](&text)
	return gde.worker_thread_pool_add_native_task(gde.ObjectPtr(worker_thread_pool_singleton()), run, data, gde.Bool(high_priority), &text)
}

// Queues `run(data, i)` for every `i` in `0 ..< count` on the pool.
@(private)
add_group :: proc "contextless" (run: gde.WorkerThreadPoolGroupTask, data: rawptr, count, tasks: int, high_priority: bool, description: string) -> i64 {
	text := string_of(description)
	defer destroy[.STRING](&text)
	return gde.worker_thread_pool_add_native_group_task(gde.ObjectPtr(worker_thread_pool_singleton()), run, data, i32(count), i32(tasks), gde.Bool(high_priority), &text)
}
