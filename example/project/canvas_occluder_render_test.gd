extends SceneTree

# Bag.canvas_occluder_place's bare canvas occluders against the shadows they cast, on a real
# renderer. example/build.sh runs it once per rendering method when a display is there. A white
# rectangle fills a 640 by 480 view whose CanvasModulate turns it black where no light falls.
# Bag.canvas_occluder_place makes 3 red point lights and one occluder bar 20 pixels right of each,
# through godot/lights.odin: 40 pixels right of each light, light 0's bar must shadow the
# rectangle black, while light 1, whose bar is off, and light 2, with shadows off, must still light
# it red. 40 pixels left of each light, away from the bars, all three must light it red. A
# node-drawn control light that does not read back makes it print SKIP instead.

const Verdict: GDScript = preload("res://render_verdict.gd")

const FRAMES: int = 4
var b: Bag
var frames: int = 0
# The rectangle draws into a viewport of its own, whose texture reads back on every rendering
# method; the root viewport's does not on Compatibility, which draws it straight to the window.
var view: SubViewport
var texture: ImageTexture


func _initialize() -> void:
	b = Bag.new()
	view = SubViewport.new()
	view.size = Vector2i(640, 480)
	view.world_2d = World2D.new()
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	var dark: CanvasModulate = CanvasModulate.new()
	dark.color = Color(0, 0, 0)
	view.add_child(dark)
	var rect: ColorRect = ColorRect.new()
	rect.color = Color(1, 1, 1)
	rect.size = Vector2(640, 480)
	view.add_child(rect)
	var img: Image = Image.create_empty(32, 32, false, Image.FORMAT_RGBA8)
	img.fill(Color(1, 1, 1))
	texture = ImageTexture.create_from_image(img)
	# A node-drawn green light, the control: where it does not read back, nothing can be checked.
	var control: PointLight2D = PointLight2D.new()
	control.texture = texture
	control.texture_scale = 2.0
	control.color = Color(0, 1, 0)
	control.position = Vector2(320, 420)
	view.add_child(control)
	get_root().add_child(view)
	b.canvas_occluder_place(view.world_2d.canvas, texture.get_rid())


func _process(_delta: float) -> bool:
	frames += 1
	if frames < FRAMES:
		return false
	var img: Image = view.get_texture().get_image()
	if not _lit(img.get_pixel(320, 420), Color(0, 1, 0)):
		b.canvas_occluder_done()
		print("canvas occluder render: SKIP no readback")
		return true
	var bad: int = 0
	var behind: Array[Color] = [Color(0, 0, 0), Color(1, 0, 0), Color(1, 0, 0)]
	for i: int in behind.size():
		var x: int = 120 + 200 * i
		var got: Color = img.get_pixel(x + 40, 240)
		if not _lit(got, behind[i]):
			print("FAIL: behind occluder ", i, " lit ", got, " for ", behind[i])
			bad += 1
		got = img.get_pixel(x - 40, 240)
		if not _lit(got, Color(1, 0, 0)):
			print("FAIL: away from occluder ", i, " lit ", got, " for red")
			bad += 1
	b.canvas_occluder_done()
	Verdict.report("canvas occluder", bad)
	return true


# Whether `got` is lit in `want`'s channels and dark in the others: each channel `want` has above
# 0.3, each it lacks below 0.05.
func _lit(got: Color, want: Color) -> bool:
	for c: int in 3:
		var g: float = [got.r, got.g, got.b][c]
		var w: float = [want.r, want.g, want.b][c]
		if (w > 0.5 and g < 0.3) or (w < 0.5 and g > 0.05):
			return false
	return true
