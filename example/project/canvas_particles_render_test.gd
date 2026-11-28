extends SceneTree

# Bag.canvas_particles_place's bare 2D GPU particle systems against what they drew, on a real
# renderer. example/build.sh runs it once per rendering method when a display is there. Each
# system draws white squares that never move off where they are emitted, over a clear background,
# tinted through its canvas item's modulate (godot.canvas_items_set_modulates):
# - While they emit, the first and third systems must draw over themselves, tinted red and green,
#   and the fourth white; the second, never started, nothing.
# - Once Bag.canvas_particles_stop has stopped all but the second, moved the first away and
#   restarted the fourth, the first one's particles, which live 100 seconds, must stay where they
#   were emitted and not follow it; the third one's, which live 0.2, must be gone after
#   STOP_WAIT_MS; and the fourth one's, which would live 100, must be cleared.
# A node-drawn control system that does not read back makes it print SKIP instead.

const Verdict: GDScript = preload("res://render_verdict.gd")

# How long the systems run before the stop, and how long after it the checks come, in milliseconds.
const RUN_MS: int = 300
const STOP_WAIT_MS: int = 600
var b: Bag
var view: SubViewport
var started_ms: int = 0
var stopped_ms: int = -1
var running_bad: int = 0


func _initialize() -> void:
	b = Bag.new()
	view = SubViewport.new()
	view.size = Vector2i(640, 480)
	view.world_2d = World2D.new()
	view.transparent_bg = true
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	# White particles that stay where they are emitted: no gravity, no speed, from a point.
	var process: ParticleProcessMaterial = ParticleProcessMaterial.new()
	process.gravity = Vector3.ZERO
	var mesh: QuadMesh = QuadMesh.new()
	mesh.size = Vector2(20, 20)
	# A node-drawn system, the control: where it does not read back, nothing can be checked.
	var control: GPUParticles2D = GPUParticles2D.new()
	control.process_material = process
	control.amount = 4
	control.lifetime = 100.0
	# Without a texture the node draws each particle one pixel wide; a white 20-pixel square
	# draws it the size of the bare systems' mesh.
	var white: Image = Image.create(20, 20, false, Image.FORMAT_RGBA8)
	white.fill(Color(1, 1, 1))
	control.texture = ImageTexture.create_from_image(white)
	control.position = Vector2(320, 400)
	view.add_child(control)
	get_root().add_child(view)
	# The control keeps the material alive; the mesh is held by this script's run only.
	set_meta("mesh", mesh)
	b.canvas_particles_place(view.world_2d.canvas, process.get_rid(), mesh.get_rid())
	started_ms = Time.get_ticks_msec()


func _process(_delta: float) -> bool:
	var now: int = Time.get_ticks_msec()
	if stopped_ms < 0:
		if now - started_ms < RUN_MS:
			return false
		var img: Image = view.get_texture().get_image()
		if not _lit(img.get_pixel(320, 400), Color(1, 1, 1)):
			b.canvas_particles_done()
			print("canvas particles render: SKIP no readback")
			return true
		running_bad += _check("first system emitting, tinted red", img.get_pixel(120, 240), Color(1, 0, 0))
		running_bad += _check("middle system never started", img.get_pixel(320, 240), Color(0, 0, 0))
		running_bad += _check("third system emitting, tinted green", img.get_pixel(520, 240), Color(0, 1, 0))
		running_bad += _check("fourth system emitting", img.get_pixel(320, 100), Color(1, 1, 1))
		b.canvas_particles_stop()
		stopped_ms = now
		return false
	if now - stopped_ms < STOP_WAIT_MS:
		return false
	var img: Image = view.get_texture().get_image()
	var bad: int = running_bad
	bad += _check("first system's particles where they were emitted", img.get_pixel(120, 240), Color(1, 0, 0))
	bad += _check("first system's particles not following it", img.get_pixel(120, 100), Color(0, 0, 0))
	bad += _check("third system stopped, its particles gone", img.get_pixel(520, 240), Color(0, 0, 0))
	bad += _check("fourth system restarted while stopped, its particles cleared", img.get_pixel(320, 100), Color(0, 0, 0))
	b.canvas_particles_done()
	Verdict.report("canvas particles", bad)
	return true


# 0 if `got` is lit as `want`, else 1, printing what `what` drew.
func _check(what: String, got: Color, want: Color) -> int:
	if _lit(got, want):
		return 0
	print("FAIL: ", what, " drew ", got, " for ", want)
	return 1


# Whether `got` is lit in `want`'s channels and dark in the others: each channel `want` has above
# 0.3, each it lacks below 0.05.
func _lit(got: Color, want: Color) -> bool:
	for c: int in 3:
		var g: float = [got.r, got.g, got.b][c]
		var w: float = [want.r, want.g, want.b][c]
		if (w > 0.5 and g < 0.3) or (w < 0.5 and g > 0.05):
			return false
	return true
