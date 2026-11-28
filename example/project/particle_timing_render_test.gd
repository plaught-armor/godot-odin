extends SceneTree

# Bag.particle_timing_place's bare emitters against where their particles went, on a real
# renderer. example/build.sh runs it once per rendering method when a display is there. Four
# emitters on the left of a black background each send one red unshaded box right at 2 units a
# second, seen from above. Once Bag.particle_timing_shift has frozen the first, sped the second to
# 3 and run the third 3 seconds ahead, and the fourth runs on at speed 1:
# - the first's box must not have moved since the shift;
# - the second's must have gone about 3 times as far as the fourth's since then;
# - the third's must be about 6 units, 3 seconds at 2 units a second, ahead of the fourth's.
# A node-drawn control system that does not read back makes it print SKIP instead.

const Verdict: GDScript = preload("res://render_verdict.gd")

# How long the emitters run before the shift, and how long after it the checks come, in
# milliseconds.
const RUN_MS: int = 300
const SHIFT_WAIT_MS: int = 1000
# Where world x and z land in the 640 by 480 view: an orthographic camera 20 units tall, looking
# down with -z up the screen.
const PIXELS_PER_UNIT: float = 24.0
# The rows the emitters stand on, first to fourth, and the control's.
const ROWS: PackedFloat64Array = [-6.0, -2.0, 2.0, 6.0]
const CONTROL_ROW: float = -9.0
var b: Bag
var view: SubViewport
var started_ms: int = 0
var shifted_ms: int = -1
# Where each emitter's box stood at the shift, in world x.
var at_shift: PackedFloat64Array = []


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
	# Particles emitted from a point at 2 units a second along +x, with no gravity.
	var process: ParticleProcessMaterial = ParticleProcessMaterial.new()
	process.gravity = Vector3.ZERO
	process.direction = Vector3(1, 0, 0)
	process.spread = 0.0
	process.initial_velocity_min = 2.0
	process.initial_velocity_max = 2.0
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
	control.position = Vector3(-10, 0.5, CONTROL_ROW)
	view.add_child(control)
	get_root().add_child(view)
	b.particle_timing_place(view.world_3d.scenario, process.get_rid(), mesh.get_rid())
	started_ms = Time.get_ticks_msec()


func _process(_delta: float) -> bool:
	var now: int = Time.get_ticks_msec()
	if shifted_ms < 0:
		if now - started_ms < RUN_MS:
			return false
		var img: Image = view.get_texture().get_image()
		if is_nan(_red_x(img, CONTROL_ROW)):
			b.particle_timing_done()
			print("particle timing render: SKIP no readback")
			return true
		for z: float in ROWS:
			at_shift.append(_red_x(img, z))
		b.particle_timing_shift()
		shifted_ms = now
		return false
	if now - shifted_ms < SHIFT_WAIT_MS:
		return false
	var img: Image = view.get_texture().get_image()
	var bad: int = 0
	var moved: PackedFloat64Array = []
	for i: int in ROWS.size():
		moved.append(_red_x(img, ROWS[i]) - at_shift[i])
	bad += _check("first emitter's box, frozen, moved", moved[0], -0.2, 0.2)
	bad += _check("fourth emitter's box, at speed 1, moved", moved[3], 1.0, 3.0)
	bad += _check(
		"second emitter's box, at speed 3, moved this many times the fourth's",
		moved[1] / moved[3],
		2.4,
		3.6,
	)
	bad += _check(
		"third emitter's box, run 3 seconds ahead, led the fourth's by",
		at_shift[2] + moved[2] - at_shift[3] - moved[3],
		5.0,
		7.0,
	)
	b.particle_timing_done()
	Verdict.report("particle timing", bad)
	return true


# 0 if `got` lies in [`lo`, `hi`], else 1, printing what `what` measured. NaN, a row with no red,
# fails.
func _check(what: String, got: float, lo: float, hi: float) -> int:
	if got >= lo and got <= hi:
		return 0
	print("FAIL: ", what, " ", got, ", not in [", lo, ", ", hi, "]")
	return 1


# The world x of the middle of the red pixels on row z of `img`, or NaN where there are none.
func _red_x(img: Image, z: float) -> float:
	var y: int = int(240.0 + z * PIXELS_PER_UNIT)
	var sum: float = 0.0
	var count: int = 0
	for x: int in img.get_width():
		var c: Color = img.get_pixel(x, y)
		if c.r > 0.3 and c.g < 0.05 and c.b < 0.05:
			sum += x
			count += 1
	if count == 0:
		return NAN
	return (sum / count - 320.0) / PIXELS_PER_UNIT
