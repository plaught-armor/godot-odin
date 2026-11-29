extends SceneTree

# Bag.area_light_place's bare area lights against what they lit, on a real renderer.
# example/build.sh runs it once per rendering method when a display is there. The view looks down
# on four white 4 by 4 floors at x = -9, -3, 3 and 9, each on a render layer of its own, under no
# ambient light, each lit only by the area light 1 unit above it that lights its layer alone. The
# one over -9 is an AreaLight3D node, the control.
# - The bare area light at the server's defaults, over -3, must light its floor as the node does.
# - The bare 4 by 4 one over 3, not normalized, must light its floor more out near the edge.
# - The bare 4 by 4 one over 9, normalized, must light its floor less in the middle than the one
#   over 3 does.
# A control floor left dark makes it print SKIP instead.

const Verdict: GDScript = preload("res://render_verdict.gd")

const FRAMES: int = 6
# Where world x and z land in a 640 by 480 view: an orthographic camera 20 units tall, looking
# down with -z up the screen.
const PIXELS_PER_UNIT: float = 24.0
const CONTROL_X: float = -9.0
# The floor points read, as offsets right of a floor's middle: the middle and near the edge.
const MIDDLE: float = 0.0
const EDGE: float = 1.8
var b: Bag
var frames: int = 0
var view: SubViewport


func _initialize() -> void:
	b = Bag.new()
	view = _view_3d()
	var xs: Array[float] = [CONTROL_X, -3.0, 3.0, 9.0]
	for k: int in xs.size():
		_floor(Vector3(xs[k], 0, 0), 1 << k)
	var control: AreaLight3D = AreaLight3D.new()
	control.area_range = 5.0
	control.light_cull_mask = 1
	control.look_at_from_position(
		Vector3(CONTROL_X, 1, 0),
		Vector3(CONTROL_X, 0, 0),
		Vector3(0, 0, -1),
	)
	view.add_child(control)
	get_root().add_child(view)
	b.area_light_place(view.world_3d.scenario)


# A 640 by 480 view from above, in a world of its own with no ambient light and a linear tonemap.
func _view_3d() -> SubViewport:
	var v: SubViewport = SubViewport.new()
	v.size = Vector2i(640, 480)
	v.world_3d = World3D.new()
	var env: Environment = Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0, 0, 0)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_DISABLED
	env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	v.world_3d.environment = env
	v.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	var cam: Camera3D = Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = 20.0
	cam.look_at_from_position(Vector3(0, 10, 0), Vector3.ZERO, Vector3(0, 0, -1))
	v.add_child(cam)
	return v


# A white 4 by 4 floor with no specular highlight, centered on `at`, on render layers `layers`.
func _floor(at: Vector3, layers: int) -> void:
	var mesh: PlaneMesh = PlaneMesh.new()
	mesh.size = Vector2(4, 4)
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.albedo_color = Color(1, 1, 1)
	mat.metallic_specular = 0.0
	mesh.material = mat
	var ground: MeshInstance3D = MeshInstance3D.new()
	ground.mesh = mesh
	ground.position = at
	ground.layers = layers
	view.add_child(ground)


func _process(_delta: float) -> bool:
	frames += 1
	if frames < FRAMES:
		return false
	var img: Image = view.get_texture().get_image()
	var lit: Array[float] = []
	for x: float in [CONTROL_X, -3.0, 3.0, 9.0]:
		lit.append_array([_at(img, x + MIDDLE), _at(img, x + EDGE)])
	if lit[0] < 0.05:
		b.area_light_done()
		print("area light render: SKIP no readback")
		return true
	var bad: int = 0
	if absf(lit[2] - lit[0]) > 0.03 or absf(lit[3] - lit[1]) > 0.03:
		print(
			"FAIL: area light at the defaults lit ",
			lit.slice(2, 4),
			" for the node's ",
			lit.slice(0, 2),
		)
		bad += 1
	if lit[5] - lit[3] < 0.05:
		print("FAIL: 4 by 4 area light lit ", lit[5], " near the edge against 1 by 1's ", lit[3])
		bad += 1
	if lit[4] - lit[6] < 0.05:
		print(
			"FAIL: normalized 4 by 4 area light lit ",
			lit[6],
			" in the middle against ",
			lit[4],
			" not normalized",
		)
		bad += 1
	b.area_light_done()
	Verdict.report("area light", bad)
	return true


# The red of `img` over world point (x, 0, 0).
func _at(img: Image, x: float) -> float:
	return img.get_pixel(int(320.0 + x * PIXELS_PER_UNIT), 240).r
