extends Node3D
## Endless terrain: the camera flies a fixed path over noise terrain streamed in 64-unit chunks.
## Worker threads build each chunk's arrays; the main thread only attaches finished chunks as bare
## RenderingServer instances and frees those left behind, so the frame stays smooth however fast
## the camera flies, as long as the workers keep up.

const SEED: int = 777
const RADIUS: int = 7
## World units per second at speed 1.
const BASE_SPEED: float = 40.0
const ALTITUDE: float = 70.0
## How far the path swings to either side, and over how many units along it.
const SWING: float = 300.0
const SWING_LENGTH: float = 2400.0

var _odin_backend: bool = true
var _speed: float = 1.0
## Distance flown along the path.
var _along: float = 0.0
var _cap: int = ChunkStreamGd.worker_cap()
var _odin: ChunkStreamOdin = ChunkStreamOdin.new()
var _gd: ChunkStreamGd = ChunkStreamGd.new()
var _material: StandardMaterial3D = StandardMaterial3D.new()
var _camera: Camera3D = Camera3D.new()
## Over the last second: the slowest frame, and the chunks built, counted from `_window_start`.
var _window_start: float = 0.0
var _window_worst: float = 0.0
var _window_built: int = 0
var _shown_worst: float = 0.0
var _shown_rate: int = 0
var _hud: DemoHud = DemoHud.new("Endless terrain", "Up/Down double or halve the speed")


func _ready() -> void:
	_material.vertex_color_use_as_albedo = true
	_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	var sun: DirectionalLight3D = DirectionalLight3D.new()
	sun.rotation = Vector3(-0.9, 0.5, 0.0)
	add_child(sun)
	var environment: Environment = Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color(0.45, 0.6, 0.8)
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(0.5, 0.55, 0.65)
	environment.fog_enabled = true
	environment.fog_light_color = Color(0.45, 0.6, 0.8)
	environment.fog_density = 0.002
	var world: WorldEnvironment = WorldEnvironment.new()
	world.environment = environment
	add_child(world)
	_camera.far = 1200.0
	add_child(_camera)
	_hud.backend_toggled.connect(_on_backend_toggled)
	_hud.reset_requested.connect(_reset)
	add_child(_hud)
	_reset()


func _exit_tree() -> void:
	_odin.reset()
	_gd.reset()


func _unhandled_input(event: InputEvent) -> void:
	var key: InputEventKey = event as InputEventKey
	if key == null or not key.pressed or key.echo:
		return
	if key.keycode == KEY_UP:
		_speed = minf(_speed * 2.0, 16.0)
	elif key.keycode == KEY_DOWN:
		_speed = maxf(_speed * 0.5, 0.25)


func _process(delta: float) -> void:
	_along += delta * _speed * BASE_SPEED
	var here: Vector3 = path_point(_along)
	_camera.look_at_from_position(here, path_point(_along + 60.0) + Vector3(0.0, -35.0, 0.0))
	var start: int = Time.get_ticks_usec()
	var built: int = 0
	var in_flight: int = 0
	if _odin_backend:
		_odin.update(here.x, here.z)
		built = _odin.built
		in_flight = _odin.in_flight
	else:
		_gd.update(here.x, here.z)
		built = _gd.built
		in_flight = _gd.in_flight
	var used: int = Time.get_ticks_usec() - start
	var now: float = Time.get_ticks_msec() / 1000.0
	_window_worst = maxf(_window_worst, delta * 1000.0)
	if now - _window_start >= 1.0:
		_shown_worst = _window_worst
		_shown_rate = roundi((built - _window_built) / (now - _window_start))
		_window_start = now
		_window_worst = 0.0
		_window_built = built
	_hud.show_frame(
		_odin_backend,
		used,
		(
			(
				"%d chunks/s    %d in flight (cap %d)    %d attaches a frame    worst frame %.1f ms    speed %sx"
				% [_shown_rate, in_flight, _cap, ChunkStreamGd.ATTACH_BUDGET, _shown_worst, _speed]
			)
		),
	)


## The point `along` units down the flight path: straight on along x, swinging from side to side.
static func path_point(along: float) -> Vector3:
	return Vector3(along, ALTITUDE, SWING * sin(along * TAU / SWING_LENGTH))


func _on_backend_toggled() -> void:
	_odin_backend = not _odin_backend
	_reset()


## Empties both streams, waiting for their tasks, and starts the flight over on the current one.
func _reset() -> void:
	var scenario: RID = get_world_3d().scenario
	_odin.setup(SEED, RADIUS, _cap, scenario, _material.get_rid())
	_gd.setup(SEED, RADIUS, _cap, scenario, _material.get_rid())
	_along = 0.0
	_window_start = Time.get_ticks_msec() / 1000.0
	_window_worst = 0.0
	_window_built = 0
	_shown_worst = 0.0
	_shown_rate = 0
	_hud.restart()
