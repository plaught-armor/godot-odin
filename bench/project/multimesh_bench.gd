extends SceneTree

# Bench.multimesh_ns on a real renderer: the per-instance RenderingServer setter against one
# Multimesh_Batch send, at a few instance counts, then Bench.swarm_ns. Needs a window; run it by
# hand:
#   godot --path bench/project --rendering-method forward_plus -s multimesh_bench.gd

const ROUNDS: int = 5


func _initialize() -> void:
	var b: Bench = Bench.new()
	var box: BoxMesh = BoxMesh.new()
	for count: int in [100, 10000, 100000]:
		var rid: RID = RenderingServer.multimesh_create()
		RenderingServer.multimesh_set_mesh(rid, box.get_rid())
		RenderingServer.multimesh_allocate_data(rid, count, RenderingServer.MULTIMESH_TRANSFORM_3D)
		var frames: int = maxi(1, 1000000 / count)
		var slow: float = INF
		var fast: float = INF
		for i: int in ROUNDS:
			slow = minf(slow, b.multimesh_ns(rid, count, false, frames))
			fast = minf(fast, b.multimesh_ns(rid, count, true, frames))
		print(
			"%7d instances, per instance: set_transform %6.2f ns, batch %6.2f ns"
			% [count, slow, fast]
		)
		RenderingServer.free_rid(rid)
	# Rigid bodies drawn as instances, the work of one physics tick (Swarm in the example).
	var space: RID = get_root().world_3d.space
	for count: int in [1000, 10000]:
		var rid: RID = RenderingServer.multimesh_create()
		RenderingServer.multimesh_set_mesh(rid, box.get_rid())
		var ticks: int = maxi(1, 200000 / count)
		var slow: float = INF
		var fast: float = INF
		for i: int in ROUNDS:
			slow = minf(slow, b.swarm_ns(space, rid, count, false, ticks))
			fast = minf(fast, b.swarm_ns(space, rid, count, true, ticks))
		print(
			"%7d bodies, per body: get_state + set_transform %6.2f ns, states + batch %6.2f ns"
			% [count, slow, fast]
		)
		RenderingServer.free_rid(rid)
	quit()
