// A minimal extension: one Resource class with typed fields, a method, a static class and a signal,
// and a Node that overrides engine virtuals. extras.odin has the rest of the class hooks.
package example

import gde "../../gdextension"
import "../../godot"
import "../../godot/Callable"
import "../../godot/InputEventKey"
import "../../godot/Object"

@(export, link_name = "example_init")
example_init :: proc "c" (gpa: gde.InterfaceGetProcAddress, lib: gde.ClassLibraryPtr, init: ^gde.Initialization) -> gde.Bool {
	return godot.entry(gpa, lib, init, register, unload_extras, #load("doc_classes.gen.xml", string), register_editor)
}

// A walker's tuning, shown in the inspector.
Walker :: struct {
	// Metres per second.
	speed:    f64 `range:"0,10,0.1"`,
	// Steps taken so far.
	steps:    i64,
	// Where the walker stands.
	position: godot.Vector3,
}

// Emitted by `walk` with the step count; GDScript and `Bag.follow` connect to it.
arrived: godot.TypedSignal(proc(steps: i64))
// Emitted by `walk` with the step count and where the walker now stands.
moved: godot.TypedSignal(proc(steps: i64, to: godot.Vector3))
walker_class: ^godot.Class(Walker)

// A node that counts the engine's calls into its virtual overrides.
Ticker :: struct {
	// Whether `_ready` ran.
	readied:  bool,
	// `_process` calls so far.
	ticks:    i64 `godot:"readonly"`,
	// The keycode of the last key event `_input` received; 0 before one.
	last_key: i64 `godot:"readonly"`,
}

register :: proc() {
	c := godot.class(Walker, "Walker", "Resource")
	walker_class = c
	godot.fields(c, &Walker{speed = 1.5})
	godot.method(c, "walk", walk, {"direction", "time"}, {1.0})
	arrived = godot.signal(c, "arrived", proc(steps: i64))
	moved = godot.signal(c, "moved", proc(steps: i64, to: godot.Vector3))

	t := godot.class(Ticker, "Ticker", "Node")
	godot.fields(t)
	godot.override_node_ready(t, ticker_ready)
	godot.override_node_process(t, ticker_process)
	godot.override_node_input(t, ticker_input)

	m := godot.class(godot.Static, "WalkMath", "Object")
	godot.method(m, "distance", distance, {"speed", "time"})
	godot.method(m, "apply", apply, {"f", "x"})
	godot.method(m, "call_float", call_float, {"target", "method", "x"})
	godot.method(m, "is_walker", is_walker, {"obj"})
	godot.method(m, "speed_of", speed_of, {"walker"})
	godot.method(m, "scratch", scratch, {"bytes"})
	godot.method(m, "temp_in_use", temp_in_use)
	godot.method(m, "co_count", co_count, {"n"})
	godot.method(m, "co_resume", co_resume)
	godot.method(m, "co_cancel", co_cancel)
	godot.method(m, "co_state", co_state, {"which"})
	godot.method(m, "co_call", co_call, {"body"})

	register_extras()
	register_swarm()
	register_waits()
	register_args()
	register_tags()
	register_walk()
	register_api_check()
	register_glyphs()
	register_native()
	register_blank()
	register_audio()
	register_gauge()
}

// Moves the walker along `direction` (normalised by the caller) for `time` seconds at its speed,
// counts one step, and emits `arrived` and `moved`. Answers the distance moved (m).
walk :: proc(self: ^Walker, direction: godot.Vector3, time: f64) -> f64 {
	d := distance(self.speed, time)
	self.position = {self.position.x + direction.x * f32(d), self.position.y + direction.y * f32(d), self.position.z + direction.z * f32(d)}
	self.steps += 1
	godot.emit(self, arrived, self.steps)
	godot.emit(self, moved, self.steps, self.position)
	return d
}

// Metres covered at `speed` (m/s) over `time` (s).
distance :: proc "contextless" (speed, time: f64) -> f64 {
	return speed * time
}

// Whether `obj` is a Walker, or a script that extends one.
is_walker :: proc(obj: godot.Object) -> bool {
	return godot.instance_of(obj, walker_class) != nil
}

// The walker's speed (m/s); -1 for null.
speed_of :: proc(walker: ^Walker) -> f64 {
	return -1 if walker == nil else walker.speed
}

// Takes `bytes` of temp memory and touches it; the call gives it back when it returns.
scratch :: proc(bytes: i64) -> i64 {
	buf := make([]u8, int(bytes), context.temp_allocator)
	buf[len(buf) - 1] = 1
	return i64(len(buf))
}

// Bytes of temp memory held now, between calls.
temp_in_use :: proc() -> i64 {
	return godot.temp_used()
}

// The coroutine lane: one coroutine at a time, counting steps, suspended between them.
co: ^godot.Coroutine
co_steps, co_finished, co_cancelled, co_lost: i64

// Starts a coroutine that takes `n` steps, suspending after each, and checks that a local made
// before each suspend is intact after it. Runs it to its first suspend.
co_count :: proc(n: i64) {
	run :: proc(data: rawptr) {
		n := i64(uintptr(data))
		for i in 0 ..< n {
			square := i * i
			co_steps += 1
			if !godot.coroutine_suspend() {
				co_cancelled += 1
				return
			}
			if square != i * i { co_lost += 1 }
		}
		co_finished += 1
	}
	co = godot.coroutine_start(run, rawptr(uintptr(n)))
}

// Resumes the coroutine for one step. Answers whether it is still suspended.
co_resume :: proc() -> bool {
	if co == nil { return false }
	if !godot.coroutine_resume(co) { co = nil }
	return co != nil
}

co_cancel :: proc() {
	if co != nil { godot.coroutine_cancel(co) }
	co = nil
}

// Calls `body` from inside a coroutine, and answers what it did.
co_call :: proc(body: godot.Callable) -> godot.Variant {
	Call :: struct {
		body:   godot.Callable,
		answer: godot.Variant,
	}
	run :: proc(data: rawptr) {
		call := (^Call)(data)
		call.answer = godot.callable_call(&call.body)
	}
	call := Call{body = body}
	godot.coroutine_start(run, &call)
	return call.answer
}

// By `which`: 0 steps taken, 1 finished runs, 2 cancelled runs, 3 locals lost, 4 stacks mapped
// since load.
co_state :: proc(which: i64) -> i64 {
	state := [5]i64{co_steps, co_finished, co_cancelled, co_lost, i64(godot.coroutine_stacks)}
	return state[which] if which >= 0 && which < len(state) else -1
}

ticker_ready :: proc(self: ^Ticker) {
	self.readied = true
}

ticker_process :: proc(self: ^Ticker, delta: f64) {
	self.ticks += 1
}

ticker_input :: proc(self: ^Ticker, event: godot.InputEvent) {
	if key := godot.cast_to(event, godot.InputEventKey); key != nil {
		self.last_key = i64(InputEventKey.get_keycode(key))
	}
}

// `f(x)` as a float, through Callable.call.
apply :: proc(f: godot.Callable, x: f64) -> f64 {
	f := f
	arg := godot.variant(x)
	r := Callable.call(&f, arg)
	defer gde.variant_destroy(&r)
	defer gde.variant_destroy(&arg)
	return godot.variant_float(&r)
}

// `target.method(x)` as a float, through Object.call.
call_float :: proc(target: godot.Object, method: godot.StringName, x: f64) -> f64 {
	arg := godot.variant(x)
	r := Object.call(target, method, arg)
	defer gde.variant_destroy(&r)
	defer gde.variant_destroy(&arg)
	return godot.variant_float(&r)
}
