package godot

import "base:intrinsics"
import "base:runtime"
import "core:mem"
import "core:sync"
import gde "../gdextension"

/*
Real-time audio: an Odin AudioStreamPlayback's `_mix` and an Odin AudioEffectInstance's
`_process`, run on the engine's audio thread under real-time rules.

Register them with `audio_mix` and `audio_process` in place of the generated
`override_audio_stream_playback_mix` and `override_audio_effect_instance_process`. Each call
then runs in a real-time scope:

- `context.allocator` is a guard that refuses (returns `.Out_Of_Memory`) and counts every
  allocation, and counts every free that reaches it.
- `context.temp_allocator` is a fixed arena of AUDIO_TEMP_MAX bytes in the library's static
  data, reset at each call's start. A request past its end fails and is counted. One thread
  holds it at a time; a second thread that enters a real-time scope meanwhile gets the guard as
  its temp allocator, and the scope is counted as busy.
- Every log path in the bindings (`error`, `warn`, `print`, `script_error`, `core:log` through
  the engine logger, and the bindings' own direct engine log calls) checks the scope first: it
  counts the line and returns before it formats anything, since formatting allocates and the
  engine's log locks.

Read the counts from main with `audio_realtime_counts`, or have `audio_realtime_report` log each
new violation as one engine error. The rest of the real-time rules are the caller's: no locking
engine call (most engine calls lock or allocate), no unbounded loop. Talk to the mix through an
`Spsc_Ring` of plain structs, and through atomics.

Other thread facts:

- The first call the engine makes into Odin on a thread allocates that thread's record (once per
  thread, not per stream or per call). The audio thread's first `_mix` therefore allocates once,
  outside the guard, before the scope starts.
- A call from the engine into Odin nested inside the scope (a free the mix code caused, say) runs
  in the thread's normal context, with the normal allocator: a free there is a real free, not one
  the guard would leak. The log check still applies to it.
- The engine may free a playback or an effect instance on the audio thread (it drops its last
  reference there). The free trampoline runs there in the normal context; `Options.destroy` must
  be safe on any thread. Only `_mix` and `_process` are real-time: the other playback virtuals
  (`_start`, `_stop`, `_is_playing`, ...) run in a normal context, on main or the audio thread,
  so keep them to atomic loads and stores.
*/

// The size of the real-time temp arena, in bytes: what a `_mix` or `_process` may take from
// `context.temp_allocator` in one call.
AUDIO_TEMP_MAX :: 64 * 1024

// One stereo sample, the engine's AudioFrame.
Audio_Frame :: struct {
	left, right: f32,
}

// The violation counts since the library loaded. All zero means every real-time call kept the
// rules (as far as the bindings can see).
Audio_Counts :: struct {
	// Allocations the guard refused.
	allocations:    u64,
	// Frees that reached the guard: memory a real-time call tried to give back through it.
	frees:          u64,
	// Temp requests past AUDIO_TEMP_MAX.
	temp_overflows: u64,
	// Log lines refused inside a real-time scope.
	errors:         u64,
	// Real-time scopes that found the temp arena held by another thread.
	busy:           u64,
	// Pushes any Spsc_Ring refused because it was full.
	ring_drops:     u64,
	// Spsc_Ring pushes or pops from a second thread on one side (debug builds).
	ring_misuse:    u64,
	// `_mix` returns outside 0 to the frames asked, clamped into that range.
	mix_clamps:     u64,
	// Real-time scopes run, `_mix` and `_process` calls together.
	calls:          u64,
}

@(private)
audio_counts: Audio_Counts

@(private)
audio_reported: Audio_Counts

@(private)
audio_temp_memory: [AUDIO_TEMP_MAX]u8

@(private)
audio_temp_arena: mem.Arena

// The thread id that holds the temp arena, 0 when free.
@(private)
audio_temp_owner: int

@(private)
audio_guard_proc :: proc(data: rawptr, mode: runtime.Allocator_Mode, size, alignment: int, old: rawptr, old_size: int, loc := #caller_location) -> ([]byte, runtime.Allocator_Error) {
	switch mode {
	case .Alloc, .Alloc_Non_Zeroed, .Resize, .Resize_Non_Zeroed:
		intrinsics.atomic_add_explicit(&audio_counts.allocations, 1, .Relaxed)
		return nil, .Out_Of_Memory
	case .Free:
		if old != nil { intrinsics.atomic_add_explicit(&audio_counts.frees, 1, .Relaxed) }
		return nil, nil
	case .Free_All:
		return nil, nil
	case .Query_Features:
		if set := (^runtime.Allocator_Mode_Set)(old); set != nil { set^ = {.Query_Features} }
		return nil, nil
	case .Query_Info:
		return nil, .Mode_Not_Implemented
	}
	return nil, nil
}

@(private)
audio_temp_proc :: proc(data: rawptr, mode: runtime.Allocator_Mode, size, alignment: int, old: rawptr, old_size: int, loc := #caller_location) -> ([]byte, runtime.Allocator_Error) {
	out, err := mem.arena_allocator_proc(data, mode, size, alignment, old, old_size, loc)
	if err == .Out_Of_Memory { intrinsics.atomic_add_explicit(&audio_counts.temp_overflows, 1, .Relaxed) }
	return out, err
}

@(private)
AUDIO_GUARD :: runtime.Allocator{procedure = audio_guard_proc}

// What `realtime_end` undoes.
@(private)
Realtime_Scope :: struct {
	thread: ^Call_Thread,
	// The thread id that took the temp arena, 0 when this scope did not.
	owner:  int,
	// False for a scope nested in another on the same thread, which leaves the state alone.
	outer:  bool,
}

// Opens a real-time scope on this thread and returns its context.
@(private)
realtime_begin :: #force_inline proc "contextless" (scope: ^Realtime_Scope) -> runtime.Context {
	t := this_thread()
	scope.thread = t
	ctx := t.ctx^
	ctx.allocator = AUDIO_GUARD
	ctx.temp_allocator = AUDIO_GUARD
	intrinsics.atomic_add_explicit(&audio_counts.calls, 1, .Relaxed)
	if t.realtime {
		// Nested: the outer scope holds the arena, or found it busy; share its state, not its offset.
		id := sync.current_thread_id()
		if intrinsics.atomic_load_explicit(&audio_temp_owner, .Relaxed) == id {
			ctx.temp_allocator = {procedure = audio_temp_proc, data = &audio_temp_arena}
		}
		return ctx
	}
	scope.outer = true
	t.realtime = true
	id := sync.current_thread_id()
	if _, ok := intrinsics.atomic_compare_exchange_strong_explicit(&audio_temp_owner, 0, id, .Acquire, .Relaxed); ok {
		scope.owner = id
		audio_temp_arena = {data = audio_temp_memory[:]}
		ctx.temp_allocator = {procedure = audio_temp_proc, data = &audio_temp_arena}
	} else {
		intrinsics.atomic_add_explicit(&audio_counts.busy, 1, .Relaxed)
	}
	return ctx
}

@(private)
realtime_end :: #force_inline proc "contextless" (scope: ^Realtime_Scope) {
	if !scope.outer { return }
	if scope.owner != 0 { intrinsics.atomic_store_explicit(&audio_temp_owner, 0, .Release) }
	scope.thread.realtime = false
}

// Overrides AudioStreamPlayback's `_mix` with `f`, run in a real-time scope. `f` writes up to
// `len(buffer)` frames, scaled in time by `rate_scale` (the pitch), and returns how many it
// wrote; fewer than asked means the stream ended. A return below 0 or past `len(buffer)` reaches
// the engine clamped into that range, and counts in `mix_clamps`.
audio_mix :: proc(c: ^Class($T), $f: proc(self: ^T, buffer: []Audio_Frame, rate_scale: f64) -> int) {
	call :: proc "c" (instance: gde.ClassInstancePtr, args: [^]gde.ConstTypePtr, ret: gde.TypePtr) {
		scope: Realtime_Scope
		context = realtime_begin(&scope)
		frames := (^i64)(args[2])^
		buffer := (^[^]Audio_Frame)(args[0])^[:max(frames, 0)]
		n := f(self_of(T, instance), buffer, (^f64)(args[1])^)
		if n < 0 || n > len(buffer) {
			intrinsics.atomic_add_explicit(&audio_counts.mix_clamps, 1, .Relaxed)
			n = clamp(n, 0, len(buffer))
		}
		realtime_end(&scope)
		(^i64)(ret)^ = i64(n)
	}
	audio_virtual(&c.virtuals, "_mix", 925936155, call)
}

// Overrides AudioEffectInstance's `_process` with `f`, run in a real-time scope. `f` reads `src`
// and writes `dst`, both the same length.
audio_process :: proc(c: ^Class($T), $f: proc(self: ^T, src: []Audio_Frame, dst: []Audio_Frame)) {
	call :: proc "c" (instance: gde.ClassInstancePtr, args: [^]gde.ConstTypePtr, ret: gde.TypePtr) {
		scope: Realtime_Scope
		context = realtime_begin(&scope)
		frames := max((^i64)(args[2])^, 0)
		src := (^[^]Audio_Frame)(args[0])^[:frames]
		dst := (^[^]Audio_Frame)(args[1])^[:frames]
		f(self_of(T, instance), src, dst)
		realtime_end(&scope)
	}
	audio_virtual(&c.virtuals, "_process", 1649997291, call)
}

@(private)
audio_virtual :: proc(list: ^[dynamic]^Virtual, name: cstring, hash: u32, call: gde.ClassCallVirtual) {
	context.allocator = ctx.allocator
	audio_registered = true
	v := new(Virtual)
	gde.string_name_new_with_utf8_chars(&v.name, name)
	v.hash = hash
	v.call = call
	append(list, v)
	append(&owned, &v.name)
}

// True once a class registered a real-time virtual.
@(private)
audio_registered: bool

// Holds the audio server's lock across an unload of a library with real-time classes, from
// `deinitialize` at the scene level, before anything unregisters. The engine frees each Odin
// instance as its class unregisters, then unmaps the library, then a hot reload recreates the
// instances; without the lock the audio thread can be inside an Odin `_mix` that whole time, on
// an instance being freed or in code being unmapped. The lock waits out a mix in progress and
// keeps the next one from starting. Unlocking is the engine's own: a deferred call of
// AudioServer.unlock, which the main thread runs at its next message flush, after the reload (or
// plain unload) returns, so no Odin code needs to outlive the library. Skipped at engine shutdown
// (no main loop by then): the server's finish waits for the mix thread, which would wait on the lock.
@(private)
audio_unload_lock :: proc() {
	if !audio_registered { return }
	if engine_get_main_loop(engine_singleton()) == nil { return }
	server := audio_server_singleton()
	if server == nil { return }
	audio_server_lock(server)
	method := static_name("unlock")
	unlock := callable_new(Object(server), method)
	callable_call_deferred(&unlock)
	destroy[.CALLABLE](&unlock)
}

// The violation counts since the library loaded. Any thread.
audio_realtime_counts :: proc "contextless" () -> (out: Audio_Counts) {
	out.allocations = intrinsics.atomic_load_explicit(&audio_counts.allocations, .Relaxed)
	out.frees = intrinsics.atomic_load_explicit(&audio_counts.frees, .Relaxed)
	out.temp_overflows = intrinsics.atomic_load_explicit(&audio_counts.temp_overflows, .Relaxed)
	out.errors = intrinsics.atomic_load_explicit(&realtime_errors, .Relaxed)
	out.busy = intrinsics.atomic_load_explicit(&audio_counts.busy, .Relaxed)
	out.ring_drops = intrinsics.atomic_load_explicit(&ring_drops_total, .Relaxed)
	out.ring_misuse = intrinsics.atomic_load_explicit(&ring_misuse_total, .Relaxed)
	out.mix_clamps = intrinsics.atomic_load_explicit(&audio_counts.mix_clamps, .Relaxed)
	out.calls = intrinsics.atomic_load_explicit(&audio_counts.calls, .Relaxed)
	return
}

// Logs one engine error for each kind of violation that grew since the last report, with how
// many, and returns the counts. Main thread only.
audio_realtime_report :: proc(loc := #caller_location) -> Audio_Counts {
	main_only("audio_realtime_report")
	now := audio_realtime_counts()
	last := audio_reported
	audio_reported = now
	if d := now.allocations - last.allocations; d > 0 { error("odin: %d allocations refused in real-time audio calls", d, loc = loc) }
	if d := now.frees - last.frees; d > 0 { error("odin: %d frees reached the real-time guard allocator (leaked)", d, loc = loc) }
	if d := now.temp_overflows - last.temp_overflows; d > 0 { error("odin: %d real-time temp requests past AUDIO_TEMP_MAX (%d bytes)", d, AUDIO_TEMP_MAX, loc = loc) }
	if d := now.errors - last.errors; d > 0 { error("odin: %d log lines refused in real-time audio calls", d, loc = loc) }
	if d := now.busy - last.busy; d > 0 { error("odin: %d real-time scopes found the temp arena held by another thread", d, loc = loc) }
	if d := now.ring_drops - last.ring_drops; d > 0 { error("odin: %d ring pushes refused (ring full)", d, loc = loc) }
	if d := now.ring_misuse - last.ring_misuse; d > 0 { error("odin: %d ring uses from a second thread on one side", d, loc = loc) }
	if d := now.mix_clamps - last.mix_clamps; d > 0 { error("odin: %d _mix returns outside 0 to the frames asked (clamped)", d, loc = loc) }
	return now
}
