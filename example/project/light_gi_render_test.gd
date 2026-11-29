extends SceneTree

# Bag.light_gi_place's bare spot lights against what they bounce through SDFGI, on a real
# renderer. example/build.sh runs it once per rendering method when a display is there; only
# Forward+ draws SDFGI, so the others print SKIP. Each view looks up from 6 units below at a white
# box 4 units wide, its top lit by a spot light 2.5 units above, under a white ceiling 3 units up
# that only light bounced off the box reaches, under no ambient light:
# - A spot light taking no global illumination must leave the ceiling black.
# - A spot light bouncing into cascade 0 only must leave the ceiling black.
# - A spot light taking only static global illumination, turned down to energy 0 once the bounce
#   settles, must keep the ceiling lit: SDFGI took its bounce in when it voxelized the cascades,
#   and nothing voxelizes them again while the test runs. The control spot light, turned down
#   with it, takes its bounce frame by frame and must leave the ceiling black.
# A node-drawn control spot light, which bounces into every cascade, that does not light the
# ceiling at first makes it print SKIP instead.

const Verdict: GDScript = preload("res://render_verdict.gd")

# SDFGI takes some frames to gather the bounce; 30 reads it settled.
const FRAMES: int = 30
# And to let a dynamic bounce fade once its light turns down: about 75 to reach black, so 120.
const DIM_FRAMES: int = 120
# Where world x and z land in a 640 by 480 view: an orthographic camera 20 units tall.
const PIXELS_PER_UNIT: float = 24.0
var b: Bag
var frames: int = 0
var bad: int = 0
var control: SpotLight3D
var control_view: SubViewport
var disabled_view: SubViewport
var static_view: SubViewport
var cascade_view: SubViewport


func _initialize() -> void:
	if RenderingServer.get_current_rendering_method() != "forward_plus":
		print("light gi render: SKIP no sdfgi")
		quit()
		return
	b = Bag.new()
	control_view = _view_3d()
	disabled_view = _view_3d()
	static_view = _view_3d()
	cascade_view = _view_3d()
	control = SpotLight3D.new()
	control.position = Vector3(0, 2.5, 0)
	control.rotation_degrees = Vector3(-90, 0, 0)
	control.spot_range = 4.0
	control.spot_angle = 30.0
	control.light_energy = 8.0
	control_view.add_child(control)
	for v: SubViewport in [control_view, disabled_view, static_view, cascade_view]:
		get_root().add_child(v)
	b.light_gi_place(
		disabled_view.world_3d.scenario, static_view.world_3d.scenario, cascade_view.world_3d.scenario
	)


# A 640 by 480 view from 6 units below of a white box under a white ceiling, in a world of its own
# with SDFGI on and no ambient light.
func _view_3d() -> SubViewport:
	var v: SubViewport = SubViewport.new()
	v.size = Vector2i(640, 480)
	v.world_3d = World3D.new()
	var env: Environment = Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0, 0, 0)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_DISABLED
	env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	env.sdfgi_enabled = true
	v.world_3d.environment = env
	v.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	var cam: Camera3D = Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = 20.0
	cam.look_at_from_position(Vector3(0, -6, 0), Vector3.ZERO, Vector3(0, 0, -1))
	v.add_child(cam)
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.albedo_color = Color(1, 1, 1)
	mat.roughness = 1.0
	mat.metallic_specular = 0.0
	var ceiling: MeshInstance3D = MeshInstance3D.new()
	var plane: PlaneMesh = PlaneMesh.new()
	plane.size = Vector2(40, 40)
	plane.flip_faces = true
	plane.material = mat
	ceiling.mesh = plane
	ceiling.position = Vector3(0, 3, 0)
	v.add_child(ceiling)
	var box: MeshInstance3D = MeshInstance3D.new()
	var box_mesh: BoxMesh = BoxMesh.new()
	box_mesh.size = Vector3(4, 0.2, 4)
	box_mesh.material = mat
	box.mesh = box_mesh
	v.add_child(box)
	return v


func _process(_delta: float) -> bool:
	# quit() takes effect after the frame, so a skipped run, which made no bag, still gets here.
	if b == null:
		return true
	frames += 1
	if frames == FRAMES:
		return _check_settled()
	if frames < FRAMES + DIM_FRAMES:
		return false
	bad += _check_black("control spot light turned down", _ceiling(control_view))
	var kept: float = _ceiling(static_view)
	if kept < 0.1:
		print("FAIL: spot light with static global illumination turned down lit the ceiling ", kept)
		bad += 1
	b.light_gi_done()
	Verdict.report("light gi", bad)
	return true


# Checks the bounce once it settles, then turns the static and control lights down. True, ending
# the test, when the control light does not light the ceiling.
func _check_settled() -> bool:
	if _ceiling(control_view) < 0.1:
		b.light_gi_done()
		print("light gi render: SKIP no readback")
		return true
	bad += _check_black("spot light with no global illumination", _ceiling(disabled_view))
	bad += _check_black("spot light bouncing into cascade 0 only", _ceiling(cascade_view))
	b.light_gi_dim()
	control.light_energy = 0.0
	return false


# The brightness of `v`'s ceiling just past the box's edge, 2.1 units off its middle.
func _ceiling(v: SubViewport) -> float:
	return v.get_texture().get_image().get_pixel(int(320.0 + 2.1 * PIXELS_PER_UNIT), 240).v


# 0 if `got` is black, else 1, printing what `what` lit.
func _check_black(what: String, got: float) -> int:
	if got < 0.02:
		return 0
	print("FAIL: ", what, " lit the ceiling ", got, " for black")
	return 1
