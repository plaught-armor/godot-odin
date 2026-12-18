class_name TerrainChunkGd
extends Resource
## TerrainChunk (demos/src/chunks.odin) in GDScript: one square of endless terrain, the arrays an
## ArrayMesh surface takes. ChunkSim fills it on a worker thread.

static var _live: int = 0
static var _live_lock: Mutex = Mutex.new()

## The chunk's place on the grid of chunks, in chunks.
var coord: Vector2i = Vector2i.ZERO
var vertices: PackedVector3Array = []
var normals: PackedVector3Array = []
var colors: PackedColorArray = []
var indices: PackedInt32Array = []


## Chunks made and not yet freed, on any thread.
static func live() -> int:
	_live_lock.lock()
	var n: int = _live
	_live_lock.unlock()
	return n


func _init() -> void:
	_live_lock.lock()
	_live += 1
	_live_lock.unlock()


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		_live_lock.lock()
		_live -= 1
		_live_lock.unlock()
