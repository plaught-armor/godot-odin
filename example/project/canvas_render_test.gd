extends SceneTree

# Bag.canvas_place's canvas items against where they drew, on a real renderer. example/build.sh
# runs it once per rendering method when a display is there. Bag.canvas_place makes 29 items in a
# SubViewport through godot/canvas_items.odin, each a white 4-pixel square, moves, tints, hides and
# shows them; a few frames on, each shown item's tint must be at its spot, each hidden one's spot the
# clear color, and the far spot every item first went to empty. A node-drawn control square that does
# not read back makes it print SKIP instead.

const Verdict: GDScript = preload("res://render_verdict.gd")

const ITEMS: int = 29
const FRAMES: int = 4
var b: Bag
var frames: int = 0
# The items draw into a viewport of their own, whose texture reads back on every rendering method;
# the root viewport's does not on Compatibility, which draws it straight to the window.
var view: SubViewport


func _initialize() -> void:
	b = Bag.new()
	view = SubViewport.new()
	view.size = Vector2i(640, 480)
	view.world_2d = World2D.new()
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	# A node-drawn square, the control: where it does not read back, nothing can be checked. On
	# Compatibility with Mesa on Wayland, Godot 4.7 hands back an empty image for any viewport.
	var control: ColorRect = ColorRect.new()
	control.color = Color(1, 0, 0)
	control.position = Vector2(600, 440)
	control.size = Vector2(8, 8)
	view.add_child(control)
	get_root().add_child(view)
	b.canvas_place(view.world_2d.canvas)


func _process(_delta: float) -> bool:
	frames += 1
	if frames < FRAMES:
		return false
	var img: Image = view.get_texture().get_image()
	var clear: Color = img.get_pixel(5, 5)
	if not _near(img.get_pixel(604, 444), Color(1, 0, 0)):
		b.canvas_done()
		print("canvas render: SKIP no readback")
		return true
	var bad: int = 0
	for i: int in ITEMS:
		var at := Vector2i(20 + 10 * (i % 10), 20 + 10 * (i / 10))
		var got: Color = img.get_pixel(at.x, at.y)
		var hidden: bool = i >= 17 and i < 23
		var want: Color = clear if hidden else Color((i + 1) / 32.0, 0.5, 1 - i / 32.0, 1)
		if not _near(got, want):
			print("FAIL: canvas item ", i, " drew ", got, " for ", want)
			bad += 1
	if not _near(img.get_pixel(500, 400), clear):
		print("FAIL: canvas items left drawing at their first spot")
		bad += 1
	b.canvas_done()
	Verdict.report("canvas", bad)
	return true


func _near(x: Color, y: Color) -> bool:
	var e: float = 3.0 / 255.0
	return absf(x.r - y.r) <= e and absf(x.g - y.g) <= e and absf(x.b - y.b) <= e
