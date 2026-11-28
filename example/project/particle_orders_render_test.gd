extends SceneTree

# Bag.particle_orders_place's bare emitters against how they drew their particles, on a real
# renderer. example/build.sh runs it once per rendering method when a display is there. Seen from
# above over a black background:
# - About 1.5 seconds in, three emitters draw a red unshaded bar 2 units long along its y and 0.3 across, creeping right,
#   turned 90 degrees by the process material's angle, which a ParticleProcessMaterial keeps in
#   CUSTOM.x. Unaligned, the bar points at the camera and shows as a square. Aligned y to its
#   velocity, the first must lie along x. As a local billboard keeping x, the second must turn y
#   up the screen, along -z. As a z billboard turned by no CUSTOM channel, the third must stand up
#   the screen too, where the default x channel would turn it by the angle to lie along x.
# - Four emitters each draw two overlapping cubes, under an alpha-blended material that writes no
#   depth, so the one drawn last shows. Each rises toward the camera at 1 unit a second and turns
#   from red to green halfway through its 2-second life; the first is emitted at once and the
#   second a second later. About 1.5 seconds in the first is the older, green and higher, and the
#   second is red: drawn by index, the second must show, red; by lifetime, oldest first, red; by
#   reverse lifetime, newest first, green; by view depth, farthest first, the nearer, green.
# - About 2.5 seconds in the first has been emitted again, red, and the second is the older,
#   green: drawn by index, the second must show, green, but by lifetime still the newer, red.
# A node-drawn control system that does not read back makes it print SKIP instead.

const Verdict: GDScript = preload("res://render_verdict.gd")

# When the early and the late checks come, in milliseconds after the emitters are made.
const EARLY_MS: int = 1500
const LATE_MS: int = 2500
# Where world x and z land in the 640 by 480 view: an orthographic camera 20 units tall, looking
# down with -z up the screen.
const PIXELS_PER_UNIT: float = 24.0
# How far from a bar's middle its ends are read, in units: inside its half length of 1, well
# outside its half width of 0.15.
const BAR_READ: float = 0.7
var b: Bag
var view: SubViewport
# The meshes and process materials the bare systems draw and run, held here: the server holds no
# reference to them.
var bar: BoxMesh
var cube: BoxMesh
var red_box: BoxMesh
var turned: ParticleProcessMaterial
var rising: ParticleProcessMaterial
var started_ms: int = 0
var early_done: bool = false
var running_bad: int = 0


func _initialize() -> void:
	b = Bag.new()
	view = SubViewport.new()
	view.size = Vector2i(640, 480)
	view.world_3d = World3D.new()
	var env: Environment = Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0, 0, 0)
	view.world_3d.environment = env
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	var cam: Camera3D = Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = 20.0
	cam.look_at_from_position(Vector3(0, 10, 0), Vector3.ZERO, Vector3(0, 0, -1))
	view.add_child(cam)
	# Creeping right, slow enough to stay put, turned 90 degrees.
	turned = _still()
	turned.direction = Vector3(1, 0, 0)
	turned.spread = 0.0
	turned.initial_velocity_min = 0.01
	turned.initial_velocity_max = 0.01
	turned.angle_min = 90.0
	turned.angle_max = 90.0
	# Rising toward the camera, red for the first half of the life and green for the second.
	rising = _still()
	rising.direction = Vector3(0, 1, 0)
	rising.spread = 0.0
	rising.initial_velocity_min = 1.0
	rising.initial_velocity_max = 1.0
	var ramp: Gradient = Gradient.new()
	ramp.interpolation_mode = Gradient.GRADIENT_INTERPOLATE_CONSTANT
	ramp.offsets = PackedFloat32Array([0.0, 0.5])
	ramp.colors = PackedColorArray([Color(1, 0, 0), Color(0, 1, 0)])
	var ramp_tex: GradientTexture1D = GradientTexture1D.new()
	ramp_tex.gradient = ramp
	rising.color_ramp = ramp_tex
	var red: StandardMaterial3D = StandardMaterial3D.new()
	red.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	red.albedo_color = Color(1, 0, 0)
	bar = BoxMesh.new()
	bar.size = Vector3(0.3, 2, 0.3)
	bar.material = red
	red_box = BoxMesh.new()
	red_box.material = red
	var blended: StandardMaterial3D = StandardMaterial3D.new()
	blended.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	blended.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	blended.vertex_color_use_as_albedo = true
	cube = BoxMesh.new()
	cube.size = Vector3(0.6, 0.6, 0.6)
	cube.material = blended
	# A node-drawn system, the control: where it does not read back, nothing can be checked.
	var control: GPUParticles3D = GPUParticles3D.new()
	control.process_material = _still()
	control.draw_pass_1 = red_box
	control.amount = 4
	control.lifetime = 100.0
	control.position = Vector3(8, 0.5, 6)
	view.add_child(control)
	get_root().add_child(view)
	b.particle_orders_place(
		view.world_3d.scenario,
		turned.get_rid(),
		rising.get_rid(),
		bar.get_rid(),
		cube.get_rid(),
	)
	started_ms = Time.get_ticks_msec()


func _process(_delta: float) -> bool:
	var since: int = Time.get_ticks_msec() - started_ms
	if not early_done:
		if since < EARLY_MS:
			return false
		var img: Image = view.get_texture().get_image()
		if not _lit(_at(img, 8, 6), Color(1, 0, 0)):
			b.particle_orders_done()
			print("particle orders render: SKIP no readback")
			return true
		running_bad += _check_bar("emitter aligned y to velocity", img, -8, true)
		running_bad += _check_bar("local billboard keeping x", img, -2, false)
		running_bad += _check_bar("z billboard turned by no channel", img, 4, false)
		running_bad += _check("drawn by index, at first", _at(img, -9, 2), Color(1, 0, 0))
		running_bad += _check("drawn by lifetime, at first", _at(img, -4, 2), Color(1, 0, 0))
		running_bad += _check("drawn by reverse lifetime", _at(img, 1, 2), Color(0, 1, 0))
		running_bad += _check("drawn by view depth", _at(img, 6, 2), Color(0, 1, 0))
		early_done = true
		return false
	if since < LATE_MS:
		return false
	var img: Image = view.get_texture().get_image()
	var bad: int = running_bad
	bad += _check("drawn by index, later", _at(img, -9, 2), Color(0, 1, 0))
	bad += _check("drawn by lifetime, later", _at(img, -4, 2), Color(1, 0, 0))
	b.particle_orders_done()
	Verdict.report("particle orders", bad)
	return true


# How many of the reads of the bar at (x, -6) went wrong: its middle must be red, and BAR_READ
# units right of it red if it lies `along_x` and black if not, and as far up the screen the other
# way round.
func _check_bar(what: String, img: Image, x: float, along_x: bool) -> int:
	var black: Color = Color(0, 0, 0)
	var red: Color = Color(1, 0, 0)
	var bad: int = _check(what + ", its middle", _at(img, x, -6), red)
	bad += _check(what + ", right", _at(img, x + BAR_READ, -6), red if along_x else black)
	bad += _check(what + ", up", _at(img, x, -6 - BAR_READ), black if along_x else red)
	return bad


# A process material emitting still particles, with no gravity.
func _still() -> ParticleProcessMaterial:
	var mat: ParticleProcessMaterial = ParticleProcessMaterial.new()
	mat.gravity = Vector3.ZERO
	mat.initial_velocity_min = 0.0
	mat.initial_velocity_max = 0.0
	return mat


# 0 if `got` is lit as `want`, else 1, printing what `what` drew.
func _check(what: String, got: Color, want: Color) -> int:
	if _lit(got, want):
		return 0
	print("FAIL: ", what, " drew ", got, " for ", want)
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
