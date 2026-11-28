extends SceneTree

# Bag.light_looks_place's bare lights against what they lit, on a real renderer. example/build.sh
# runs it once per rendering method when a display is there. Each view shows a white plane from
# above under no ambient light:
# - A white omni light and a negative green one of the same energy together must light the plane
#   magenta, the green taken away.
# - A red omni light on no render layer must leave the plane black.
# - A red omni light fading from 2 units off the camera over 1 more, about 12 units off it, must
#   leave the plane black.
# - In a view of its own, a blue directional light shining down that lights the sky only must
#   leave the plane black.
# A node-drawn control light that does not read back makes it print SKIP instead.

const Verdict: GDScript = preload("res://render_verdict.gd")

const FRAMES: int = 4
# Where world x and z land in a 640 by 480 view: an orthographic camera 20 units tall, looking
# down with -z up the screen.
const PIXELS_PER_UNIT: float = 24.0
var b: Bag
var frames: int = 0
var view: SubViewport
var sun_view: SubViewport


func _initialize() -> void:
	b = Bag.new()
	view = _view_3d()
	sun_view = _view_3d()
	# A node-drawn red light, the control: where it does not read back, nothing can be checked.
	var control: OmniLight3D = OmniLight3D.new()
	control.light_color = Color(1, 0, 0)
	control.light_energy = 2.0
	control.omni_range = 1.5
	control.position = Vector3(0, 0.5, 6)
	view.add_child(control)
	get_root().add_child(view)
	get_root().add_child(sun_view)
	b.light_looks_place(view.world_3d.scenario, sun_view.world_3d.scenario)


# A 640 by 480 view of a white plane from above, in a world of its own with no ambient light.
func _view_3d() -> SubViewport:
	var v: SubViewport = SubViewport.new()
	v.size = Vector2i(640, 480)
	v.world_3d = World3D.new()
	var env: Environment = Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0, 0, 0)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_DISABLED
	env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	v.world_3d.environment = env
	v.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	var cam: Camera3D = Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = 20.0
	cam.look_at_from_position(Vector3(0, 10, 0), Vector3.ZERO, Vector3(0, 0, -1))
	v.add_child(cam)
	var plane: MeshInstance3D = MeshInstance3D.new()
	var mesh: PlaneMesh = PlaneMesh.new()
	mesh.size = Vector2(40, 40)
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.albedo_color = Color(1, 1, 1)
	mat.roughness = 1.0
	mat.metallic_specular = 0.0
	mesh.material = mat
	plane.mesh = mesh
	v.add_child(plane)
	return v


func _process(_delta: float) -> bool:
	frames += 1
	if frames < FRAMES:
		return false
	var img: Image = view.get_texture().get_image()
	if not _lit(_at(img, 0, 6), Color(1, 0, 0)):
		b.light_looks_done()
		print("light looks render: SKIP no readback")
		return true
	var suns: Image = sun_view.get_texture().get_image()
	var bad: int = 0
	bad += _check("white light with a negative green one", _at(img, -6, -4), Color(1, 0, 1))
	bad += _check("red light on no layer", _at(img, 0, -4), Color(0, 0, 0))
	bad += _check("red light faded by distance", _at(img, 6, -4), Color(0, 0, 0))
	bad += _check("directional light on the sky only", _at(suns, 0, 0), Color(0, 0, 0))
	b.light_looks_done()
	Verdict.report("light looks", bad)
	return true


# 0 if `got` is lit as `want`, else 1, printing what `what` lit.
func _check(what: String, got: Color, want: Color) -> int:
	if _lit(got, want):
		return 0
	print("FAIL: ", what, " lit ", got, " for ", want)
	return 1


# The pixel of `img` over world point (x, 0, z).
func _at(img: Image, x: float, z: float) -> Color:
	return img.get_pixel(int(320.0 + x * PIXELS_PER_UNIT), int(240.0 + z * PIXELS_PER_UNIT))


# Whether `got` is lit in `want`'s channels and dark in the others: each channel `want` has above
# 0.3, each it lacks below 0.05.
func _lit(got: Color, want: Color) -> bool:
	for c: int in 3:
		var g: float = [got.r, got.g, got.b][c]
		var w: float = [want.r, want.g, want.b][c]
		if (w > 0.5 and g < 0.3) or (w < 0.5 and g > 0.05):
			return false
	return true
