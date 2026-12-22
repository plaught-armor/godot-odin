extends SceneTree

# What Taker (src/args.odin) takes from a caller: every kind of value into a method, a connected
# handler, a Callable, a wait and a field, and over ENet into an RPC open to any peer. Each refusal
# must leave the Odin proc uncalled and log engine errors, whose number is checked here and whose
# origin the suite checks against golden/errors-args.


class ErrorCounter:
	extends Logger
	var _lock: Mutex = Mutex.new()
	var _count: int = 0

	func _log_error(
		_function: String,
		_file: String,
		_line: int,
		_code: String,
		_rationale: String,
		_editor_notify: bool,
		error_type: int,
		_script_backtraces: Array[ScriptBacktrace],
	) -> void:
		if error_type != ERROR_TYPE_ERROR:
			return
		_lock.lock()
		_count += 1
		_lock.unlock()

	func count() -> int:
		_lock.lock()
		var n: int = _count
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
	await _check_objects_rpc()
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


# The same methods called by a client over ENet. The engine sends an object as an
# EncodedObjectAsID, so a client can put one where a Node belongs.
func _check_objects_rpc() -> void:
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
	client_peer.close()
	server_peer.close()
	set_multiplayer(null, ^"/root/Server")
	set_multiplayer(null, ^"/root/Client")
	server.get_parent().free()
	client.get_parent().free()


func _check_rpc(client: Taker, server: Taker, method: StringName, v: Variant, want: String) -> void:
	server.saw = "-"
	var before: int = _counter.count()
	client.rpc_id(1, method, v)
	for i: int in 300:
		await process_frame
		if server.saw != "-" or _counter.count() != before:
			break
	_expect("rpc %s(%s)" % [method, v], server.saw, want, _counter.count() - before, 1 if want == REFUSED else 0)
