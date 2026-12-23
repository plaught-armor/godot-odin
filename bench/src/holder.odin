package bench

import "core:time"
import "../../godot"

// One field of each kind whose store, read, create or free does work, for timing them from GDScript.
Holder :: struct {
	any:   godot.Object,
	node:  godot.Node,
	res:   godot.Resource,
	items: godot.Array,
	weak:  godot.Weak(godot.Node),
}

register_holder :: proc() {
	c := godot.class(Holder, "BenchHolder", "RefCounted")
	godot.fields(c)
	godot.method(c, "takes", proc(self: ^Holder, x: i64) -> i64 { return x + 1 }, {"x"})
	godot.method(c, "object_call_ns", object_call_ns, {"n"})
}

// Nanoseconds per `Object.call` of a method by name with one argument, over `n` rounds.
object_call_ns :: proc(self: ^Holder, n: i64) -> f64 {
	name := godot.name_of("takes")
	defer godot.string_name_destroy(&name)
	me := godot.object_of(self)
	sum: i64
	start := time.tick_now()
	for i in 0 ..< n {
		v := godot.object_call(me, name, godot.variant(i))
		sum += godot.variant_int(&v)
	}
	ns := f64(time.tick_since(start)) / f64(n)
	return ns if sum == n * (n + 1) / 2 else -1
}
