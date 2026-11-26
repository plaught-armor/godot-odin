extends Node3D
## Rigid spheres poured into a pit, each a physics server body with no node, all drawn as the
## instances of one MultiMesh. Each physics tick reads every body's transform and sends them all in
## one buffer; physics interpolation blends them between ticks. The readout times that sync alone,
## not the physics step, which costs the same on both backends.

const SEED: int = 777
const MIN_COUNT: int = 500
const MAX_COUNT: int = 32000
## The pit's inside half-width and wall height, and the half-width of the floor round it, which
## catches what spills over (m).
const PIT: float = 20.0
const WALL: float = 4.0
const FLOOR: float = 50.0
## Spheres per layer side as they are poured, and their spacing (m).
const SIDE: int = 16
const SPACING: float = 1.4
const RADIUS: float = 0.5

var _odin_backend: bool = true
var _count: int = 4000
var _odin: SwarmOdin = SwarmOdin.new()
var _gd: SwarmSim = SwarmSim.new()
var _bodies: Array[RID] = []
var _shape: RID
var _multimesh: MultiMesh = MultiMesh.new()
var _spent: int = 0
var _interpolated_before: bool = false
var _hud: DemoHud = DemoHud.new(
	"Rigid body swarm",
	"Up/Down double/halve the bodies   timed: the sync of transforms to the MultiMesh",
)


func _ready() -> void:
	_interpolated_before = get_tree().physics_interpolation
	get_tree().physics_interpolation = true
	_shape = PhysicsServer3D.sphere_shape_create()
	PhysicsServer3D.shape_set_data(_shape, RADIUS)
	_add_pit()
	var sphere: SphereMesh = SphereMesh.new()
	sphere.radius = RADIUS
	sphere.height = RADIUS * 2.0
	sphere.radial_segments = 12
	sphere.rings = 6
	var look: StandardMaterial3D = StandardMaterial3D.new()
	look.albedo_color = Color(1.0, 0.6, 0.2)
	sphere.material = look
	_multimesh.transform_format = MultiMesh.TRANSFORM_3D
	_multimesh.mesh = sphere
	var instance: MultiMeshInstance3D = MultiMeshInstance3D.new()
	instance.multimesh = _multimesh
	add_child(instance)
	var camera: Camera3D = Camera3D.new()
	camera.position = Vector3(0.0, 32.0, 44.0)
	add_child(camera)
	camera.look_at(Vector3(0.0, 2.0, 0.0))
	var sun: DirectionalLight3D = DirectionalLight3D.new()
	sun.rotation = Vector3(-1.0, 0.6, 0.0)
	add_child(sun)
	_hud.backend_toggled.connect(_on_backend_toggled)
	_hud.reset_requested.connect(_reset)
	add_child(_hud)
	_reset()


func _exit_tree() -> void:
	_free_bodies()
	PhysicsServer3D.free_rid(_shape)
	get_tree().physics_interpolation = _interpolated_before


## A floor and the four walls of the pit on it, each a box of the same static body.
func _add_pit() -> void:
	var pit: StaticBody3D = StaticBody3D.new()
	add_child(pit)
	var wall_at: float = PIT + 0.5
	var boxes: Array[AABB] = [
		AABB(Vector3(-FLOOR, -1.0, -FLOOR), Vector3(FLOOR * 2.0, 1.0, FLOOR * 2.0)),
		AABB(Vector3(-wall_at - 0.5, 0.0, -PIT), Vector3(1.0, WALL, PIT * 2.0)),
		AABB(Vector3(wall_at - 0.5, 0.0, -PIT), Vector3(1.0, WALL, PIT * 2.0)),
		AABB(Vector3(-PIT - 1.0, 0.0, -wall_at - 0.5), Vector3(PIT * 2.0 + 2.0, WALL, 1.0)),
		AABB(Vector3(-PIT - 1.0, 0.0, wall_at - 0.5), Vector3(PIT * 2.0 + 2.0, WALL, 1.0)),
	]
	var stone: StandardMaterial3D = StandardMaterial3D.new()
	stone.albedo_color = Color(0.35, 0.37, 0.42)
	for box: AABB in boxes:
		var shape: BoxShape3D = BoxShape3D.new()
		shape.size = box.size
		var collider: CollisionShape3D = CollisionShape3D.new()
		collider.shape = shape
		collider.position = box.get_center()
		pit.add_child(collider)
		var mesh: BoxMesh = BoxMesh.new()
		mesh.size = box.size
		mesh.material = stone
		var view: MeshInstance3D = MeshInstance3D.new()
		view.mesh = mesh
		view.position = box.get_center()
		pit.add_child(view)


func _unhandled_input(event: InputEvent) -> void:
	var key: InputEventKey = event as InputEventKey
	if key == null or not key.pressed:
		return
	if key.keycode == KEY_UP and _count < MAX_COUNT:
		_count *= 2
		_reset()
	elif key.keycode == KEY_DOWN and _count > MIN_COUNT:
		@warning_ignore("integer_division")
		_count /= 2
		_reset()


func _physics_process(_delta: float) -> void:
	var start: int = Time.get_ticks_usec()
	if _odin_backend:
		_odin.sync()
	else:
		_gd.sync()
	_spent = Time.get_ticks_usec() - start


func _process(_delta: float) -> void:
	_hud.show_frame(_odin_backend, _spent, "%d bodies" % _count)


## The same bodies, now synced by the other backend.
func _on_backend_toggled() -> void:
	_odin_backend = not _odin_backend
	_setup_backends()
	_hud.restart()


## Pours the bodies again: layers of SIDE by SIDE spheres over the pit, each layer shifted by a
## random offset from the seed so the stack topples.
func _reset() -> void:
	_free_bodies()
	var space: RID = get_world_3d().space
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = SEED
	var shift: Vector2 = Vector2()
	for i: int in _count:
		@warning_ignore("integer_division")
		var layer: int = i / (SIDE * SIDE)
		if i % (SIDE * SIDE) == 0:
			shift = Vector2(rng.randf_range(-0.5, 0.5), rng.randf_range(-0.5, 0.5))
		@warning_ignore("integer_division")
		var row: int = i % (SIDE * SIDE) / SIDE
		var spot: Vector3 = Vector3(
			(i % SIDE - SIDE * 0.5 + 0.5) * SPACING + shift.x,
			2.0 + layer * SPACING,
			(row - SIDE * 0.5 + 0.5) * SPACING + shift.y,
		)
		var b: RID = PhysicsServer3D.body_create()
		PhysicsServer3D.body_set_mode(b, PhysicsServer3D.BODY_MODE_RIGID)
		PhysicsServer3D.body_add_shape(b, _shape)
		PhysicsServer3D.body_set_state(
			b,
			PhysicsServer3D.BODY_STATE_TRANSFORM,
			Transform3D(Basis(), spot),
		)
		PhysicsServer3D.body_set_space(b, space)
		_bodies.append(b)
	# The format changes only on an empty multimesh.
	_multimesh.instance_count = 0
	_multimesh.instance_count = _count
	_setup_backends()
	_hud.restart()


## Gives the bodies to the current backend, and none to the other.
func _setup_backends() -> void:
	var none: Array[RID] = []
	var rid: RID = _multimesh.get_rid()
	_odin.setup(_bodies if _odin_backend else none, rid)
	_gd.setup(none if _odin_backend else _bodies, rid)


func _free_bodies() -> void:
	for b: RID in _bodies:
		PhysicsServer3D.free_rid(b)
	_bodies.clear()
