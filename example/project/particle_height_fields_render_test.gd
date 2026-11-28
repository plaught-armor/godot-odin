extends SceneTree

# Bag.particle_height_fields_place's bare emitters and height fields against what the emitters
# drew, on a real renderer. example/build.sh runs it once per rendering method when a display is
# there. Seen from above over a black background, four emitters each hold still red unshaded boxes
# half a unit up, which vanish on contact with a collider, over a height field each. Walls 2 units
# tall, on render layer 2 and out of the camera's sight, give the height fields their heights: the
# first two stand under the first two emitters from the start, the last two away from theirs.
# - At first, the first emitter's height field, taking in layer 2, must hide its boxes, and the
#   second's, taking in layer 3 only, must not. The third and fourth must draw their boxes, their
#   walls away.
# - Once both walls have moved under the third and fourth emitters and Bag.particle_height_fields_shift
#   has dropped the first height field's resolution, had the second's mask take in layer 2 and had
#   the third take in the geometry anew, the first three must hide their boxes. The fourth, not
#   told to, must still draw its own: the server does not take in moved geometry by itself.
# A node-drawn control system that does not read back makes it print SKIP instead.

const Verdict: GDScript = preload("res://render_verdict.gd")

# How long the emitters run before the shift, and how long after it the checks come, in
# milliseconds.
const RUN_MS: int = 500
const SHIFT_WAIT_MS: int = 600
# Where world x and z land in the 640 by 480 view: an orthographic camera 20 units tall, looking
# down with -z up the screen.
const PIXELS_PER_UNIT: float = 24.0
# Where the emitters stand, as world (x, z).
const PLACES: PackedVector2Array = [Vector2(-8, -4), Vector2(0, -4), Vector2(8, -4), Vector2(-8, 4)]
var b: Bag
var view: SubViewport
# The mesh and process material the bare systems draw and run, held here: the server holds no
# reference to them.
var red_box: BoxMesh
var still: ParticleProcessMaterial
var walls: Array[MeshInstance3D] = []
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
	cam.cull_mask = 1
	cam.look_at_from_position(Vector3(0, 10, 0), Vector3.ZERO, Vector3(0, 0, -1))
	view.add_child(cam)
	# Particles emitted still from a point, with no gravity, that vanish on contact.
	still = ParticleProcessMaterial.new()
	still.gravity = Vector3.ZERO
	still.initial_velocity_min = 0.0
	still.initial_velocity_max = 0.0
	still.collision_mode = ParticleProcessMaterial.COLLISION_HIDE_ON_CONTACT
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(1, 0, 0)
	red_box = BoxMesh.new()
	red_box.material = mat
	var wall_mesh: BoxMesh = BoxMesh.new()
	wall_mesh.size = Vector3(2, 2, 2)
	for i: int in 4:
		var wall: MeshInstance3D = MeshInstance3D.new()
		wall.mesh = wall_mesh
		wall.layers = 2
		wall.position = _wall_at(i, i < 2)
		view.add_child(wall)
		walls.append(wall)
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
	b.particle_height_fields_place(view.world_3d.scenario, still.get_rid(), red_box.get_rid())
	started_ms = Time.get_ticks_msec()


func _process(_delta: float) -> bool:
	var now: int = Time.get_ticks_msec()
	if shifted_ms < 0:
		if now - started_ms < RUN_MS:
			return false
		var img: Image = view.get_texture().get_image()
		if not _lit(_at(img, Vector2(8, 6)), Color(1, 0, 0)):
			b.particle_height_fields_done()
			print("particle height fields render: SKIP no readback")
			return true
		running_bad += _check("first emitter, its wall in its mask", img, 0, Color(0, 0, 0))
		running_bad += _check("second emitter, its wall not in its mask", img, 1, Color(1, 0, 0))
		running_bad += _check("third emitter, its wall away", img, 2, Color(1, 0, 0))
		running_bad += _check("fourth emitter, its wall away", img, 3, Color(1, 0, 0))
		walls[2].position = _wall_at(2, true)
		walls[3].position = _wall_at(3, true)
		b.particle_height_fields_shift()
		shifted_ms = now
		return false
	if now - shifted_ms < SHIFT_WAIT_MS:
		return false
	var img: Image = view.get_texture().get_image()
	var bad: int = running_bad
	bad += _check("first emitter, its resolution dropped", img, 0, Color(0, 0, 0))
	bad += _check("second emitter, its wall put in its mask", img, 1, Color(0, 0, 0))
	bad += _check("third emitter, its height field taking its wall in", img, 2, Color(0, 0, 0))
	bad += _check("fourth emitter, its height field not told of its wall", img, 3, Color(1, 0, 0))
	b.particle_height_fields_done()
	Verdict.report("particle height fields", bad)
	return true


# Where emitter `i`'s wall stands: under it when `under`, else 3 units nearer the view's bottom,
# out of its height field.
func _wall_at(i: int, under: bool) -> Vector3:
	var p: Vector2 = PLACES[i]
	return Vector3(p.x, 0, p.y if under else p.y + 3.0)


# 0 if emitter `i` drew `want` over itself in `img`, else 1, printing what `what` drew.
func _check(what: String, img: Image, i: int, want: Color) -> int:
	var got: Color = _at(img, PLACES[i])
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
