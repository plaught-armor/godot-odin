extends SceneTree

# Many canvas light occluders as LightOccluder2D nodes or as bare RenderingServer occluders, each
# moved every frame, from GDScript or from Odin (Bench.occluder_move), or left still, all casting
# one small square's shadow from a few shadowed PointLight2D nodes over a white rectangle. One way
# per run, for a set number of frames. The shadow redraw costs far more than the moves and varies
# from run to run, so a still run taken away under `perf stat` leaves only noise; instead the run
# times the moves alone each frame and prints their cost per occluder per frame at the end. A
# node's move reaches the server inside its position setter, so the time holds all of it. Needs a
# window; run by hand:
#   godot --path bench/project -s occluder_bench.gd -- MODE COUNT FRAMES
# MODE is one of: nodes_gd, rids_odin, or nodes_still and rids_still to see the scene alone.

const LIGHTS: int = 4
var _bench: Bench = Bench.new()
var _parent: Node2D = Node2D.new()
var _mode: String = ""
var _frames: int = 0
var _frame: int = 0
var _t: float = 0.0
var _count: int = 0
var _usec: int = 0


func _initialize() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	if args.size() != 3:
		print("FAIL: occluder_bench.gd takes MODE COUNT FRAMES")
		quit(1)
		return
	_mode = args[0]
	var count: int = int(args[1])
	_count = count
	_frames = int(args[2])
	var rect: ColorRect = ColorRect.new()
	rect.color = Color(1, 1, 1)
	rect.size = Vector2(620, 620)
	get_root().add_child(rect)
	var img: Image = Image.create_empty(64, 64, false, Image.FORMAT_RGBA8)
	img.fill(Color(1, 1, 1))
	var texture: ImageTexture = ImageTexture.create_from_image(img)
	for i: int in LIGHTS:
		var light: PointLight2D = PointLight2D.new()
		light.texture = texture
		light.texture_scale = 5.0
		light.shadow_enabled = true
		light.position = Vector2(155 + 310 * (i % 2), 155 + 310 * (i / 2))
		get_root().add_child(light)
	if _mode.begins_with("rids"):
		_parent.free()
		_bench.occluder_make(get_root().world_2d.canvas, count)
		return
	get_root().add_child(_parent)
	var polygon: OccluderPolygon2D = OccluderPolygon2D.new()
	polygon.polygon = PackedVector2Array([Vector2(-2, -2), Vector2(2, -2), Vector2(2, 2), Vector2(-2, 2)])
	for i: int in count:
		var occluder: LightOccluder2D = LightOccluder2D.new()
		occluder.occluder = polygon
		occluder.position = Vector2(8 + float(i % 100) * 6, 8 + float(i / 100) * 6)
		_parent.add_child(occluder)


func _process(delta: float) -> bool:
	_t += delta
	var start: int = Time.get_ticks_usec()
	if _mode == "nodes_gd":
		var i: int = 0
		for occluder: LightOccluder2D in _parent.get_children():
			occluder.position = Vector2(8 + float(i % 100) * 6, 8 + float(i / 100) * 6 + 0.25 * float(i % 7) * _t)
			i += 1
	elif _mode == "rids_odin":
		_bench.occluder_move(_t)
	_usec += Time.get_ticks_usec() - start
	_frame += 1
	if _frame < _frames:
		return false
	if _mode.begins_with("rids"):
		_bench.occluder_free()
	print(_mode, " ", _count, " x ", _frames, ": ", 1000.0 * _usec / (_count * _frames), " ns an occluder a frame")
	return true
