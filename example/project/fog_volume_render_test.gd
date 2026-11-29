extends SceneTree

# Bag.fog_volume_place's bare fog volumes against what they drew, on a real renderer. example/build.sh
# runs it once per rendering method when a display is there. The view looks down on a black
# background through volumetric fog of density 0, so only the volumes draw, each by its material's
# emission:
# - A red 5 by 5 box must draw red at its middle and at 2.1 to either side, which its size reaches
#   and the server's default 2-wide box does not.
# - A red 5 by 5 ellipsoid must draw red at its middle and nothing at 2.1 to either side, outside
#   the ellipsoid but inside its box.
# - A blue volume left at the server's default size must draw blue at its middle and nothing 1.6
#   off it.
# The Mobile and Compatibility renderers have no volumetric fog, and warn or fail to build the fog
# shader when asked for it, so on them it makes nothing and prints SKIP. On Forward+ a red FogVolume
# node, the control, that does not draw makes it print SKIP too, which example/build.sh fails.

const Verdict: GDScript = preload("res://render_verdict.gd")

const FRAMES: int = 8
# Where world x and z land in a 640 by 480 view: an orthographic camera 20 units tall, looking
# down with -z up the screen.
const PIXELS_PER_UNIT: float = 24.0
const RED: Color = Color(1, 0, 0)
const BLUE: Color = Color(0, 0, 1)
const BLACK: Color = Color(0, 0, 0)
# Left null on a renderer with no volumetric fog, which makes nothing.
var b: Bag
var frames: int = 0
var view: SubViewport
# Held so the materials outlive the volumes that read them.
var materials: Array[FogMaterial] = []


func _initialize() -> void:
	if RenderingServer.get_current_rendering_method() != "forward_plus":
		return
	b = Bag.new()
	# Froxels fine enough, and unblurred, that a volume's edge lands within a unit of where it is.
	RenderingServer.environment_set_volumetric_fog_volume_size(256, 64)
	RenderingServer.environment_set_volumetric_fog_filter_active(false)
	view = _view_3d()
	var control: FogVolume = FogVolume.new()
	control.material = _material(RED)
	control.position = Vector3(0, 0, -6)
	view.add_child(control)
	get_root().add_child(view)
	b.fog_volume_place(view.world_3d.scenario, _material(RED).get_rid(), _material(BLUE).get_rid())


# A 640 by 480 view from above, in a world of its own with no ambient light, a linear tonemap and
# volumetric fog of density 0 with no temporal reprojection, so it settles in one frame.
func _view_3d() -> SubViewport:
	var v: SubViewport = SubViewport.new()
	v.size = Vector2i(640, 480)
	v.world_3d = World3D.new()
	var env: Environment = Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = BLACK
	env.ambient_light_source = Environment.AMBIENT_SOURCE_DISABLED
	env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	env.volumetric_fog_enabled = true
	env.volumetric_fog_density = 0.0
	env.volumetric_fog_temporal_reprojection_enabled = false
	v.world_3d.environment = env
	v.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	var cam: Camera3D = Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = 20.0
	cam.look_at_from_position(Vector3(0, 10, 0), Vector3.ZERO, Vector3(0, 0, -1))
	v.add_child(cam)
	return v


# A fog material that only shines `c`, with a black albedo.
func _material(c: Color) -> FogMaterial:
	var m: FogMaterial = FogMaterial.new()
	m.albedo = BLACK
	m.emission = c
	materials.append(m)
	return m


func _process(_delta: float) -> bool:
	if b == null:
		print("fog volume render: SKIP no fog")
		return true
	frames += 1
	if frames < FRAMES:
		return false
	var img: Image = view.get_texture().get_image()
	if not _lit(_at(img, 0, -6), RED):
		b.fog_volume_done()
		print("fog volume render: SKIP no fog")
		return true
	var bad: int = 0
	bad += _check("red box", _at(img, -7, 0), RED)
	bad += _check("red box 2.1 off its middle", _at(img, -4.9, 2.1), RED)
	bad += _check("red ellipsoid", _at(img, 0, 0), RED)
	bad += _check("red ellipsoid 2.1 off its middle", _at(img, 2.1, 2.1), BLACK)
	bad += _check("blue volume", _at(img, 7, 0), BLUE)
	bad += _check("blue volume 1.6 off its middle", _at(img, 8.6, 0), BLACK)
	b.fog_volume_done()
	Verdict.report("fog volume", bad)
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


# Whether `got` is lit in `want`'s channels and dark in the others: each channel `want` has above
# 0.3, each it lacks below 0.05.
func _lit(got: Color, want: Color) -> bool:
	for c: int in 3:
		var g: float = [got.r, got.g, got.b][c]
		var w: float = [want.r, want.g, want.b][c]
		if (w > 0.5 and g < 0.3) or (w < 0.5 and g > 0.05):
			return false
	return true
