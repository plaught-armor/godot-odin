class_name ChunkStreamGd
extends RefCounted
## ChunkStreamOdin (demos/src/chunks.odin) in GDScript: streams chunks around a moving point, built
## by ChunkSim on the WorkerThreadPool. Each task puts its slot and chunk on a Mutex-guarded done
## list; `update` takes them off on the main thread into the slots, frees what fell out of range,
## attaches at most ATTACH_BUDGET of the built chunks, nearest first, as bare RenderingServer
## instances and queues the nearest missing chunks, at most `cap` in flight. Every task queued is waited for, by `update` or `reset`.

## The most slots a stream holds: attached, built and queued chunks together.
const SLOTS: int = 512
const MAX_RADIUS: int = 9
## The most chunks a stream attaches in one update, as ChunkStreamOdin's CHUNK_ATTACH_BUDGET.
const ATTACH_BUDGET: int = 8
const SLOT_FREE: int = 0
const SLOT_QUEUED: int = 1
## Built, and its task waited for: waiting its turn to attach.
const SLOT_BUILT: int = 2
const SLOT_ATTACHED: int = 3

## Stream tasks queued and not yet waited for, across every stream. Touched on the main thread only.
static var pending: int = 0

## Chunks attached so far, and built so far, since the last reset; tasks now queued.
var attached: int = 0
var built: int = 0
var in_flight: int = 0

## One row per slot.
var _coord: Array[Vector2i] = []
var _state: PackedInt32Array = []
var _chunk: Array[TerrainChunkGd] = []
var _task: PackedInt64Array = []
var _mesh: Array[RID] = []
var _instance: Array[RID] = []
var _free: PackedInt32Array = []
var _free_count: int = 0
var _lookup: Dictionary[Vector2i, int] = { }
## Every offset within the radius, nearest first.
var _offsets: Array[Vector2i] = []
var _sim: ChunkSim = null
var _scenario: RID = RID()
var _material: RID = RID()
var _radius: int = 0
var _cap: int = 1
## What finished tasks hand over: slots and their chunks, in step, under `_done_lock`.
var _done_slots: PackedInt32Array = []
var _done_chunks: Array[TerrainChunkGd] = []
var _done_lock: Mutex = Mutex.new()


## The most tasks both streams keep in flight: twice the worker pool's threads, as the project
## sets them or else one per processor.
static func worker_cap() -> int:
	var threads: int = ProjectSettings.get_setting("threading/worker_pool/max_threads", -1)
	if threads <= 0:
		threads = OS.get_processor_count()
	return threads * 2


func _init() -> void:
	_coord.resize(SLOTS)
	_state.resize(SLOTS)
	_chunk.resize(SLOTS)
	_task.resize(SLOTS)
	_mesh.resize(SLOTS)
	_instance.resize(SLOTS)
	_free.resize(SLOTS)
	reset()


## A stream cannot wait for its tasks here, where GDScript calls none of its methods: whoever
## frees it calls `reset` first, and a stream freed with tasks in flight says so.
func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and in_flight > 0:
		push_error("ChunkStreamGd: freed with %d tasks in flight; call reset first" % in_flight)


## Permutes the noise by `seed` (not 0) and frees every chunk, ready to stream within `radius`
## chunks (at most MAX_RADIUS) with at most `cap` (at least 1) tasks in flight. Instances go into
## `scenario`, drawn with `material` when it is valid.
func setup(seed: int, radius: int, cap: int, scenario: RID, material: RID) -> void:
	assert(seed != 0 and radius >= 0 and radius <= MAX_RADIUS and cap >= 1)
	reset()
	_sim = ChunkSim.new(seed)
	_radius = radius
	_cap = cap
	_scenario = scenario
	_material = material
	_offsets.clear()
	for dz: int in range(-radius, radius + 1):
		for dx: int in range(-radius, radius + 1):
			if dx * dx + dz * dz <= radius * radius:
				_offsets.append(Vector2i(dx, dz))
	_offsets.sort_custom(_offset_before)


## Nearest first; ties in row order, as the Odin stream sorts them.
static func _offset_before(a: Vector2i, b: Vector2i) -> bool:
	var da: int = a.x * a.x + a.y * a.y
	var db: int = b.x * b.x + b.y * b.y
	if da != db:
		return da < db
	if a.y != b.y:
		return a.y < b.y
	return a.x < b.x


## One frame of streaming around world point (`x`, `z`): attaches the chunks that finished
## building, frees those beyond one chunk past the radius and queues the nearest missing ones.
func update(x: float, z: float) -> void:
	var cx: int = floori(x / ChunkSim.CELLS)
	var cz: int = floori(z / ChunkSim.CELLS)
	var keep: int = (_radius + 1) * (_radius + 1)
	_done_lock.lock()
	var slots: PackedInt32Array = _done_slots
	var chunks: Array[TerrainChunkGd] = _done_chunks
	_done_slots = []
	_done_chunks = []
	_done_lock.unlock()
	for d: int in slots.size():
		var s: int = slots[d]
		WorkerThreadPool.wait_for_task_completion(_task[s])
		pending -= 1
		in_flight -= 1
		built += 1
		_chunk[s] = chunks[d]
		_state[s] = SLOT_BUILT
	for s: int in SLOTS:
		var state: int = _state[s]
		if (
			(state == SLOT_BUILT or state == SLOT_ATTACHED)
			and _out_of_range(_coord[s], cx, cz, keep)
		):
			_free_slot(s)
	var budget: int = ATTACH_BUDGET
	for o: Vector2i in _offsets:
		if budget == 0:
			break
		var s: int = _lookup.get(Vector2i(cx + o.x, cz + o.y), -1)
		if s >= 0 and _state[s] == SLOT_BUILT:
			_attach(s)
			budget -= 1
	for o: Vector2i in _offsets:
		if in_flight >= _cap or _free_count == 0:
			break
		var at: Vector2i = Vector2i(cx + o.x, cz + o.y)
		if _lookup.has(at):
			continue
		_free_count -= 1
		var s: int = _free[_free_count]
		_lookup[at] = s
		_coord[s] = at
		_state[s] = SLOT_QUEUED
		pending += 1
		_task[s] = WorkerThreadPool.add_task(_build_task.bind(s, at), false, "chunk")
		in_flight += 1


func _out_of_range(at: Vector2i, cx: int, cz: int, keep: int) -> bool:
	var dx: int = at.x - cx
	var dz: int = at.y - cz
	return dx * dx + dz * dz > keep


## A worker builds one chunk and hands it over on the done list.
func _build_task(s: int, at: Vector2i) -> void:
	var c: TerrainChunkGd = _sim.build_chunk(at)
	_done_lock.lock()
	_done_slots.append(s)
	_done_chunks.append(c)
	_done_lock.unlock()


## Uploads slot `s`'s chunk as a mesh and puts an instance of it at the chunk's corner.
func _attach(s: int) -> void:
	var c: TerrainChunkGd = _chunk[s]
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = c.vertices
	arrays[Mesh.ARRAY_NORMAL] = c.normals
	arrays[Mesh.ARRAY_COLOR] = c.colors
	arrays[Mesh.ARRAY_INDEX] = c.indices
	var mesh: RID = RenderingServer.mesh_create()
	RenderingServer.mesh_add_surface_from_arrays(mesh, RenderingServer.PRIMITIVE_TRIANGLES, arrays)
	var instance: RID = RenderingServer.instance_create2(mesh, _scenario)
	var corner: Vector3 = Vector3(c.coord.x * ChunkSim.CELLS, 0.0, c.coord.y * ChunkSim.CELLS)
	RenderingServer.instance_set_transform(instance, Transform3D(Basis.IDENTITY, corner))
	if _material.is_valid():
		RenderingServer.instance_geometry_set_material_override(instance, _material)
	_mesh[s] = mesh
	_instance[s] = instance
	_state[s] = SLOT_ATTACHED
	attached += 1


## Frees slot `s`, built or attached, back to the free stack.
func _free_slot(s: int) -> void:
	_clear_slot(s)
	_free[_free_count] = s
	_free_count += 1


## Frees slot `s`'s instance, mesh and chunk, and marks it free.
func _clear_slot(s: int) -> void:
	if _instance[s].is_valid():
		RenderingServer.free_rid(_instance[s])
	if _mesh[s].is_valid():
		RenderingServer.free_rid(_mesh[s])
	_instance[s] = RID()
	_mesh[s] = RID()
	_chunk[s] = null
	_lookup.erase(_coord[s])
	_state[s] = SLOT_FREE


## Waits for every queued task, then frees every chunk, leaving all slots free.
func reset() -> void:
	for s: int in SLOTS:
		if _state[s] == SLOT_QUEUED:
			WorkerThreadPool.wait_for_task_completion(_task[s])
			pending -= 1
		if _state[s] != SLOT_FREE:
			_clear_slot(s)
	_done_lock.lock()
	_done_slots = []
	_done_chunks = []
	_done_lock.unlock()
	# Slot 0 on top, so a fresh stream fills from the start.
	for s: int in SLOTS:
		_free[s] = SLOTS - 1 - s
	_free_count = SLOTS
	attached = 0
	built = 0
	in_flight = 0


## The chunks at `coords`, x and z in turn, in that order, with the noise `setup` permuted, each
## built by its own task.
func build_set(coords: PackedInt32Array) -> Array[TerrainChunkGd]:
	var n: int = coords.size() / 2
	var out: Array[TerrainChunkGd] = []
	out.resize(n)
	var tasks: PackedInt64Array = []
	tasks.resize(n)
	var lock: Mutex = Mutex.new()
	for i: int in n:
		var at: Vector2i = Vector2i(coords[2 * i], coords[2 * i + 1])
		tasks[i] = WorkerThreadPool.add_task(_set_task.bind(out, lock, i, at), false, "chunk set")
	for i: int in n:
		WorkerThreadPool.wait_for_task_completion(tasks[i])
	return out


func _set_task(out: Array[TerrainChunkGd], lock: Mutex, i: int, at: Vector2i) -> void:
	var c: TerrainChunkGd = _sim.build_chunk(at)
	lock.lock()
	out[i] = c
	lock.unlock()
