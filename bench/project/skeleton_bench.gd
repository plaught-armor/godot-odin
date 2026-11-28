extends SceneTree

# Every bone of a Skeleton3D in the tree, written and read two ways each: GDScript calling
# set_bone_pose_position, _rotation and _scale per bone, or get_bone_global_pose per bone; and
# Odin's skeleton_set_bone_positions, _rotations and _scales, or skeleton_get_bone_global_poses.
#   godot --headless --path bench/project -s skeleton_bench.gd -- BONES FANOUT
# The skeleton has BONES bones; bone i hangs off bone (i - 1) / FANOUT, so FANOUT 1 is one chain.
# The global reads run on a skeleton whose poses are clean, so they time the reads, not the update.
# Then every Bone2D of a Skeleton2D of the same shape, written two ways: GDScript setting each
# bone's position, rotation and scale, or Odin's bones_set_positions_2d, _rotations_2d and _scales_2d.

const ROUNDS: int = 5

var _bench: Bench = Bench.new()
var _skeleton: Skeleton3D = Skeleton3D.new()
var _positions: PackedVector3Array = PackedVector3Array()
var _rotations: Array[Quaternion] = []
var _scales: PackedVector3Array = PackedVector3Array()
var _skeleton_2d: Skeleton2D


func _initialize() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	if args.size() != 2:
		print("FAIL: skeleton_bench.gd takes BONES FANOUT")
		quit(1)
		return
	var bones: int = int(args[0])
	var fanout: int = int(args[1])
	for i: int in bones:
		_skeleton.add_bone("bone_%d" % i)
		if i > 0:
			_skeleton.set_bone_parent(i, (i - 1) / fanout)
		_positions.append(Vector3(0, 0.1, 0))
		_rotations.append(Quaternion.from_euler(Vector3(0, 0, 0.01 * float(i))))
		_scales.append(Vector3.ONE)
	get_root().add_child(_skeleton)
	var n: int = maxi(1, 2000000 / bones)
	_report("GDScript set_bone_pose_*, per bone", bones, func() -> float: return _gd_write(n))
	_report("Odin skeleton_set_bone_*, per bone", bones, func() -> float: return _bench.skeleton_ns(_skeleton, true, n))
	_skeleton.get_bone_global_pose(0)
	_report("GDScript get_bone_global_pose, per bone", bones, func() -> float: return _gd_read(n))
	_report("Odin skeleton_get_bone_global_poses, per bone", bones, func() -> float: return _bench.skeleton_ns(_skeleton, false, n))
	_skeleton.free()
	_skeleton_2d = _make_skeleton_2d(bones, fanout)
	get_root().add_child(_skeleton_2d)


# A Skeleton2D finds its bones only inside the tree, which the root is not in until the first frame.
func _process(_delta: float) -> bool:
	var bones: int = _skeleton_2d.get_bone_count()
	var n: int = maxi(1, 2000000 / bones)
	_report("GDScript Bone2D position, rotation, scale, per bone", bones, func() -> float: return _gd_write_2d(_skeleton_2d, n))
	_report("Odin bones_set_*_2d, per bone", bones, func() -> float: return _bench.skeleton_2d_ns(_skeleton_2d, n))
	_skeleton_2d.free()
	return true


# A Skeleton2D whose bone i is a Bone2D under bone (i - 1) / FANOUT, each at rest at the identity,
# with no length or angle worked out from its children, which a leaf warns it cannot.
func _make_skeleton_2d(bones: int, fanout: int) -> Skeleton2D:
	var skeleton: Skeleton2D = Skeleton2D.new()
	var made: Array[Bone2D] = []
	for i: int in bones:
		var bone: Bone2D = Bone2D.new()
		bone.rest = Transform2D.IDENTITY
		bone.set_autocalculate_length_and_angle(false)
		if i == 0:
			skeleton.add_child(bone)
		else:
			made[(i - 1) / fanout].add_child(bone)
		made.append(bone)
	return skeleton


func _gd_write_2d(skeleton: Skeleton2D, n: int) -> float:
	var bones: Array[Bone2D] = []
	for i: int in skeleton.get_bone_count():
		bones.append(skeleton.get_bone(i))
	var count: int = bones.size()
	var start: int = Time.get_ticks_usec()
	for _r: int in n:
		for i: int in count:
			var bone: Bone2D = bones[i]
			bone.position = Vector2(0, 10)
			bone.rotation = 0.01 * float(i)
			bone.scale = Vector2.ONE
	return float(Time.get_ticks_usec() - start) * 1000.0 / float(n * count)


# Prints the best of ROUNDS runs of `f`, in nanoseconds per bone.
func _report(label: String, bones: int, f: Callable) -> void:
	var best: float = INF
	for _r: int in ROUNDS:
		best = minf(best, f.call())
	print("%-50s %8.1f ns  (%d bones)" % [label, best, bones])


func _gd_write(n: int) -> float:
	var bones: int = _positions.size()
	var start: int = Time.get_ticks_usec()
	for _r: int in n:
		for i: int in bones:
			_skeleton.set_bone_pose_position(i, _positions[i])
			_skeleton.set_bone_pose_rotation(i, _rotations[i])
			_skeleton.set_bone_pose_scale(i, _scales[i])
	return float(Time.get_ticks_usec() - start) * 1000.0 / float(n * bones)


func _gd_read(n: int) -> float:
	var bones: int = _positions.size()
	var sum: float = 0.0
	var start: int = Time.get_ticks_usec()
	for _r: int in n:
		for i: int in bones:
			sum += _skeleton.get_bone_global_pose(i).origin.y
	var ns: float = float(Time.get_ticks_usec() - start) * 1000.0 / float(n * bones)
	if sum == -1.0:
		print(sum)
	return ns
