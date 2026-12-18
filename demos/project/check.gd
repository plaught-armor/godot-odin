extends SceneTree
## Runs each demo's Odin and GDScript backends from one seed, compares their outputs exactly, prints
## both timings, then opens every scene for a few frames on each backend. Quits 0 on success, 1 on any failure.
##   godot --headless --path demos/project -s check.gd

const SEED: int = 20261111
const SCENE_FRAMES: int = 6
## The frame of each scene that presses Tab, switching it to GDScript.
const TOGGLE_FRAME: int = 3

var _scenes: PackedStringArray = [
	"res://menu.tscn",
	"res://boids/boids.tscn",
	"res://sand/sand.tscn",
	"res://flow/flow.tscn",
	"res://terrain/terrain.tscn",
	"res://swarm/swarm.tscn",
	"res://churn/churn.tscn",
]
var _failures: int = 0
var _scene: int = -1
var _frames: int = 0
var _gate: ErrorGate = ErrorGate.new()


func _initialize() -> void:
	OS.add_logger(_gate)
	_check_boids()
	_check_sand()
	_check_flow()
	_check_terrain()
	_check_swarm()
	_check_churn()


func _process(_delta: float) -> bool:
	_frames += 1
	if _scene >= 0 and _frames == TOGGLE_FRAME:
		var tab: InputEventKey = InputEventKey.new()
		tab.keycode = KEY_TAB
		tab.pressed = true
		Input.parse_input_event(tab)
	if _scene >= 0 and _frames < SCENE_FRAMES:
		return false
	_scene += 1
	_frames = 0
	if _scene >= _scenes.size():
		OS.remove_logger(_gate)
		if _gate.count() > 0:
			_fail("%d errors or warnings above" % _gate.count())
		print("demos: PASS" if _failures == 0 else "demos: FAIL (%d)" % _failures)
		quit(0 if _failures == 0 else 1)
		return true
	var err: Error = change_scene_to_file(_scenes[_scene])
	if err != OK:
		_fail("cannot open %s: %s" % [_scenes[_scene], error_string(err)])
	return false


func _fail(what: String) -> void:
	print("FAIL: ", what)
	_failures += 1


## Prints the two timings; `odin_us` and `gd_us` cover the same work.
func _report(demo: String, odin_us: int, gd_us: int) -> void:
	var speedup: float = float(gd_us) / maxf(float(odin_us), 1.0)
	print(
		(
			"%-8s odin %8.2f ms   gdscript %9.2f ms   %6.1fx"
			% [demo, odin_us / 1000.0, gd_us / 1000.0, speedup]
		)
	)


func _same_floats(demo: String, a: PackedFloat32Array, b: PackedFloat32Array) -> void:
	if a.size() != b.size():
		_fail("%s: %d floats against %d" % [demo, a.size(), b.size()])
		return
	for i: int in a.size():
		if a[i] != b[i]:
			_fail("%s: float %d is %s in Odin, %s in GDScript" % [demo, i, a[i], b[i]])
			return


func _same_bytes(demo: String, a: PackedByteArray, b: PackedByteArray) -> void:
	if a.size() != b.size():
		_fail("%s: %d bytes against %d" % [demo, a.size(), b.size()])
		return
	for i: int in a.size():
		if a[i] != b[i]:
			_fail("%s: byte %d is %d in Odin, %d in GDScript" % [demo, i, a[i], b[i]])
			return


func _check_boids() -> void:
	const COUNT: int = 2000
	const STEPS: int = 60
	var odin: BoidsOdin = BoidsOdin.new()
	var gd: BoidsSim = BoidsSim.new()
	odin.setup(COUNT, 1280.0, 720.0, SEED)
	gd.setup(COUNT, 1280.0, 720.0, SEED)
	_same_floats("boids setup", odin.buffer, gd.buffer)
	odin.set_pointer(640.0, 360.0, 40000.0)
	gd.set_pointer(640.0, 360.0, 40000.0)
	var t0: int = Time.get_ticks_usec()
	for s: int in STEPS:
		odin.step(1.0 / 60.0)
	var t1: int = Time.get_ticks_usec()
	for s: int in STEPS:
		gd.step(1.0 / 60.0)
	var t2: int = Time.get_ticks_usec()
	_same_floats("boids", odin.buffer, gd.buffer)
	_report("boids", t1 - t0, t2 - t1)


func _check_sand() -> void:
	const W: int = 480
	const H: int = 270
	const STEPS: int = 120
	var odin: SandOdin = SandOdin.new()
	var gd: SandSim = SandSim.new()
	odin.setup(W, H, SEED)
	gd.setup(W, H, SEED)
	for sim: int in 2:
		for k: int in 6:
			var x: int = 40 + k * 80
			if sim == 0:
				odin.paint(x, 200, 30, SandOdin.WALL)
				odin.paint(x, 60, 25, SandOdin.SAND if k % 2 == 0 else SandOdin.WATER)
			else:
				gd.paint(x, 200, 30, SandSim.WALL)
				gd.paint(x, 60, 25, SandSim.SAND if k % 2 == 0 else SandSim.WATER)
	var grains: int = odin.count(SandOdin.SAND)
	var drops: int = odin.count(SandOdin.WATER)
	var t0: int = Time.get_ticks_usec()
	for s: int in STEPS:
		odin.step()
	var t1: int = Time.get_ticks_usec()
	for s: int in STEPS:
		gd.step()
	var t2: int = Time.get_ticks_usec()
	_same_bytes("sand", odin.image_data, gd.image_data)
	if odin.count(SandOdin.SAND) != grains or odin.count(SandOdin.WATER) != drops:
		_fail("sand: grains or drops appeared or vanished")
	_report("sand", t1 - t0, t2 - t1)


func _check_flow() -> void:
	const STEPS: int = 120
	var odin: FlowOdin = FlowOdin.new()
	var gd: FlowSim = FlowSim.new()
	odin.setup(256, 144, 5.0, 4000, SEED)
	gd.setup(256, 144, 5.0, 4000, SEED)
	_same_bytes("flow field", odin.field_image, gd.field_image)
	var t0: int = Time.get_ticks_usec()
	for s: int in STEPS:
		if s % 30 == 29:
			odin.set_target(200.0 + s * 5.0, 100.0 + s * 2.0)
		odin.step(1.0 / 60.0)
	var t1: int = Time.get_ticks_usec()
	for s: int in STEPS:
		if s % 30 == 29:
			gd.set_target(200.0 + s * 5.0, 100.0 + s * 2.0)
		gd.step(1.0 / 60.0)
	var t2: int = Time.get_ticks_usec()
	_same_bytes("flow field", odin.field_image, gd.field_image)
	_same_floats("flow units", odin.buffer, gd.buffer)
	if odin.rebuilds() != gd.rebuilds() or odin.rebuilds() < 2:
		_fail("flow: %d rebuilds in Odin, %d in GDScript" % [odin.rebuilds(), gd.rebuilds()])
	_report("flow", t1 - t0, t2 - t1)


func _check_terrain() -> void:
	const SIZE: int = 256
	var odin: TerrainOdin = TerrainOdin.new()
	var gd: TerrainSim = TerrainSim.new()
	var t0: int = Time.get_ticks_usec()
	odin.build(SIZE, 6, 4.0, 20.0, SEED)
	var t1: int = Time.get_ticks_usec()
	gd.build(SIZE, 6, 4.0, 20.0, SEED)
	var t2: int = Time.get_ticks_usec()
	if odin.vertices != gd.vertices:
		_fail("terrain: vertices differ")
	if odin.normals != gd.normals:
		_fail("terrain: normals differ")
	if odin.colors != gd.colors:
		_fail("terrain: colours differ")
	if odin.indices != gd.indices:
		_fail("terrain: indices differ")
	_report("terrain", t1 - t0, t2 - t1)


## Both backends sync the same bodies, each turned at random from the seed so every float of the
## basis counts, into a multimesh each; the two buffers the server holds must match, and match the
## bodies' own transforms.
func _check_swarm() -> void:
	const COUNT: int = 10000
	const STEPS: int = 60
	var space: RID = PhysicsServer3D.space_create()
	var shape: RID = PhysicsServer3D.sphere_shape_create()
	PhysicsServer3D.shape_set_data(shape, 0.5)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = SEED
	var bodies: Array[RID] = []
	for i: int in COUNT:
		var b: RID = PhysicsServer3D.body_create()
		PhysicsServer3D.body_set_mode(b, PhysicsServer3D.BODY_MODE_RIGID)
		PhysicsServer3D.body_add_shape(b, shape)
		var axis: Vector3 = Vector3(rng.randf() - 0.5, rng.randf() - 0.5, rng.randf() + 0.1).normalized()
		var spot: Vector3 = Vector3(
			rng.randf_range(-50, 50),
			rng.randf_range(0, 50),
			rng.randf_range(-50, 50),
		)
		var at: Transform3D = Transform3D(Basis(axis, rng.randf_range(-PI, PI)), spot)
		PhysicsServer3D.body_set_state(b, PhysicsServer3D.BODY_STATE_TRANSFORM, at)
		PhysicsServer3D.body_set_space(b, space)
		bodies.append(b)
	var meshes: Array[RID] = [
		RenderingServer.multimesh_create(),
		RenderingServer.multimesh_create(),
	]
	for m: RID in meshes:
		RenderingServer.multimesh_allocate_data(m, COUNT, RenderingServer.MULTIMESH_TRANSFORM_3D)
	var odin: SwarmOdin = SwarmOdin.new()
	var gd: SwarmSim = SwarmSim.new()
	odin.setup(bodies, meshes[0])
	gd.setup(bodies, meshes[1])
	var t0: int = Time.get_ticks_usec()
	for s: int in STEPS:
		odin.sync()
	var t1: int = Time.get_ticks_usec()
	for s: int in STEPS:
		gd.sync()
	var t2: int = Time.get_ticks_usec()
	var drawn: PackedFloat32Array = RenderingServer.multimesh_get_buffer(meshes[0])
	_same_floats("swarm", drawn, RenderingServer.multimesh_get_buffer(meshes[1]))
	var last: int = COUNT - 1
	var t: Transform3D = PhysicsServer3D.body_get_state(
		bodies[last],
		PhysicsServer3D.BODY_STATE_TRANSFORM,
	)
	var want: PackedFloat32Array = [
		t.basis.x.x,
		t.basis.y.x,
		t.basis.z.x,
		t.origin.x,
		t.basis.x.y,
		t.basis.y.y,
		t.basis.z.y,
		t.origin.y,
		t.basis.x.z,
		t.basis.y.z,
		t.basis.z.z,
		t.origin.z,
	]
	_same_floats("swarm body", drawn.slice(last * 12), want)
	_report("swarm", t1 - t0, t2 - t1)
	odin = null
	gd = null
	for m: RID in meshes:
		RenderingServer.free_rid(m)
	for b: RID in bodies:
		PhysicsServer3D.free_rid(b)
	PhysicsServer3D.free_rid(shape)
	PhysicsServer3D.free_rid(space)


## Both backends churn the same projectiles from one seed into a multimesh each: the two buffers
## the server holds must match, and so must the live, tagged and despawned counts. The pool fills
## within the run, so a full pool's dropped spawns are checked too.
func _check_churn() -> void:
	const CAPACITY: int = 65536
	const STEPS: int = 120
	const SPAWNS: int = 1200
	var meshes: Array[RID] = [
		RenderingServer.multimesh_create(),
		RenderingServer.multimesh_create(),
	]
	for m: RID in meshes:
		RenderingServer.multimesh_allocate_data(m, CAPACITY, RenderingServer.MULTIMESH_TRANSFORM_2D, true)
	var odin: ChurnOdin = ChurnOdin.new()
	var gd: ChurnSim = ChurnSim.new()
	odin.setup(CAPACITY, 1280.0, 720.0, SEED, meshes[0])
	gd.setup(CAPACITY, 1280.0, 720.0, SEED, meshes[1])
	var full: bool = false
	var t0: int = Time.get_ticks_usec()
	for s: int in STEPS:
		odin.step(1.0 / 60.0, SPAWNS)
		full = full or odin.live() == CAPACITY
	var t1: int = Time.get_ticks_usec()
	for s: int in STEPS:
		gd.step(1.0 / 60.0, SPAWNS)
	var t2: int = Time.get_ticks_usec()
	_same_floats(
		"churn",
		RenderingServer.multimesh_get_buffer(meshes[0]),
		RenderingServer.multimesh_get_buffer(meshes[1]),
	)
	var counts: Array[int] = [odin.live(), odin.tagged(), odin.despawned()]
	if counts != [gd.live(), gd.tagged(), gd.despawned()]:
		_fail("churn: Odin counts %s, GDScript %s" % [counts, [gd.live(), gd.tagged(), gd.despawned()]])
	if not full or counts[1] == 0 or counts[2] == 0:
		_fail("churn: the pool never filled, or nothing was tagged or despawned: %s" % [counts])
	_report("churn", t1 - t0, t2 - t1)
	odin = null
	gd = null
	for m: RID in meshes:
		RenderingServer.free_rid(m)


## Counts every error and warning reported while it is installed, from any thread, so that one the
## checks themselves do not catch still fails the run.
class ErrorGate:
	extends Logger
	var _lock: Mutex = Mutex.new()
	var _count: int = 0

	func _log_error(
		_function: String,
		_file: String,
		_line: int,
		_code: String,
		_rationale: String,
		_editor_notify: bool,
		_error_type: int,
		_script_backtraces: Array[ScriptBacktrace],
	) -> void:
		_lock.lock()
		_count += 1
		_lock.unlock()

	func count() -> int:
		_lock.lock()
		var n: int = _count
		_lock.unlock()
		return n
