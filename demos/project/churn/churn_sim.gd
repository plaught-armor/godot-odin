class_name ChurnSim
extends RefCounted
## The projectiles of ChurnOdin (demos/src/churn.odin) in GDScript, written the way GDScript does
## it: packed arrays for the columns, an id for each projectile with a Dictionary from id to row,
## a removal that moves the last row into the freed one, and a Dictionary of ids for the tagged
## set. The same steps in the same order, so from one seed both send the same buffer.

## Floats per instance in the multimesh buffer: a 2D transform, then a color.
const FLOATS: int = 12
const SPEED: float = 300.0
const LIFE: float = 0.5
const LIFE_SPREAD: float = 1.5
const ZONE_RADIUS: float = 90.0
const ZONE_SPEED: float = 240.0
const ZONE_HEIGHT: float = 0.3
const PLAIN: Color = Color(1.0, 0.875, 0.5, 1.0)
const TAGGED: Color = Color(1.0, 0.25, 0.375, 1.0)

var _capacity: int = 0
var _count: int = 0
var _px: PackedFloat64Array = []
var _py: PackedFloat64Array = []
var _vx: PackedFloat64Array = []
var _vy: PackedFloat64Array = []
var _life: PackedFloat64Array = []
## Per row: its projectile's id.
var _ids: PackedInt64Array = []
## Per live id: its row.
var _row_of: Dictionary[int, int] = {}
## The tagged ids, each mapped to true.
var _tagged: Dictionary[int, bool] = {}
var _next_id: int = 0
var _despawned: int = 0
var _width: float = 0.0
var _height: float = 0.0
var _zone_x: float = 0.0
var _zone_dir: float = 1.0
var _rng: int = 1
var _multimesh: RID
var _buffer: PackedFloat32Array = []


## Room for `capacity` projectiles over a `width` by `height` field (px), drawn into `multimesh`,
## a 2D multimesh that holds `capacity` instances with colors. `seed` must not be 0.
func setup(capacity: int, width: float, height: float, seed: int, multimesh: RID) -> void:
	assert(capacity > 0 and seed != 0 and width > 2.0 * ZONE_RADIUS)
	clear()
	_capacity = capacity
	for a: PackedFloat64Array in [_px, _py, _vx, _vy, _life]:
		a.resize(capacity)
	_ids.resize(capacity)
	_buffer.resize(capacity * FLOATS)
	_width = width
	_height = height
	_zone_x = ZONE_RADIUS
	_zone_dir = 1.0
	_rng = seed & 0xFFFFFFFF
	_multimesh = multimesh


## Drops every projectile and frees the columns.
func clear() -> void:
	_capacity = 0
	_count = 0
	for a: PackedFloat64Array in [_px, _py, _vx, _vy, _life]:
		a.clear()
	_ids.clear()
	_buffer.clear()
	_row_of.clear()
	_tagged.clear()
	_next_id = 0
	_despawned = 0


## Advances `delta` seconds: moves and ages every projectile, despawns the expired ones, spawns
## `spawns` more while there is room, tags the ones in the zone, and draws them.
func step(delta: float, spawns: int) -> void:
	_move(delta)
	_expire()
	_spawn(spawns)
	_zone(delta)
	_write()
	RenderingServer.multimesh_set_buffer(_multimesh, _buffer)
	RenderingServer.multimesh_set_visible_instances(_multimesh, _count)


func live() -> int:
	return _count


func tagged() -> int:
	return _tagged.size()


func despawned() -> int:
	return _despawned


func _move(delta: float) -> void:
	for i: int in _count:
		_px[i] += _vx[i] * delta
		_py[i] += _vy[i] * delta
		_life[i] -= delta


## Removes every projectile out of lifetime, moving the last row into its place; the moved-in row
## is checked in its turn.
func _expire() -> void:
	var i: int = 0
	while i < _count:
		if _life[i] > 0.0:
			i += 1
			continue
		var id: int = _ids[i]
		_tagged.erase(id)
		_row_of.erase(id)
		var last: int = _count - 1
		if i != last:
			_px[i] = _px[last]
			_py[i] = _py[last]
			_vx[i] = _vx[last]
			_vy[i] = _vy[last]
			_life[i] = _life[last]
			_ids[i] = _ids[last]
			_row_of[_ids[i]] = i
		_count = last
		_despawned += 1


## Spawns up to `k` projectiles at the field's centre, while there is room.
func _spawn(k: int) -> void:
	for n: int in k:
		if _count == _capacity:
			break
		var row: int = _count
		_count += 1
		_ids[row] = _next_id
		_row_of[_next_id] = row
		_next_id += 1
		_px[row] = _width * 0.5
		_py[row] = _height * 0.5
		_vx[row] = (_unit() * 2.0 - 1.0) * SPEED
		_vy[row] = (_unit() * 2.0 - 1.0) * SPEED
		_life[row] = LIFE + _unit() * LIFE_SPREAD


## Sweeps the zone along its line, bouncing at the field's edges, and tags every projectile in it.
func _zone(delta: float) -> void:
	_zone_x += _zone_dir * ZONE_SPEED * delta
	if _zone_x > _width - ZONE_RADIUS:
		_zone_x = _width - ZONE_RADIUS
		_zone_dir = -1.0
	elif _zone_x < ZONE_RADIUS:
		_zone_x = ZONE_RADIUS
		_zone_dir = 1.0
	var zy: float = _height * ZONE_HEIGHT
	var r2: float = ZONE_RADIUS * ZONE_RADIUS
	for i: int in _count:
		var dx: float = _px[i] - _zone_x
		var dy: float = _py[i] - zy
		if dx * dx + dy * dy < r2:
			_tagged[_ids[i]] = true


## One instance per projectile, facing along its velocity in the plain color; then the tagged ones
## tinted.
func _write() -> void:
	var o: int = 0
	for i: int in _count:
		var ux: float = 1.0
		var uy: float = 0.0
		var s: float = sqrt(_vx[i] * _vx[i] + _vy[i] * _vy[i])
		if s > 0.0:
			ux = _vx[i] / s
			uy = _vy[i] / s
		_buffer[o] = ux
		_buffer[o + 1] = -uy
		_buffer[o + 2] = 0.0
		_buffer[o + 3] = _px[i]
		_buffer[o + 4] = uy
		_buffer[o + 5] = ux
		_buffer[o + 6] = 0.0
		_buffer[o + 7] = _py[i]
		_buffer[o + 8] = PLAIN.r
		_buffer[o + 9] = PLAIN.g
		_buffer[o + 10] = PLAIN.b
		_buffer[o + 11] = PLAIN.a
		o += FLOATS
	for id: int in _tagged:
		var t: int = _row_of[id] * FLOATS + 8
		_buffer[t] = TAGGED.r
		_buffer[t + 1] = TAGGED.g
		_buffer[t + 2] = TAGGED.b
		_buffer[t + 3] = TAGGED.a


## xorshift32, as demos.odin's next_random, then scaled to [0, 1).
func _unit() -> float:
	var x: int = _rng
	x ^= (x << 13) & 0xFFFFFFFF
	x ^= x >> 17
	x ^= (x << 5) & 0xFFFFFFFF
	_rng = x
	return float(x) / 4294967296.0
