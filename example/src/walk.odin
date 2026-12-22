// What a loop body may do to the Variant it walks: `variant_next` beside GDScript's own `for`, for
// example/project/walk_test.gd.
package example

import "../../godot"
import gde "../../gdextension"

Looper :: struct {}

// More steps than any walk of the test takes, so that one that never ends still fails.
MOST_STEPS :: 20

register_walk :: proc() {
	c := godot.class(Looper, "Looper", "RefCounted")
	godot.method(c, "walk", looper_walk, {"over", "body"})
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
