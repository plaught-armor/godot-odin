class_name ComputeParticlesGd
extends RefCounted
## The particles of ComputeParticlesOdin (demos/src/compute.odin) in GDScript, written the way
## GDScript does it: a packed array per field, packed into the shader's bytes with encode_float and
## encode_u32 to upload, and decoded back the same way after a read. The same shader steps them,
## so from one seed both read back the same bytes.

## Bytes per particle: the Particle struct of compute.odin, as std430 lays it out.
const STRIDE: int = 32
const GRAVITY: float = 9.8
const FLOOR: float = 0.0
const GROUP: int = 64
const MASK: int = 0xffffffff

var _rd: RenderingDevice
var _shader: RID
var _buffer: RID
var _pipeline: RID
var _set: RID
var _frame: int = 0
var _pos: PackedVector3Array = []
var _vel: PackedVector3Array = []
var _life: PackedFloat32Array = []
var _seed: PackedInt64Array = []
## The bytes of the last read, before decoding.
var _bytes: PackedByteArray = []


## Frees the shader and buffer; call it before freeing the device, which is the caller's.
func clear() -> void:
	if _rd != null:
		if _buffer.is_valid():
			_rd.free_rid(_buffer)
		if _shader.is_valid():
			_rd.free_rid(_shader)
	_rd = null
	_shader = RID()
	_buffer = RID()
	_pipeline = RID()
	_set = RID()


static func _hash(x: int) -> int:
	x &= MASK
	x ^= x >> 16
	x = (x * 0x7feb352d) & MASK
	x ^= x >> 15
	x = (x * 0x846ca68b) & MASK
	x ^= x >> 16
	return x


static func _unit(h: int) -> float:
	return float(h >> 8) * (1.0 / 16777216.0)


func _spawn(i: int, h: int) -> void:
	_pos[i] = Vector3(_unit(_hash(h)) * 2.0 - 1.0, 4.0, _unit(_hash(h + 1)) * 2.0 - 1.0)
	_vel[i] = Vector3(_unit(_hash(h + 2)) * 2.0 - 1.0, _unit(_hash(h + 3)) * 3.0, _unit(_hash(h + 4)) * 2.0 - 1.0)
	_life[i] = 1.0 + _unit(_hash(h + 5)) * 2.0
	_seed[i] = h


func setup(rd: RenderingDevice, count: int, seed: int) -> void:
	clear()
	_rd = rd
	_frame = 0
	_pos.resize(count)
	_vel.resize(count)
	_life.resize(count)
	_seed.resize(count)
	for i: int in count:
		_spawn(i, _hash(seed + i))
	var bytes: PackedByteArray = _pack()
	_buffer = rd.storage_buffer_create(bytes.size(), bytes)
	var file: RDShaderFile = load("res://compute/particles.glsl")
	_shader = rd.shader_create_from_spirv(file.get_spirv())
	_pipeline = rd.compute_pipeline_create(_shader)
	var uniform: RDUniform = RDUniform.new()
	uniform.uniform_type = RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER
	uniform.binding = 0
	uniform.add_id(_buffer)
	_set = rd.uniform_set_create([uniform], _shader, 0)


func _pack() -> PackedByteArray:
	var bytes: PackedByteArray = []
	bytes.resize(_pos.size() * STRIDE)
	for i: int in _pos.size():
		var at: int = i * STRIDE
		var p: Vector3 = _pos[i]
		var v: Vector3 = _vel[i]
		bytes.encode_float(at, p.x)
		bytes.encode_float(at + 4, p.y)
		bytes.encode_float(at + 8, p.z)
		bytes.encode_float(at + 12, _life[i])
		bytes.encode_float(at + 16, v.x)
		bytes.encode_float(at + 20, v.y)
		bytes.encode_float(at + 24, v.z)
		bytes.encode_u32(at + 28, _seed[i])
	return bytes


func step(frames: int, delta: float) -> void:
	var push: PackedByteArray = []
	push.resize(16)
	push.encode_float(4, GRAVITY)
	push.encode_float(8, FLOOR)
	for f: int in frames:
		_frame += 1
		push.encode_float(0, delta)
		push.encode_u32(12, _frame)
		var list: int = _rd.compute_list_begin()
		_rd.compute_list_bind_compute_pipeline(list, _pipeline)
		_rd.compute_list_bind_uniform_set(list, _set, 0)
		_rd.compute_list_set_push_constant(list, push, push.size())
		_rd.compute_list_dispatch(list, _pos.size() / GROUP, 1, 1)
		_rd.compute_list_end()
		_rd.submit()
		_rd.sync()


## Reads every particle back from the GPU and decodes it into the packed arrays.
func read() -> void:
	_bytes = _rd.buffer_get_data(_buffer)
	for i: int in _pos.size():
		var at: int = i * STRIDE
		_pos[i] = Vector3(_bytes.decode_float(at), _bytes.decode_float(at + 4), _bytes.decode_float(at + 8))
		_life[i] = _bytes.decode_float(at + 12)
		_vel[i] = Vector3(_bytes.decode_float(at + 16), _bytes.decode_float(at + 20), _bytes.decode_float(at + 24))
		_seed[i] = _bytes.decode_u32(at + 28)


## The decoded particles packed again, to compare with the Odin side's bytes.
func bytes() -> PackedByteArray:
	return _pack()
