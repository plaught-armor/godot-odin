extends SceneTree

# Bag.light_place's bare omni lights against what they lit, on a real renderer. example/build.sh
# runs it once per rendering method when a display is there. Bag.light_place makes 5 omni lights
# through godot/lights.odin over a white plane seen from above, with no ambient light: red, green
# and blue lights must light the plane in their color below them, light 3, put out, and light 4,
# moved away, must leave it black. A node-drawn control light that does not read back makes it
# print SKIP instead.

const Verdict: GDScript = preload("res://render_verdict.gd")

const FRAMES: int = 4
# Where world x and z land in the 640 by 480 view: an orthographic camera 20 units tall, looking
# down with -z up the screen.
const PIXELS_PER_UNIT: float = 24.0
var b: Bag
var frames: int = 0
# The plane draws into a viewport of its own, whose texture reads back on every rendering method;
# the root viewport's does not on Compatibility, which draws it straight to the window.
var view: SubViewport


func _initialize() -> void:
	b = Bag.new()
	view = SubViewport.new()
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
	# A node-drawn red light, the control: where it does not read back, nothing can be checked.
	var control: OmniLight3D = OmniLight3D.new()
	control.light_color = Color(1, 0, 0)
	control.light_energy = 2.0
	control.omni_range = 1.5
	control.position = Vector3(0, 0.5, 6)
	view.add_child(control)
	get_root().add_child(view)
	b.light_place(view.world_3d.scenario)


func _process(_delta: float) -> bool:
	frames += 1
	if frames < FRAMES:
		return false
	var img: Image = view.get_texture().get_image()
	if not _lit(_at(img, 0, 6), Color(1, 0, 0)):
		b.light_done()
		print("light render: SKIP no readback")
		return true
	var bad: int = 0
	var wants: Array[Color] = [Color(1, 0, 0), Color(0, 1, 0), Color(0, 0, 1), Color(0, 0, 0), Color(0, 0, 0)]
	for i: int in wants.size():
		var got: Color = _at(img, -8 + 4 * i, 0)
		if not _lit(got, wants[i]):
			print("FAIL: light ", i, " lit ", got, " for ", wants[i])
			bad += 1
	b.light_done()
	Verdict.report("light", bad)
	return true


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
