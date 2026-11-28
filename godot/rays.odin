// Many ray casts through one query object. The engine's `intersect_ray` takes a
// PhysicsRayQueryParameters3D (or 2D) and answers with a new Dictionary per ray; GDScript code
// usually also makes a new query object per ray with `create`. Here one query object, whose mask,
// exclusions and flags the caller sets once, is aimed at each ray in turn with two ptrcalls, and
// each answer's keys are read from the Dictionary's storage in place (dictionary.odin), with no call,
// into a plain struct. The Dictionary itself the engine still makes: no other call casts a ray.
//
// The cast itself dominates: about 850 ns per ray at 1000 spheres with Godot Physics on 4.7-stable,
// mostly broadphase and building the answer. The batch saves about 15 ns per ray over a new query
// per ray from Odin, and about 250 ns over the usual GDScript loop (`bench/project/bench.gd`).
package godot

import gde "../gdextension"

// One ray's answer. `hit` is false, and the rest zero, when the ray met nothing.
Ray_Hit_3D :: struct {
	position:    Vector3,
	normal:      Vector3,
	// The collider's RID and object id; `instance_from_id` gives its object.
	collider:    RID,
	collider_id: u64,
	shape:       i32,
	// The index of the face hit, on a ConcavePolygonShape3D with face indices kept; else -1.
	face_index:  i32,
	hit:         bool,
}

Ray_Hit_2D :: struct {
	position:    Vector2,
	normal:      Vector2,
	collider:    RID,
	collider_id: u64,
	shape:       i32,
	hit:         bool,
}

// The keys of an `intersect_ray` or `intersect_shape` answer, as Variants holding StringNames the
// engine keeps for the life of the process. `load_query_keys` makes them at load, so queries on any
// thread only read them.
@(private)
Query_Keys :: struct {
	position, normal, rid, collider_id, shape, face_index: Variant,
}

@(private)
query_keys: Query_Keys

@(private)
load_query_keys :: proc "contextless" () {
	query_keys = {
		position    = variant(static_name("position")),
		normal      = variant(static_name("normal")),
		rid         = variant(static_name("rid")),
		collider_id = variant(static_name("collider_id")),
		shape       = variant(static_name("shape")),
		face_index  = variant(static_name("face_index")),
	}
}

// The value of `key` in an `intersect_ray` or `intersect_shape` answer, which must hold it as a
// `type`. Stops the process when it does not: the engine's answer is not the one read here.
@(private)
query_field :: #force_inline proc "contextless" (d: ^Dictionary, key: Variant, type: gde.VariantType, $A: typeid) -> A {
	v := dictionary_get(d, key, {})
	if variant_tag(&v) != type { fail("odin: unexpected space query answer", "a key is missing or of another type") }
	return variant_value(A, &v)
}

// Casts one ray per element of `from`, from `from[i]` to `to[i]`, through `query`, and writes the
// answer to `out[i]`. The lengths must match. `query` keeps the `from` and `to` of the last ray; its
// other settings are the caller's and stay as set. Returns how many rays hit. `space` is a World3D's
// `direct_space_state`, or `physics_server3d_space_get_direct_state` of a space; with physics on a
// thread of its own, cast only in `_physics_process`.
physics_intersect_rays_3d :: proc "contextless" (space: PhysicsDirectSpaceState3D, query: PhysicsRayQueryParameters3D, from, to: []Vector3, out: []Ray_Hit_3D) -> (hits: int) {
	assert_contextless(len(from) == len(to) && len(from) == len(out), "physics_intersect_rays_3d: lengths differ")
	assert_contextless(space != nil && query != nil, "physics_intersect_rays_3d: no space or no query")
	k := &query_keys
	for f, i in from {
		physics_ray_query_parameters3d_set_from(query, f)
		physics_ray_query_parameters3d_set_to(query, to[i])
		d := physics_direct_space_state3d_intersect_ray(space, query)
		if dictionary_is_empty(&d) {
			out[i] = {face_index = -1}
		} else {
			out[i] = {
				position    = query_field(&d, k.position, .VECTOR3, Vector3),
				normal      = query_field(&d, k.normal, .VECTOR3, Vector3),
				collider    = query_field(&d, k.rid, .RID, RID),
				collider_id = u64(query_field(&d, k.collider_id, .INT, i64)),
				shape       = i32(query_field(&d, k.shape, .INT, i64)),
				face_index  = i32(query_field(&d, k.face_index, .INT, i64)),
				hit         = true,
			}
			hits += 1
		}
		dictionary_destroy(&d)
	}
	return
}

physics_intersect_rays_2d :: proc "contextless" (space: PhysicsDirectSpaceState2D, query: PhysicsRayQueryParameters2D, from, to: []Vector2, out: []Ray_Hit_2D) -> (hits: int) {
	assert_contextless(len(from) == len(to) && len(from) == len(out), "physics_intersect_rays_2d: lengths differ")
	assert_contextless(space != nil && query != nil, "physics_intersect_rays_2d: no space or no query")
	k := &query_keys
	for f, i in from {
		physics_ray_query_parameters2d_set_from(query, f)
		physics_ray_query_parameters2d_set_to(query, to[i])
		d := physics_direct_space_state2d_intersect_ray(space, query)
		if dictionary_is_empty(&d) {
			out[i] = {}
		} else {
			out[i] = {
				position    = query_field(&d, k.position, .VECTOR2, Vector2),
				normal      = query_field(&d, k.normal, .VECTOR2, Vector2),
				collider    = query_field(&d, k.rid, .RID, RID),
				collider_id = u64(query_field(&d, k.collider_id, .INT, i64)),
				shape       = i32(query_field(&d, k.shape, .INT, i64)),
				hit         = true,
			}
			hits += 1
		}
		dictionary_destroy(&d)
	}
	return
}
