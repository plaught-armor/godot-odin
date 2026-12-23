extends SceneTree

# Bag.particle_subemit_place's bare emitters against what they drew, on a real renderer.
# example/build.sh runs it once per rendering method when a display is there. Seen from above over
# a black background, two emitters on the left each hold one still red unshaded box and spawn 10
# particles a second from it into a sub-emitter, if linked to one, each of which sends a green box
# right at 4 units a second. Two more, placed off the view's left edge, emit nothing on their own.
# - At first, with only the second emitter linked, nothing must lie 1.5 units right of the first,
#   and green must lie there for the second.
# - Once Bag.particle_subemit_fire has linked the first, detached the second and emitted one still
#   particle at (2, 2) from the third and one at (-4, 6) going right at 4 units a second from the
#   fourth, green must lie 1.5 units right of the first and nothing right of the second, the
#   third's red box must stand at x = 2, and the fourth's must have gone a second's 4 units, to
#   about x = 0. Both of those lie inside the visibility boxes the bag gives their emitters, not
#   the server's default 8 units around the emitters, which would leave them undrawn.
# A node-drawn control system that does not read back makes it print FAIL. The Compatibility
# renderer has neither sub-emitters nor emitting, so there it prints SKIP before running them.

const Verdict: GDScript = preload("res://render_verdict.gd")

# How long the emitters run before the fire, and how long after it the checks come, in
# milliseconds.
const RUN_MS: int = 600
const FIRE_WAIT_MS: int = 1000
# Where world x and z land in the 640 by 480 view: an orthographic camera 20 units tall, looking
# down with -z up the screen.
const PIXELS_PER_UNIT: float = 24.0
var b: Bag
var view: SubViewport
# The meshes and process materials the bare systems draw and run, held here: the server holds no
# reference to them.
var red_box: BoxMesh
var green_box: BoxMesh
var parent: ParticleProcessMaterial
var child: ParticleProcessMaterial
var still: ParticleProcessMaterial
var started_ms: int = 0
var fired_ms: int = -1
var running_bad: int = 0


func _initialize() -> void:
	# The Compatibility renderer errors on sub-emitters and emitting, so the bag is not run there.
	if RenderingServer.get_current_rendering_method() == "gl_compatibility":
		print(
			"particle subemit render: SKIP no sub-emitters or emitting on the Compatibility renderer",
		)
		quit()
		return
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
	# Particles emitted still from a point, ones that also spawn 10 particles a second into a
	# sub-emitter, and ones sent right at 4 units a second, all with no gravity.
	still = _still()
	parent = _still()
	parent.sub_emitter_mode = ParticleProcessMaterial.SUB_EMITTER_CONSTANT
	parent.sub_emitter_frequency = 10.0
	child = ParticleProcessMaterial.new()
	child.gravity = Vector3.ZERO
	child.direction = Vector3(1, 0, 0)
	child.spread = 0.0
	child.initial_velocity_min = 4.0
	child.initial_velocity_max = 4.0
	red_box = _box(Color(1, 0, 0))
	green_box = _box(Color(0, 1, 0))
	# A node-drawn system, the control: where it does not read back, nothing can be checked.
	var control: GPUParticles3D = GPUParticles3D.new()
	control.process_material = still
	control.draw_pass_1 = red_box
	control.amount = 4
	control.lifetime = 100.0
	control.position = Vector3(6, 0.5, -6)
	view.add_child(control)
	get_root().add_child(view)
	b.particle_subemit_place(
		view.world_3d.scenario,
		parent.get_rid(),
		child.get_rid(),
		still.get_rid(),
		red_box.get_rid(),
		green_box.get_rid(),
	)
	started_ms = Time.get_ticks_msec()


func _process(_delta: float) -> bool:
	# quit() takes effect after the frame, so a skipped run, which made no bag, still gets here.
	if b == null:
		return true
	var now: int = Time.get_ticks_msec()
	if fired_ms < 0:
		if now - started_ms < RUN_MS:
			return false
		var img: Image = view.get_texture().get_image()
		if not _lit(_at(img, 6, -6), Color(1, 0, 0)):
			b.particle_subemit_done()
			print("particle subemit render: FAIL no readback")
			return true
		running_bad += _check("first emitter, unlinked", _at(img, -6.5, -6), Color(0, 0, 0))
		running_bad += _check("second emitter, linked", _at(img, -6.5, -2), Color(0, 1, 0))
		b.particle_subemit_fire()
		fired_ms = now
		return false
	if now - fired_ms < FIRE_WAIT_MS:
		return false
	var img: Image = view.get_texture().get_image()
	var bad: int = running_bad
	bad += _check("first emitter, linked", _at(img, -6.5, -6), Color(0, 1, 0))
	bad += _check("second emitter, detached", _at(img, -6.5, -2), Color(0, 0, 0))
	bad += _check_x("third emitter's box, emitted at x = 2,", _red_x(img, 2), 1.5, 2.5)
	bad += _check_x("fourth emitter's box, emitted moving,", _red_x(img, 6), -1.0, 1.0)
	b.particle_subemit_done()
	Verdict.report("particle subemit", bad)
	return true


# A process material emitting still particles, with no gravity.
func _still() -> ParticleProcessMaterial:
	var mat: ParticleProcessMaterial = ParticleProcessMaterial.new()
	mat.gravity = Vector3.ZERO
	mat.initial_velocity_min = 0.0
	mat.initial_velocity_max = 0.0
	return mat


# A box 1 unit wide, unshaded in `color`.
func _box(color: Color) -> BoxMesh:
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = color
	var box: BoxMesh = BoxMesh.new()
	box.material = mat
	return box


# 0 if `got` is lit as `want`, else 1, printing what `what` drew.
func _check(what: String, got: Color, want: Color) -> int:
	if _lit(got, want):
		return 0
	print("FAIL: ", what, " drew ", got, " for ", want)
	return 1


# 0 if `got` lies in [`lo`, `hi`], else 1, printing where `what` stood. NaN, a row with no red,
# fails.
func _check_x(what: String, got: float, lo: float, hi: float) -> int:
	if got >= lo and got <= hi:
		return 0
	print("FAIL: ", what, " stood at x = ", got, ", not in [", lo, ", ", hi, "]")
	return 1


# The pixel of `img` over world point (x, 0, z).
func _at(img: Image, x: float, z: float) -> Color:
	return img.get_pixel(int(320.0 + x * PIXELS_PER_UNIT), int(240.0 + z * PIXELS_PER_UNIT))


# The world x of the middle of the red pixels on row z of `img`, or NaN where there are none.
func _red_x(img: Image, z: float) -> float:
	var y: int = int(240.0 + z * PIXELS_PER_UNIT)
	var sum: float = 0.0
	var count: int = 0
	for x: int in img.get_width():
		if _lit(img.get_pixel(x, y), Color(1, 0, 0)):
			sum += x
			count += 1
	if count == 0:
		return NAN
	return (sum / count - 320.0) / PIXELS_PER_UNIT


# Whether `got` is lit in `want`'s channels and dark in the others: each channel `want` has above
# 0.3, each it lacks below 0.05.
func _lit(got: Color, want: Color) -> bool:
	for c: int in 3:
		var g: float = [got.r, got.g, got.b][c]
		var w: float = [want.r, want.g, want.b][c]
		if (w > 0.5 and g < 0.3) or (w < 0.5 and g > 0.05):
			return false
	return true
