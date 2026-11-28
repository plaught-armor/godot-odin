extends SceneTree

# Bag.particle_cycles_place's bare emitters against where their particles went, on a real
# renderer. example/build.sh runs it once per rendering method when a display is there. Five
# emitters on the left of a black background send red unshaded boxes right at 1 unit a second,
# seen from above, each with one emission setting.
# - Early on, the one-shot emitter's, the explosive one's and the random one's first boxes must
#   lie about half a unit right of them, the one run 3 seconds ahead must have its box 3 units
#   further on, and the one with an amount ratio of 0 must draw nothing.
# - About 2.3 seconds in, when the one-shot emitter would have sent its third box, the explosive
#   one its second and the random one its third were it not for their settings, none of those must
#   lie a third of a unit right of them. The explosive emitter's second box must have gone with its
#   first, the one run ahead must be 3 units further on still, and the one with an amount ratio of
#   0 must still draw nothing.
# The random emitter's third particle comes out at 2.57 seconds, not 2: the shader's hash of its
# index puts it 0.57 of its third of the cycle late.
# A node-drawn control system that does not read back makes it print SKIP instead.

const Verdict: GDScript = preload("res://render_verdict.gd")

# When the early and the late checks come, in milliseconds after the emitters are made.
const EARLY_MS: int = 600
const LATE_MS: int = 2300
# Where world x and z land in the 640 by 480 view: an orthographic camera 20 units tall, looking
# down with -z up the screen.
const PIXELS_PER_UNIT: float = 24.0
# Where the emitters stand, as world (x, z): one-shot, amount ratio 0, run ahead, explosive,
# random.
var places: PackedVector2Array = [
	Vector2(-10, -6),
	Vector2(-10, 0),
	Vector2(-6, -6),
	Vector2(-6, 0),
	Vector2(-6, 6),
]
var b: Bag
var view: SubViewport
# The mesh and process material the bare systems draw and run, held here: the server holds no
# reference to them.
var red_box: BoxMesh
var moving: ParticleProcessMaterial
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
	# Particles sent right at 1 unit a second, with no gravity.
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
	b.particle_cycles_place(view.world_3d.scenario, moving.get_rid(), red_box.get_rid())
	started_ms = Time.get_ticks_msec()


func _process(_delta: float) -> bool:
	var since: int = Time.get_ticks_msec() - started_ms
	if not early_done:
		if since < EARLY_MS:
			return false
		var img: Image = view.get_texture().get_image()
		if not _lit(_at(img, Vector2(8, 6)), Color(1, 0, 0)):
			b.particle_cycles_done()
			print("particle cycles render: SKIP no readback")
			return true
		running_bad += _check("one-shot emitter, its first box", img, 0, 0.5, Color(1, 0, 0))
		running_bad += _check("amount ratio 0 emitter, at first", img, 1, 0.5, Color(0, 0, 0))
		running_bad += _check("emitter run ahead, at first", img, 2, 3.5, Color(1, 0, 0))
		running_bad += _check("explosive emitter, its first boxes", img, 3, 0.5, Color(1, 0, 0))
		running_bad += _check("random emitter, its first box", img, 4, 0.5, Color(1, 0, 0))
		early_done = true
		return false
	if since < LATE_MS:
		return false
	var img: Image = view.get_texture().get_image()
	var bad: int = running_bad
	bad += _check("one-shot emitter, no third box", img, 0, 0.3, Color(0, 0, 0))
	bad += _check("amount ratio 0 emitter, later", img, 1, 2.3, Color(0, 0, 0))
	bad += _check("emitter run ahead, later", img, 2, 5.3, Color(1, 0, 0))
	bad += _check("explosive emitter, no box left behind", img, 3, 0.3, Color(0, 0, 0))
	bad += _check("explosive emitter, its boxes together", img, 3, 2.3, Color(1, 0, 0))
	bad += _check("random emitter, its third box late", img, 4, 0.3, Color(0, 0, 0))
	b.particle_cycles_done()
	Verdict.report("particle cycles", bad)
	return true


# 0 if emitter `i` drew `want` `ahead` units right of itself in `img`, else 1, printing what `what`
# drew.
func _check(what: String, img: Image, i: int, ahead: float, want: Color) -> int:
	var got: Color = _at(img, places[i] + Vector2(ahead, 0))
	if _lit(got, want):
		return 0
	print("FAIL: ", what, " drew ", got, " for ", want)
	return 1


# The pixel of `img` over world point (p.x, 0, p.y).
func _at(img: Image, p: Vector2) -> Color:
	return img.get_pixel(int(320.0 + p.x * PIXELS_PER_UNIT), int(240.0 + p.y * PIXELS_PER_UNIT))


# Whether `got` is lit in `want`'s channels and dark in the others: each channel `want` has above
# 0.3, each it lacks below 0.05.
func _lit(got: Color, want: Color) -> bool:
	for c: int in 3:
		var g: float = [got.r, got.g, got.b][c]
		var w: float = [want.r, want.g, want.b][c]
		if (w > 0.5 and g < 0.3) or (w < 0.5 and g > 0.05):
			return false
	return true
