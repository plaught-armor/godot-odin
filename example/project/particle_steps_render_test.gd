extends SceneTree

# Bag.particle_steps_place's bare emitters against where their particles went, on a real renderer.
# example/build.sh runs it once per rendering method when a display is there. Four emitters on the
# left of a black background send red unshaded boxes right at 1 unit a second, seen from above.
# - Read back every frame for a second from 0.7 seconds in, once Compatibility, which takes a
#   system's first step only a step's time in, has drawn them, the first emitter's box, at 2 fixed
#   steps a second and not interpolated, must stand at 3 places at most, and the second's, at 2
#   steps interpolated, at 6 or more.
# - About 2.5 seconds in, the third emitter, at 1 step a second with fractional deltas, must have
#   its second box, emitted 1.5 seconds after its first, half a unit clear of the first: run the
#   whole step instead, it would touch it. Its first step comes at once on Forward+ and Mobile and
#   a second in on Compatibility, which leaves both boxes out by then on each.
# - The fourth emitter's box, interpolated to the end of its life at once under a process material
#   whose scale curve ends at 0, must not be drawn at all.
# A node-drawn control system that does not read back makes it print SKIP instead.

const Verdict: GDScript = preload("res://render_verdict.gd")

# When the per-frame reads start and stop, and when the last checks come, in milliseconds after
# the emitters are made.
const SAMPLE_FROM_MS: int = 700
const SAMPLE_TO_MS: int = 1700
const LATE_MS: int = 2500
# Where world x and z land in the 640 by 480 view: an orthographic camera 20 units tall, looking
# down with -z up the screen.
const PIXELS_PER_UNIT: float = 24.0
# The emitters' x, all on one column, and each one's row z.
const EMITTER_X: float = -10.0
var rows: PackedFloat64Array = [-6.0, -2.0, 2.0, 6.0]
var b: Bag
var view: SubViewport
# The mesh and process materials the bare systems draw and run, held here: the server holds no
# reference to them.
var red_box: BoxMesh
var moving: ParticleProcessMaterial
var shrinking: ParticleProcessMaterial
var started_ms: int = 0
var checked_control: bool = false
var samples: int = 0
# The distinct pixel columns the first two emitters' boxes began at, as keys.
var stepped_places: Dictionary[int, bool] = { }
var interpolated_places: Dictionary[int, bool] = { }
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
	moving = _moving()
	# The same, with a scale that falls to 0 at the end of a particle's life.
	shrinking = _moving()
	var curve: Curve = Curve.new()
	curve.add_point(Vector2(0, 1))
	curve.add_point(Vector2(1, 0))
	var curve_tex: CurveTexture = CurveTexture.new()
	curve_tex.curve = curve
	shrinking.scale_curve = curve_tex
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(1, 0, 0)
	red_box = BoxMesh.new()
	red_box.material = mat
	# A node-drawn system, the control: where it does not read back, nothing can be checked.
	var control: GPUParticles3D = GPUParticles3D.new()
	var still: ParticleProcessMaterial = ParticleProcessMaterial.new()
	still.gravity = Vector3.ZERO
	still.initial_velocity_min = 0.0
	still.initial_velocity_max = 0.0
	control.process_material = still
	control.draw_pass_1 = red_box
	control.amount = 4
	control.lifetime = 100.0
	control.position = Vector3(8, 0.5, 6)
	view.add_child(control)
	get_root().add_child(view)
	b.particle_steps_place(
		view.world_3d.scenario,
		moving.get_rid(),
		shrinking.get_rid(),
		red_box.get_rid(),
	)
	started_ms = Time.get_ticks_msec()


func _process(_delta: float) -> bool:
	var since: int = Time.get_ticks_msec() - started_ms
	if since < SAMPLE_FROM_MS:
		return false
	if since < SAMPLE_TO_MS:
		var img: Image = view.get_texture().get_image()
		if not checked_control:
			if not _lit(_at(img, 8, 6), Color(1, 0, 0)):
				b.particle_steps_done()
				print("particle steps render: SKIP no readback")
				return true
			checked_control = true
		samples += 1
		stepped_places[_left_edge(img, rows[0])] = true
		interpolated_places[_left_edge(img, rows[1])] = true
		return false
	if since < LATE_MS:
		return false
	var img: Image = view.get_texture().get_image()
	var bad: int = running_bad + _check_samples()
	bad += _check_fractional(img)
	if _left_edge(img, rows[3]) >= 0:
		print("FAIL: fourth emitter, at the end of its life, drew its box")
		bad += 1
	b.particle_steps_done()
	Verdict.report("particle steps", bad)
	return true


# How many of the per-frame reads went wrong: too few frames to tell, a box missing, or the first
# two emitters' boxes standing at too few or too many places.
func _check_samples() -> int:
	if samples < 20:
		print("FAIL: only ", samples, " frames read back in a second")
		return 1
	var bad: int = 0
	if stepped_places.has(-1) or interpolated_places.has(-1):
		print("FAIL: a box of the first two emitters went undrawn")
		bad += 1
	if stepped_places.size() > 3:
		print("FAIL: first emitter, not interpolated, stood at ", stepped_places.size(), " places")
		bad += 1
	if interpolated_places.size() < 6:
		print(
			"FAIL: second emitter, interpolated, stood at ",
			interpolated_places.size(),
			" places",
		)
		bad += 1
	return bad


# 1 if the third emitter's second box does not stand half a unit clear of its first, else 0.
func _check_fractional(img: Image) -> int:
	var y: int = _row_y(rows[2])
	# Scanning from the right, the last red pixel of the first red run met: the first box's left
	# edge.
	var first_left: int = -1
	var px: int = _column(EMITTER_X + 8.0)
	for i: int in int(9.0 * PIXELS_PER_UNIT):
		if _lit(img.get_pixel(px, y), Color(1, 0, 0)):
			first_left = px
		elif first_left >= 0:
			break
		px -= 1
	if first_left < 0:
		print("FAIL: third emitter drew no box")
		return 1
	# Boxes touching read as one run, whose left edge is the second box's: nothing then lies left
	# of it, and the check below fails on the second box's place.
	var gap: Color = img.get_pixel(first_left - int(0.25 * PIXELS_PER_UNIT), y)
	var second: Color = img.get_pixel(first_left - int(0.75 * PIXELS_PER_UNIT), y)
	if _lit(gap, Color(0, 0, 0)) and _lit(second, Color(1, 0, 0)):
		return 0
	print(
		"FAIL: third emitter, its second box not half a unit clear of its first: drew ",
		gap,
		" in the gap and ",
		second,
		" for the second box",
	)
	return 1


# The leftmost pixel column of row `z` lit red, from 1 unit left of the emitters to 7 right, or -1.
func _left_edge(img: Image, z: float) -> int:
	var y: int = _row_y(z)
	var px: int = _column(EMITTER_X - 1.0)
	for i: int in int(8.0 * PIXELS_PER_UNIT):
		if _lit(img.get_pixel(px + i, y), Color(1, 0, 0)):
			return px + i
	return -1


# A process material sending particles right at 1 unit a second, with no gravity.
func _moving() -> ParticleProcessMaterial:
	var mat: ParticleProcessMaterial = ParticleProcessMaterial.new()
	mat.gravity = Vector3.ZERO
	mat.direction = Vector3(1, 0, 0)
	mat.spread = 0.0
	mat.initial_velocity_min = 1.0
	mat.initial_velocity_max = 1.0
	return mat


func _column(x: float) -> int:
	return int(320.0 + x * PIXELS_PER_UNIT)


func _row_y(z: float) -> int:
	return int(240.0 + z * PIXELS_PER_UNIT)


# The pixel of `img` over world point (x, 0, z).
func _at(img: Image, x: float, z: float) -> Color:
	return img.get_pixel(_column(x), _row_y(z))


# Whether `got` is lit in `want`'s channels and dark in the others: each channel `want` has above
# 0.3, each it lacks below 0.05.
func _lit(got: Color, want: Color) -> bool:
	for c: int in 3:
		var g: float = [got.r, got.g, got.b][c]
		var w: float = [want.r, want.g, want.b][c]
		if (w > 0.5 and g < 0.3) or (w < 0.5 and g > 0.05):
			return false
	return true
