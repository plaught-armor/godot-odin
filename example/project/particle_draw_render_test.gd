extends SceneTree

# Bag.particle_draw_place's bare emitters against what they drew, on a real renderer.
# example/build.sh runs it once per rendering method when a display is there. Three emitters each
# emit one unshaded particle over a black background, seen from above: the first two still, drawing
# a red box 1 unit wide, the third moving right at 4 units a second, drawing a red trail mesh, a
# tube 1 unit long and wide.
# - At first, the first emitter must draw red over itself, and nothing must lie 0.75 units right of
#   the second.
# - Once Bag.particle_draw_change has swapped the first's mesh for a green box 2 units wide, given
#   the second a second draw pass drawing that box, and turned on the third's trails, 1 second
#   long, the first must draw green over itself, the second green 0.75 units right of itself, and,
#   on a renderer with trails, the third's tube must stretch over 2.5 to 4.5 units of its path:
#   the 4 units its particle covers in a second, less the rounding of the tube's ends. Bind poses
#   that put the tube's sections in the wrong places stretch it past 5.
# A node-drawn control system that does not read back makes it print SKIP instead.

const Verdict: GDScript = preload("res://render_verdict.gd")

# How long the emitters run before the change, and how long after it the checks come, in
# milliseconds.
const RUN_MS: int = 300
const CHANGE_WAIT_MS: int = 1000
# Where world x and z land in the 640 by 480 view: an orthographic camera 20 units tall, looking
# down with -z up the screen.
const PIXELS_PER_UNIT: float = 24.0
var b: Bag
var view: SubViewport
# The meshes the bare systems draw, held here: the server holds no reference to them.
var big_box: BoxMesh
var tube: TubeTrailMesh
# The moving systems' process material, held here for the same reason.
var moving: ParticleProcessMaterial
var started_ms: int = 0
var changed_ms: int = -1
var running_bad: int = 0
# The Compatibility renderer has no trails, and warns when a material, bind poses or a system asks
# for them, so there the third emitter draws its tube untrailed and goes unchecked.
var trails: bool = RenderingServer.get_current_rendering_method() != "gl_compatibility"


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
	# Particles emitted still from a point, and ones sent right at 4 units a second, with no
	# gravity.
	var still: ParticleProcessMaterial = ParticleProcessMaterial.new()
	still.gravity = Vector3.ZERO
	still.initial_velocity_min = 0.0
	still.initial_velocity_max = 0.0
	moving = ParticleProcessMaterial.new()
	moving.gravity = Vector3.ZERO
	moving.direction = Vector3(1, 0, 0)
	moving.spread = 0.0
	moving.initial_velocity_min = 4.0
	moving.initial_velocity_max = 4.0
	# Each particle's Y along its path, as a trail mesh, built along Y, needs to follow it.
	moving.particle_flag_align_y = true
	var box: BoxMesh = BoxMesh.new()
	box.material = _unshaded(Color(1, 0, 0), false)
	big_box = BoxMesh.new()
	big_box.size = Vector3(2, 2, 2)
	big_box.material = _unshaded(Color(0, 1, 0), false)
	tube = TubeTrailMesh.new()
	tube.material = _unshaded(Color(1, 0, 0), trails)
	# A node-drawn system, the control: where it does not read back, nothing can be checked.
	var control: GPUParticles3D = GPUParticles3D.new()
	control.process_material = still
	control.draw_pass_1 = box
	control.amount = 4
	control.lifetime = 100.0
	control.position = Vector3(6, 0.5, -6)
	view.add_child(control)
	get_root().add_child(view)
	b.particle_draw_place(
		view.world_3d.scenario,
		still.get_rid(),
		moving.get_rid(),
		box.get_rid(),
		tube.get_rid(),
		trails,
	)
	started_ms = Time.get_ticks_msec()


func _process(_delta: float) -> bool:
	var now: int = Time.get_ticks_msec()
	if changed_ms < 0:
		if now - started_ms < RUN_MS:
			return false
		var img: Image = view.get_texture().get_image()
		if not _lit(_at(img, 6, -6), Color(1, 0, 0)):
			b.particle_draw_done()
			print("particle draw render: SKIP no readback")
			return true
		running_bad += _check("first emitter, its red box", _at(img, -6, -6), Color(1, 0, 0))
		running_bad += _check(
			"second emitter, right of its box",
			_at(img, -5.25, -2),
			Color(0, 0, 0),
		)
		b.particle_draw_change(big_box.get_rid(), trails)
		changed_ms = now
		return false
	if now - changed_ms < CHANGE_WAIT_MS:
		return false
	var img: Image = view.get_texture().get_image()
	var bad: int = running_bad
	bad += _check("first emitter, its mesh swapped", _at(img, -6, -6), Color(0, 1, 0))
	bad += _check("second emitter, its second pass", _at(img, -5.25, -2), Color(0, 1, 0))
	if not trails:
		print("particle draw render: no trails on the Compatibility renderer, not checked")
	else:
		bad += _check_span("third emitter's tube, trailing", _red_span(img, 2), 2.5, 4.5)
	b.particle_draw_done()
	Verdict.report("particle draw", bad)
	return true


# An unshaded material of `color`, set up for trails when `trails`.
func _unshaded(color: Color, trails: bool) -> StandardMaterial3D:
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = color
	mat.use_particle_trails = trails
	return mat


# 0 if `got` is lit as `want`, else 1, printing what `what` drew.
func _check(what: String, got: Color, want: Color) -> int:
	if _lit(got, want):
		return 0
	print("FAIL: ", what, " drew ", got, " for ", want)
	return 1


# 0 if `got` lies in [`lo`, `hi`], else 1, printing what `what` spanned. NaN fails.
func _check_span(what: String, got: float, lo: float, hi: float) -> int:
	if got >= lo and got <= hi:
		return 0
	print("FAIL: ", what, " spans ", got, " units, not in [", lo, ", ", hi, "]")
	return 1


# The pixel of `img` over world point (x, 0, z).
func _at(img: Image, x: float, z: float) -> Color:
	return img.get_pixel(int(320.0 + x * PIXELS_PER_UNIT), int(240.0 + z * PIXELS_PER_UNIT))


# How many units the red pixels on row z of `img` span, first to last, or NaN where there are none.
func _red_span(img: Image, z: float) -> float:
	var y: int = int(240.0 + z * PIXELS_PER_UNIT)
	var first: int = -1
	var last: int = -1
	for x: int in img.get_width():
		if _lit(img.get_pixel(x, y), Color(1, 0, 0)):
			if first < 0:
				first = x
			last = x
	if first < 0:
		return NAN
	return float(last - first + 1) / PIXELS_PER_UNIT


# Whether `got` is lit in `want`'s channels and dark in the others: each channel `want` has above
# 0.3, each it lacks below 0.05.
func _lit(got: Color, want: Color) -> bool:
	for c: int in 3:
		var g: float = [got.r, got.g, got.b][c]
		var w: float = [want.r, want.g, want.b][c]
		if (w > 0.5 and g < 0.3) or (w < 0.5 and g > 0.05):
			return false
	return true
