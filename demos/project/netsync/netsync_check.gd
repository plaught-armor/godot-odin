class_name NetsyncCheck
extends RefCounted
## The snapshot sync check: the same entities, moved the same way from one seed, synced from a
## server to a client six ways. A is a MultiplayerSynchronizer per entity over ENet on 127.0.0.1,
## its position replicated on change. B is GDScript packing each tick's changed positions into a
## PackedByteArray, sent reliable over ENet, against the tick before. C and D are NetsyncOdin,
## godot/Netsync's deltas against the client's last acked tick over package wire: C on UDP sockets
## on 127.0.0.1 received through io_uring, D on wire's in-process Ring link, each encrypted and plaintext. Every client must
## end equal to the server, bit for bit, and all of them to each other. Prints, per entity count, the bytes both hosts put on the wire
## per tick and at 30 Hz, and the sync time per tick: polling and packing, not the moves.
## Then C and D carry one-off messages on the same connection: MSG_TICKS idle ticks, the client
## sending MSG_PER_TICK purchases and chat lines a tick and the server echoing each chat line.
## Every message must arrive in order and equal; prints the wire bytes per message, idle ticks
## included, and messages a second.

const COUNTS: Array[int] = [256, 1024]
const TICKS: int = 90
const MOVING: int = 10
const HZ: int = 30
const MSG_TICKS: int = 30
const MSG_PER_TICK: int = 30


## Returns how many checks failed, each printed as FAIL.
static func run(tree: SceneTree, seed: int) -> int:
	var failures: int = 0
	for n: int in COUNTS:
		var a: Dictionary = _run_a(tree, n, seed)
		var b: Dictionary = _run_b(n, seed)
		var names: PackedStringArray = [
			"A MultiplayerSynchronizer",
			"B GDScript PackedByteArray",
			"C Odin wire UDP encrypted",
			"C Odin wire UDP plaintext",
			"D Odin wire Ring encrypted",
			"D Odin wire Ring plaintext",
		]
		var runs: Array[Dictionary] = [
			a, b, _run_c(n, seed, false, true), _run_c(n, seed, false, false), _run_c(n, seed, true, true), _run_c(n, seed, true, false)
		]
		for i: int in runs.size():
			var r: Dictionary = runs[i]
			if not r["ok"]:
				print("FAIL: netsync: %d entities: %s: the client did not reach the server's state" % [n, names[i]])
				failures += 1
				continue
			if r["pos"] != b["want"]:
				print("FAIL: netsync: %d entities: %s: the client differs from the GDScript reference" % [n, names[i]])
				failures += 1
			print(
				"netsync: %d entities, %d%% moving, %d ticks: %s: %.0f bytes a tick, %.1f KB/s at %d Hz, sync %.1f us a tick"
				% [n, MOVING, TICKS, names[i], float(r["bytes"]) / TICKS, float(r["bytes"]) / TICKS * HZ / 1000.0, HZ, float(r["usec"]) / TICKS]
			)
			if not r.has("msgs"):
				continue
			if not r["msgs_ok"]:
				print("FAIL: netsync: %d entities: %s: messages did not all arrive in order" % [n, names[i]])
				failures += 1
				continue
			print(
				"netsync: %d entities: %s: %d messages in %d ticks, %.1f bytes a message, %.0f messages a second"
				% [n, names[i], r["msgs"], MSG_TICKS, float(r["msg_bytes"]) / r["msgs"], r["msgs"] * 1e6 / maxf(1.0, r["msg_usec"])]
			)
	print("netsync: PASS" if failures == 0 else "netsync: FAIL")
	return failures


## The check's move: the generator demos/src/demos.odin's next_random is, one draw per entity,
## about MOVING percent of them stepping up to 3 units in x and z.
static func _next(s: int) -> int:
	s ^= (s << 13) & 0xffffffff
	s ^= s >> 17
	s ^= (s << 5) & 0xffffffff
	return s


static func _grid(i: int) -> Vector3:
	return Vector3(i % 32, 0, i / 32)


static func _run_a(tree: SceneTree, n: int, seed: int) -> Dictionary:
	var config: SceneReplicationConfig = SceneReplicationConfig.new()
	var prop: NodePath = NodePath(".:position")
	config.add_property(prop)
	config.property_set_replication_mode(prop, SceneReplicationConfig.REPLICATION_MODE_ON_CHANGE)
	var speer: ENetMultiplayerPeer = ENetMultiplayerPeer.new()
	var cpeer: ENetMultiplayerPeer = ENetMultiplayerPeer.new()
	var sapi: SceneMultiplayer = SceneMultiplayer.new()
	var capi: SceneMultiplayer = SceneMultiplayer.new()
	var out: Dictionary = {"ok": false, "pos": PackedVector3Array(), "bytes": 0, "usec": 0}
	var paths: Array[NodePath] = [NodePath("/root/NetsyncServer"), NodePath("/root/NetsyncClient")]
	# Each side's API is set before its nodes enter the tree: a synchronizer registers with the
	# API of its branch as it enters.
	tree.multiplayer_poll = false
	tree.set_multiplayer(sapi, paths[0])
	tree.set_multiplayer(capi, paths[1])
	var sides: Array[Node] = []
	var entities: Array[Array] = [[], []]
	for side: int in 2:
		var root: Node = Node.new()
		root.name = paths[side].get_name(1)
		var world: Node = Node.new()
		world.name = "World"
		root.add_child(world)
		for i: int in n:
			var e: Node3D = Node3D.new()
			e.name = "E%d" % i
			e.position = _grid(i)
			var sync: MultiplayerSynchronizer = MultiplayerSynchronizer.new()
			sync.name = "Sync"
			sync.replication_config = config
			e.add_child(sync)
			world.add_child(e)
			entities[side].append(e)
		tree.root.add_child(root)
		sides.append(root)
	if speer.create_server(0, 1) == OK and cpeer.create_client("127.0.0.1", speer.host.get_local_port()) == OK:
		sapi.multiplayer_peer = speer
		capi.multiplayer_peer = cpeer
		for _w: int in 500:
			sapi.poll()
			capi.poll()
			if sapi.get_peers().size() > 0 and capi.get_peers().size() > 0:
				break
			OS.delay_msec(1)
		speer.host.pop_statistic(ENetConnection.HOST_TOTAL_SENT_DATA)
		cpeer.host.pop_statistic(ENetConnection.HOST_TOTAL_SENT_DATA)
		var rng: int = (seed & 0xffffffff) | 1
		var server: Array = entities[0]
		var usec: int = 0
		var wire: float = 0.0
		for _t: int in TICKS:
			for e: Node3D in server:
				rng = _next(rng)
				if rng % 100 < MOVING:
					e.position += Vector3(float((rng >> 8) % 7) - 3.0, 0, float((rng >> 16) % 7) - 3.0)
			var at: int = Time.get_ticks_usec()
			sapi.poll()
			capi.poll()
			usec += Time.get_ticks_usec() - at
			wire += speer.host.pop_statistic(ENetConnection.HOST_TOTAL_SENT_DATA)
			wire += cpeer.host.pop_statistic(ENetConnection.HOST_TOTAL_SENT_DATA)
		var want: PackedVector3Array = _positions(server)
		for _w: int in 500:
			if _positions(entities[1]) == want:
				out["ok"] = true
				break
			OS.delay_msec(1)
			sapi.poll()
			capi.poll()
			wire += speer.host.pop_statistic(ENetConnection.HOST_TOTAL_SENT_DATA)
			wire += cpeer.host.pop_statistic(ENetConnection.HOST_TOTAL_SENT_DATA)
		out["pos"] = _positions(entities[1])
		out["bytes"] = int(wire)
		out["usec"] = usec
	sapi.multiplayer_peer = null
	capi.multiplayer_peer = null
	speer.close()
	cpeer.close()
	for root: Node in sides:
		tree.root.remove_child(root)
		root.free()
	tree.set_multiplayer(null, paths[0])
	tree.set_multiplayer(null, paths[1])
	tree.multiplayer_poll = true
	return out


static func _positions(nodes: Array) -> PackedVector3Array:
	var out: PackedVector3Array = PackedVector3Array()
	out.resize(nodes.size())
	for i: int in nodes.size():
		out[i] = (nodes[i] as Node3D).position
	return out


static func _run_b(n: int, seed: int) -> Dictionary:
	var out: Dictionary = {"ok": false, "pos": PackedVector3Array(), "want": PackedVector3Array(), "bytes": 0, "usec": 0}
	var srv: ENetConnection = ENetConnection.new()
	var cli: ENetConnection = ENetConnection.new()
	if srv.create_host_bound("127.0.0.1", 0, 4, 1) != OK or cli.create_host(1, 1) != OK:
		return out
	var cpeer: ENetPacketPeer = cli.connect_to_host("127.0.0.1", srv.get_local_port(), 1)
	var speer: ENetPacketPeer = null
	var connected: bool = false
	for _w: int in 500:
		var ev: Array = srv.service(1)
		if ev[0] == ENetConnection.EVENT_CONNECT:
			speer = ev[1]
		ev = cli.service(1)
		if ev[0] == ENetConnection.EVENT_CONNECT:
			connected = true
		if speer != null and connected:
			break
	if speer == null or not connected:
		return out
	srv.pop_statistic(ENetConnection.HOST_TOTAL_SENT_DATA)
	cli.pop_statistic(ENetConnection.HOST_TOTAL_SENT_DATA)
	var server: PackedVector3Array = PackedVector3Array()
	server.resize(n)
	for i: int in n:
		server[i] = _grid(i)
	var sent: PackedVector3Array = PackedVector3Array()
	var client: PackedVector3Array = PackedVector3Array()
	var rng: int = (seed & 0xffffffff) | 1
	var usec: int = 0
	var wire: float = 0.0
	for _t: int in TICKS:
		for i: int in n:
			rng = _next(rng)
			if rng % 100 < MOVING:
				server[i] += Vector3(float((rng >> 8) % 7) - 3.0, 0, float((rng >> 16) % 7) - 3.0)
		var at: int = Time.get_ticks_usec()
		speer.send(0, _pack(server, sent), ENetPacketPeer.FLAG_RELIABLE)
		sent = server.duplicate()
		srv.flush()
		_drain_b(cli, client)
		usec += Time.get_ticks_usec() - at
		wire += srv.pop_statistic(ENetConnection.HOST_TOTAL_SENT_DATA)
		wire += cli.pop_statistic(ENetConnection.HOST_TOTAL_SENT_DATA)
	for _w: int in 500:
		if client == server:
			out["ok"] = true
			break
		OS.delay_msec(1)
		srv.service(0)
		_drain_b(cli, client)
		wire += srv.pop_statistic(ENetConnection.HOST_TOTAL_SENT_DATA)
		wire += cli.pop_statistic(ENetConnection.HOST_TOTAL_SENT_DATA)
	out["pos"] = client
	out["want"] = server
	out["bytes"] = int(wire)
	out["usec"] = usec
	cpeer.peer_disconnect_now()
	srv.destroy()
	cli.destroy()
	return out


## The entity count, the changed count, then each changed entity's index and position, against
## `sent`, the tick before: all of them when `sent` is shorter.
static func _pack(server: PackedVector3Array, sent: PackedVector3Array) -> PackedByteArray:
	var pkt: PackedByteArray = PackedByteArray()
	pkt.resize(8 + 16 * server.size())
	var at: int = 8
	for i: int in server.size():
		var p: Vector3 = server[i]
		if i < sent.size() and sent[i] == p:
			continue
		pkt.encode_u32(at, i)
		pkt.encode_float(at + 4, p.x)
		pkt.encode_float(at + 8, p.y)
		pkt.encode_float(at + 12, p.z)
		at += 16
	pkt.encode_u32(0, server.size())
	pkt.encode_u32(4, (at - 8) / 16)
	pkt.resize(at)
	return pkt


static func _drain_b(cli: ENetConnection, client: PackedVector3Array) -> void:
	while true:
		var ev: Array = cli.service(0)
		if ev[0] == ENetConnection.EVENT_NONE:
			return
		if ev[0] != ENetConnection.EVENT_RECEIVE:
			continue
		var pkt: PackedByteArray = (ev[1] as ENetPacketPeer).get_packet()
		client.resize(pkt.decode_u32(0))
		var at: int = 8
		for _k: int in pkt.decode_u32(4):
			client[pkt.decode_u32(at)] = Vector3(pkt.decode_float(at + 4), pkt.decode_float(at + 8), pkt.decode_float(at + 12))
			at += 16


static func _run_c(n: int, seed: int, ring: bool, encrypted: bool) -> Dictionary:
	var out: Dictionary = {"ok": false, "pos": PackedVector3Array(), "bytes": 0, "usec": 0}
	var odin: NetsyncOdin = NetsyncOdin.new()
	if not odin.setup(n, seed, ring, encrypted):
		return out
	for _t: int in TICKS:
		odin.step(MOVING)
	out["ok"] = odin.finish()
	out["pos"] = odin.positions()
	out["bytes"] = odin.wire_bytes()
	out["usec"] = odin.sync_usec()
	out["msgs_ok"] = out["ok"] and odin.messages(MSG_TICKS, MSG_PER_TICK)
	out["msgs"] = odin.message_count()
	out["msg_bytes"] = odin.message_bytes()
	out["msg_usec"] = odin.message_usec()
	odin.clear()
	return out
