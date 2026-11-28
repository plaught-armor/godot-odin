// Many shape queries through one query object: overlaps (`intersect_shape`) and sweeps
// (`cast_motion`). The engine takes a PhysicsShapeQueryParameters3D (or 2D) per query; here one
// query object, whose shape, margin, mask, exclusions and flags the caller sets once, is moved to
// each query's place in turn with one ptrcall (two for a sweep), and each answer is read from the
// engine's Array, Dictionaries and PackedFloat32Array in place (array_read, dictionary.odin,
// packed_read), with no call, into plain structs. The answers themselves the engine still makes:
// no other call runs a shape query. The 2D procs are the same with 2D types.
//
// The query itself dominates: about 455 ns to place a sphere on each of 1000 spheres with Godot
// Physics on 4.7-stable, the same with the batch as with its calls written out from Odin, against
// about 680 ns from GDScript with one query object (`bench/project/bench.gd`).
package godot

// One body or area a shape overlaps: its RID and object id (`instance_from_id` gives its object),
// and the index of its shape that the query's shape overlaps.
Shape_Hit :: struct {
	collider:    RID,
	collider_id: u64,
	shape:       i32,
}

// How far a swept shape gets along its motion, as fractions of it: `safe`, the most it can travel
// touching nothing, and `unsafe`, the least at which it touches. Both 1 when it meets nothing; both
// 0 when the engine answered with nothing, as it does, with its error, for a query with no shape.
Shape_Cast :: struct {
	safe, unsafe: f32,
}

// For each element of `at`, the bodies and areas `query`'s shape overlaps when placed at `at[i]`:
// up to `len(out) / len(at)` of them, written from `out[i * len(out) / len(at)]` on, with their count
// in `counts[i]`. `len(out)` must be a nonzero multiple of `len(at)`, and `counts` as long as `at`.
// Returns the count of all of them. `query` keeps the transform of the last query; its other
// settings are the caller's and stay as set. `space` is as for `physics_intersect_rays_3d`.
physics_intersect_shapes_3d :: proc "contextless" (space: PhysicsDirectSpaceState3D, query: PhysicsShapeQueryParameters3D, at: []Transform3D, out: []Shape_Hit, counts: []i32) -> (total: int) {
	assert_contextless(len(counts) == len(at), "physics_intersect_shapes_3d: lengths differ")
	assert_contextless(space != nil && query != nil, "physics_intersect_shapes_3d: no space or no query")
	if len(at) == 0 { return }
	room := len(out) / len(at)
	assert_contextless(room > 0 && room * len(at) == len(out), "physics_intersect_shapes_3d: out is not a nonzero multiple of at")
	for t, i in at {
		physics_shape_query_parameters3d_set_transform(query, t)
		a := physics_direct_space_state3d_intersect_shape(space, query, i64(room))
		counts[i] = shape_hits(&a, out[i * room:][:room])
		total += int(counts[i])
	}
	return
}

physics_intersect_shapes_2d :: proc "contextless" (space: PhysicsDirectSpaceState2D, query: PhysicsShapeQueryParameters2D, at: []Transform2D, out: []Shape_Hit, counts: []i32) -> (total: int) {
	assert_contextless(len(counts) == len(at), "physics_intersect_shapes_2d: lengths differ")
	assert_contextless(space != nil && query != nil, "physics_intersect_shapes_2d: no space or no query")
	if len(at) == 0 { return }
	room := len(out) / len(at)
	assert_contextless(room > 0 && room * len(at) == len(out), "physics_intersect_shapes_2d: out is not a nonzero multiple of at")
	for t, i in at {
		physics_shape_query_parameters2d_set_transform(query, t)
		a := physics_direct_space_state2d_intersect_shape(space, query, i64(room))
		counts[i] = shape_hits(&a, out[i * room:][:room])
		total += int(counts[i])
	}
	return
}

// Sweeps `query`'s shape from `at[i]` along `motion[i]`, for each element of `at`, and writes how far
// it gets to `out[i]`. The lengths must match. `query` keeps the transform and motion of the last
// sweep; its other settings stay as set.
physics_cast_motions_3d :: proc "contextless" (space: PhysicsDirectSpaceState3D, query: PhysicsShapeQueryParameters3D, at: []Transform3D, motion: []Vector3, out: []Shape_Cast) {
	assert_contextless(len(at) == len(motion) && len(at) == len(out), "physics_cast_motions_3d: lengths differ")
	assert_contextless(space != nil && query != nil, "physics_cast_motions_3d: no space or no query")
	for t, i in at {
		physics_shape_query_parameters3d_set_transform(query, t)
		physics_shape_query_parameters3d_set_motion(query, motion[i])
		p := physics_direct_space_state3d_cast_motion(space, query)
		out[i] = shape_cast(&p)
	}
}

physics_cast_motions_2d :: proc "contextless" (space: PhysicsDirectSpaceState2D, query: PhysicsShapeQueryParameters2D, at: []Transform2D, motion: []Vector2, out: []Shape_Cast) {
	assert_contextless(len(at) == len(motion) && len(at) == len(out), "physics_cast_motions_2d: lengths differ")
	assert_contextless(space != nil && query != nil, "physics_cast_motions_2d: no space or no query")
	for t, i in at {
		physics_shape_query_parameters2d_set_transform(query, t)
		physics_shape_query_parameters2d_set_motion(query, motion[i])
		p := physics_direct_space_state2d_cast_motion(space, query)
		out[i] = shape_cast(&p)
	}
}

// Reads the Dictionaries of an `intersect_shape` answer into `out`, which the engine's `max_results`
// made long enough, destroys the answer, and returns how many there were.
@(private)
shape_hits :: proc "contextless" (a: ^TypedArray(Dictionary), out: []Shape_Hit) -> i32 {
	k := &query_keys
	xs := array_read(a)
	if len(xs) > len(out) { fail("odin: unexpected space query answer", "more overlaps than max_results") }
	for &x, j in xs {
		if variant_tag(&x) != .DICTIONARY { fail("odin: unexpected space query answer", "an overlap is not a Dictionary") }
		d := variant_value(Dictionary, &x)
		out[j] = {
			collider    = query_field(&d, k.rid, .RID, RID),
			collider_id = u64(query_field(&d, k.collider_id, .INT, i64)),
			shape       = i32(query_field(&d, k.shape, .INT, i64)),
		}
	}
	n := i32(len(xs))
	array_destroy(a)
	return n
}

// Reads a `cast_motion` answer, `[safe, unsafe]` or empty, and destroys it.
@(private)
shape_cast :: proc "contextless" (p: ^PackedFloat32Array) -> (c: Shape_Cast) {
	fs := packed_read(p)
	if len(fs) == 2 {
		c = {fs[0], fs[1]}
	} else if len(fs) != 0 {
		fail("odin: unexpected space query answer", "cast_motion gave other than two fractions")
	}
	packed_float32_array_destroy(p)
	return
}
