extends SceneTree

# Bag.particle_colliders_place's bare particle colliders against what the bare emitters beside them
# drew, on a real renderer. example/build.sh runs it once per rendering method when a display is
# there. Four emitters sit still over a black background, drawing red unshaded boxes that never
# move off them, seen from above, and their particles vanish on touching a collider:
# - At first only the first emitter, under a box, must draw nothing; the second and fourth, with a
#   small sphere and a small box beside them, and the third, with none, must draw red.
# - Once Bag.particle_colliders_shift has moved the first box over the third emitter and grown the
#   sphere and the second box to reach theirs, only the first emitter must draw red.
# A node-drawn control system that does not read back makes it print SKIP instead.

const Verdict: GDScript = preload("res://render_verdict.gd")

# How long the colliders stand before the shift, and how long after it the checks come, in
# milliseconds.
const RUN_MS: int = 300
const SHIFT_WAIT_MS: int = 600
# Where world x and z land in the 640 by 480 view: an orthographic camera 20 units tall, looking
# down with -z up the screen.
const PIXELS_PER_UNIT: float = 24.0
var b: Bag
var view: SubViewport
var started_ms: int = 0
var shifted_ms: int = -1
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
	# Particles that stay where they are emitted, from a point, and vanish on touching a collider.
	var process: ParticleProcessMaterial = ParticleProcessMaterial.new()
	process.gravity = Vector3.ZERO
	process.collision_mode = ParticleProcessMaterial.COLLISION_HIDE_ON_CONTACT
	var mesh: BoxMesh = BoxMesh.new()
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(1, 0, 0)
	mesh.material = mat
	# A node-drawn system, the control: where it does not read back, nothing can be checked.
	var control: GPUParticles3D = GPUParticles3D.new()
	control.process_material = process
	control.draw_pass_1 = mesh
	control.position = Vector3(0, 0.5, 6)
	view.add_child(control)
	get_root().add_child(view)
	b.particle_colliders_place(view.world_3d.scenario, process.get_rid(), mesh.get_rid())
	started_ms = Time.get_ticks_msec()


func _process(_delta: float) -> bool:
	var now: int = Time.get_ticks_msec()
	if shifted_ms < 0:
		if now - started_ms < RUN_MS:
			return false
		var img: Image = view.get_texture().get_image()
		if not _lit(_at(img, 0, 6), Color(1, 0, 0)):
			b.particle_colliders_done()
			print("particle colliders render: SKIP no readback")
			return true
		running_bad += _check("first emitter under the first box", _at(img, -6, 0), Color(0, 0, 0))
		running_bad += _check("second emitter beside the small sphere", _at(img, 0, 0), Color(1, 0, 0))
		running_bad += _check("third emitter with no collider", _at(img, 6, 0), Color(1, 0, 0))
		running_bad += _check("fourth emitter beside the small second box", _at(img, -6, 6), Color(1, 0, 0))
		b.particle_colliders_shift()
		shifted_ms = now
		return false
	if now - shifted_ms < SHIFT_WAIT_MS:
		return false
	var img: Image = view.get_texture().get_image()
	var bad: int = running_bad
	bad += _check("first emitter, the box moved off it", _at(img, -6, 0), Color(1, 0, 0))
	bad += _check("second emitter in the grown sphere", _at(img, 0, 0), Color(0, 0, 0))
	bad += _check("third emitter under the moved box", _at(img, 6, 0), Color(0, 0, 0))
	bad += _check("fourth emitter in the grown second box", _at(img, -6, 6), Color(0, 0, 0))
	b.particle_colliders_done()
	Verdict.report("particle colliders", bad)
	return true

# 0 if `got` is lit as `want`, else 1, printing what `what` drew.
func _check(what: String, got: Color, want: Color) -> int:
	if _lit(got, want):
		return 0
	print("FAIL: ", what, " drew ", got, " for ", want)
	return 1


# The pixel of `img` over world point (x, 0, z).
func _at(img: Image, x: float, z: float) -> Color:
	return img.get_pixel(
		int(320.0 + x * PIXELS_PER_UNIT), int(240.0 + z * PIXELS_PER_UNIT)
	)


# Whether `got` is lit in `want`'s channels and dark in the others: each channel `want` has above
# 0.3, each it lacks below 0.05.
func _lit(got: Color, want: Color) -> bool:
	for c: int in 3:
		var g: float = [got.r, got.g, got.b][c]
		var w: float = [want.r, want.g, want.b][c]
		if (w > 0.5 and g < 0.3) or (w < 0.5 and g > 0.05):
			return false
	return true
