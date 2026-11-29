extends SceneTree

# Bag.occluder_place's bare occluders against what they hid, on a real renderer. example/build.sh
# runs it once per rendering method when a display is there. The view, with occlusion culling on,
# looks down on red 3 by 3 planes, one under each occluder, 2 below it:
# - The plane under a 4 by 4 occluder, which covers all of it, must be hidden.
# - The plane under the occluder given a 1 by 1 mesh after it, through a sub-slice, must show red.
# - The plane under the occluder given no mesh after it must show red.
# A 4 by 4 OccluderInstance3D node, the control, that does not hide its plane makes it print SKIP
# instead, as does a red plane with nothing over it that does not show red.

const Verdict: GDScript = preload("res://render_verdict.gd")

# Past the 9 frames the server waits, with an instance covered, before it hides it, which keeps
# its jittered occlusion from flickering.
const FRAMES: int = 16
# Where world x and z land in a 640 by 480 view: an orthographic camera 20 units tall, looking
# down with -z up the screen.
const PIXELS_PER_UNIT: float = 24.0
const RED: Color = Color(1, 0, 0)
const BLACK: Color = Color(0, 0, 0)
var b: Bag
var frames: int = 0
var view: SubViewport


func _initialize() -> void:
	b = Bag.new()
	view = _view_3d()
	for p: Vector2 in [Vector2(-6, 0), Vector2(0, 0), Vector2(6, 0), Vector2(0, -6), Vector2(6, -6)]:
		_plane(view, p)
	var quad: QuadOccluder3D = QuadOccluder3D.new()
	quad.size = Vector2(4, 4)
	var control: OccluderInstance3D = OccluderInstance3D.new()
	control.occluder = quad
	control.rotation_degrees = Vector3(-90, 0, 0)
	control.position = Vector3(0, 2, -6)
	view.add_child(control)
	get_root().add_child(view)
	b.occluder_place(view.world_3d.scenario)


# A 640 by 480 view from above with occlusion culling on, in a world of its own with no ambient
# light and a linear tonemap.
func _view_3d() -> SubViewport:
	var v: SubViewport = SubViewport.new()
	v.size = Vector2i(640, 480)
	v.use_occlusion_culling = true
	v.world_3d = World3D.new()
	var env: Environment = Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = BLACK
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


# An unshaded red 3 by 3 plane in `v`, centered on world point (at.x, 0, at.y).
func _plane(v: SubViewport, at: Vector2) -> void:
	var mesh: PlaneMesh = PlaneMesh.new()
	mesh.size = Vector2(3, 3)
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.albedo_color = RED
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mesh.material = mat
	var plane: MeshInstance3D = MeshInstance3D.new()
	plane.mesh = mesh
	plane.position = Vector3(at.x, 0, at.y)
	v.add_child(plane)


func _process(_delta: float) -> bool:
	frames += 1
	if frames < FRAMES:
		return false
	var img: Image = view.get_texture().get_image()
	if not _lit(_at(img, 6, -6), RED) or not _lit(_at(img, 0, -6), BLACK):
		b.occluder_done()
		print("occluder render: SKIP no occlusion culling")
		return true
	var bad: int = 0
	bad += _check("plane under a 4 by 4 occluder", _at(img, -6, 0), BLACK)
	bad += _check("plane under a 1 by 1 occluder", _at(img, 0, 0), RED)
	bad += _check("plane under an occluder with no mesh", _at(img, 6, 0), RED)
	b.occluder_done()
	Verdict.report("occluder", bad)
	return true


# 0 if `got` is lit as `want`, else 1, printing what `what` showed.
func _check(what: String, got: Color, want: Color) -> int:
	if _lit(got, want):
		return 0
	print("FAIL: ", what, " showed ", got, " for ", want)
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
