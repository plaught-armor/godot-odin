extends SceneTree

# Bag.voxel_gi_place's bare voxel GIs against what they lit, on a real renderer. example/build.sh
# runs it once per rendering method when a display is there. Two views, since Forward+ draws at
# most 8 voxel GIs in one, look down on the same ten cells, in two columns of five. Each holds a
# white 4 by 4 floor and a red wall standing on its left edge, which a sideways sun lights on the
# side facing the floor. The sun lights no floor itself, so a floor shows only the red its cell's
# voxel GI bounces off the wall. Cell 9 of the first view holds a VoxelGI node, the
# control, baked on the first frame; Bag copies its data into a bare voxel GI in each other cell,
# cells 0 to 4 in the first view and 5 to 8 in the second, then tunes them:
# - The voxel GI at the node's defaults must light its floor as the node does.
# - Lower energy, dynamic range and propagation, higher biases and one bounce must each light it
#   less near the wall.
# - Interior, not blending into the black ambient light, must light it more near the wall.
# - A lower baked exposure must light it more near the wall.
# A control floor not lit red makes it print SKIP instead: only Forward+ draws voxel GI.

const Verdict: GDScript = preload("res://render_verdict.gd")

# Frames past the bake for the voxel GIs to take in the sun's light and settle.
const FRAMES: int = 14
const CELLS: int = 10
const CONTROL: int = 9
# The VoxelGI node's box, which Bag.voxel_gi_place copies for its bare voxel GIs.
const GI_SIZE: Vector3 = Vector3(5, 4, 5)
# The floor points read, as offsets right of a cell's middle: near the wall and away from it.
const NEAR: float = -1.0
const FAR: float = 1.5
# Each tuned voxel GI against the one at the node's defaults (cell 0), both read near the wall: the
# cell, whether it must be lighter or darker there, and by how much at least.
const TUNED: Array[Dictionary] = [
	{ "what": "energy 0.25", "cell": 1, "sign": -1.0, "by": 0.1 },
	{ "what": "dynamic range 0.2", "cell": 2, "sign": -1.0, "by": 0.06 },
	{ "what": "propagation 0", "cell": 3, "sign": -1.0, "by": 0.1 },
	{ "what": "bias 6", "cell": 4, "sign": -1.0, "by": 0.1 },
	{ "what": "normal bias 6", "cell": 5, "sign": -1.0, "by": 0.1 },
	{ "what": "one bounce", "cell": 6, "sign": -1.0, "by": 0.08 },
	{ "what": "interior", "cell": 7, "sign": 1.0, "by": 0.15 },
	{ "what": "baked exposure 0.5", "cell": 8, "sign": 1.0, "by": 0.1 },
]
var b: Bag
var frames: int = 0
# The first view, holding the control and cells 0 to 4, and the second, holding cells 5 to 8.
var views: Array[SubViewport] = []
# The first view's camera; the second's stands the same, so it reads both.
var cam: Camera3D
var control: VoxelGI


func _initialize() -> void:
	b = Bag.new()
	for k: int in 2:
		var eye: Camera3D = _camera()
		if k == 0:
			cam = eye
		var v: SubViewport = _view_3d(eye)
		var sun: DirectionalLight3D = DirectionalLight3D.new()
		sun.light_energy = 4.0
		sun.look_at_from_position(Vector3.ZERO, Vector3(-1, 0, 0), Vector3.UP)
		v.add_child(sun)
		for i: int in CELLS:
			_cell(v, _middle(i))
		get_root().add_child(v)
		views.append(v)
	control = VoxelGI.new()
	control.size = GI_SIZE
	control.position = _middle(CONTROL) + Vector3(0, 1.5, 0)
	views[0].add_child(control)


# A 640 by 480 view through `eye`, in a world of its own with no ambient light and a linear
# tonemap.
func _view_3d(eye: Camera3D) -> SubViewport:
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
	v.add_child(eye)
	return v


# A perspective camera 30 above the middle, looking down with -z up the screen: an orthogonal one
# shows no voxel GI. Its attributes let the baked exposure show.
func _camera() -> Camera3D:
	var eye: Camera3D = Camera3D.new()
	eye.fov = 55.0
	eye.attributes = CameraAttributesPractical.new()
	eye.look_at_from_position(Vector3(0, 30, 0), Vector3.ZERO, Vector3(0, 0, -1))
	return eye


# The middle of cell `i`'s floor: x = -4 for even `i` and 4 for odd, z = -12 + 6 * (i / 2), as
# Bag.voxel_gi_place stands its voxel GIs.
func _middle(i: int) -> Vector3:
	return Vector3(-4.0 if i % 2 == 0 else 4.0, 0, -12.0 + 6.0 * floorf(i / 2.0))


# A white 4 by 4 floor at `at` in `v`, with a red 0.4 by 2 by 4 wall standing on its left edge.
func _cell(v: SubViewport, at: Vector3) -> void:
	var floor_mesh: PlaneMesh = PlaneMesh.new()
	floor_mesh.size = Vector2(4, 4)
	floor_mesh.material = _matte(Color(1, 1, 1))
	var ground: MeshInstance3D = MeshInstance3D.new()
	ground.mesh = floor_mesh
	ground.position = at
	v.add_child(ground)
	var wall_mesh: BoxMesh = BoxMesh.new()
	wall_mesh.size = Vector3(0.4, 2, 4)
	wall_mesh.material = _matte(Color(1, 0, 0))
	var wall: MeshInstance3D = MeshInstance3D.new()
	wall.mesh = wall_mesh
	wall.position = at + Vector3(-1.8, 1, 0)
	v.add_child(wall)


# A material of `color` with no specular highlight.
func _matte(color: Color) -> StandardMaterial3D:
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.albedo_color = color
	mat.metallic_specular = 0.0
	return mat


func _process(_delta: float) -> bool:
	frames += 1
	if frames == 1:
		control.bake(views[0])
		b.voxel_gi_place(
			views[0].world_3d.scenario,
			views[1].world_3d.scenario,
			control.data.get_rid(),
		)
		return false
	if frames < FRAMES:
		return false
	var imgs: Array[Image] = [
		views[0].get_texture().get_image(),
		views[1].get_texture().get_image(),
	]
	if _red(imgs, CONTROL, NEAR) < 0.3:
		b.voxel_gi_done()
		print("voxel gi render: SKIP no voxel gi")
		return true
	var bad: int = 0
	for dx: float in [NEAR, FAR]:
		var got: float = _red(imgs, 0, dx)
		var want: float = _red(imgs, CONTROL, dx)
		if absf(got - want) > 0.05:
			print("FAIL: voxel GI at the defaults lit ", got, " at ", dx, " for the node's ", want)
			bad += 1
	for t: Dictionary in TUNED:
		var base: float = _red(imgs, 0, NEAR)
		var got: float = _red(imgs, t["cell"], NEAR)
		if (got - base) * t["sign"] < t["by"]:
			print("FAIL: voxel GI with ", t["what"], " lit ", got, " against ", base)
			bad += 1
	b.voxel_gi_done()
	Verdict.report("voxel gi", bad)
	return true


# The red over the floor of cell `i`, `dx` right of its middle, in the image of the view holding
# its voxel GI: the second of `imgs` for cells 5 to 8, else the first.
func _red(imgs: Array[Image], i: int, dx: float) -> float:
	var at: Vector2 = cam.unproject_position(_middle(i) + Vector3(dx, 0, 0))
	return imgs[1 if i >= 5 and i < CONTROL else 0].get_pixelv(Vector2i(at)).r
