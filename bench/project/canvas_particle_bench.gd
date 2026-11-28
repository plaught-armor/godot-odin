extends SceneTree

# Many 2D GPU particle emitters as GPUParticles2D nodes or as bare RenderingServer particle
# systems on canvas items, each moved every frame, from GDScript or from Odin
# (Bench.canvas_particle_move), or left still, all emitting 8 small squares a second from where
# they stand. One way per run, for a set number of frames. As in particle_bench.gd, the run times
# each frame from the start of the script's _process to RenderingServer.frame_pre_draw, which
# holds the scene tree's transform flush and the nodes' own processing, and prints the time per
# emitter per frame at the end; a still run of the same emitters, taken away, leaves what moving
# costs. Needs a window; run by hand:
#   godot --path bench/project -s canvas_particle_bench.gd -- MODE COUNT FRAMES
# MODE is one of: nodes_still, nodes_gd, rids_still, rids_odin.

var _bench: Bench = Bench.new()
var _parent: Node2D = Node2D.new()
var _mode: String = ""
var _frames: int = 0
var _frame: int = 0
var _t: float = 0.0
var _count: int = 0
# The time spent in finished frames' spans, and when the current one started, in microseconds.
var _usec: int = 0
var _start: int = -1
# Held here: bare systems hold only their RIDs, which go when nothing else holds these.
var _process_material: ParticleProcessMaterial = ParticleProcessMaterial.new()
var _mesh: QuadMesh = QuadMesh.new()


func _initialize() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	if args.size() != 3:
		print("FAIL: canvas_particle_bench.gd takes MODE COUNT FRAMES")
		quit(1)
		return
	_mode = args[0]
	_count = int(args[1])
	_frames = int(args[2])
	RenderingServer.frame_pre_draw.connect(_end_span)
	_mesh.size = Vector2(2, 2)
	if _mode.begins_with("rids"):
		_parent.free()
		_bench.canvas_particle_make(get_root().world_2d.canvas, _process_material.get_rid(), _mesh.get_rid(), _count)
		return
	get_root().add_child(_parent)
	for i: int in _count:
		var emitter: GPUParticles2D = GPUParticles2D.new()
		emitter.process_material = _process_material
		emitter.position = Vector2(8 + float(i % 100) * 6, 8 + float(i / 100) * 6)
		_parent.add_child(emitter)


func _process(delta: float) -> bool:
	_t += delta
	_start = Time.get_ticks_usec()
	if _mode == "nodes_gd":
		var i: int = 0
		for emitter: GPUParticles2D in _parent.get_children():
			emitter.position = Vector2(8 + float(i % 100) * 6, 8 + float(i / 100) * 6 + 0.25 * float(i % 7) * _t)
			i += 1
	elif _mode == "rids_odin":
		_bench.canvas_particle_move(_t)
	_frame += 1
	if _frame < _frames:
		return false
	if _mode.begins_with("rids"):
		_bench.canvas_particle_free()
	# The last frame's span ends after the quit, so it counts as one fewer.
	print(_mode, " ", _count, " x ", _frames, ": ", 1000.0 * _usec / (_count * (_frames - 1)), " ns an emitter a frame")
	return true


func _end_span() -> void:
	if _start >= 0:
		_usec += Time.get_ticks_usec() - _start
		_start = -1
