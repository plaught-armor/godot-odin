class_name ComputeCheck
extends RefCounted
## The compute particles check: ComputeParticlesOdin and ComputeParticlesGd from one seed on one
## local RenderingDevice, stepped by the same shader, read back and compared byte for byte, with
## the time each takes to pack and upload, step a frame, and read back and unpack. check.gd runs it
## headless, where there is no device; demos/build.sh runs it with a window under each renderer.

const COUNT: int = 65536
const FRAMES: int = 120
## FRAMES runs in this many rounds, the side that goes first alternating, and the per-frame time
## is each side's best round: the first dispatches pay for the driver's warm-up.
const ROUNDS: int = 6
const DELTA: float = 1.0 / 60.0


## Returns how many checks failed, each printed as FAIL.
static func run(seed: int) -> int:
	var rd: RenderingDevice = RenderingServer.create_local_rendering_device()
	if rd == null:
		var why: String = "headless" if DisplayServer.get_name() == "headless" else RenderingServer.get_current_rendering_method()
		print("compute: SKIP no RenderingDevice (%s)" % why)
		return 0
	var odin: ComputeParticlesOdin = ComputeParticlesOdin.new()
	var gd: ComputeParticlesGd = ComputeParticlesGd.new()
	var t: Array[int] = [Time.get_ticks_usec()]
	odin.setup(rd, COUNT, seed)
	t.append(Time.get_ticks_usec())
	gd.setup(rd, COUNT, seed)
	t.append(Time.get_ticks_usec())
	var first: PackedByteArray = odin.bytes()
	var best: Array[int] = [1 << 62, 1 << 62]
	for r: int in ROUNDS:
		for side: int in [r % 2, 1 - r % 2]:
			var at: int = Time.get_ticks_usec()
			if side == 0:
				odin.step(FRAMES / ROUNDS, DELTA)
			else:
				gd.step(FRAMES / ROUNDS, DELTA)
			best[side] = mini(best[side], Time.get_ticks_usec() - at)
	t.append(Time.get_ticks_usec())
	odin.read()
	t.append(Time.get_ticks_usec())
	gd.read()
	t.append(Time.get_ticks_usec())
	var failures: int = 0
	var a: PackedByteArray = odin.bytes()
	var b: PackedByteArray = gd.bytes()
	if a.size() != COUNT * ComputeParticlesGd.STRIDE or a != b:
		var at: int = 0
		while at < mini(a.size(), b.size()) and a[at] == b[at]:
			at += 1
		print("FAIL: compute: Odin and GDScript read back %d and %d bytes, first differing at byte %d" % [a.size(), b.size(), at])
		failures += 1
	if a == first:
		print("FAIL: compute: the particles never moved")
		failures += 1
	odin.clear()
	gd.clear()
	rd.free()
	print("compute: %d particles, pack+upload Odin %.2f ms, GDScript %.2f ms" % [COUNT, (t[1] - t[0]) / 1000.0, (t[2] - t[1]) / 1000.0])
	print("compute: per frame, dispatch and wait, best of %d rounds, Odin %.3f ms, GDScript %.3f ms" % [ROUNDS, best[0] * ROUNDS / 1000.0 / FRAMES, best[1] * ROUNDS / 1000.0 / FRAMES])
	print("compute: readback+unpack Odin %.2f ms, GDScript %.2f ms" % [(t[4] - t[3]) / 1000.0, (t[5] - t[4]) / 1000.0])
	print("compute: PASS" if failures == 0 else "compute: FAIL")
	return failures
