extends SceneTree

# Bag.lightmap_probe_place's bare lightmap probes against what they lit, on a real renderer.
# example/build.sh runs it once per rendering method when a display is there. The view shows white
# 2 by 2 by 2 boxes with dynamic global illumination from above, at x = -6, -2, 2 and 6, under no
# light and no ambient light, so all they show is the light the lightmaps' probes give them.
# - The box at -6, under one red lightmap's probe bounds, must show red.
# - The box at -2, under no lightmap's probe bounds, must show nothing.
# - The box at 2, under a red lightmap's and an interior blue one's, must show blue alone.
# - The box at 6, under a red lightmap's and an exterior blue one's, must show both.
# An unshaded red box drawn by a node, the control, that does not read back makes it print SKIP
# instead.

const Verdict: GDScript = preload("res://render_verdict.gd")

const FRAMES: int = 6
# Where world x and z land in a 640 by 480 view: an orthographic camera 20 units tall, looking
# down with -z up the screen.
const PIXELS_PER_UNIT: float = 24.0
# The control's z, above the row of boxes.
const CONTROL_Z: float = -5.0
var b: Bag
var frames: int = 0
var view: SubViewport


func _initialize() -> void:
	b = Bag.new()
	view = _view_3d()
	var control: MeshInstance3D = _box(Vector3(0, 0, CONTROL_Z))
	var red: StandardMaterial3D = StandardMaterial3D.new()
	red.albedo_color = Color(1, 0, 0)
	red.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	control.material_override = red
	for x: float in [-6.0, -2.0, 2.0, 6.0]:
		_box(Vector3(x, 0, 0))
	get_root().add_child(view)
	b.lightmap_probe_place(view.world_3d.scenario)


# A 640 by 480 view from above, in a world of its own with no ambient light.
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
	return v


# A white 2 by 2 by 2 box in the view, centered on `at`, that takes dynamic global illumination, as
# lightmap probes need.
func _box(at: Vector3) -> MeshInstance3D:
	var mesh: BoxMesh = BoxMesh.new()
	mesh.size = Vector3(2, 2, 2)
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.albedo_color = Color(1, 1, 1)
	mat.roughness = 1.0
	mat.metallic_specular = 0.0
	mesh.material = mat
	var box: MeshInstance3D = MeshInstance3D.new()
	box.mesh = mesh
	box.position = at
	box.gi_mode = GeometryInstance3D.GI_MODE_DYNAMIC
	view.add_child(box)
	return box


func _process(_delta: float) -> bool:
	frames += 1
	if frames < FRAMES:
		return false
	var img: Image = view.get_texture().get_image()
	if not _lit(_at(img, 0, CONTROL_Z), Color(1, 0, 0)):
		b.lightmap_probe_done()
		print("lightmap probe render: SKIP no readback")
		return true
	var bad: int = 0
	bad += _check("box under red probes", _at(img, -6, 0), Color(1, 0, 0))
	bad += _check("box under no probe bounds", _at(img, -2, 0), Color(0, 0, 0))
	bad += _check("box under interior blue probes", _at(img, 2, 0), Color(0, 0, 1))
	bad += _check("box under red and blue probes", _at(img, 6, 0), Color(1, 0, 1))
	b.lightmap_probe_done()
	Verdict.report("lightmap probe", bad)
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
# 0.1, each it lacks below 0.05.
func _lit(got: Color, want: Color) -> bool:
	for c: int in 3:
		var g: float = [got.r, got.g, got.b][c]
		var w: float = [want.r, want.g, want.b][c]
		if (w > 0.5 and g < 0.1) or (w < 0.5 and g > 0.05):
			return false
	return true
