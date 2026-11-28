extends SceneTree

# Many avoidance agents pressing on each other, their safe velocities heard one way per run: through
# agents of the Odin library that write them into the bench (Bench.agent_make with `logged`),
# through bare server agents whose avoidance callback is a GDScript method, or through
# NavigationAgent3D nodes whose velocity_computed signal reaches a GDScript method; or not at all,
# bare server agents with no callback, which the other runs are taken against. Bench.agent_push
# gives every agent its velocity the same way in every mode. Run for a set number of ticks, one a
# frame with --fixed-fps, so `perf record -e cycles:u` prices the main thread:
#   perf record -e cycles:u godot --headless --fixed-fps 60 --path bench/project -s agent_bench.gd -- MODE COUNT TICKS
# MODE is one of: bare, log, gd_callable, nodes.

var _bench: Bench = Bench.new()
var _mode: String = ""
var _ticks: int = 0
var _tick: int = 0
var _heard: int = 0
var _sum: Vector3 = Vector3.ZERO


func _initialize() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	if args.size() != 3:
		print("FAIL: agent_bench.gd takes MODE COUNT TICKS")
		quit(1)
		return
	_mode = args[0]
	var count: int = int(args[1])
	_ticks = int(args[2])
	var map: RID = get_root().world_3d.navigation_map
	if _mode == "nodes":
		for i: int in count:
			var body: Node3D = Node3D.new()
			body.position = _bench.agent_spot(i)
			var agent: NavigationAgent3D = NavigationAgent3D.new()
			agent.radius = 0.5
			agent.max_speed = 2
			agent.avoidance_enabled = true
			agent.velocity_computed.connect(_on_velocity)
			body.add_child(agent)
			get_root().add_child(body)
			_bench.agent_adopt(agent.get_rid())
		return
	_bench.agent_make(map, count, _mode == "log")
	if _mode == "gd_callable":
		for i: int in count:
			NavigationServer3D.agent_set_avoidance_callback(_bench.agent_rid(i), _on_velocity)


func _on_velocity(safe_velocity: Vector3) -> void:
	_heard += 1
	_sum += safe_velocity


func _physics_process(_delta: float) -> bool:
	if _ticks == 0:
		return true
	_bench.agent_push(_tick)
	if _mode == "log":
		_heard += _bench.agent_drain()
	_tick += 1
	if _tick < _ticks:
		return false
	print("%s: %d velocities in %d ticks" % [_mode, _heard, _ticks])
	_bench.agent_free()
	return true
