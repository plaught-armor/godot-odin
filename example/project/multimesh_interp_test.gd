extends SceneTree

# Bag.multimesh_fill and multimesh_move on an interpolated multimesh, on a real renderer: the
# headless one has no interpolation. example/build.sh runs it once per rendering method when a
# display is there. Two instances move along x on each physics tick, and every drawn frame's
# buffer is kept. Between two ticks the instances must be drawn between their places (the blend);
# the first fill, sent with teleport, must not blend up from zero; and at the jump to x = 5000,
# instance 1, teleported alone, must not blend, while instance 0, not teleported, must.

const JUMP_TICK: int = 6
const LAST_TICK: int = 8
const FAR: float = 5000.0

var b: Bag
var rid: RID
var box: BoxMesh
var ticks: int = 0
# Frames processed since the fill. The first one reads the buffer before any frame drew the fill:
# the allocation's contents, which a 4.7 gl_compatibility leaves as garbage (zeroed in 4.8 by
# upstream 34cdc6e43f), so it is not kept.
var frames: int = 0
# The x of instance 0 and of instance 1 in each drawn frame.
var drawn: Array[PackedFloat32Array] = [PackedFloat32Array(), PackedFloat32Array()]


func _initialize() -> void:
	physics_interpolation = true
	Engine.physics_ticks_per_second = 10
	b = Bag.new()
	box = BoxMesh.new()
	rid = RenderingServer.multimesh_create()
	RenderingServer.multimesh_set_mesh(rid, box.get_rid())


# Instance i at x on tick k: 10 k before the jump, FAR from it on.
func _origins(k: int) -> PackedVector3Array:
	var x: float = FAR if k >= JUMP_TICK else 10.0 * k
	return PackedVector3Array([Vector3(x, 0, 0), Vector3(x, 1, 0)])


func _physics_process(_delta: float) -> bool:
	ticks += 1
	if ticks == 1:
		var axes: PackedVector3Array = []
		for o: Vector3 in _origins(1):
			axes.append_array(
				PackedVector3Array([Vector3(1, 0, 0), Vector3(0, 1, 0), Vector3(0, 0, 1), o])
			)
		b.multimesh_fill(
			rid,
			false,
			false,
			false,
			true,
			true,
			axes,
			PackedColorArray([Color(), Color(), Color(), Color()]),
			2,
		)
	elif ticks <= LAST_TICK:
		b.multimesh_move(_origins(ticks), 2, 1 if ticks == JUMP_TICK else -1)
	return false


func _process(_delta: float) -> bool:
	if ticks == 0:
		return false
	frames += 1
	if frames == 1:
		return false
	var buffer: PackedFloat32Array = RenderingServer.multimesh_get_buffer(rid)
	drawn[0].append(buffer[3])
	drawn[1].append(buffer[15])
	if ticks <= LAST_TICK:
		return false
	var blends: int = _count(drawn[0], 10.0, 40.0) + _count(drawn[1], 10.0, 40.0)
	var from_zero: int = _count(drawn[0], 0.0, 10.0) + _count(drawn[1], 0.0, 10.0)
	var jump_blend: int = _count(drawn[0], 10.0 * (JUMP_TICK - 1), FAR)
	var teleport_blend: int = _count(drawn[1], 10.0 * (JUMP_TICK - 1), FAR)
	var passed: bool = blends > 0 and from_zero == 0 and jump_blend > 0 and teleport_blend == 0
	if not passed:
		print(
			"FAIL: multimesh interpolation blends ",
			blends,
			" from zero ",
			from_zero,
			" jump ",
			jump_blend,
			" teleport ",
			teleport_blend,
			" frames ",
			drawn[0].size(),
		)
	print("multimesh interpolation: ", "PASS" if passed else "FAIL")
	b.multimesh_done()
	RenderingServer.free_rid(rid)
	return true


# How many of `xs` lie strictly between lo and hi, half a unit in from each.
func _count(xs: PackedFloat32Array, lo: float, hi: float) -> int:
	var n: int = 0
	for x: float in xs:
		if x > lo + 0.5 and x < hi - 0.5:
			n += 1
	return n
