extends SceneTree

# Bag.particle_emission_place's bare emitters against where their particles went, on a real
# renderer. example/build.sh runs it once per rendering method when a display is there. Four
# emitters on the left of a black background each emit one red unshaded box, standing still, with
# a process material that hands each particle its emitter's whole velocity, seen from above:
# - Once Bag.particle_emission_move has moved the first two emitters 6 units right, the first's
#   box, in world coordinates, must have stayed where it was emitted, and the second's, in local
#   coordinates, must have gone with its emitter.
# - The third's box, its emitter given a velocity of 2 units a second along +x, must have left the
#   emitter going right; the fourth's, its emitter still, must have stayed on it.
# A node-drawn control system that does not read back makes it print SKIP instead.

const Verdict: GDScript = preload("res://render_verdict.gd")

# How long the emitters run before the move, and how long after it the checks come, in
# milliseconds.
const RUN_MS: int = 300
const MOVE_WAIT_MS: int = 1000
# Where world x and z land in the 640 by 480 view: an orthographic camera 20 units tall, looking
# down with -z up the screen.
const PIXELS_PER_UNIT: float = 24.0
var b: Bag
var view: SubViewport
var started_ms: int = 0
var moved_ms: int = -1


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
	# Particles emitted still from a point, with no gravity, taking their emitter's velocity.
	var process: ParticleProcessMaterial = ParticleProcessMaterial.new()
	process.gravity = Vector3.ZERO
	process.initial_velocity_min = 0.0
	process.initial_velocity_max = 0.0
	process.inherit_velocity_ratio = 1.0
	var mesh: BoxMesh = BoxMesh.new()
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(1, 0, 0)
	mesh.material = mat
	# A node-drawn system, the control: where it does not read back, nothing can be checked.
	var control: GPUParticles3D = GPUParticles3D.new()
	control.process_material = process
	control.draw_pass_1 = mesh
	control.amount = 4
	control.lifetime = 100.0
	control.position = Vector3(6, 0.5, 6)
	view.add_child(control)
	get_root().add_child(view)
	b.particle_emission_place(view.world_3d.scenario, process.get_rid(), mesh.get_rid())
	started_ms = Time.get_ticks_msec()


func _process(_delta: float) -> bool:
	var now: int = Time.get_ticks_msec()
	if moved_ms < 0:
		if now - started_ms < RUN_MS:
			return false
		if not _lit(_at(view.get_texture().get_image(), 6, 6), Color(1, 0, 0)):
			b.particle_emission_done()
			print("particle emission render: SKIP no readback")
			return true
		b.particle_emission_move()
		moved_ms = now
		return false
	if now - moved_ms < MOVE_WAIT_MS:
		return false
	var img: Image = view.get_texture().get_image()
	var bad: int = 0
	bad += _check(
		"first emitter's box, in world coordinates, where emitted",
		_at(img, -6, -6),
		Color(1, 0, 0),
	)
	bad += _check("first emitter, moved, without its box", _at(img, 0, -6), Color(0, 0, 0))
	bad += _check(
		"second emitter's box, in local coordinates, left behind",
		_at(img, -6, -2),
		Color(0, 0, 0),
	)
	bad += _check("second emitter, moved, with its box", _at(img, 0, -2), Color(1, 0, 0))
	bad += _check("third emitter, moving, still on its box", _at(img, -6, 2), Color(0, 0, 0))
	var x: float = _red_x(img, 2)
	if not (x >= -5.0 and x <= -1.0):
		print("FAIL: third emitter's box, sent off right, at x ", x, ", not in [-5, -1]")
		bad += 1
	bad += _check("fourth emitter, still, on its box", _at(img, -6, 6), Color(1, 0, 0))
	b.particle_emission_done()
	Verdict.report("particle emission", bad)
	return true


# 0 if `got` is lit as `want`, else 1, printing what `what` drew.
func _check(what: String, got: Color, want: Color) -> int:
	if _lit(got, want):
		return 0
	print("FAIL: ", what, " drew ", got, " for ", want)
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
