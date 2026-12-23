#+build linux amd64
// Coroutines: an Odin proc that runs on a stack of its own, so it can stop in the middle, as a
// GDScript function stops at `await`, and go on later from the same line with its locals intact.
// This file is the core: start, suspend, resume, cancel, and the pool of stacks. The waits built
// on it, in await.odin (a signal, a timer), suspend here and resume from the engine's callback.
//
// One rule makes this safe: a coroutine suspends only at the depth it was resumed at. If it called
// into the engine and the engine called back into Odin, that callback cannot suspend, because the
// engine's own frames would then stop half run on a stack the engine does not know about.
// `coroutine_suspend` stops the program when the rule is broken.
package godot

import "core:sys/linux"
import "core:sys/posix"

// The stack switch, as machine code in the text section: an asm template cannot leave its own
// procedure's frame, and the compiler saves registers around it in a layout of its choosing.
// Here the layout is fixed: push rbp rbx r12 r13 r14 r15, store rsp in from^, load rsp from `to`,
// pop the six, ret. Every suspended stack therefore ends in those six words and a return address,
// and that is all a new stack needs to be given (see `coroutine_take`). The other registers are
// the caller's to save in the System V ABI, and the call through a proc "c" value saves them.
@(private, link_section = ".text.godot_odin_switch", rodata)
switch_code := [27]u8{
	0x55, 0x53, 0x41, 0x54, 0x41, 0x55, 0x41, 0x56, 0x41, 0x57, // push rbp rbx r12 r13 r14 r15
	0x48, 0x89, 0x27,                                           // mov [rdi], rsp
	0x48, 0x89, 0xf4,                                           // mov rsp, rsi
	0x41, 0x5f, 0x41, 0x5e, 0x41, 0x5d, 0x41, 0x5c, 0x5b, 0x5d, // pop r15 r14 r13 r12 rbx rbp
	0xc3,                                                       // ret
}

// Saves this stack's place in from^ and continues the one saved in `to`.
@(private)
switch_stack :: #force_inline proc "contextless" (from: ^rawptr, to: rawptr) {
	(cast(proc "c" (from: ^rawptr, to: rawptr))rawptr(&switch_code))(from, to)
}

// Bytes of address space per coroutine stack, as many as the main thread has: a coroutine calls
// into the engine and into scripts, which recurse as deep there as anywhere. The kernel gives a page
// memory only when it is first touched, so a coroutine that stays shallow uses a few pages of it.
COROUTINE_STACK :: 8 * 1024 * 1024
// Bytes with no access below each stack: an overflow faults there, and the crash handler, which runs
// on a stack of its own, reports it, instead of the stack writing over other memory. As wide as the
// gap the kernel keeps below the main thread's stack, since a proc whose locals it does not zero can
// skip over a narrow guard without touching it. Address space only.
@(private)
COROUTINE_GUARD :: 1024 * 1024
@(private)
COROUTINE_MAP :: COROUTINE_GUARD + COROUTINE_STACK

// A coroutine, while it is suspended. The handle is valid until `coroutine_resume` answers false:
// its stack then goes back to the pool and the next `coroutine_start` reuses it.
Coroutine :: struct {
	sp:        rawptr,           // where it is suspended, or the new frame before its first run
	back:      rawptr,           // where the last resume came from
	base:      rawptr,           // the mapping, guard first
	run:       proc(data: rawptr),
	data:      rawptr,
	owner:     u64,              // instance id of the object `start` ran it for, 0 for none (see await.odin)
	depth:     uint,             // the temp arena's mark count at the last resume (see the file comment)
	active:    bool,             // between a resume and the suspend or return that ends it
	cancelled: bool,             // set by `coroutine_cancel`: waits return false at once from then on
	done:      bool,
	next:      ^Coroutine,       // the free list, or the live list
	prev:      ^Coroutine,       // the live list
}

// The coroutine running now, nil on the main stack.
@(private)
coroutine_running: ^Coroutine
// Finished coroutines, whose stacks the next `coroutine_start` reuses.
@(private)
coroutine_pool: ^Coroutine
// Started and not yet finished, so unload can cancel them.
@(private)
coroutine_live: ^Coroutine
// Stacks mapped since load, for the debug lanes that prove the pool is reused.
coroutine_stacks: int

// Where every coroutine starts: `coroutine_take` puts its address where the switch's ret finds it.
@(private)
coroutine_main :: proc "contextless" () -> ! {
	c := coroutine_running
	context = here()
	c.run(c.data)
	c.done = true
	// Off the live list and onto the free one. Its stack stays in use until the switch below
	// leaves it, and nothing takes it from the pool before then: this thread is the only user.
	if c.prev != nil { c.prev.next = c.next } else { coroutine_live = c.next }
	if c.next != nil { c.next.prev = c.prev }
	c.prev = nil
	c.next = coroutine_pool
	coroutine_pool = c
	switch_stack(&c.sp, c.back)
	unreachable()
}

// A coroutine with a new frame on its stack: a pooled one if there is one, else a new mapping.
@(private)
coroutine_take :: proc "contextless" () -> ^Coroutine {
	c := coroutine_pool
	if c != nil {
		coroutine_pool = c.next
	} else {
		context = here()
		mem := posix.mmap(nil, COROUTINE_MAP, {.READ, .WRITE}, {.PRIVATE, .ANONYMOUS})
		if mem == posix.MAP_FAILED { fail("odin: no memory for a coroutine's stack", "coroutine_start") }
		if posix.mprotect(mem, COROUTINE_GUARD, {}) != .OK {
			fail("odin: could not protect a coroutine stack's guard", "coroutine_start")
		}
		// With transparent huge pages on, the first touch would take 2 MiB for each coroutine. A kernel
		// built without them refuses the advice, and has nothing to turn off.
		linux.madvise(mem, COROUTINE_MAP, .NOHUGEPAGE)
		c = new(Coroutine)
		c.base = mem
		coroutine_stacks += 1
	}
	// Six zero registers, then coroutine_main as the return address, then a zero word in place of
	// coroutine_main's own return address, which leaves rsp as a call would: 8 below a multiple of 16.
	top := (uintptr(c.base) + COROUTINE_MAP) &~ 15
	frame := ([^]uintptr)(rawptr(top - 8 * 8))
	for i in 0 ..< 6 { frame[i] = 0 }
	frame[6] = uintptr(rawptr(coroutine_main))
	frame[7] = 0
	c^ = {sp = rawptr(top - 8 * 8), base = c.base}
	return c
}

// Whether `at`, the address of a fault, is in the running coroutine's guard: its stack is full. The
// crash handler asks, from any thread.
@(private)
coroutine_overflowed :: proc "contextless" (at: uintptr) -> bool {
	c := coroutine_running
	return c != nil && at >= uintptr(c.base) && at < uintptr(c.base) + COROUTINE_GUARD
}

// Runs run(data) on a stack of its own until it returns or first suspends. Answers the coroutine
// while it is suspended, or nil if it has already finished. Main thread only.
//
// Temp memory does not outlive a suspend: each engine call rolls the temp arena back when it
// returns, and the call that started or resumed the coroutine returns while it is suspended. Keep
// what must survive a wait in memory of the coroutine's own, its locals or `data`.
coroutine_start :: proc "contextless" (run: proc(data: rawptr), data: rawptr) -> ^Coroutine {
	return coroutine_begin(run, data, 0)
}

// `coroutine_start` for a coroutine owned by the object with instance id `owner`, 0 for none: its
// waits end, answering false, when that object is freed.
@(private)
coroutine_begin :: proc "contextless" (run: proc(data: rawptr), data: rawptr, owner: u64) -> ^Coroutine {
	if !on_main_thread() { fail("odin: a coroutine started off the main thread", "coroutine_start") }
	c := coroutine_take()
	c.run, c.data, c.owner = run, data, owner
	c.next = coroutine_live
	if coroutine_live != nil { coroutine_live.prev = c }
	coroutine_live = c
	return c if coroutine_resume(c) else nil
}

// Continues `c` from where it suspended, until it suspends again or returns. Answers true while it
// is suspended, false once it has returned. Main thread only.
coroutine_resume :: proc "contextless" (c: ^Coroutine) -> bool {
	if !on_main_thread() { fail("odin: a coroutine resumed off the main thread", "coroutine_resume") }
	if c.done { fail("odin: a finished coroutine was resumed", "coroutine_resume") }
	// Running, itself or further out: its saved place is stale until it suspends.
	if c.active { fail("odin: a coroutine was resumed while it runs", "coroutine_resume") }
	outer := coroutine_running
	coroutine_running = c
	c.active = true
	c.depth = this_call.arena.temp_count
	switch_stack(&c.back, c.sp)
	c.active = false
	coroutine_running = outer
	return !c.done
}

// Stops the running coroutine; the `coroutine_resume` that comes next continues after this call,
// and the call answers true. It answers false, without stopping, once the coroutine is cancelled:
// the wait it was for will not come, and the coroutine should return.
coroutine_suspend :: proc "contextless" () -> bool {
	c := coroutine_running
	if c == nil { fail("odin: a wait outside a coroutine; start one with `start`", "coroutine_suspend") }
	if !on_main_thread() { fail("odin: a coroutine waited off the main thread", "coroutine_suspend") }
	if c.cancelled { return false }
	if this_call.arena.temp_count != c.depth {
		fail("odin: a coroutine waited inside a call the engine made into Odin; wait only in the coroutine's own code", "coroutine_suspend")
	}
	switch_stack(&c.sp, c.back)
	return !c.cancelled
}

// Cancels `c`: resumes it, and every wait it is in or starts from then on answers false, so it
// returns. Its stack goes back to the pool when it does.
coroutine_cancel :: proc "contextless" (c: ^Coroutine) {
	if c.done || c.cancelled { return }
	c.cancelled = true
	// One that runs now sees the flag at its next wait.
	if !c.active { coroutine_resume(c) }
}

// At unload, before `on_unload`: cancels every coroutine still waiting, while their code and the
// user's state are still there, so each returns through its own cleanup, then frees every stack.
// A cancelled coroutine cannot wait again (`coroutine_suspend` answers false at once), so each
// cancel runs it to its end.
@(private)
coroutine_close :: proc "contextless" () {
	context = here()
	for c := coroutine_live; c != nil; c = coroutine_live {
		coroutine_cancel(c)
		if !c.done { fail("odin: a coroutine did not finish when cancelled at unload", "coroutine_close") }
	}
	for c := coroutine_pool; c != nil; {
		next := c.next
		posix.munmap(c.base, COROUTINE_MAP)
		free(c)
		c = next
	}
	coroutine_pool = nil
	coroutine_stacks = 0
}
