// What a caller can put in an argument: a node whose methods, signal handler, Callables, waits and
// field each take an object, and note what they got, for example/project/args_test.gd.
package example

import "../../godot"
import "../../godot/Object"
import "../../godot/String"

// A node that notes the class of the last object it was given.
Taker :: struct {
	// The class of the object the last call brought, "null" for none, or for a `^Ghost` parameter
	// an object that is not a Ghost. The test sets it to "-" before each call, so "-" afterwards
	// says that the call never ran.
	saw:  godot.String,
	held: godot.Node,
}

// How many waits of any Taker answered false. Not a field: such a wait may not touch its object.
taker_dropped: i64

taker_sent: godot.TypedSignal(proc(node: godot.Node))
taker_sent_ghost: godot.TypedSignal(proc(ghost: ^Ghost))

register_args :: proc() {
	t := godot.class(Taker, "Taker", "Node")
	godot.fields(t)
	taker_sent = godot.signal(t, "sent", proc(node: godot.Node))
	taker_sent_ghost = godot.signal(t, "sent_ghost", proc(ghost: ^Ghost))
	godot.method(t, "take_node", taker_node, {"node"}, rpc = {mode = .ANY_PEER})
	godot.method(t, "take_object", taker_object, {"object"}, rpc = {mode = .ANY_PEER})
	godot.method(t, "take_ghost", taker_ghost, {"ghost"}, rpc = {mode = .ANY_PEER})
	godot.method(t, "take_rest", taker_rest, {"node"})
	godot.method(t, "take_listed", taker_listed, {"list", "node"})
	godot.method(t, "listen", taker_listen)
	godot.method(t, "node_callable", taker_node_callable)
	godot.method(t, "ghost_callable", taker_ghost_callable)
	godot.method(t, "wait_node", taker_wait_node)
	godot.method(t, "wait_ghost", taker_wait_ghost)
	godot.method(t, "dropped", proc() -> i64 { return taker_dropped })
}

@(private = "file")
note :: proc(self: ^Taker, s: godot.String) {
	godot.destroy[.STRING](&self.saw)
	self.saw = s
}

taker_node :: proc(self: ^Taker, node: godot.Node) { taker_object(self, godot.Object(node)) }

taker_object :: proc(self: ^Taker, object: godot.Object) {
	note(self, String.of("null") if object == nil else Object.get_class(object))
}

taker_ghost :: proc(self: ^Taker, ghost: ^Ghost) {
	note(self, String.of("null") if ghost == nil else Object.get_class(godot.object_of(ghost)))
}

// The object rule holds for the named parameters of a vararg method too.
taker_rest :: proc(self: ^Taker, node: godot.Node, rest: []godot.Variant) { taker_node(self, node) }

// And beside an Array, which a caller's packed array would be converted to.
taker_listed :: proc(self: ^Taker, list: godot.Array, node: godot.Node) { taker_node(self, node) }

// Connects the handlers of `sent` and `sent_ghost`.
taker_listen :: proc(self: ^Taker) {
	godot.connect(self, taker_sent, self, taker_node)
	godot.connect(self, taker_sent_ghost, self, taker_ghost)
}

taker_node_callable :: proc(self: ^Taker) -> godot.Callable { return godot.callable(self, taker_node) }

taker_ghost_callable :: proc(self: ^Taker) -> godot.Callable { return godot.callable(self, taker_ghost) }

// Waits for one `sent`.
taker_wait_node :: proc(self: ^Taker) {
	godot.start(self, proc(self: ^Taker) {
		node, ok := godot.await(self, taker_sent)
		if ok { taker_node(self, node) } else { taker_dropped += 1 }
	})
}

// Waits for one `sent_ghost`.
taker_wait_ghost :: proc(self: ^Taker) {
	godot.start(self, proc(self: ^Taker) {
		ghost, ok := godot.await(self, taker_sent_ghost)
		if ok { taker_ghost(self, ghost) } else { taker_dropped += 1 }
	})
}
