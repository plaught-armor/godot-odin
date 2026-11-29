extends SceneTree

# Bag.camera_place's bare cameras against Camera3D nodes set up the same way, on a real renderer.
# example/build.sh runs it once per rendering method when a display is there. One world holds an
# unshaded red 2 by 2 by 2 box at the origin on layer 1, a green one at x = 4 on layer 2 and a
# white one lit by a light from the front at (1, 2.5, 0) on layer 1, which camera attributes'
# exposure dims where it leaves unshaded boxes as they are, on black. Each of Bag.CAMERAS setups has two 320 by 240 views of that world: one through a Camera3D
# node, one through a bare camera attached to the view, and the two must draw the same. Each setup
# must also draw other than setup 0, or its check proves nothing. A view through setup 0's node
# that shows no red where the red box stands makes it print SKIP instead.

const Verdict: GDScript = preload("res://render_verdict.gd")

const FRAMES: int = 6
const CAMERAS: int = 7
# The most two views of one setup may differ, in mean absolute difference per channel.
const SAME: float = 0.02
# The least a setup's view must differ from setup 0's.
const APART: float = 0.01
const WHAT: PackedStringArray = [
	"perspective",
	"orthogonal",
	"frustum",
	"cull mask",
	"environment",
	"vertical aspect",
	"camera attributes",
]
var b: Bag
var frames: int = 0
var world: World3D = World3D.new()
var env: Environment = Environment.new()
var attributes: CameraAttributesPractical = CameraAttributesPractical.new()
var nodes: Array[SubViewport] = []
var bares: Array[SubViewport] = []


func _initialize() -> void:
	b = Bag.new()
	var black: Environment = Environment.new()
	black.background_mode = Environment.BG_COLOR
	black.background_color = Color(0, 0, 0)
	black.ambient_light_source = Environment.AMBIENT_SOURCE_DISABLED
	black.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	world.environment = black
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0, 0, 1)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_DISABLED
	env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	attributes.exposure_multiplier = 0.3
	var rids: Array = []
	for i: int in CAMERAS:
		var node: SubViewport = _view()
		node.add_child(_camera(i))
		nodes.append(node)
		var bare: SubViewport = _view()
		bares.append(bare)
		rids.append(bare.get_viewport_rid())
	nodes[0].add_child(_box(Vector3(0, 0, 0), Color(1, 0, 0), 1))
	nodes[0].add_child(_box(Vector3(4, 0, 0), Color(0, 1, 0), 2))
	var lit: MeshInstance3D = _box(Vector3(1, 2.5, 0), Color(1, 1, 1), 1)
	(lit.mesh.material as StandardMaterial3D).shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
	nodes[0].add_child(lit)
	var sun: DirectionalLight3D = DirectionalLight3D.new()
	sun.rotation = Vector3(-0.3, 0, 0)
	nodes[0].add_child(sun)
	if not b.camera_place(rids, env.get_rid(), attributes.get_rid()):
		print("FAIL: camera_place took ", rids.size(), " viewports")
		print("camera render: FAIL")
		quit(1)


# A 320 by 240 view of the shared world.
func _view() -> SubViewport:
	var v: SubViewport = SubViewport.new()
	v.size = Vector2i(320, 240)
	v.world_3d = world
	v.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	get_root().add_child(v)
	return v


# A Camera3D node at (1, 0.5, 10) looking down -Z, set up as Bag.camera_place sets up camera `i`.
func _camera(i: int) -> Camera3D:
	var cam: Camera3D = Camera3D.new()
	cam.position = Vector3(1, 0.5, 10)
	cam.fov = 40.0
	cam.near = 0.1
	cam.far = 50.0
	if i == 1:
		cam.projection = Camera3D.PROJECTION_ORTHOGONAL
		cam.size = 6.0
	elif i == 2:
		cam.projection = Camera3D.PROJECTION_FRUSTUM
		cam.size = 2.0
		cam.frustum_offset = Vector2(1, 0)
		cam.near = 2.0
	elif i == 3:
		cam.cull_mask = 1 << 1
	elif i == 4:
		cam.environment = env
	elif i == 5:
		cam.keep_aspect = Camera3D.KEEP_WIDTH
	elif i == 6:
		cam.attributes = attributes
	return cam


# An unshaded 2 by 2 by 2 box of `color` at `at`, on the render layers `layers`.
func _box(at: Vector3, color: Color, layers: int) -> MeshInstance3D:
	var mesh: BoxMesh = BoxMesh.new()
	mesh.size = Vector3(2, 2, 2)
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.albedo_color = color
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mesh.material = mat
	var box: MeshInstance3D = MeshInstance3D.new()
	box.mesh = mesh
	box.position = at
	box.layers = layers
	return box


func _process(_delta: float) -> bool:
	frames += 1
	if frames < FRAMES:
		return false
	var first: Image = nodes[0].get_texture().get_image()
	# Where the red box's middle lands in setup 0's view: one unit left of the camera's axis, 9
	# units out, 40 degrees across 240 pixels.
	var red: Color = first.get_pixel(int(160.0 - 120.0 / (9.0 * tan(deg_to_rad(20.0)))), 120)
	if red.r < 0.5 or red.g > 0.1:
		b.camera_done()
		print("camera render: SKIP no readback")
		return true
	var bad: int = 0
	for i: int in CAMERAS:
		var node: Image = nodes[i].get_texture().get_image()
		var same: float = _diff(node, bares[i].get_texture().get_image())
		if same > SAME:
			print("FAIL: ", WHAT[i], " bare camera drew %.3f off its node" % same)
			bad += 1
		if i > 0 and _diff(node, first) < APART:
			print("FAIL: ", WHAT[i], " node drew as the perspective one")
			bad += 1
	b.camera_done()
	Verdict.report("camera", bad)
	return true


# The mean absolute difference per channel between `a` and `c`, over every fourth pixel each way.
func _diff(a: Image, c: Image) -> float:
	var sum: float = 0.0
	var n: int = 0
	for y: int in range(0, 240, 4):
		for x: int in range(0, 320, 4):
			var p: Color = a.get_pixel(x, y)
			var q: Color = c.get_pixel(x, y)
			sum += absf(p.r - q.r) + absf(p.g - q.g) + absf(p.b - q.b)
			n += 3
	return sum / n
