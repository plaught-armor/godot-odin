// Bulk work on bare RenderingServer occluders: one occluder RID and one instance RID per occluder,
// with no OccluderInstance3D node, made, given their meshes and freed over slices. An occluder's
// mesh belongs to the occluder; where it stands belongs to its instance, which
// `instances_set_transforms` (instances.odin) moves.
//
// An occluder draws nothing. It hides from a view the geometry it fully covers, and only in a
// viewport with occlusion culling on (`Viewport.use_occlusion_culling`, or
// `RenderingServer.viewport_set_use_occlusion_culling`), on any renderer.
package godot

// Fills `occluders` with new occluders, each with no mesh, so hiding nothing, and `instances` with
// an instance of each in `scenario` (a World3D's `scenario`), at the identity transform, occluder
// `i` in instance `i`. The lengths must match. Give them meshes with `occluders_set_mesh`. Free
// with `occluders_free`.
occluders_make :: proc "contextless" (scenario: RID, occluders, instances: []RID) {
	assert_contextless(len(occluders) == len(instances), "occluders_make: lengths differ")
	rs := rendering_server_singleton()
	for &o, i in occluders {
		o = rendering_server_occluder_create(rs)
		instances[i] = rendering_server_instance_create2(rs, o, scenario)
	}
}

// Frees each instance, then each occluder. The lengths must match.
occluders_free :: proc "contextless" (occluders, instances: []RID) {
	assert_contextless(len(occluders) == len(instances), "occluders_free: lengths differ")
	rs := rendering_server_singleton()
	for r in instances { rendering_server_free_rid(rs, r) }
	for r in occluders { rendering_server_free_rid(rs, r) }
}

// Gives every occluder in `occluders` the same mesh: the triangles `indices` makes of `vertices`,
// three indices a triangle, in each occluder's own space. The server keeps a copy for each, so the
// slices may go once this returns; a sub-slice of occluders takes a mesh of its own. An empty
// mesh hides nothing.
occluders_set_mesh :: proc "contextless" (occluders: []RID, vertices: []Vector3, indices: []i32) {
	assert_contextless(len(indices) % 3 == 0, "occluders_set_mesh: the indices make no whole triangles")
	for x in indices { assert_contextless(x >= 0 && int(x) < len(vertices), "occluders_set_mesh: an index is out of range") }
	rs := rendering_server_singleton()
	vs := packed_of_vector3(vertices)
	is := packed_of_int32(indices)
	for o in occluders { rendering_server_occluder_set_mesh(rs, o, vs, is) }
	packed_int32_array_destroy(&is)
	packed_vector3_array_destroy(&vs)
}
