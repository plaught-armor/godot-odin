extends SceneTree

# Bag.decal_place's bare decals against what they drew, on a real renderer. example/build.sh runs it
# once per rendering method when a display is there. Each view looks down on white 3 by 3 planes,
# one under each decal, since the Mobile renderer draws at most 8 decals on one plane. The lit view
# has a light straight down and its decals' plain textures are albedo:
# - A red decal must draw red, out to 1.2 from its middle, which its 3-wide box reaches and the
#   server's default 2-wide box does not.
# - A white decal tinted green must draw green.
# - A red decal that mixes in no albedo, one on no layer and one faded out by distance must each
#   leave its plane white.
# - Of two red decals raised so the plane is near their boxes' bottoms, with no upper fade, the one
#   with no lower fade must draw full red and the one with lower fade 1 a paler red.
# - Of two red decals tilted 60 degrees, the one with no normal fade must draw red and the one with
#   normal fade 0.999 must leave its plane white.
# The other view has no light and its two decals' blue textures are emission: the one at energy 1
# must shine full blue and the one at energy 0.25 a dimmer blue.
# A red Decal node, the control, that does not draw makes it print SKIP instead, as on the
# Compatibility renderer of 4.7-stable, which draws no decals.

const Verdict: GDScript = preload("res://render_verdict.gd")

const FRAMES: int = 6
# Where world x and z land in a 640 by 480 view: an orthographic camera 20 units tall, looking
# down with -z up the screen.
const PIXELS_PER_UNIT: float = 24.0
const RED: Color = Color(1, 0, 0)
const WHITE: Color = Color(1, 1, 1)
var b: Bag
var frames: int = 0
var view: SubViewport
var dark: SubViewport
# Held so the textures outlive the decals that read them.
var textures: Array[ImageTexture] = []


func _initialize() -> void:
	b = Bag.new()
	view = _view_3d()
	dark = _view_3d()
	var sun: DirectionalLight3D = DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-90, 0, 0)
	sun.light_energy = 0.5
	view.add_child(sun)
	for p: Vector2 in [
		Vector2(-8, -4),
		Vector2(-4, -4),
		Vector2(0, -4),
		Vector2(4, -4),
		Vector2(8, -4),
		Vector2(-8, 4),
		Vector2(-4, 4),
		Vector2(0, 4),
		Vector2(4, 4),
		Vector2(8, 4),
	]:
		_plane(view, p)
	_plane(dark, Vector2(-4, 0))
	_plane(dark, Vector2(4, 0))
	var red: ImageTexture = _texture(RED)
	var control: Decal = Decal.new()
	control.size = Vector3(3, 2, 3)
	control.texture_albedo = red
	control.position = Vector3(0, 0, 4)
	view.add_child(control)
	get_root().add_child(view)
	get_root().add_child(dark)
	b.decal_place(
		view.world_3d.scenario,
		dark.world_3d.scenario,
		red.get_rid(),
		_texture(WHITE).get_rid(),
		_texture(Color(0, 0, 1)).get_rid(),
	)


# A 640 by 480 view from above, in a world of its own with no ambient light and a linear tonemap.
func _view_3d() -> SubViewport:
	var v: SubViewport = SubViewport.new()
	v.size = Vector2i(640, 480)
	v.world_3d = World3D.new()
	var env: Environment = Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0, 0, 0)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_DISABLED
	env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	v.world_3d.environment = env
	v.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	var cam: Camera3D = Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = 20.0
	cam.look_at_from_position(Vector3(0, 10, 0), Vector3.ZERO, Vector3(0, 0, -1))
	v.add_child(cam)
	return v


# A white 3 by 3 plane in `v`, centered on world point (at.x, 0, at.y).
func _plane(v: SubViewport, at: Vector2) -> void:
	var mesh: PlaneMesh = PlaneMesh.new()
	mesh.size = Vector2(3, 3)
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.albedo_color = WHITE
	mat.roughness = 1.0
	mat.metallic_specular = 0.0
	mesh.material = mat
	var plane: MeshInstance3D = MeshInstance3D.new()
	plane.mesh = mesh
	plane.position = Vector3(at.x, 0, at.y)
	v.add_child(plane)


# An 8 by 8 texture all of color `c`.
func _texture(c: Color) -> ImageTexture:
	var img: Image = Image.create(8, 8, false, Image.FORMAT_RGBA8)
	img.fill(c)
	var t: ImageTexture = ImageTexture.create_from_image(img)
	textures.append(t)
	return t


func _process(_delta: float) -> bool:
	frames += 1
	if frames < FRAMES:
		return false
	var img: Image = view.get_texture().get_image()
	if not _lit(_at(img, 0, 4), RED):
		b.decal_done()
		print("decal render: SKIP no decals")
		return true
	var bad: int = 0
	bad += _check("red decal", _at(img, -8, -4), RED)
	bad += _check("red decal 1.2 off its middle", _at(img, -6.8, -4), RED)
	bad += _check("white decal tinted green", _at(img, -4, -4), Color(0, 1, 0))
	bad += _check("decal mixing in no albedo", _at(img, 0, -4), WHITE)
	bad += _check("decal on no layer", _at(img, 4, -4), WHITE)
	bad += _check("decal faded by distance", _at(img, 8, -4), WHITE)
	bad += _check("decal with no lower fade", _at(img, -8, 4), RED)
	bad += _check("tilted decal with no normal fade", _at(img, 4, 4), RED)
	bad += _check("tilted decal with normal fade", _at(img, 8, 4), WHITE)
	var pale: Color = _at(img, -4, 4)
	if pale.r < 0.3 or pale.g < 0.1 or pale.g > pale.r * 0.9:
		print("FAIL: decal with lower fade 1 drew ", pale, ", not a paler red")
		bad += 1
	var d: Image = dark.get_texture().get_image()
	var full: Color = _at(d, -4, 0)
	bad += _check("emission at energy 1", full, Color(0, 0, 1))
	if full.b < 0.9:
		print("FAIL: emission at energy 1 shone ", full, ", not full blue")
		bad += 1
	var dim: Color = _at(d, 4, 0)
	bad += _check("emission at energy 0.25", dim, Color(0, 0, 1))
	if dim.b > full.b * 0.8:
		print("FAIL: emission at energy 0.25 shone ", dim, ", not dimmer than ", full)
		bad += 1
	b.decal_done()
	Verdict.report("decal", bad)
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
