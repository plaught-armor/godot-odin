extends SceneTree

# Bag.particle_queries_place's bare emitters against what they drew and what the server says of
# them, on a real renderer. example/build.sh runs it once per rendering method when a display is
# there. Seen from above over a black background, about 1.5 seconds in:
# - The server must say the first of two still emitters is set emitting and not inactive, and the
#   second, never set emitting, is not emitting and is inactive.
# - An emitter at x = 100, out of the camera's sight, sends its particle right at 1 unit a second,
#   run each frame only because Bag.particle_queries_process asks the server to: its current box,
#   relative to it, must reach over 1 unit right.
# - Two still emitters drawing red unshaded boxes that vanish on touching a collider each have a
#   sphere of radius 1 standing 1.5 units right of them: the first, 2 units large to colliders,
#   must draw nothing, and the second, at the 0.01 a system starts at, red.
# - Two more sit each in the middle of a sphere: the first's sphere acts on no render layer, so it
#   must draw red, and the second's on every one, so it must draw nothing.
# A node-drawn control system that does not read back makes it print SKIP instead.

const Verdict: GDScript = preload("res://render_verdict.gd")

# When the checks come, in milliseconds after the emitters are made.
const CHECK_MS: int = 1500
# Where world x and z land in the 640 by 480 view: an orthographic camera 20 units tall, looking
# down with -z up the screen.
const PIXELS_PER_UNIT: float = 24.0
var b: Bag
var view: SubViewport
# The mesh and process materials the bare systems draw and run, held here: the server holds no
# reference to them.
var red_box: BoxMesh
var still: ParticleProcessMaterial
var moving: ParticleProcessMaterial
var started_ms: int = 0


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
	# Particles that stay where they are emitted and vanish on touching a collider.
	still = ParticleProcessMaterial.new()
	still.gravity = Vector3.ZERO
	still.initial_velocity_min = 0.0
	still.initial_velocity_max = 0.0
	still.collision_mode = ParticleProcessMaterial.COLLISION_HIDE_ON_CONTACT
	# Particles sent right at 1 unit a second.
	moving = ParticleProcessMaterial.new()
	moving.gravity = Vector3.ZERO
	moving.direction = Vector3(1, 0, 0)
	moving.spread = 0.0
	moving.initial_velocity_min = 1.0
	moving.initial_velocity_max = 1.0
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(1, 0, 0)
	red_box = BoxMesh.new()
	red_box.material = mat
	# A node-drawn system, the control: where it does not read back, nothing can be checked.
	var control: GPUParticles3D = GPUParticles3D.new()
	var control_mat: ParticleProcessMaterial = ParticleProcessMaterial.new()
	control_mat.gravity = Vector3.ZERO
	control_mat.initial_velocity_min = 0.0
	control_mat.initial_velocity_max = 0.0
	control.process_material = control_mat
	control.draw_pass_1 = red_box
	control.amount = 4
	control.lifetime = 100.0
	control.position = Vector3(8, 0.5, 6)
	view.add_child(control)
	get_root().add_child(view)
	b.particle_queries_place(
		view.world_3d.scenario,
		still.get_rid(),
		moving.get_rid(),
		red_box.get_rid(),
	)
	started_ms = Time.get_ticks_msec()


func _process(_delta: float) -> bool:
	b.particle_queries_process()
	if Time.get_ticks_msec() - started_ms < CHECK_MS:
		return false
	var img: Image = view.get_texture().get_image()
	if not _lit(_at(img, 8, 6), Color(1, 0, 0)):
		b.particle_queries_done()
		print("particle queries render: SKIP no readback")
		return true
	var got: PackedFloat32Array = b.particle_queries_read()
	var bad: int = 0
	bad += _check_flag("first emitter set emitting", got[0], true)
	bad += _check_flag("second emitter set emitting", got[1], false)
	bad += _check_flag("first emitter inactive", got[2], false)
	bad += _check_flag("second emitter inactive", got[3], true)
	if got[4] + got[5] <= 1.0:
		print("FAIL: out-of-sight emitter's box reached ", got[4] + got[5], " right, not over 1")
		bad += 1
	bad += _check("emitter 2 units large beside a sphere", _at(img, -8, 2), Color(0, 0, 0))
	bad += _check("emitter at the starting size beside a sphere", _at(img, -2, 2), Color(1, 0, 0))
	bad += _check("emitter in a sphere on no layer", _at(img, -8, 6), Color(1, 0, 0))
	bad += _check("emitter in a sphere on every layer", _at(img, -2, 6), Color(0, 0, 0))
	b.particle_queries_done()
	Verdict.report("particle queries", bad)
	return true


# 0 if `got`, 1 for true and 0 for false, says `want`, else 1, printing what `what` read.
func _check_flag(what: String, got: float, want: bool) -> int:
	if (got > 0.5) == want:
		return 0
	print("FAIL: ", what, " read ", got > 0.5, " for ", want)
	return 1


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
