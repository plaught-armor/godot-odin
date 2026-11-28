extends SceneTree

# Bag.light_shadows_place's bare lights against the shadows they cast, on a real renderer.
# example/build.sh runs it once per rendering method when a display is there. Each view shows a
# white plane from above under no ambient light:
# - Under omni lights 1.5 units up, over occluders drawn into shadows only, 0.75 units up: one
#   casting shadows over a box must leave the plane black; one casting only from layer 2, over a
#   box on layer 1, must light it white; one casting from the faces turned away from it, over a
#   one-sided plane facing it, must light it white, except on the Mobile renderer, which ignores
#   that and leaves it black. One projecting a green texture must light the plane green, except on
#   the Compatibility renderer, which ignores projectors and lights it white.
# - In a view of its own, an omni light 1 unit up casting shadows in cube mode past a pole 2 units
#   off must cast one unbroken shadow, black 6 units off, where dual paraboloid mode splits it
#   along the plane across the light's Z axis and lights the middle.
# - In two views of their own, a directional light slanting down casting shadows out to 1000
#   units, its first split ending 20 units out, must shade the plane behind a pole 0.5 units
#   across below 0.5, in 2 splits and in 4. In the orthogonal mode a bare directional light starts
#   in, one map over 1000 units is too coarse for the pole, and the plane stays white. The second
#   blends its splits, which shows nowhere a readback can tell.
# A node-drawn control light that does not read back makes it print SKIP instead.

const Verdict: GDScript = preload("res://render_verdict.gd")

const FRAMES: int = 4
# Where world x and z land in a 640 by 480 view: an orthographic camera 20 units tall, looking
# down with -z up the screen.
const PIXELS_PER_UNIT: float = 24.0
var b: Bag
var frames: int = 0
var view: SubViewport
var omni_view: SubViewport
var split2_view: SubViewport
var split4_view: SubViewport
# The green texture the fourth omni light projects, held here: the server holds no reference to it.
var projector: ImageTexture


func _initialize() -> void:
	b = Bag.new()
	view = _view_3d()
	omni_view = _view_3d()
	split2_view = _view_3d()
	split4_view = _view_3d()
	_occluder(view, _box(Vector3(1, 0.05, 1)), Vector3(-6, 0.75, -4))
	_occluder(view, _box(Vector3(1, 0.05, 1)), Vector3(0, 0.75, -4))
	# A PlaneMesh has one side, facing up toward the light.
	var one_sided: PlaneMesh = PlaneMesh.new()
	one_sided.size = Vector2(1, 1)
	_occluder(view, one_sided, Vector3(6, 0.75, -4))
	_pole(omni_view, Vector3(0.3, 2, 0.3), Vector3(2, 0.5, 0))
	_pole(split2_view, Vector3(0.5, 2, 0.5), Vector3(0, 1, 0))
	_pole(split4_view, Vector3(0.5, 2, 0.5), Vector3(0, 1, 0))
	var green: Image = Image.create(4, 4, false, Image.FORMAT_RGBA8)
	green.fill(Color(0, 1, 0))
	projector = ImageTexture.create_from_image(green)
	# A node-drawn red light, the control: where it does not read back, nothing can be checked.
	var control: OmniLight3D = OmniLight3D.new()
	control.light_color = Color(1, 0, 0)
	control.light_energy = 4.0
	control.omni_range = 3.0
	control.position = Vector3(-6, 1.5, 4)
	view.add_child(control)
	for v: SubViewport in [view, omni_view, split2_view, split4_view]:
		get_root().add_child(v)
	b.light_shadows_place(
		view.world_3d.scenario,
		omni_view.world_3d.scenario,
		split2_view.world_3d.scenario,
		split4_view.world_3d.scenario,
		projector.get_rid(),
	)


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


func _box(size: Vector3) -> BoxMesh:
	var mesh: BoxMesh = BoxMesh.new()
	mesh.size = size
	return mesh


# Puts `mesh` in `v` at `pos`, drawn into shadows only, so the camera above does not see it.
func _occluder(v: SubViewport, mesh: Mesh, pos: Vector3) -> void:
	var inst: MeshInstance3D = MeshInstance3D.new()
	inst.mesh = mesh
	inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	inst.position = pos
	v.add_child(inst)


# Puts a box of `size` in `v` at `pos`, drawn and casting shadows.
func _pole(v: SubViewport, size: Vector3, pos: Vector3) -> void:
	var inst: MeshInstance3D = MeshInstance3D.new()
	inst.mesh = _box(size)
	inst.position = pos
	v.add_child(inst)


func _process(_delta: float) -> bool:
	frames += 1
	if frames < FRAMES:
		return false
	var img: Image = view.get_texture().get_image()
	if not _lit(_at(img, -6, 4), Color(1, 0, 0)):
		b.light_shadows_done()
		print("light shadows render: SKIP no readback")
		return true
	var omni: Image = omni_view.get_texture().get_image()
	var split2: Image = split2_view.get_texture().get_image()
	var split4: Image = split4_view.get_texture().get_image()
	var white: Color = Color(1, 1, 1)
	var black: Color = Color(0, 0, 0)
	var method: String = RenderingServer.get_current_rendering_method()
	var bad: int = 0
	bad += _check("light casting shadows", _at(img, -6, -4), black)
	bad += _check("light casting from layer 2 only", _at(img, 0, -4), white)
	var reversed: Color = black if method == "mobile" else white
	bad += _check("light casting from faces turned away", _at(img, 6, -4), reversed)
	var projected: Color = white if method == "gl_compatibility" else Color(0, 1, 0)
	bad += _check("light projecting green", _at(img, 6, 4), projected)
	bad += _check("omni light beside its shadow", _at(omni, 6, 3), white)
	bad += _check("omni light in cube shadow mode", _at(omni, 6, 0), black)
	bad += _check_shaded("directional light in 2 splits", _at(split2, 0, -0.85))
	bad += _check_shaded("directional light in 4 splits", _at(split4, 0, -0.85))
	b.light_shadows_done()
	Verdict.report("light shadows", bad)
	return true


# 0 if `got` is lit as `want`, else 1, printing what `what` lit.
func _check(what: String, got: Color, want: Color) -> int:
	if _lit(got, want):
		return 0
	print("FAIL: ", what, " lit ", got, " for ", want)
	return 1


# 0 if `got` is shaded below 0.5, else 1, printing what `what` lit. The Compatibility renderer
# shades a split shadow about 0.2 where Forward+ and Mobile draw it black.
func _check_shaded(what: String, got: Color) -> int:
	if got.v < 0.5:
		return 0
	print("FAIL: ", what, " lit ", got, " for below 0.5")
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
