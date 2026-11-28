extends SceneTree

# Many objects drawn as MeshInstance3D nodes or as bare RenderingServer instances, moved every
# frame from GDScript or from Odin (Bench.instance_move), or left still. One way per run, for a set
# number of frames, so `perf stat -e cycles:u` prices it; a still run of the same objects, taken
# away, leaves what moving costs, the transform flush a moved node causes included. The frame's
# sleep, when the window cannot draw, takes no user cycles. Needs a window; run by hand:
#   perf stat -e cycles:u godot --path bench/project -s instance_bench.gd -- MODE COUNT FRAMES
# MODE is one of: nodes_still, nodes_gd, nodes_odin, rids_still, rids_odin.

var _bench: Bench = Bench.new()
var _box: BoxMesh = BoxMesh.new()
var _parent: Node3D = Node3D.new()
var _mode: String = ""
var _frames: int = 0
var _frame: int = 0
var _t: float = 0.0


func _initialize() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	_mode = args[0]
	var count: int = int(args[1])
	_frames = int(args[2])
	var cam: Camera3D = Camera3D.new()
	cam.look_at_from_position(Vector3(100, 120, 260), Vector3(100, 0, 100))
	get_root().add_child(cam)
	get_root().add_child(_parent)
	if _mode.begins_with("rids"):
		_bench.instance_make(_box.get_rid(), get_root().world_3d.scenario, count)
		return
	for i: int in count:
		var m: MeshInstance3D = MeshInstance3D.new()
		m.mesh = _box
		m.position = Vector3(float(i % 100) * 2, 0.5, float(i / 100) * 2)
		_parent.add_child(m)
	if _mode == "nodes_odin":
		_bench.instance_grab(_parent)


func _process(delta: float) -> bool:
	_t += delta
	if _mode == "nodes_gd":
		var i: int = 0
		for nd: Node3D in _parent.get_children():
			nd.global_transform = Transform3D(
				Basis.IDENTITY,
				Vector3(float(i % 100) * 2, 0.5 + 0.25 * float(i % 7) * _t, float(i / 100) * 2)
			)
			i += 1
	elif _mode == "nodes_odin" or _mode == "rids_odin":
		_bench.instance_move(_t)
	_frame += 1
	if _frame < _frames:
		return false
	_bench.instance_free()
	return true
