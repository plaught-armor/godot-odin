// What a loop body may do to the Variant it walks: `variant_next` beside GDScript's own `for`, for
// example/project/walk_test.gd. And what an Array or a Dictionary holds after a call that frees an
// object in it whose destructor changes it. And an Odin class GDScript's `for` walks.
package example

import "../../godot"
import gde "../../gdextension"

Looper :: struct {}

// Counts from `start` down to 1. The loop's place is in the Array the engine passes, not in the
// struct, so two loops can walk one Countdown at once.
Countdown :: struct {
	start: i64,
}

// More steps than any walk of the test takes, so that one that never ends still fails.
MOST_STEPS :: 20

register_walk :: proc() {
	c := godot.class(Looper, "Looper", "RefCounted")
	godot.method(c, "walk", looper_walk, {"over", "body"})
	godot.method(c, "resize", proc(self: ^Looper, a: godot.Array, size: i64) {
		a := a
		godot.array_resize(&a, size)
	}, {"a", "size"})
	godot.method(c, "fill", proc(self: ^Looper, a: godot.Array, v: godot.Variant) {
		a := a
		godot.array_fill(&a, v)
	}, {"a", "v"})
	godot.method(c, "put", proc(self: ^Looper, a: godot.Array, index: i64, v: godot.Variant) {
		a := a
		godot.array_set(&a, index, v)
	}, {"a", "index", "v"})
	godot.method(c, "put_key", proc(self: ^Looper, d: godot.Dictionary, key: godot.Variant, v: godot.Variant) {
		d := d
		godot.dictionary_set(&d, key, v)
	}, {"d", "key", "v"})
	// The Callable outlives the call, and so must what is behind it, whatever allocator the proc is on.
	godot.method(c, "hook_on_temp", proc(self: ^Looper) -> godot.Callable {
		context.allocator = context.temp_allocator
		return godot.callable(proc(into: godot.Array, bound: i64) {
			into := into
			godot.array_append(&into, godot.variant(bound))
		}, godot.variant(i64(7)))
	})
	godot.method(c, "scribble", proc(self: ^Looper) {
		for &x in make([]u8, 32 << 10, context.temp_allocator) { x = 0x41 }
	})
	godot.method(c, "merge", proc(self: ^Looper, d: godot.Dictionary, other: godot.Dictionary) {
		d := d
		godot.dictionary_merge(&d, other, true)
	}, {"d", "other"})
	d := godot.class(Countdown, "Countdown", "RefCounted")
	godot.fields(d)
	godot.method(d, "_iter_init", countdown_first, {"iter"})
	godot.method(d, "_iter_next", countdown_next, {"iter"})
	godot.method(d, "_iter_get", proc(self: ^Countdown, at: godot.Variant) -> i64 {
		at := at
		return godot.variant_int(&at)
	}, {"at"})
}

// Both answer whether there is a value to read.
countdown_first :: proc(self: ^Countdown, iter: godot.Array) -> bool {
	iter := iter
	godot.array_set(&iter, 0, godot.variant(self.start))
	return self.start > 0
}

countdown_next :: proc(self: ^Countdown, iter: godot.Array) -> bool {
	iter := iter
	at := godot.variant_int(godot.array_at(&iter, 0)) - 1
	godot.array_set(&iter, 0, godot.variant(at))
	return at > 0
}

// Calls `body` with each value of `over`, and answers how many there were, -1 when `over` cannot
// be walked.
looper_walk :: proc(self: ^Looper, over: godot.Variant, body: godot.Callable) -> (steps: i64) {
	over, body := over, body
	it, ok := godot.variant_iter(&over)
	defer godot.variant_iter_end(&it)
	if !ok { return -1 }
	for x in godot.variant_next(&it) {
		x := x
		defer gde.variant_destroy(&x)
		steps += 1
		if steps > MOST_STEPS { break }
		answer := godot.callable_call(&body, x)
		gde.variant_destroy(&answer)
	}
	return
}
