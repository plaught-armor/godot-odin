class_name SwarmSim
extends RefCounted
## The sync of SwarmOdin (demos/src/swarm.odin) in GDScript: each body's transform read through
## its direct state, fetched once at `setup`, and written into one buffer sent in one call, so from
## the same bodies both send the same buffer.

const FLOATS: int = 12

var _states: Array[PhysicsDirectBodyState3D] = []
var _multimesh: RID
var _buffer: PackedFloat32Array = []
var _sent: bool = false


## Takes `bodies`, each in a space, and `multimesh`, a 3D multimesh with one instance per body, no
## colors and no custom data, and turns on its physics interpolation.
func setup(bodies: Array[RID], multimesh: RID) -> void:
	_states.clear()
	for b: RID in bodies:
		_states.append(PhysicsServer3D.body_get_direct_state(b))
	_multimesh = multimesh
	_buffer.resize(bodies.size() * FLOATS)
	_sent = false
	RenderingServer.multimesh_set_physics_interpolated(multimesh, true)


## Sends every body's transform as its instance: the basis rows, each followed by that row's
## origin component. Call it from `_physics_process`.
func sync() -> void:
	var o: int = 0
	for s: PhysicsDirectBodyState3D in _states:
		var t: Transform3D = s.transform
		_buffer[o] = t.basis.x.x
		_buffer[o + 1] = t.basis.y.x
		_buffer[o + 2] = t.basis.z.x
		_buffer[o + 3] = t.origin.x
		_buffer[o + 4] = t.basis.x.y
		_buffer[o + 5] = t.basis.y.y
		_buffer[o + 6] = t.basis.z.y
		_buffer[o + 7] = t.origin.y
		_buffer[o + 8] = t.basis.x.z
		_buffer[o + 9] = t.basis.y.z
		_buffer[o + 10] = t.basis.z.z
		_buffer[o + 11] = t.origin.z
		o += FLOATS
	RenderingServer.multimesh_set_buffer(_multimesh, _buffer)
	if not _sent:
		RenderingServer.multimesh_instances_reset_physics_interpolation(_multimesh)
	_sent = true
