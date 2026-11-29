extends SceneTree

# Bag.particle_fields_place's bare emitters, SDF colliders and vector field against what the
# emitters drew, on a real renderer. example/build.sh runs it once per rendering method when a
# display is there. Seen from above over a black background, three emitters each hold still red
# unshaded boxes, which vanish on contact with a collider: the first two inside an SDF collider
# each, the third in a vector field.
# - At first, with the first SDF collider's texture all 5 units out and the second's all inside, 1
#   unit under its surface, the first emitter must draw red and the second nothing. With the
#   vector field's texture at 0.5 everywhere, pushing nowhere, nothing must lie 1 unit left of the
#   third.
# - Bag.particle_fields_swap then gives the first SDF collider a texture all inside and the second
#   one all out, and the vector field one at 0 in red, pushing along -x at its strength of 4. The
#   old textures of the first and the vector field are freed, which has the renderer take in the
#   new ones, and the second's kept. The first must draw nothing and the third's boxes must have
#   been pushed 1 unit left of it, but the second must still draw nothing, its system still
#   reading the kept texture. A freed texture the first still read would draw red, as no texture.
# A node-drawn control system that does not read back makes it print SKIP instead, as the
# Compatibility renderer, which has neither SDF colliders nor vector fields, does before running
# them.

const Verdict: GDScript = preload("res://render_verdict.gd")

# How long the emitters run before the swap, and how long after it the checks come, in
# milliseconds.
const RUN_MS: int = 500
const SWAP_WAIT_MS: int = 1000
# Where world x and z land in the 640 by 480 view: an orthographic camera 20 units tall, looking
# down with -z up the screen.
const PIXELS_PER_UNIT: float = 24.0
# The size of each field texture, in texels along each side.
const FIELD_SIZE: int = 4
var b: Bag
var view: SubViewport
# The mesh, process material and field textures the bare systems and colliders use, held here: the
# server holds no reference to them.
var red_box: BoxMesh
var still: ParticleProcessMaterial
# The textures the bag starts with, the first SDF collider's and the vector field's dropped at the
# swap, and the ones it swaps in.
var first_far: ImageTexture3D
var second_inside: ImageTexture3D
var no_push: ImageTexture3D
var first_inside: ImageTexture3D
var second_far: ImageTexture3D
var push: ImageTexture3D
var started_ms: int = 0
var swapped_ms: int = -1
var running_bad: int = 0


func _initialize() -> void:
	# The Compatibility renderer warns on SDF colliders and vector fields, so the bag is not run
	# there.
	if RenderingServer.get_current_rendering_method() == "gl_compatibility":
		print(
			"particle fields render: SKIP no SDF colliders or vector fields on the Compatibility renderer",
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
	# Particles emitted still from a point, with no gravity, that vanish on contact.
	still = _still()
	still.collision_mode = ParticleProcessMaterial.COLLISION_HIDE_ON_CONTACT
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(1, 0, 0)
	red_box = BoxMesh.new()
	red_box.material = mat
	first_inside = _field(Image.FORMAT_RF, Color(-1, 0, 0))
	second_far = _field(Image.FORMAT_RF, Color(5, 0, 0))
	first_far = _field(Image.FORMAT_RF, Color(5, 0, 0))
	second_inside = _field(Image.FORMAT_RF, Color(-1, 0, 0))
	no_push = _field(Image.FORMAT_RGB8, Color(0.5, 0.5, 0.5))
	push = _field(Image.FORMAT_RGB8, Color(0, 0.5, 0.5))
	# A node-drawn system, the control: where it does not read back, nothing can be checked.
	var control: GPUParticles3D = GPUParticles3D.new()
	control.process_material = _still()
	control.draw_pass_1 = red_box
	control.amount = 4
	control.lifetime = 100.0
	control.position = Vector3(8, 0.5, 6)
	view.add_child(control)
	get_root().add_child(view)
	b.particle_fields_place(
		view.world_3d.scenario,
		still.get_rid(),
		red_box.get_rid(),
		first_far.get_rid(),
		second_inside.get_rid(),
		no_push.get_rid(),
	)
	started_ms = Time.get_ticks_msec()


func _process(_delta: float) -> bool:
	# quit() takes effect after the frame, so a skipped run, which made no bag, still gets here.
	if b == null:
		return true
	var now: int = Time.get_ticks_msec()
	if swapped_ms < 0:
		if now - started_ms < RUN_MS:
			return false
		var img: Image = view.get_texture().get_image()
		if not _lit(_at(img, 8, 6), Color(1, 0, 0)):
			b.particle_fields_done()
			print("particle fields render: SKIP no readback")
			return true
		running_bad += _check("first emitter, out of its SDF", _at(img, -8, -4), Color(1, 0, 0))
		running_bad += _check("second emitter, inside its SDF", _at(img, 0, -4), Color(0, 0, 0))
		running_bad += _check("third emitter, its box", _at(img, -8, 4), Color(1, 0, 0))
		running_bad += _check("third emitter, not pushed", _at(img, -9, 4), Color(0, 0, 0))
		b.particle_fields_swap(first_inside.get_rid(), second_far.get_rid(), push.get_rid())
		first_far = null
		no_push = null
		swapped_ms = now
		return false
	if now - swapped_ms < SWAP_WAIT_MS:
		return false
	var img: Image = view.get_texture().get_image()
	var bad: int = running_bad
	bad += _check("first emitter, inside its SDF", _at(img, -8, -4), Color(0, 0, 0))
	bad += _check(
		"second emitter, its old texture kept",
		_at(img, 0, -4),
		Color(0, 0, 0),
	)
	bad += _check("third emitter, pushed along -x", _at(img, -9, 4), Color(1, 0, 0))
	b.particle_fields_done()
	Verdict.report("particle fields", bad)
	return true


# A process material emitting still particles, with no gravity.
func _still() -> ParticleProcessMaterial:
	var mat: ParticleProcessMaterial = ParticleProcessMaterial.new()
	mat.gravity = Vector3.ZERO
	mat.initial_velocity_min = 0.0
	mat.initial_velocity_max = 0.0
	return mat


# A FIELD_SIZE-sided 3D texture of `format`, `value` in every texel.
func _field(format: Image.Format, value: Color) -> ImageTexture3D:
	var layers: Array[Image] = []
	for z: int in FIELD_SIZE:
		var layer: Image = Image.create_empty(FIELD_SIZE, FIELD_SIZE, false, format)
		layer.fill(value)
		layers.append(layer)
	var tex: ImageTexture3D = ImageTexture3D.new()
	var err: Error = tex.create(format, FIELD_SIZE, FIELD_SIZE, FIELD_SIZE, false, layers)
	if err != OK:
		push_error("particle fields render: field texture not made: ", error_string(err))
	return tex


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
