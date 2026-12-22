extends SceneTree

# What Taker (src/args.odin) takes from a caller: every kind of value into a method, a connected
# handler, a Callable, a wait and a field, and over ENet into an RPC open to any peer. Each refusal
# must leave the Odin proc uncalled and log engine errors, whose number is checked here and whose
# origin the suite checks against golden/errors-args.


class ErrorCounter:
	extends Logger
	var _lock: Mutex = Mutex.new()
	var _count: int = 0
	var _freed_count: int = 0

	func _log_error(
		_function: String,
		_file: String,
		_line: int,
		code: String,
		_rationale: String,
		_editor_notify: bool,
		error_type: int,
		_script_backtraces: Array[ScriptBacktrace],
	) -> void:
		if error_type != ERROR_TYPE_ERROR:
			return
		_lock.lock()
		_count += 1
		if code.begins_with("odin: a freed object in "):
			_freed_count += 1
		_lock.unlock()

	func count() -> int:
		_lock.lock()
		var n: int = _count
		_lock.unlock()
		return n

	# How many of the errors were the bindings' own for a container with a freed object in it. The
	# engine's own check for one is not in an exported game, so a container must not reach it.
	func freed_count() -> int:
		_lock.lock()
		var n: int = _freed_count
		_lock.unlock()
		return n


const PORT: int = 45917
const REFUSED: String = "-"

var _counter: ErrorCounter = ErrorCounter.new()
var _failures: int = 0
var _checks: int = 0


func _initialize() -> void:
	OS.add_logger(_counter)
	_check_objects()
	_check_containers()
	await _check_rpcs()
	OS.remove_logger(_counter)
	if _failures == 0:
		print("args: PASS %d checks" % _checks)
	else:
		print("args: FAIL %d of %d checks" % [_failures, _checks])
	quit()


# Counts one check: what `got` is must equal `want`, and `logged` errors must be `errors`.
func _expect(what: String, got: Variant, want: Variant, logged: int, errors: int) -> void:
	_checks += 1
	if got == want and logged == errors:
		return
	_failures += 1
	print("args: %s gave %s with %d errors, not %s with %d" % [what, got, logged, want, errors])


# A node already freed, still held in a Variant.
func _freed() -> Variant:
	var n: Node = Node.new()
	var v: Variant = n
	n.free()
	return v


# Each value with the class a Node, an Object and a Ghost parameter must see of it.
func _object_cases() -> Array[Array]:
	var encoded: EncodedObjectAsID = EncodedObjectAsID.new()
	encoded.object_id = 0x123456789
	return [
		["null", null, "null", "null", "null"],
		["a Resource", Resource.new(), REFUSED, "Resource", "null"],
		["a freed Node", _freed(), REFUSED, REFUSED, REFUSED],
		["an EncodedObjectAsID", encoded, REFUSED, "EncodedObjectAsID", "null"],
		["a Node2D", Node2D.new(), "Node2D", "Node2D", "null"],
		["a Ghost", Ghost.new(), "Ghost", "Ghost", "Ghost"],
	]


func _check_objects() -> void:
	var t: Taker = Taker.new()
	get_root().add_child(t)
	var cases: Array[Array] = _object_cases()
	for c: Array in cases:
		# The lambdas hold `args`, not the value: GDScript hands a lambda null for a freed object.
		var args: Array = [c[1]]
		_check_call(t, "take_node(%s)" % c[0], func() -> void: t.callv(&"take_node", args), c[2])
		_check_call(t, "take_object(%s)" % c[0], func() -> void: t.callv(&"take_object", args), c[3])
		_check_call(t, "take_ghost(%s)" % c[0], func() -> void: t.callv(&"take_ghost", args), c[4])
		_check_call(t, "take_rest(%s)" % c[0], func() -> void: t.callv(&"take_rest", [args[0], 1]), c[2])
		_check_call(t, "take_listed(%s)" % c[0], func() -> void: t.callv(&"take_listed", [[1], args[0]]), c[2])
		var node_callable: Callable = t.node_callable()
		var ghost_callable: Callable = t.ghost_callable()
		_check_call(t, "a callable(%s)" % c[0], func() -> void: _emit_to(node_callable, args[0]), c[2])
		_check_call(t, "a ghost callable(%s)" % c[0], func() -> void: _emit_to(ghost_callable, args[0]), c[4])
		t.wait_node()
		_check_call(t, "a wait(%s)" % c[0], func() -> void: t.emit_signal(&"sent", args[0]), _waited(c[2]))
		t.wait_ghost()
		_check_call(t, "a ghost wait(%s)" % c[0], func() -> void: t.emit_signal(&"sent_ghost", args[0]), _waited(c[4]))
		_check_field(t, c)
	t.listen()
	for c: Array in cases:
		var args: Array = [c[1]]
		_check_call(t, "a handler(%s)" % c[0], func() -> void: t.emit_signal(&"sent", args[0]), c[2])
		_check_call(t, "a ghost handler(%s)" % c[0], func() -> void: t.emit_signal(&"sent_ghost", args[0]), c[4])
		if is_instance_valid(args[0]) and args[0] is Node:
			args[0].free()
	t.free()


# A wait whose value is refused answers false.
func _waited(want: String) -> String:
	return "dropped" if want == REFUSED else want


# Calls `c` with `v` through a signal of its own, whose emission logs a refusal.
func _emit_to(c: Callable, v: Variant) -> void:
	var o: Object = Object.new()
	o.add_user_signal("go")
	o.connect(&"go", c)
	o.emit_signal(&"go", v)
	o.free()


# Runs `run`, after which `t` must have seen `want`; one error when that is a refusal.
func _check_call(t: Taker, what: String, run: Callable, want: String) -> void:
	t.saw = "-"
	var before: int = _counter.count()
	var dropped: int = Taker.dropped()
	run.call()
	if Taker.dropped() == dropped + 1:
		t.saw = "dropped"
	var errors: int = 1 if want == REFUSED or want == "dropped" else 0
	_expect(what, t.saw, want, _counter.count() - before, errors)


# A refused value leaves the field as it was, as the engine's own setters do, with no error.
func _check_field(t: Taker, c: Array) -> void:
	var kept: Node = Node.new()
	t.held = kept
	var before: int = _counter.count()
	t.set(&"held", c[1])
	var want: Variant = kept if c[2] == REFUSED else c[1]
	_expect("held = %s" % c[0], is_same(t.held, want), true, _counter.count() - before, 0)
	t.held = null
	kept.free()


# Each container with the method that takes it, how a typed one must arrive, or null when it is
# refused, and how many errors the refusal itself logs, before the one of the call.
func _container_cases(node: Node, ghost: Ghost) -> Array[Array]:
	var res: Resource = Resource.new()
	var strings: Array[String] = ["a"]
	var ints: Array[int] = [5]
	var nodes: Array[Node] = [node]
	var ghosts: Array[Ghost] = [ghost]
	var nodes_2d: Array[Node2D] = [node]
	var read_only: Array = ["a"]
	read_only.make_read_only()
	var scores: Dictionary[String, int] = {"a": 1}
	var int_ints: Dictionary[int, int] = {1: 1}
	var roles: Dictionary[String, Node] = {"a": node}
	var roles_2d: Dictionary[String, Node2D] = {"a": node}
	var any: Dictionary[Variant, Node] = {5: node}
	var fixed: Dictionary = {"a": 1}
	fixed.make_read_only()
	return [
		["strings", strings, strings, 0],
		["strings", ["a", "b"], ["a", "b"], 0],
		["strings", ["a", &"b"], ["a", "b"], 0],
		["strings", PackedStringArray(["a"]), ["a"], 0],
		["strings", read_only, ["a"], 0],
		["strings", [], [], 0],
		["strings", ints, null, 1],
		["strings", [5], null, 1],
		["strings", ["a", 5], null, 1],
		["ints", ints, ints, 0],
		["ints", [1, 2.0], [1, 2], 0],
		["ints", PackedInt32Array([1, 2]), [1, 2], 0],
		["ints", ["5"], null, 1],
		["nodes", nodes, nodes, 0],
		["nodes", nodes_2d, [node], 0],
		["nodes", ghosts, [ghost], 0],
		["nodes", [node, null, ghost], [node, null, ghost], 0],
		["nodes", [res], null, 1],
		["nodes", [5], null, 1],
		["nodes", [node, _freed()], null, 1],
		["ghosts", ghosts, ghosts, 0],
		["ghosts", [ghost], [ghost], 0],
		["ghosts", [node], null, 1],
		["ghosts", [_freed()], null, 1],
		["dicts", [{"a": 1}], [{"a": 1}], 0],
		["dicts", [5], null, 1],
		["scores", scores, scores, 0],
		["scores", {"a": 1, "b": 2}, {"a": 1, "b": 2}, 0],
		["scores", {&"a": 1.0}, {"a": 1}, 0],
		["scores", fixed, {"a": 1}, 0],
		["scores", {}, {}, 0],
		["scores", {5: 1}, null, 1],
		["scores", {"a": "x"}, null, 1],
		["scores", int_ints, null, 1],
		["roles", roles, roles, 0],
		["roles", roles_2d, {"a": node}, 0],
		["roles", {"a": node, "b": null}, {"a": node, "b": null}, 0],
		["roles", {"a": res}, null, 1],
		["roles", {"a": _freed()}, null, 1],
		["homes", {node: 1}, {node: 1}, 0],
		["homes", {_freed(): 1}, null, 1],
		["any", any, any, 0],
		["any", {5: node, "x": null}, {5: node, "x": null}, 0],
		["any", {5: _freed()}, null, 1],
	]


# The Variant type and class of the elements of each method's container, or of its keys and values.
const CONTAINER_TYPES: Dictionary = {
	"strings": [TYPE_STRING, &""],
	"ints": [TYPE_INT, &""],
	"nodes": [TYPE_OBJECT, &"Node"],
	"ghosts": [TYPE_OBJECT, &"Ghost"],
	"dicts": [TYPE_DICTIONARY, &""],
	"scores": [TYPE_STRING, &"", TYPE_INT, &""],
	"roles": [TYPE_STRING, &"", TYPE_OBJECT, &"Node"],
	"homes": [TYPE_OBJECT, &"Node", TYPE_INT, &""],
	"any": [TYPE_NIL, &"", TYPE_OBJECT, &"Node"],
}


# What the container `c` is: its types and what it holds.
func _shape(c: Variant) -> Array:
	if c is Array:
		return [c.get_typed_builtin(), c.get_typed_class_name(), c.size(), c]
	return [
		c.get_typed_key_builtin(),
		c.get_typed_key_class_name(),
		c.get_typed_value_builtin(),
		c.get_typed_value_class_name(),
		c.size(),
		c,
	]


# What `t` got from the last call: "-" when it was not made, else the shape of the container.
func _got(t: Taker) -> Array:
	return [t.saw] if t.saw == "-" else [t.saw] + _shape(t.list if t.saw == "list" else t.dict)


func _check_containers() -> void:
	var t: Taker = Taker.new()
	get_root().add_child(t)
	var node: Node2D = Node2D.new()
	var ghost: Ghost = Ghost.new()
	for c: Array in _container_cases(node, ghost):
		var freed: bool = "freed" in str(c[1]).to_lower()
		var what: String = "take_%s(%s)" % [c[0], "a freed Node" if freed else str(c[1])]
		var types: Array = CONTAINER_TYPES[c[0]]
		var kind: String = "list" if types.size() == 2 else "dict"
		var none: Variant = [] if kind == "list" else {}
		var took: Variant = none if c[2] == null else c[2]
		var want: Array = [kind] + types + [took.size(), took]
		# A Variant call: refused, and the proc not run.
		_reset(t)
		var ours: int = _counter.freed_count()
		var before: int = _counter.count()
		t.callv("take_" + c[0], [c[1]])
		if c[2] == null:
			_expect(what, _got(t), [REFUSED], _counter.count() - before, c[3] + 1)
		else:
			_expect(what, _got(t), want, _counter.count() - before, 0)
			# A container typed so already is passed as it is, not copied.
			var got: Variant = t.list if kind == "list" else t.dict
			_expect(what + " as it came", is_same(got, c[1]), is_same(c[1], c[2]), 0, 0)
		# A typed call, which cannot refuse: the proc runs with an empty container.
		if c[1] is Array or c[1] is Dictionary:
			_reset(t)
			before = _counter.count()
			var calls: int = Bag.variant_calls()
			_typed_call(t, c[0], c[1])
			calls = Bag.variant_calls() - calls
			_expect("typed " + what, _got(t), want, _counter.count() - before, c[3])
			_expect("typed " + what + " by a Variant call", calls, 0, 0, 0)
		_expect(what + " refused by the bindings", _counter.freed_count() - ours, 2 if freed else 0, 0, 0)
	_check_both(t, node)
	_check_container_fields(t, node)
	_check_growth(t, node)
	_reset(t)
	t.free()
	node.free()
	ghost.free()


func _reset(t: Taker) -> void:
	t.saw = "-"
	t.list = []
	t.dict = {}


# Calls a method of `t` as GDScript does when it knows the types: by ptrcall, with no check of what
# the container is typed to.
func _typed_call(t: Taker, to: String, c: Variant) -> void:
	if c is Dictionary:
		var d: Dictionary = c
		match to:
			"scores": t.take_scores(d)
			"roles": t.take_roles(d)
			"homes": t.take_homes(d)
			"any": t.take_any(d)
		return
	var a: Array = c
	match to:
		"strings": t.take_strings(a)
		"ints": t.take_ints(a)
		"nodes": t.take_nodes(a)
		"ghosts": t.take_ghosts(a)
		"dicts": t.take_dicts(a)


# Two containers in one call, by each way in: both converted, one, or one of them refused.
func _check_both(t: Taker, node: Node) -> void:
	var freed: Variant = _freed()
	var nodes: Array[Node] = [node]
	var roles: Dictionary[String, Node] = {"a": node}
	var both: Callable = t.both_callable()
	t.sent_nodes.connect(both)
	for c: Array in [
		[nodes, roles, true, true],
		[[node], {"a": node}, true, true],
		[nodes, {"a": node}, true, true],
		[[node], roles, true, true],
		[[node], {"a": freed}, true, false],
		[[freed], {"a": node}, false, true],
	]:
		var ok: bool = c[2] and c[3]
		var want: Array = [1, 1] if ok else [0, 0]
		var errors: int = 0 if ok else 2
		var ways: Array[Callable] = [
			func() -> void: t.callv(&"take_both", [1, c[0], 2, c[1]]),
			func() -> void: t.sent_nodes.emit(c[0], c[1]),
		]
		for way: Callable in ways:
			_reset(t)
			var before: int = _counter.count()
			way.call()
			_expect("both %s" % [c.slice(2)], [t.list.size(), t.dict.size()], want, _counter.count() - before, errors)
		var a: Array = c[0]
		var d: Dictionary = c[1]
		_reset(t)
		var logged: int = _counter.count()
		var sum: int = t.take_both(1, a, 2, d)
		logged = _counter.count() - logged
		_expect("typed both %s" % [c.slice(2)], [sum, t.list.size(), t.dict.size()], [3, int(c[2]), int(c[3])], logged, 0 if ok else 1)
	t.sent_nodes.disconnect(both)
	for c: Array in [[nodes, roles, true], [[node], {"a": node}, true], [[node], {"a": freed}, false]]:
		t.wait_nodes()
		_reset(t)
		var before: int = _counter.count()
		var dropped: int = Taker.dropped()
		t.sent_nodes.emit(c[0], c[1])
		dropped = Taker.dropped() - dropped
		var want: Array = [1, 1, 0] if c[2] else [0, 0, 1]
		_expect("a wait for both", [t.list.size(), t.dict.size(), dropped], want, _counter.count() - before, 0 if c[2] else 2)
	# A container typed exactly so holds what it holds: a Node in it may be freed, as in the engine.
	var gone: Node = Node.new()
	nodes.append(gone)
	gone.free()
	_reset(t)
	var before: int = _counter.count()
	t.callv(&"take_nodes", [nodes])
	_expect("typed nodes, one freed", t.list.size(), 2, _counter.count() - before, 0)
	_reset(t)
	t.callv(&"take_first", [[node], 1, 2])
	_expect("take_first", _shape(t.list), [TYPE_OBJECT, &"Node", 1, [node]], 0, 0)


# No way in keeps a container it converted, or one it refused: a kept one is over 50 bytes a round.
# The engine's own memory moves by a few allocations in all.
func _check_growth(t: Taker, node: Node) -> void:
	var freed: Variant = _freed()
	var good: Array = [node]
	var bad: Array = [freed]
	var good_dict: Dictionary = {"a": node}
	var bad_dict: Dictionary = {"a": freed}
	var both: Callable = t.both_callable()
	var ways: Dictionary[String, Callable] = {
		"a call": func() -> void: t.callv(&"take_both", [1, good, 2, good_dict]),
		"a refused call": func() -> void: t.callv(&"take_both", [1, good, 2, bad_dict]),
		"a call with a packed array": func() -> void: t.callv(&"take_ints", [PackedInt32Array([1, 2])]),
		"a refused packed array": func() -> void: t.callv(&"take_ints", [PackedStringArray(["a"])]),
		"a vararg call": func() -> void: t.callv(&"take_first", [good, 1]),
		"a refused vararg call": func() -> void: t.callv(&"take_first", [bad, 1]),
		"a typed call": func() -> void: t.take_both(1, good, 2, good_dict),
		"a typed call with a freed Node": func() -> void: t.take_both(1, bad, 2, good_dict),
		"a handler": func() -> void:
			t.sent_nodes.connect(both)
			t.sent_nodes.emit(good, good_dict)
			t.sent_nodes.disconnect(both),
		"a refused handler": func() -> void:
			t.sent_nodes.connect(both)
			t.sent_nodes.emit(good, bad_dict)
			t.sent_nodes.disconnect(both),
		"a wait": func() -> void:
			t.wait_nodes()
			t.sent_nodes.emit(good, good_dict),
		"a refused wait": func() -> void:
			t.wait_nodes()
			t.sent_nodes.emit(good, bad_dict),
	}
	for way: String in ways:
		var run: Callable = ways[way]
		for i: int in 40:
			run.call()
		_reset(t)
		var before: int = OS.get_static_memory_usage()
		for i: int in 40:
			run.call()
		_reset(t)
		var kept: int = OS.get_static_memory_usage() - before
		_expect("%s kept %d bytes, which" % [way, kept], kept < 40 * 10, true, 0, 0)


# A typed field takes what it can hold; a freed Node leaves it as it was, with an error.
func _check_container_fields(t: Taker, node: Node) -> void:
	var freed: Variant = _freed()
	t.team = [node]
	t.posts = {"a": node}
	var before: int = _counter.count()
	t.set(&"team", [freed])
	_expect("team = a freed Node", _shape(t.team), [TYPE_OBJECT, &"Node", 1, [node]], _counter.count() - before, 1)
	before = _counter.count()
	t.set(&"posts", {"b": freed})
	_expect("posts = a freed Node", t.posts, {"a": node}, _counter.count() - before, 1)
	var team: Array = [freed]
	var posts: Dictionary = {"b": freed}
	before = _counter.count()
	t.team = team
	_expect("typed team = a freed Node", t.team, [node], _counter.count() - before, 1)
	before = _counter.count()
	t.posts = posts
	_expect("typed posts = a freed Node", t.posts, {"a": node}, _counter.count() - before, 1)


# The same methods called by a client over ENet. The engine sends an object as an
# EncodedObjectAsID, so a client can put one where a Node belongs.
func _check_rpcs() -> void:
	var taker: Callable = func(side: String) -> Taker:
		var root: Node = Node.new()
		root.name = side
		get_root().add_child(root)
		var t: Taker = Taker.new()
		t.name = "Taker"
		root.add_child(t)
		return t
	var server: Taker = taker.call("Server")
	var client: Taker = taker.call("Client")
	var server_peer: ENetMultiplayerPeer = ENetMultiplayerPeer.new()
	var client_peer: ENetMultiplayerPeer = ENetMultiplayerPeer.new()
	server_peer.create_server(PORT, 1)
	client_peer.create_client("127.0.0.1", PORT)
	var server_api: SceneMultiplayer = SceneMultiplayer.new()
	var client_api: SceneMultiplayer = SceneMultiplayer.new()
	set_multiplayer(server_api, ^"/root/Server")
	set_multiplayer(client_api, ^"/root/Client")
	server_api.multiplayer_peer = server_peer
	client_api.multiplayer_peer = client_peer
	for i: int in 300:
		await process_frame
		if server_api.get_peers().size() == 1 and client_api.get_peers().size() == 1:
			break
	_expect("the client's connection", server_api.get_peers().size(), 1, 0, 0)
	await _check_rpc(client, server, &"take_node", client, REFUSED)
	await _check_rpc(client, server, &"take_node", Resource.new(), REFUSED)
	await _check_rpc(client, server, &"take_node", null, "null")
	await _check_rpc(client, server, &"take_object", client, "EncodedObjectAsID")
	await _check_rpc(client, server, &"take_ghost", client, "null")
	await _check_rpc(client, server, &"take_strings", ["a"], "list")
	await _check_rpc(client, server, &"take_strings", [5], REFUSED, 2)
	await _check_rpc(client, server, &"take_nodes", [client], REFUSED, 2)
	await _check_rpc(client, server, &"take_scores", {"a": 1}, "dict")
	await _check_rpc(client, server, &"take_scores", {5: 1}, REFUSED, 2)
	await _check_rpc(client, server, &"take_roles", {"a": client}, REFUSED, 2)
	client_peer.close()
	server_peer.close()
	set_multiplayer(null, ^"/root/Server")
	set_multiplayer(null, ^"/root/Client")
	server.get_parent().free()
	client.get_parent().free()


func _check_rpc(client: Taker, server: Taker, method: StringName, v: Variant, want: String, errors: int = 1) -> void:
	server.saw = "-"
	var before: int = _counter.count()
	client.rpc_id(1, method, v)
	for i: int in 300:
		await process_frame
		if server.saw != "-" or _counter.count() != before:
			break
	_expect("rpc %s(%s)" % [method, v], server.saw, want, _counter.count() - before, errors if want == REFUSED else 0)
