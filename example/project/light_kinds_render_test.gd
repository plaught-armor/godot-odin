extends SceneTree

# Bag.light_kinds_place's bare spot, directional and directional canvas lights against what they
# lit, on a real renderer. example/build.sh runs it once per rendering method when a display is
# there. Each kind lights a view of its own, white under no ambient light, so one kind's light
# never reaches another's checks:
# - Spots, over a plane seen from above: the red spot pointing down must light the plane red below
#   it and leave it black 2.5 units aside, outside its cone; the green spot pointing up must leave
#   the plane below it black.
# - Directional lights: the blue one shining down must light the plane blue, the red one shining
#   up not at all.
# - Directional canvas lights, over a white rectangle that a CanvasModulate turns black: the red
#   one must light it red, the green one, turned off, not at all.
# A node-drawn control light in the spot view that does not read back makes it print SKIP instead.

const Verdict: GDScript = preload("res://render_verdict.gd")

const FRAMES: int = 4
# Where world x and z land in a 640 by 480 3D view: an orthographic camera 20 units tall, looking
# down with -z up the screen.
const PIXELS_PER_UNIT: float = 24.0
var b: Bag
var frames: int = 0
# Each kind draws into a viewport of its own, whose texture reads back on every rendering method;
# the root viewport's does not on Compatibility, which draws it straight to the window.
var spot_view: SubViewport
var sun_view: SubViewport
var canvas_view: SubViewport


func _initialize() -> void:
	b = Bag.new()
	spot_view = _view_3d()
	sun_view = _view_3d()
	# A node-drawn red light, the control: where it does not read back, nothing can be checked.
	var control: OmniLight3D = OmniLight3D.new()
	control.light_color = Color(1, 0, 0)
	control.light_energy = 2.0
	control.omni_range = 1.5
	control.position = Vector3(0, 0.5, 6)
	spot_view.add_child(control)
	canvas_view = SubViewport.new()
	canvas_view.size = Vector2i(640, 480)
	canvas_view.world_2d = World2D.new()
	canvas_view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	var dark: CanvasModulate = CanvasModulate.new()
	dark.color = Color(0, 0, 0)
	canvas_view.add_child(dark)
	var rect: ColorRect = ColorRect.new()
	rect.color = Color(1, 1, 1)
	rect.size = Vector2(640, 480)
	canvas_view.add_child(rect)
	get_root().add_child(spot_view)
	get_root().add_child(sun_view)
	get_root().add_child(canvas_view)
	b.light_kinds_place(spot_view.world_3d.scenario, sun_view.world_3d.scenario, canvas_view.world_2d.canvas)


# A 640 by 480 view of a white plane from above, in a world of its own with no ambient light.
func _view_3d() -> SubViewport:
	var view: SubViewport = SubViewport.new()
	view.size = Vector2i(640, 480)
	view.world_3d = World3D.new()
	var env: Environment = Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0, 0, 0)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_DISABLED
	env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	view.world_3d.environment = env
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	var cam: Camera3D = Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = 20.0
	cam.look_at_from_position(Vector3(0, 10, 0), Vector3.ZERO, Vector3(0, 0, -1))
	view.add_child(cam)
	var plane: MeshInstance3D = MeshInstance3D.new()
	var mesh: PlaneMesh = PlaneMesh.new()
	mesh.size = Vector2(40, 40)
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.albedo_color = Color(1, 1, 1)
	mat.roughness = 1.0
	mat.metallic_specular = 0.0
	mesh.material = mat
	plane.mesh = mesh
	view.add_child(plane)
	return view


func _process(_delta: float) -> bool:
	frames += 1
	if frames < FRAMES:
		return false
	var spots: Image = spot_view.get_texture().get_image()
	if not _lit(_at(spots, 0, 6), Color(1, 0, 0)):
		b.light_kinds_done()
		print("light kinds render: SKIP no readback")
		return true
	var suns: Image = sun_view.get_texture().get_image()
	var canvas: Image = canvas_view.get_texture().get_image()
	var bad: int = 0
	bad += _check("red spot below it", _at(spots, -6, 0), Color(1, 0, 0))
	bad += _check("red spot outside its cone", _at(spots, -3.5, 0), Color(0, 0, 0))
	bad += _check("green spot pointing up", _at(spots, 4, 0), Color(0, 0, 0))
	bad += _check("directional lights", _at(suns, 0, 0), Color(0, 0, 1))
	bad += _check("directional canvas lights", canvas.get_pixel(320, 240), Color(1, 0, 0))
	b.light_kinds_done()
	Verdict.report("light kinds", bad)
	return true


# 0 if `got` is lit as `want`, else 1, printing what `what` lit.
func _check(what: String, got: Color, want: Color) -> int:
	if _lit(got, want):
		return 0
	print("FAIL: ", what, " lit ", got, " for ", want)
	return 1


# The pixel of `img` over world point (x, 0, z).
func _at(img: Image, x: float, z: float) -> Color:
	return img.get_pixel(
		int(320.0 + x * PIXELS_PER_UNIT), int(240.0 + z * PIXELS_PER_UNIT)
	)


# Whether `got` is lit in `want`'s channels and dark in the others: each channel `want` has above
# 0.3, each it lacks below 0.05.
func _lit(got: Color, want: Color) -> bool:
	for c: int in 3:
		var g: float = [got.r, got.g, got.b][c]
		var w: float = [want.r, want.g, want.b][c]
		if (w > 0.5 and g < 0.3) or (w < 0.5 and g > 0.05):
			return false
	return true
