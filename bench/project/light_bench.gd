extends SceneTree

# Many omni lights as OmniLight3D nodes or as bare RenderingServer lights, each moved and given a
# new energy every frame, from GDScript or from Odin (Bench.light_move), or left still. One way per
# run, for a set number of frames, so `perf stat -e cycles:u` prices it; a still run of the same
# lights, taken away, leaves what moving and flickering cost, the transform flush a moved node
# causes included. Needs a window; run by hand:
#   perf stat -e cycles:u godot --path bench/project -s light_bench.gd -- MODE COUNT FRAMES
# MODE is one of: nodes_still, nodes_gd, rids_still, rids_odin.

var _bench: Bench = Bench.new()
var _parent: Node3D = Node3D.new()
var _mode: String = ""
var _frames: int = 0
var _frame: int = 0
var _t: float = 0.0


func _initialize() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	if args.size() != 3:
		print("FAIL: light_bench.gd takes MODE COUNT FRAMES")
		quit(1)
		return
	_mode = args[0]
	var count: int = int(args[1])
	_frames = int(args[2])
	var cam: Camera3D = Camera3D.new()
	cam.look_at_from_position(Vector3(100, 120, 260), Vector3(100, 0, 100))
	get_root().add_child(cam)
	get_root().add_child(_parent)
	if _mode.begins_with("rids"):
		_bench.light_make(get_root().world_3d.scenario, count)
		return
	for i: int in count:
		var light: OmniLight3D = OmniLight3D.new()
		light.omni_range = 3.0
		light.position = Vector3(float(i % 100) * 2, 0.5, float(i / 100) * 2)
		light.light_energy = 1.0
		_parent.add_child(light)


func _process(delta: float) -> bool:
	_t += delta
	if _mode == "nodes_gd":
		var i: int = 0
		for light: OmniLight3D in _parent.get_children():
			light.global_transform = Transform3D(
				Basis.IDENTITY,
				Vector3(float(i % 100) * 2, 0.5 + 0.25 * float(i % 7) * _t, float(i / 100) * 2)
			)
			light.light_energy = 1.0 + 0.5 * float(i % 5) * _t
			i += 1
	elif _mode == "rids_odin":
		_bench.light_move(_t)
	_frame += 1
	if _frame < _frames:
		return false
	_bench.light_free()
	return true
