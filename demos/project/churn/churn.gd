extends Node2D
## Spawn churn: thousands of short-lived projectiles, a batch spawned every frame and the expired
## ones despawned, so entities come and go all the time. Odin keeps them as dense columns behind a
## handle pool and holds the tagged ones in a handle set; GDScript keeps packed arrays with an id
## to row Dictionary and a Dictionary of tagged ids.

const SEED: int = 777
const CAPACITY: int = 65536
const MIN_RATE: int = 25
const MAX_RATE: int = 3200

var _odin_backend: bool = true
var _rate: int = 200
var _odin: ChurnOdin = ChurnOdin.new()
var _gd: ChurnSim = ChurnSim.new()
var _multimesh: MultiMesh = MultiMesh.new()
var _hud: DemoHud = DemoHud.new(
	"Spawn churn",
	"Up/Down double/halve the spawn rate   red: tagged by the sweeping zone",
)


func _ready() -> void:
	var mesh: ArrayMesh = ArrayMesh.new()
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = PackedVector2Array(
		[Vector2(5.0, 0.0), Vector2(-3.0, 2.0), Vector2(-3.0, -2.0)]
	)
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	_multimesh.transform_format = MultiMesh.TRANSFORM_2D
	_multimesh.use_colors = true
	_multimesh.mesh = mesh
	_multimesh.instance_count = CAPACITY
	_multimesh.visible_instance_count = 0
	var instance: MultiMeshInstance2D = MultiMeshInstance2D.new()
	instance.multimesh = _multimesh
	add_child(instance)
	_hud.backend_toggled.connect(_on_backend_toggled)
	_hud.reset_requested.connect(_reset)
	add_child(_hud)
	_reset()


func _unhandled_input(event: InputEvent) -> void:
	var key: InputEventKey = event as InputEventKey
	if key == null or not key.pressed:
		return
	if key.keycode == KEY_UP and _rate < MAX_RATE:
		_rate *= 2
	elif key.keycode == KEY_DOWN and _rate > MIN_RATE:
		@warning_ignore("integer_division")
		_rate /= 2


func _process(delta: float) -> void:
	var dt: float = minf(delta, 1.0 / 30.0)
	var start: int = Time.get_ticks_usec()
	if _odin_backend:
		_odin.step(dt, _rate)
	else:
		_gd.step(dt, _rate)
	var spent: int = Time.get_ticks_usec() - start
	var live: int = _odin.live() if _odin_backend else _gd.live()
	var tagged: int = _odin.tagged() if _odin_backend else _gd.tagged()
	_hud.show_frame(
		_odin_backend,
		spent,
		"%d live   %d tagged   %d spawned per frame" % [live, tagged, _rate],
	)


func _on_backend_toggled() -> void:
	_odin_backend = not _odin_backend
	_reset()


## Starts over from the same seed on the current backend, with no projectiles.
func _reset() -> void:
	var size: Vector2 = get_viewport_rect().size
	var rid: RID = _multimesh.get_rid()
	if _odin_backend:
		_gd.clear()
		_odin.setup(CAPACITY, size.x, size.y, SEED, rid)
	else:
		_odin.clear()
		_gd.setup(CAPACITY, size.x, size.y, SEED, rid)
	_hud.restart()
