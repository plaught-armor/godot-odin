extends SceneTree

# Many kinematic spheres moved in and out of an area each every physics tick, so each tick brings
# one overlap change per sphere, heard one way per run: through areas of the Odin library that log
# each change (Bench.area_make with `logged`), through bare server areas whose monitor callback is a
# GDScript method, or through Area3D nodes whose body_entered and body_exited signals reach a
# GDScript method. Bench.area_toggle moves the spheres the same way in every mode. Run for a set
# number of ticks, one a frame with --fixed-fps, so `perf stat -e cycles:u` prices it; the same run
# with the spheres left still, taken away, leaves what the changes cost:
#   perf stat -e cycles:u godot --headless --fixed-fps 60 --path bench/project -s area_bench.gd -- MODE COUNT TICKS MOVE
# MODE is one of: bodies, log, gd_callable, nodes. MOVE is 1 to move the spheres, 0 to leave them.

var _bench: Bench = Bench.new()
var _mode: String = ""
var _ticks: int = 0
var _tick: int = 0
var _move: bool = false
var _events: int = 0
# Nodes standing for the spheres in the nodes mode, as an Area3D reports a body by its node, and
# only one in the tree.
var _stand_ins: Array[Node] = []


func _initialize() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	_mode = args[0]
	var count: int = int(args[1])
	_ticks = int(args[2])
	_move = args[3] == "1"
	var areas: bool = _mode == "log" or _mode == "gd_callable"
	_bench.area_make(get_root().world_3d.space, count, areas, _mode == "log")
	if _mode == "gd_callable":
		for i: int in count:
			PhysicsServer3D.area_set_monitor_callback(_bench.area_rid(i), _on_monitor)
	elif _mode == "nodes":
		var sphere: SphereShape3D = SphereShape3D.new()
		sphere.radius = 0.5
		for i: int in count:
			var area: Area3D = Area3D.new()
			var shape: CollisionShape3D = CollisionShape3D.new()
			shape.shape = sphere
			area.add_child(shape)
			area.position = Vector3(float(i % 100) * 4, float(i / 100 % 100) * 4, -200)
			area.body_entered.connect(_on_body)
			area.body_exited.connect(_on_body)
			get_root().add_child(area)
			var stand_in: Node = Node.new()
			_stand_ins.append(stand_in)
			get_root().add_child(stand_in)
			PhysicsServer3D.body_attach_object_instance_id(_bench.area_body(i), stand_in.get_instance_id())


func _on_monitor(_status: int, _rid: RID, _id: int, _body_shape: int, _area_shape: int) -> void:
	_events += 1


func _on_body(_body: Node) -> void:
	_events += 1


func _physics_process(_delta: float) -> bool:
	if _move:
		_bench.area_toggle(_tick)
	if _mode == "log":
		_events += _bench.area_drain()
	_tick += 1
	if _tick < _ticks:
		return false
	print("%s: %d changes in %d ticks" % [_mode, _events, _ticks])
	_bench.area_free()
	for n: Node in _stand_ins:
		n.free()
	return true
