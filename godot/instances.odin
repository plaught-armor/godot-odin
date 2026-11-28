// Bulk work on bare RenderingServer instances: one RID per drawn object, with no node, made,
// moved, shown, hidden and freed over slices. A MeshInstance3D moved every frame pays for the
// node's transform propagation and notification before its instance is told where it is; an
// instance moved here is told directly. On Godot 4.7-stable, at 10000 objects each moved every
// frame, that costs about 71 cycles an object against 316 for MeshInstance3D nodes moved from Odin
// and 1048 for the same nodes moved from GDScript (`bench/project/instance_bench.gd`).
//
// The RenderingServer has no call that takes many instances at once, so each proc is one server
// call per instance; what it saves is the node. For many copies of one mesh, a MultiMesh batch
// (multimesh.odin) costs less again, one send for all of them. Instances serve where objects
// differ: each its own mesh, material, layer mask or visibility.
package godot

// Fills `out` with new instances of `base` (a mesh's RID, or any other instanceable resource's)
// in `scenario` (a World3D's `scenario`), each at the identity transform. Free with
// `instances_free`.
instances_make :: proc "contextless" (base, scenario: RID, out: []RID) {
	rs := rendering_server_singleton()
	for &r in out { r = rendering_server_instance_create2(rs, base, scenario) }
}

// Frees each of `rids`.
instances_free :: proc "contextless" (rids: []RID) {
	rs := rendering_server_singleton()
	for r in rids { rendering_server_free_rid(rs, r) }
}

// Each procedure below takes a slice of instances and, where it sets a value per instance, a slice
// of values of the same length, the value at `i` for the instance at `i`. Sub-slices of both serve
// for a range of instances.

instances_set_transforms :: proc "contextless" (rids: []RID, ts: []Transform3D) {
	assert_contextless(len(rids) == len(ts), "instances_set_transforms: lengths differ")
	rs := rendering_server_singleton()
	for r, i in rids { rendering_server_instance_set_transform(rs, r, ts[i]) }
}

// Shows or hides every one of `rids`.
instances_set_visible :: proc "contextless" (rids: []RID, visible: bool) {
	rs := rendering_server_singleton()
	for r in rids { rendering_server_instance_set_visible(rs, r, visible) }
}
