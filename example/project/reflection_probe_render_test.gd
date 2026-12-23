extends SceneTree

# Bag.reflection_probe_place's bare reflection probes against what they reflected, on a real
# renderer. example/build.sh runs it once per rendering method when a display is there. Each view
# looks down on 3 by 3 planes, one under each probe, since the Mobile renderer reflects at most 8
# probes on one plane. Most planes are mirrors under a red unshaded ceiling that faces down from
# 4 up, so a mirror that reflects its probe shows red. In the main view, with a black background:
# - The plain probe must reflect full red, and the one at intensity 0.25 a dimmer red.
# - The probe that captures layer 1 only, under a ceiling on layer 2, the probe that lends its
#   reflection to no layer, the probe whose 1 by 1 by 1 box misses its plane and the probe that
#   captures from above its ceiling must each reflect black.
# - Of two probes in boxes 4 tall, the one that captures out to 10 must reflect the ceiling past its
#   box, and the other black.
# - The probe that blends over 3 must reflect red at its middle and a dimmer red than the plain probe
#   1.2 off it.
# - Under a red ceiling that covers only the right part of the cell, from 0.25 right of the middle,
#   the probe with no box projection must reflect black 1 to either side of the middle, since every
#   point of its mirror reflects what lies straight above the probe. The probe that projects onto
#   its box must reflect red on one side and black on the other. The renderer takes each pixel's
#   view direction from the camera's position even for an orthographic camera, so a mirror x from
#   the middle of the view reflects tilted by about x / 30; these two cells sit next to the middle,
#   where that tilt is too small to reach the ceiling.
# - Two rough planes under probes with blue ambient light must show blue, the one at energy 0.25 a
#   dimmer blue.
# - Of two probes whose ceilings turn blue after they first capture, the one that updates once must
#   still reflect red, and the one that updates always blue.
# In the view with a green background, the plain probe must reflect green and the interior one no
# green background; under a ceiling whose coarse LOD is one empty triangle, the probe at LOD
# threshold 1e6 must reflect green and the plain one red. In the view lit from below, of two mirrors
# under a lit white ceiling, the mirror that casts its shadow onto it reflects it dark only from the
# probe that captures shadows.
# A ReflectionProbe node, the control, that does not reflect makes it print SKIP instead, as on the
# Compatibility renderer, where a probe in a SubViewport reflects black.

const Verdict: GDScript = preload("res://render_verdict.gd")

const FRAMES: int = 14
# The frame the once and always probes' ceilings turn blue, after both have captured.
const TURN_FRAME: int = 6
# Where world x and z land in a 640 by 480 view: an orthographic camera 20 units tall, looking
# down with -z up the screen.
const PIXELS_PER_UNIT: float = 24.0
const RED: Color = Color(1, 0, 0)
const BLUE: Color = Color(0, 0, 1)
const BLACK: Color = Color(0, 0, 0)
const BOX: Vector3 = Vector3(3.8, 10, 3.8)
var b: Bag
var frames: int = 0
var view: SubViewport
var green: SubViewport
var lit: SubViewport
# The ceilings of the once and always probes, which turn blue at TURN_FRAME.
var turning: Array[StandardMaterial3D] = []


func _initialize() -> void:
	b = Bag.new()
	view = _view_3d(BLACK)
	green = _view_3d(Color(0, 0.5, 0))
	lit = _view_3d(BLACK)
	for p: Vector2 in [
		Vector2(-10, -6),
		Vector2(-6, -6),
		Vector2(2, -6),
		Vector2(-10, -2),
		Vector2(-6, -2),
		Vector2(-2, -2),
		Vector2(2, -2),
		Vector2(6, -2),
		Vector2(6, 2),
	]:
		_mirror(view, p)
		_ceiling(view, p, RED)
	_mirror(view, Vector2(-2, -6))
	_ceiling(view, Vector2(-2, -6), RED, 2)
	_rough(view, Vector2(6, -6))
	_rough(view, Vector2(10, -6))
	for p: Vector2 in [Vector2(-2, 2), Vector2(2, 2)]:
		_mirror(view, p)
		_ceiling(view, p, RED, 1, 1.25, 0.875)
	for p: Vector2 in [Vector2(-6, 2), Vector2(-10, 2)]:
		_mirror(view, p)
		turning.append(_ceiling(view, p, RED))
	var control: ReflectionProbe = ReflectionProbe.new()
	control.size = BOX
	# A node probe that updates once has not captured by FRAMES.
	control.update_mode = ReflectionProbe.UPDATE_ALWAYS
	control.position = Vector3(6, 2, 2)
	view.add_child(control)
	for x: float in [-6.0, -2.0, 2.0, 6.0]:
		_mirror(green, Vector2(x, 0))
	_lod_ceiling(green, Vector2(2, 0))
	_lod_ceiling(green, Vector2(6, 0))
	_lit_world()
	b.reflection_probe_place(view.world_3d.scenario, green.world_3d.scenario, lit.world_3d.scenario)


# A 640 by 480 view from 30 above, in a world of its own with background `bg`, no ambient light, no
# reflected light and a linear tonemap.
func _view_3d(bg: Color) -> SubViewport:
	var v: SubViewport = SubViewport.new()
	v.size = Vector2i(640, 480)
	v.world_3d = World3D.new()
	var env: Environment = Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = bg
	env.ambient_light_source = Environment.AMBIENT_SOURCE_DISABLED
	env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	v.world_3d.environment = env
	v.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	var cam: Camera3D = Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = 20.0
	cam.far = 100.0
	cam.look_at_from_position(Vector3(0, 30, 0), Vector3.ZERO, Vector3(0, 0, -1))
	v.add_child(cam)
	get_root().add_child(v)
	return v


# The lit view's two mirrors at x = -4 and 4, under lit white ceilings, with a light pointing up
# from below that casts shadows.
func _lit_world() -> void:
	var sun: DirectionalLight3D = DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(90, 0, 0)
	sun.shadow_enabled = true
	lit.add_child(sun)
	for x: float in [-4.0, 4.0]:
		_mirror(lit, Vector2(x, 0))
		var mesh: PlaneMesh = PlaneMesh.new()
		mesh.size = Vector2(3, 3)
		mesh.flip_faces = true
		var mat: StandardMaterial3D = StandardMaterial3D.new()
		mat.roughness = 1.0
		mesh.material = mat
		var ceiling: MeshInstance3D = MeshInstance3D.new()
		ceiling.mesh = mesh
		ceiling.position = Vector3(x, 4, 0)
		lit.add_child(ceiling)


# A 3 by 3 plane in `v` centered on world point (at.x, 0, at.y), with material `mat`, casting
# shadows from both faces.
func _plane(v: SubViewport, at: Vector2, mat: StandardMaterial3D) -> void:
	var mesh: PlaneMesh = PlaneMesh.new()
	mesh.size = Vector2(3, 3)
	mesh.material = mat
	var plane: MeshInstance3D = MeshInstance3D.new()
	plane.mesh = mesh
	plane.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_DOUBLE_SIDED
	plane.position = Vector3(at.x, 0, at.y)
	v.add_child(plane)


# A white mirror plane at `at`.
func _mirror(v: SubViewport, at: Vector2) -> void:
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.metallic = 1.0
	mat.roughness = 0.0
	_plane(v, at, mat)


# A rough white plane at `at`, with no specular.
func _rough(v: SubViewport, at: Vector2) -> void:
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.roughness = 1.0
	mat.metallic_specular = 0.0
	_plane(v, at, mat)


# An unshaded quad `w` wide in x and 3 deep, of color `c` on render layer `layer`, facing down from
# 4 above (at.x + dx, at.y), so the camera above does not see it. Returns its material.
func _ceiling(
	v: SubViewport,
	at: Vector2,
	c: Color,
	layer: int = 1,
	w: float = 3.0,
	dx: float = 0.0,
) -> StandardMaterial3D:
	var mesh: PlaneMesh = PlaneMesh.new()
	mesh.size = Vector2(w, 3)
	mesh.flip_faces = true
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.albedo_color = c
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mesh.material = mat
	var ceiling: MeshInstance3D = MeshInstance3D.new()
	ceiling.mesh = mesh
	ceiling.layers = layer
	ceiling.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ceiling.position = Vector3(at.x + dx, 4, at.y)
	v.add_child(ceiling)
	return mat


# A red unshaded 3 by 3 quad facing down from 4 above (at.x, at.y), whose one LOD, for edge length
# 1, is a single empty triangle.
func _lod_ceiling(v: SubViewport, at: Vector2) -> void:
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array(
		[Vector3(-1.5, 0, -1.5), Vector3(1.5, 0, -1.5), Vector3(1.5, 0, 1.5), Vector3(-1.5, 0, 1.5)],
	)
	arrays[Mesh.ARRAY_NORMAL] = PackedVector3Array(
		[Vector3.DOWN, Vector3.DOWN, Vector3.DOWN, Vector3.DOWN],
	)
	arrays[Mesh.ARRAY_INDEX] = PackedInt32Array([0, 1, 2, 0, 2, 3])
	var mesh: ArrayMesh = ArrayMesh.new()
	mesh.add_surface_from_arrays(
		Mesh.PRIMITIVE_TRIANGLES,
		arrays,
		[],
		{ 1.0: PackedInt32Array([0, 0, 0]) },
	)
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.albedo_color = RED
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	# The triangles wind to face up; culling their fronts shows them only from below.
	mat.cull_mode = BaseMaterial3D.CULL_FRONT
	mesh.surface_set_material(0, mat)
	var ceiling: MeshInstance3D = MeshInstance3D.new()
	ceiling.mesh = mesh
	ceiling.position = Vector3(at.x, 4, at.y)
	v.add_child(ceiling)


func _process(_delta: float) -> bool:
	frames += 1
	if frames == TURN_FRAME:
		for m: StandardMaterial3D in turning:
			m.albedo_color = BLUE
	if frames < FRAMES:
		return false
	var img: Image = view.get_texture().get_image()
	if not _lit(_at(img, 6, 2), RED):
		b.reflection_probe_done()
		print("reflection probe render: SKIP no probes")
		return true
	var bad: int = _check_main(img)
	var g: Image = green.get_texture().get_image()
	bad += _check("plain probe on green", _at(g, -6, 0), Color(0, 1, 0))
	var interior: Color = _at(g, -2, 0)
	if interior.r < 0.1:
		print("FAIL: interior probe reflected ", interior, ", the green background")
		bad += 1
	bad += _check("probe at LOD threshold 1e6", _at(g, 2, 0), Color(0, 1, 0))
	bad += _check("probe at the default LOD threshold", _at(g, 6, 0), RED)
	var l: Image = lit.get_texture().get_image()
	bad += _check("probe with no shadows", _at(l, -4, 0), Color(1, 1, 1))
	bad += _check("probe with shadows", _at(l, 4, 0), BLACK)
	b.reflection_probe_done()
	Verdict.report("reflection probe", bad)
	return true


# The main view's checks; returns how many failed.
func _check_main(img: Image) -> int:
	var bad: int = 0
	var full: Color = _at(img, -10, -6)
	bad += _check("plain probe", full, RED)
	if full.r < 0.9:
		print("FAIL: plain probe reflected ", full, ", not full red")
		bad += 1
	var dim: Color = _at(img, -6, -6)
	bad += _check("probe at intensity 0.25", dim, RED)
	if dim.r > 0.85:
		print("FAIL: probe at intensity 0.25 reflected ", dim, ", not a dimmer red")
		bad += 1
	bad += _check("probe capturing layer 1 only", _at(img, -2, -6), BLACK)
	bad += _check("probe lending to no layer", _at(img, 2, -6), BLACK)
	var ambient: Color = _at(img, 6, -6)
	bad += _check("blue ambient", ambient, BLUE)
	var ambient_dim: Color = _at(img, 10, -6)
	bad += _check("blue ambient at energy 0.25", ambient_dim, BLUE)
	if ambient_dim.b > ambient.b * 0.8:
		print(
			"FAIL: blue ambient at energy 0.25 showed ",
			ambient_dim,
			", not dimmer than ",
			ambient,
		)
		bad += 1
	bad += _check("probe in a box missing its plane", _at(img, -10, -2), BLACK)
	bad += _check("probe capturing from above its ceiling", _at(img, -6, -2), BLACK)
	bad += _check("probe in a short box", _at(img, -2, -2), BLACK)
	bad += _check("probe in a short box capturing out to 10", _at(img, 2, -2), RED)
	bad += _check("probe blending over 3", _at(img, 6, -2), RED)
	var edge: Color = _at(img, 7.2, -2)
	var plain_edge: Color = _at(img, -8.8, -6)
	if edge.r > plain_edge.r * 0.8:
		print(
			"FAIL: probe blending over 3 reflected ",
			edge,
			" 1.2 off its middle, not dimmer than ",
			plain_edge,
		)
		bad += 1
	bad += _check("probe with no box projection, left", _at(img, -3, 2), BLACK)
	bad += _check("probe with no box projection, right", _at(img, -1, 2), BLACK)
	var left: Color = _at(img, 1, 2)
	var right: Color = _at(img, 3, 2)
	if maxf(left.r, right.r) < 0.3 or minf(left.r, right.r) > 0.05:
		print(
			"FAIL: probe projecting onto its box reflected ",
			left,
			" and ",
			right,
			" 1 to either side, not red on one side only",
		)
		bad += 1
	bad += _check("probe updating once", _at(img, -6, 2), RED)
	bad += _check("probe updating always", _at(img, -10, 2), BLUE)
	return bad


# 0 if `got` is lit as `want`, else 1, printing what `what` reflected.
func _check(what: String, got: Color, want: Color) -> int:
	if _lit(got, want):
		return 0
	print("FAIL: ", what, " reflected ", got, " for ", want)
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
