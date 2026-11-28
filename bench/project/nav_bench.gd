extends SceneTree

# Many paths across a square grid navigation map, found four ways: GDScript calling map_get_path
# per path; GDScript running query_path through one query object and one result object; Odin
# calling map_get_path per path; and Odin's navigation_query_paths_3d through one query object.
# The map syncs with its region some frames after it is made, so the timing runs once it has:
#   godot --headless --path bench/project -s nav_bench.gd -- SIDE PATHS
# SIDE is the grid's squares a side, PATHS how many paths a round finds.

const ROUNDS: int = 5
# Frames to wait for the map to sync before giving up.
const MAX_FRAMES: int = 600

var _bench: Bench = Bench.new()
var _map: RID
var _side: int = 0
var _paths: int = 0
var _frames: int = 0


func _initialize() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	if args.size() != 2:
		print("FAIL: nav_bench.gd takes SIDE PATHS")
		quit(1)
		return
	_side = int(args[0])
	_paths = int(args[1])


func _process(_delta: float) -> bool:
	if _side == 0:
		return true
	if _frames == 0:
		_map = _bench.nav_map_make(_side)
	_frames += 1
	if not _bench.nav_map_ready():
		if _frames < MAX_FRAMES:
			return false
		print("FAIL: the map did not sync in %d frames" % MAX_FRAMES)
		_bench.nav_map_free()
		return true
	var n: int = maxi(1, 200000 / (_side * _paths))
	_report("GDScript map_get_path, per path", func() -> float: return _gd_get_paths(n))
	_report("GDScript query_path, one query object, per path", func() -> float: return _gd_query_paths(n))
	_report("Odin map_get_path, per path", func() -> float: return _bench.nav_paths_ns(_paths, false, n))
	_report("Odin navigation_query_paths_3d, per path", func() -> float: return _bench.nav_paths_ns(_paths, true, n))
	_bench.nav_map_free()
	return true


# Prints the best of ROUNDS runs of `f`, in nanoseconds per path.
func _report(label: String, f: Callable) -> void:
	var best: float = INF
	for _r: int in ROUNDS:
		best = minf(best, f.call())
	print("%-55s %10.1f ns  (%d squares a side, %d paths)" % [label, best, _side, _paths])


# The ends of path `i`, as Bench.nav_path_ends gives them.
func _from(i: int) -> Vector3:
	return Vector3(float(i % _side) + 0.5, 0, 0.5)


func _to(i: int) -> Vector3:
	return Vector3(float(_side) - (float(i % _side) + 0.5), 0, float(_side) - 0.5)


func _gd_get_paths(n: int) -> float:
	var sum: int = 0
	var start: int = Time.get_ticks_usec()
	for _r: int in n:
		for i: int in _paths:
			sum += NavigationServer3D.map_get_path(_map, _from(i), _to(i), true).size()
	var ns: float = float(Time.get_ticks_usec() - start) * 1000.0 / float(n * _paths)
	if sum == -1:
		print(sum)
	return ns


func _gd_query_paths(n: int) -> float:
	var query: NavigationPathQueryParameters3D = NavigationPathQueryParameters3D.new()
	var result: NavigationPathQueryResult3D = NavigationPathQueryResult3D.new()
	query.map = _map
	query.metadata_flags = NavigationPathQueryParameters3D.PATH_METADATA_INCLUDE_NONE
	var sum: int = 0
	var start: int = Time.get_ticks_usec()
	for _r: int in n:
		for i: int in _paths:
			query.start_position = _from(i)
			query.target_position = _to(i)
			NavigationServer3D.query_path(query, result)
			sum += result.path.size()
	var ns: float = float(Time.get_ticks_usec() - start) * 1000.0 / float(n * _paths)
	if sum == -1:
		print(sum)
	return ns
