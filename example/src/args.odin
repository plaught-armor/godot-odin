// What a caller can put in an argument: a node whose methods, signal handler, Callables, waits and
// fields each take an object or a typed container, and note what they got, for
// example/project/args_test.gd.
package example

import gde "../../gdextension"
import "../../godot"
import "../../godot/Node"
import "../../godot/Object"
import "../../godot/SceneTree"
import "../../godot/String"

// A node that notes the class of the last object it was given.
Taker :: struct {
	// The class of the object the last call brought, "null" for none, or for a `^Ghost` parameter
	// an object that is not a Ghost. The test sets it to "-" before each call, so "-" afterwards
	// says that the call never ran.
	saw:   godot.String,
	held:  godot.Node,
	// The container the last call brought, as it came.
	list:  godot.Array,
	dict:  godot.Dictionary,
	team:  godot.Array `array:"Node"`,
	posts: godot.Dictionary `dict:"String,Node"`,
	ints:  godot.Array `array:"int"`,
	kept:  godot.Array `array:"RefCounted"`,
	act:   godot.Callable,
}

// How many waits of any Taker answered false. Not a field: such a wait may not touch its object.
taker_dropped: i64

taker_sent: godot.TypedSignal(proc(node: godot.Node))
taker_sent_ghost: godot.TypedSignal(proc(ghost: ^Ghost))
taker_sent_nodes: godot.TypedSignal(proc(nodes: Nodes, roles: Roles))

Nodes :: godot.TypedArray(godot.Node)
Roles :: godot.TypedDictionary(godot.String, godot.Node)

register_args :: proc() {
	t := godot.class(Taker, "Taker", "Node")
	godot.fields(t)
	taker_sent = godot.signal(t, "sent", proc(node: godot.Node))
	taker_sent_ghost = godot.signal(t, "sent_ghost", proc(ghost: ^Ghost))
	taker_sent_nodes = godot.signal(t, "sent_nodes", proc(nodes: Nodes, roles: Roles))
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
	godot.method(t, "take_strings", taker_strings, {"list"}, rpc = {mode = .ANY_PEER})
	godot.method(t, "take_ints", proc(self: ^Taker, list: godot.TypedArray(i64)) { note_list(self, list) }, {"list"})
	godot.method(t, "take_nodes", proc(self: ^Taker, list: Nodes) { note_list(self, list) }, {"list"}, rpc = {mode = .ANY_PEER})
	godot.method(t, "take_ghosts", proc(self: ^Taker, list: godot.TypedArray(^Ghost)) { note_list(self, list) }, {"list"})
	godot.method(t, "take_dicts", proc(self: ^Taker, list: godot.TypedArray(godot.Dictionary)) { note_list(self, list) }, {"list"})
	godot.method(t, "take_scores", proc(self: ^Taker, dict: godot.TypedDictionary(godot.String, i64)) { note_dict(self, dict) }, {"dict"}, rpc = {mode = .ANY_PEER})
	godot.method(t, "take_roles", proc(self: ^Taker, dict: Roles) { note_dict(self, dict) }, {"dict"}, rpc = {mode = .ANY_PEER})
	godot.method(t, "take_homes", proc(self: ^Taker, dict: godot.TypedDictionary(godot.Node, i64)) { note_dict(self, dict) }, {"dict"})
	godot.method(t, "take_any", proc(self: ^Taker, dict: godot.TypedDictionary(godot.Variant, godot.Node)) { note_dict(self, dict) }, {"dict"})
	godot.method(t, "take_both", taker_both, {"n", "nodes", "more", "roles"})
	godot.method(t, "take_first", proc(self: ^Taker, nodes: Nodes, rest: []godot.Variant) { note_list(self, nodes) }, {"nodes"})
	godot.method(t, "both_callable", proc(self: ^Taker) -> godot.Callable { return godot.callable(self, taker_nodes_roles) })
	godot.method(t, "wait_nodes", taker_wait_nodes)
	godot.method(t, "dropped", proc() -> i64 { return taker_dropped })
	godot.method(t, "by_name", taker_by_name, {"node", "list"})
	godot.method(t, "send_node", taker_send_node, {"peer", "node"})
	godot.method(t, "send_strings", taker_send_strings, {"list"})
	godot.method(t, "send_unlisted", taker_send_unlisted, {"node"})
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
	godot.connect(self, taker_sent_nodes, self, taker_nodes_roles)
}

taker_node_callable :: proc(self: ^Taker) -> godot.Callable { return godot.callable(self, taker_node) }

// Calls `node`'s methods and sets its properties by name with plain Odin values: at once, at the end
// of the frame, through its group and over 0.02 seconds. Answers the "hits" it set and read back, or
// -1 for a node outside the tree, which has no groups or tweens to reach.
taker_by_name :: proc(self: ^Taker, node: godot.Node2D, list: godot.Array) -> i64 {
	if !Node.is_inside_tree(godot.Node(node)) { return -1 }
	godot.set(node, "name", "Renamed")
	godot.call(node, "set_meta", "hits", 5)
	godot.call(node, "set_meta", "list", list)
	godot.call(node, "add_to_group", "by_name")
	godot.call_deferred(node, "set_meta", "late", godot.Vector2{1, 2})
	godot.set_deferred(node, "z_index", 7)
	tree := Node.get_tree(godot.Node(node))
	godot.call_group(tree, "by_name", "set_meta", "grouped", self)
	tween := SceneTree.create_tween(tree)
	defer godot.release(tween)
	godot.release(godot.tween_property(tween, node, "position:x", 40.0, 0.02))
	hits := godot.call_ret(node, "get_meta", "hits", 0)
	defer gde.variant_destroy(&hits)
	return godot.variant_int(&hits)
}

// `take_node` and `take_strings` on other peers, checked against their procs, and an RPC that `method`
// did not register as one, which logs an error.
taker_send_node :: proc(self: ^Taker, peer: i64, node: godot.Node) -> godot.Error { return godot.rpc_id(self, peer, taker_node, node) }

taker_send_strings :: proc(self: ^Taker, list: godot.TypedArray(godot.String)) -> godot.Error { return godot.rpc(self, taker_strings, list) }

taker_send_unlisted :: proc(self: ^Taker, node: godot.Node) -> godot.Error { return godot.rpc(self, taker_unlisted, node) }

taker_strings :: proc(self: ^Taker, list: godot.TypedArray(godot.String)) { note_list(self, list) }

taker_unlisted :: proc(self: ^Taker, node: godot.Node) { taker_node(self, node) }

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

@(private = "file")
note_list :: proc(self: ^Taker, list: godot.Array) {
	note(self, String.of("list"))
	godot.destroy[.ARRAY](&self.list)
	self.list = godot.array_new_from_array(list)
}

@(private = "file")
note_dict :: proc(self: ^Taker, dict: godot.Dictionary) {
	note(self, String.of("dict"))
	godot.destroy[.DICTIONARY](&self.dict)
	self.dict = godot.dictionary_new_from_dictionary(dict)
}

// Answers `n` + `more`, which sit between two containers that a call may each convert.
taker_both :: proc(self: ^Taker, n: i64, nodes: Nodes, more: i64, roles: Roles) -> i64 {
	taker_nodes_roles(self, nodes, roles)
	return n + more
}

taker_nodes_roles :: proc(self: ^Taker, nodes: Nodes, roles: Roles) {
	note_list(self, nodes)
	note_dict(self, roles)
}

// Waits for one `sent_nodes`, whose containers are the coroutine's own to destroy.
taker_wait_nodes :: proc(self: ^Taker) {
	godot.start(self, proc(self: ^Taker) {
		nodes, roles, ok := godot.await(self, taker_sent_nodes)
		if !ok {
			taker_dropped += 1
			return
		}
		taker_nodes_roles(self, nodes, roles)
		godot.destroy[.ARRAY](&nodes)
		godot.destroy[.DICTIONARY](&roles)
	})
}
