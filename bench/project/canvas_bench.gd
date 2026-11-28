extends SceneTree

# Many 2D objects drawn as Sprite2D nodes or as bare RenderingServer canvas items, moved every frame
# from GDScript or from Odin (Bench.canvas_move), or left still. One way per run, for a set number of
# frames, so `perf stat -e cycles:u` prices it; a still run of the same objects, taken away, leaves
# what moving costs, the transform flush a moved node causes included. The 2D counterpart of
# instance_bench.gd. Needs a window; run by hand:
#   perf stat -e cycles:u godot --path bench/project -s canvas_bench.gd -- MODE COUNT FRAMES
# MODE is one of: nodes_still, nodes_gd, nodes_odin, rids_still, rids_odin.

var _bench: Bench = Bench.new()
var _texture: ImageTexture = null
var _parent: Node2D = Node2D.new()
var _mode: String = ""
var _frames: int = 0
var _frame: int = 0
var _t: float = 0.0


func _initialize() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	_mode = args[0]
	var count: int = int(args[1])
	_frames = int(args[2])
	var img: Image = Image.create_empty(4, 4, false, Image.FORMAT_RGBA8)
	img.fill(Color(1, 1, 1))
	_texture = ImageTexture.create_from_image(img)
	get_root().add_child(_parent)
	if _mode.begins_with("rids"):
		_bench.canvas_make(get_root().world_2d.canvas, _texture.get_rid(), count)
		return
	for i: int in count:
		var s: Sprite2D = Sprite2D.new()
		s.texture = _texture
		s.position = Vector2(8 + float(i % 100) * 6, 8 + float(i / 100) * 6)
		_parent.add_child(s)
	if _mode == "nodes_odin":
		_bench.canvas_grab(_parent)


func _process(delta: float) -> bool:
	_t += delta
	if _mode == "nodes_gd":
		var i: int = 0
		for nd: Node2D in _parent.get_children():
			nd.global_transform = Transform2D(
				0.0,
				Vector2(8 + float(i % 100) * 6, 8 + float(i / 100) * 6 + 0.25 * float(i % 7) * _t)
			)
			i += 1
	elif _mode == "nodes_odin" or _mode == "rids_odin":
		_bench.canvas_move(_t)
	_frame += 1
	if _frame < _frames:
		return false
	_bench.canvas_free()
	return true
