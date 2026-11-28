// Many path queries through one query object. The engine's `map_get_path` makes a new
// NavigationPathQueryParameters3D (or 2D) and a new NavigationPathQueryResult3D for each path, and
// GDScript code that calls `query_path` itself usually makes them per path too. Here one query
// object, whose map, layers, algorithm, postprocessing and metadata flags the caller sets once, is
// aimed at each path in turn with two ptrcalls, run into one result object, and the path's points
// are copied from the result's packed array in place into one flat slice the caller owns.
//
// The search dominates: on a grid of 1-unit squares on 4.7-stable, a path across 4 squares a side
// costs about 1410 ns here, against 1730 for `map_get_path` per path from Odin and 2050 from
// GDScript; at 16 squares a side the search is about 17 µs and the saving stays 300 to 600 ns
// (`bench/project/nav_bench.gd`).
//
// The query runs on the calling thread, done when the call returns. The map must have synced with
// its regions in it: the server syncs a region on a later frame than its map, so a map whose
// iteration id is above 0 may still give empty paths.
package godot

// Where one path sits in the points slice: `count` points from `points[first]`. `total` is how
// many the path has; it is above `count` when the slice ran out of room. `length` is the length of
// the whole path, as the engine measures it. A path not found has no points and length 0.
Nav_Path :: struct {
	first:  i32,
	count:  i32,
	total:  i32,
	length: f32,
}

// Finds one path per element of `from`, from `from[i]` to `to[i]`, through `query` and `result`,
// and writes its points to `points` after the last path's, and where they sit to `out[i]`. The
// lengths of `from`, `to` and `out` must match. `query` keeps the ends of the last path; its other
// settings are the caller's and stay as set. With `metadata_flags` 0 the engine skips the path's
// types, RIDs and owner ids, which nothing here reads. Returns how many points were written.
navigation_query_paths_3d :: proc "contextless" (query: NavigationPathQueryParameters3D, result: NavigationPathQueryResult3D, from, to, points: []Vector3, out: []Nav_Path) -> (written: int) {
	assert_contextless(len(from) == len(to) && len(from) == len(out), "navigation_query_paths_3d: lengths differ")
	assert_contextless(query != nil && result != nil, "navigation_query_paths_3d: no query or no result")
	ns := navigation_server3d_singleton()
	for f, i in from {
		navigation_path_query_parameters3d_set_start_position(query, f)
		navigation_path_query_parameters3d_set_target_position(query, to[i])
		navigation_server3d_query_path(ns, query, result, {})
		path := navigation_path_query_result3d_get_path(result)
		got := packed_read_vector3(&path)
		n := copy(points[written:], got)
		out[i] = {
			first  = i32(written),
			count  = i32(n),
			total  = i32(len(got)),
			length = f32(navigation_path_query_result3d_get_path_length(result)),
		}
		written += n
		destroy[.PACKED_VECTOR3_ARRAY](&path)
	}
	return
}

navigation_query_paths_2d :: proc "contextless" (query: NavigationPathQueryParameters2D, result: NavigationPathQueryResult2D, from, to, points: []Vector2, out: []Nav_Path) -> (written: int) {
	assert_contextless(len(from) == len(to) && len(from) == len(out), "navigation_query_paths_2d: lengths differ")
	assert_contextless(query != nil && result != nil, "navigation_query_paths_2d: no query or no result")
	ns := navigation_server2d_singleton()
	for f, i in from {
		navigation_path_query_parameters2d_set_start_position(query, f)
		navigation_path_query_parameters2d_set_target_position(query, to[i])
		navigation_server2d_query_path(ns, query, result, {})
		path := navigation_path_query_result2d_get_path(result)
		got := packed_read_vector2(&path)
		n := copy(points[written:], got)
		out[i] = {
			first  = i32(written),
			count  = i32(n),
			total  = i32(len(got)),
			length = f32(navigation_path_query_result2d_get_path_length(result)),
		}
		written += n
		destroy[.PACKED_VECTOR2_ARRAY](&path)
	}
	return
}
