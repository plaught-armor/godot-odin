extends SceneTree

# Bag.multimesh_fill and multimesh_move against the engine's own per-instance setters, on a real
# renderer, which packs and reads back the buffer as the headless one does not. example/build.sh
# runs it once per rendering method when a display is there. Each config fills one multimesh
# through the batch and another through multimesh_instance_set_transform (or _2d), _set_color and
# _set_custom_data, then moves both, and compares the buffers the server hands back.


const Verdict: GDScript = preload("res://render_verdict.gd")

func _initialize() -> void:
	var b: Bag = Bag.new()
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 20261126
	var failures: int = 0
	# The server checks a multimesh's mesh when its data changes.
	var box: BoxMesh = BoxMesh.new()
	# is_2d, colors, custom.
	for config: Array in [
		[false, false, false],
		[false, true, true],
		[true, true, false],
		[true, false, true],
		[false, false, true],
	]:
		var is_2d: bool = config[0]
		var colors: bool = config[1]
		var custom: bool = config[2]
		var n: int = 37
		var axes: PackedVector3Array = PackedVector3Array()
		var tints: PackedColorArray = PackedColorArray()
		var moved: PackedVector3Array = PackedVector3Array()
		for i: int in n:
			for k: int in 4:
				axes.append(
					Vector3(
						rng.randf_range(-100, 100),
						rng.randf_range(-100, 100),
						rng.randf_range(-100, 100),
					)
				)
			tints.append(Color(rng.randf(), rng.randf(), rng.randf(), rng.randf()))
			tints.append(
				Color(
					rng.randf_range(-9, 9),
					rng.randf_range(-9, 9),
					rng.randf_range(-9, 9),
					rng.randf_range(-9, 9),
				)
			)
			moved.append(
				Vector3(
					rng.randf_range(-100, 100),
					rng.randf_range(-100, 100),
					rng.randf_range(-100, 100),
				)
			)
		var ours: RID = RenderingServer.multimesh_create()
		var theirs: RID = RenderingServer.multimesh_create()
		RenderingServer.multimesh_set_mesh(ours, box.get_rid())
		RenderingServer.multimesh_set_mesh(theirs, box.get_rid())
		var format: RenderingServer.MultimeshTransformFormat = RenderingServer.MULTIMESH_TRANSFORM_2D if is_2d else RenderingServer.MULTIMESH_TRANSFORM_3D
		RenderingServer.multimesh_allocate_data(theirs, n, format, colors, custom)
		b.multimesh_fill(ours, is_2d, colors, custom, true, false, axes, tints, n)
		_set_each(theirs, is_2d, colors, custom, axes, tints, PackedVector3Array())
		var filled: bool = RenderingServer.multimesh_get_buffer(ours) == RenderingServer.multimesh_get_buffer(
			theirs
		)
		b.multimesh_move(moved, n, -1)
		_set_each(theirs, is_2d, colors, custom, axes, tints, moved)
		var same_moved: bool = RenderingServer.multimesh_get_buffer(ours) == RenderingServer.multimesh_get_buffer(
			theirs
		)
		if not filled or not same_moved:
			print("FAIL: multimesh render ", config, " fill ", filled, " move ", same_moved)
			failures += 1
		b.multimesh_done()
		RenderingServer.free_rid(ours)
		RenderingServer.free_rid(theirs)
	Verdict.report("multimesh", failures)
	quit()


# The engine's per-instance setters for what Bag.multimesh_fill writes, each origin replaced by
# `moved`'s when it is not empty.
func _set_each(
	rid: RID,
	is_2d: bool,
	colors: bool,
	custom: bool,
	axes: PackedVector3Array,
	tints: PackedColorArray,
	moved: PackedVector3Array,
) -> void:
	for i: int in axes.size() / 4:
		var o: Vector3 = moved[i] if not moved.is_empty() else axes[4 * i + 3]
		if is_2d:
			RenderingServer.multimesh_instance_set_transform_2d(
				rid,
				i,
				Transform2D(
					Vector2(axes[4 * i].x, axes[4 * i].y),
					Vector2(axes[4 * i + 1].x, axes[4 * i + 1].y),
					Vector2(o.x, o.y),
				),
			)
		else:
			RenderingServer.multimesh_instance_set_transform(
				rid,
				i,
				Transform3D(axes[4 * i], axes[4 * i + 1], axes[4 * i + 2], o),
			)
		if colors:
			RenderingServer.multimesh_instance_set_color(rid, i, tints[2 * i])
		if custom:
			RenderingServer.multimesh_instance_set_custom_data(rid, i, tints[2 * i + 1])
