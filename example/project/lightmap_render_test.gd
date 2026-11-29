extends SceneTree

# Bag.lightmap_place's bare lightmaps against what they lit, on a real renderer. example/build.sh
# runs it once per rendering method when a display is there. Each view shows white planes with UV2
# from above under no light and no ambient light, so all they show is the lightmap they read: an 8
# by 8 texture whose layer 0 is red on its left half and green on its right, and whose layer 1 is
# blue.
# - A plane reading all of layer 0 must show red on its left and green on its right.
# - A plane reading the left half of layer 0 must show red on its right too.
# - A plane reading all of layer 1 must show blue.
# - In a view of its own whose world has camera attributes, a plane reading a lightmap baked at
#   exposure 2 must show its red dimmer than a full 1, as at exposure 1 it does not.
# An unshaded red plane drawn by a node, the control, that does not read back makes it print SKIP
# instead.

const Verdict: GDScript = preload("res://render_verdict.gd")

const FRAMES: int = 6
# Where world x and z land in a 640 by 480 view: an orthographic camera 20 units tall, looking
# down with -z up the screen.
const PIXELS_PER_UNIT: float = 24.0
var b: Bag
var frames: int = 0
var view: SubViewport
var exposure_view: SubViewport
# Held so the texture outlives the lightmaps that read it.
var texture: Texture2DArray


func _initialize() -> void:
	b = Bag.new()
	view = _view_3d()
	exposure_view = _view_3d()
	exposure_view.world_3d.camera_attributes = CameraAttributesPractical.new()
	var control: MeshInstance3D = _plane(view, 6)
	var red: StandardMaterial3D = StandardMaterial3D.new()
	red.albedo_color = Color(1, 0, 0)
	red.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	control.material_override = red
	var full: MeshInstance3D = _plane(view, -6)
	var half: MeshInstance3D = _plane(view, -2)
	var layer: MeshInstance3D = _plane(view, 2)
	var exposed: MeshInstance3D = _plane(exposure_view, 0)
	get_root().add_child(view)
	get_root().add_child(exposure_view)
	texture = _texture()
	b.lightmap_place(
		view.world_3d.scenario,
		exposure_view.world_3d.scenario,
		texture.get_rid(),
		full.get_instance(),
		half.get_instance(),
		layer.get_instance(),
		exposed.get_instance(),
	)


# A 640 by 480 view from above, in a world of its own with no ambient light.
func _view_3d() -> SubViewport:
	var v: SubViewport = SubViewport.new()
	v.size = Vector2i(640, 480)
	v.world_3d = World3D.new()
	var env: Environment = Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0, 0, 0)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_DISABLED
	env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	v.world_3d.environment = env
	v.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	var cam: Camera3D = Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = 20.0
	cam.look_at_from_position(Vector3(0, 10, 0), Vector3.ZERO, Vector3(0, 0, -1))
	v.add_child(cam)
	return v


# A white 3 by 3 plane with UV2 in `v`, centered on world point (x, 0, 0), that takes static global
# illumination, as a lightmap needs.
func _plane(v: SubViewport, x: float) -> MeshInstance3D:
	var mesh: PlaneMesh = PlaneMesh.new()
	mesh.size = Vector2(3, 3)
	mesh.add_uv2 = true
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.albedo_color = Color(1, 1, 1)
	mat.roughness = 1.0
	mat.metallic_specular = 0.0
	mesh.material = mat
	var plane: MeshInstance3D = MeshInstance3D.new()
	plane.mesh = mesh
	plane.position = Vector3(x, 0, 0)
	plane.gi_mode = GeometryInstance3D.GI_MODE_STATIC
	v.add_child(plane)
	return plane


# The 2-layer, 8 by 8 lightmap texture: layer 0 red on its left half and green on its right,
# layer 1 blue.
func _texture() -> Texture2DArray:
	var split: Image = Image.create(8, 8, false, Image.FORMAT_RGBAH)
	split.fill_rect(Rect2i(0, 0, 4, 8), Color(1, 0, 0))
	split.fill_rect(Rect2i(4, 0, 4, 8), Color(0, 1, 0))
	var blue: Image = Image.create(8, 8, false, Image.FORMAT_RGBAH)
	blue.fill(Color(0, 0, 1))
	var t: Texture2DArray = Texture2DArray.new()
	var err: Error = t.create_from_images([split, blue])
	assert(err == OK, "lightmap render: the texture was not made")
	return t


func _process(_delta: float) -> bool:
	frames += 1
	if frames < FRAMES:
		return false
	var img: Image = view.get_texture().get_image()
	if not _lit(_at(img, 6), Color(1, 0, 0)):
		b.lightmap_done()
		print("lightmap render: SKIP no readback")
		return true
	var bad: int = 0
	bad += _check("left of the full plane", _at(img, -7), Color(1, 0, 0))
	bad += _check("right of the full plane", _at(img, -5), Color(0, 1, 0))
	bad += _check("right of the half plane", _at(img, -1.5), Color(1, 0, 0))
	bad += _check("plane on layer 1", _at(img, 2), Color(0, 0, 1))
	var exposed: Color = _at(exposure_view.get_texture().get_image(), -0.5)
	bad += _check("plane baked at exposure 2", exposed, Color(1, 0, 0))
	if exposed.r > 0.9:
		print("FAIL: plane baked at exposure 2 lit ", exposed, ", not dimmed")
		bad += 1
	b.lightmap_done()
	Verdict.report("lightmap", bad)
	return true


# 0 if `got` is lit as `want`, else 1, printing what `what` lit.
func _check(what: String, got: Color, want: Color) -> int:
	if _lit(got, want):
		return 0
	print("FAIL: ", what, " lit ", got, " for ", want)
	return 1


# The pixel of `img` over world point (x, 0, 0).
func _at(img: Image, x: float) -> Color:
	return img.get_pixel(int(320.0 + x * PIXELS_PER_UNIT), 240)


# Whether `got` is lit in `want`'s channels and dark in the others: each channel `want` has above
# 0.3, each it lacks below 0.05.
func _lit(got: Color, want: Color) -> bool:
	for c: int in 3:
		var g: float = [got.r, got.g, got.b][c]
		var w: float = [want.r, want.g, want.b][c]
		if (w > 0.5 and g < 0.3) or (w < 0.5 and g > 0.05):
			return false
	return true
