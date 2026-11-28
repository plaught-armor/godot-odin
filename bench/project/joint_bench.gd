extends SceneTree

# Many hinge joints as HingeJoint3D nodes or as bare PhysicsServer3D joints, each given a new upper
# limit every frame, from GDScript or from Odin (Bench.joint_tune), or left alone; or, in the modes
# that end in 2d, damped springs as DampedSpringJoint2D nodes or bare PhysicsServer2D joints, each
# given a new stiffness the same way (Bench.spring_tune). All join the same two static bodies, so
# the solver has no work in any mode. One way per run, for a set number
# of frames, so `perf stat -e cycles:u` prices it; a still run of the same joints, taken away,
# leaves what retuning them costs. Run by hand:
#   perf stat -e cycles:u godot --headless --path bench/project -s joint_bench.gd -- MODE COUNT FRAMES
# MODE is one of: nodes_still, nodes_gd, rids_still, rids_odin, and each of those with 2d after it.

var _bench: Bench = Bench.new()
var _joints: Array[HingeJoint3D] = []
var _springs: Array[DampedSpringJoint2D] = []
var _mode: String = ""
var _frames: int = 0
var _frame: int = 0
var _t: float = 0.0


func _initialize() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	if args.size() != 3:
		print("FAIL: joint_bench.gd takes MODE COUNT FRAMES")
		quit(1)
		return
	_mode = args[0]
	var count: int = int(args[1])
	_frames = int(args[2])
	if _mode.ends_with("2d"):
		_make_2d(count)
		return
	if _mode.begins_with("rids"):
		_bench.joint_make(get_root().world_3d.space, count)
		return
	var a: StaticBody3D = StaticBody3D.new()
	var b: StaticBody3D = StaticBody3D.new()
	a.name = "A"
	b.name = "B"
	b.position = Vector3(0, -1.5, 0)
	get_root().add_child(a)
	get_root().add_child(b)
	for i: int in count:
		var j: HingeJoint3D = HingeJoint3D.new()
		j.position = Vector3(0, -0.75, 0)
		j.node_a = ^"../A"
		j.node_b = ^"../B"
		j.set_param(HingeJoint3D.PARAM_LIMIT_UPPER, 0.5)
		get_root().add_child(j)
		_joints.append(j)


func _make_2d(count: int) -> void:
	if _mode.begins_with("rids"):
		_bench.spring_make(get_root().world_2d.space, count)
		return
	var a: StaticBody2D = StaticBody2D.new()
	var b: StaticBody2D = StaticBody2D.new()
	a.name = "A"
	b.name = "B"
	b.position = Vector2(0, 50)
	get_root().add_child(a)
	get_root().add_child(b)
	for i: int in count:
		var j: DampedSpringJoint2D = DampedSpringJoint2D.new()
		j.length = 50.0
		j.node_a = ^"../A"
		j.node_b = ^"../B"
		j.stiffness = 0.5
		get_root().add_child(j)
		_springs.append(j)


func _process(delta: float) -> bool:
	_t += delta
	if _mode == "nodes_gd":
		var i: int = 0
		for j: HingeJoint3D in _joints:
			j.set_param(HingeJoint3D.PARAM_LIMIT_UPPER, 0.5 + 0.1 * float(i % 7) * _t)
			i += 1
	elif _mode == "rids_odin":
		_bench.joint_tune(_t)
	elif _mode == "nodes_gd2d":
		var i: int = 0
		for j: DampedSpringJoint2D in _springs:
			j.stiffness = 0.5 + 0.1 * float(i % 7) * _t
			i += 1
	elif _mode == "rids_odin2d":
		_bench.spring_tune(_t)
	_frame += 1
	if _frame < _frames:
		return false
	if _mode == "rids_still2d" or _mode == "rids_odin2d":
		_bench.spring_free()
	elif _mode.begins_with("rids"):
		_bench.joint_free()
	return true
