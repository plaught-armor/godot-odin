// Bone poses read and written over slices: a range of a Skeleton3D's bones, a slice of a
// Skeleton2D's Bone2D nodes, or a range of a bare 3D or 2D RenderingServer skeleton's, one slice
// element per bone. Neither the nodes nor the server have a call that takes many bones at once, so
// each proc is one ptrcall per bone; what it saves is the per-call dispatch of a GDScript loop,
// which pays for a Variant call and its argument packing on each bone. On 4.7-stable, writing a
// Skeleton3D bone's position, rotation and scale costs about 11.5 ns here against 60 from GDScript,
// and reading its global pose 5 ns against 26, at 60 bones and at 1000 alike. A Bone2D's three
// writes cost 90 ns against 175 at 60 bones and 135 against 220 at 1000, most of it the engine's
// transform notifications to the bone's subtree (`bench/project/skeleton_bench.gd`).
//
// A pose is set as the engine keeps it: a position, a rotation and a scale per bone, each with a
// setter of its own, so a caller that animates only rotations sends only rotations. Each setter
// marks the bone's subtree dirty once; the skeleton recomputes global poses when it next needs them.
package godot

// The range `[first, first + n)` must be bones of `bones` many.
@(private)
bone_range :: #force_inline proc "contextless" (first, n: int, bones: i64, msg: string) {
	assert_contextless(first >= 0 && i64(first + n) <= bones, msg)
}

// Each procedure below takes the first bone of a range, and a slice of values, the value at `i` for
// bone `first + i`. The range must lie within the skeleton's bones.

skeleton_set_bone_positions :: proc "contextless" (skeleton: Skeleton3D, first: int, positions: []Vector3) {
	bone_range(first, len(positions), skeleton3d_get_bone_count(skeleton), "skeleton_set_bone_positions: bones out of range")
	for p, i in positions { skeleton3d_set_bone_pose_position(skeleton, i64(first + i), p) }
}

skeleton_set_bone_rotations :: proc "contextless" (skeleton: Skeleton3D, first: int, rotations: []Quaternion) {
	bone_range(first, len(rotations), skeleton3d_get_bone_count(skeleton), "skeleton_set_bone_rotations: bones out of range")
	for q, i in rotations { skeleton3d_set_bone_pose_rotation(skeleton, i64(first + i), q) }
}

skeleton_set_bone_scales :: proc "contextless" (skeleton: Skeleton3D, first: int, scales: []Vector3) {
	bone_range(first, len(scales), skeleton3d_get_bone_count(skeleton), "skeleton_set_bone_scales: bones out of range")
	for s, i in scales { skeleton3d_set_bone_pose_scale(skeleton, i64(first + i), s) }
}

skeleton_get_bone_positions :: proc "contextless" (skeleton: Skeleton3D, first: int, out: []Vector3) {
	bone_range(first, len(out), skeleton3d_get_bone_count(skeleton), "skeleton_get_bone_positions: bones out of range")
	for &p, i in out { p = skeleton3d_get_bone_pose_position(skeleton, i64(first + i)) }
}

skeleton_get_bone_rotations :: proc "contextless" (skeleton: Skeleton3D, first: int, out: []Quaternion) {
	bone_range(first, len(out), skeleton3d_get_bone_count(skeleton), "skeleton_get_bone_rotations: bones out of range")
	for &q, i in out { q = skeleton3d_get_bone_pose_rotation(skeleton, i64(first + i)) }
}

skeleton_get_bone_scales :: proc "contextless" (skeleton: Skeleton3D, first: int, out: []Vector3) {
	bone_range(first, len(out), skeleton3d_get_bone_count(skeleton), "skeleton_get_bone_scales: bones out of range")
	for &s, i in out { s = skeleton3d_get_bone_pose_scale(skeleton, i64(first + i)) }
}

// Each bone's pose relative to the skeleton, its parents' poses applied. The first bone read after a
// pose changed recomputes every dirty bone's; the rest read what that computed.
skeleton_get_bone_global_poses :: proc "contextless" (skeleton: Skeleton3D, first: int, out: []Transform3D) {
	bone_range(first, len(out), skeleton3d_get_bone_count(skeleton), "skeleton_get_bone_global_poses: bones out of range")
	for &t, i in out { t = skeleton3d_get_bone_global_pose(skeleton, i64(first + i)) }
}

// A bare RenderingServer skeleton (`rendering_server_skeleton_create`, then
// `rendering_server_skeleton_allocate_data`), attached to instances with
// `rendering_server_instance_attach_skeleton`, takes each bone's final skinning transform, the bone's
// global pose times its inverse bind, with no Skeleton3D to compute it. These set and read a range
// of them.
server_skeleton_set_bones :: proc "contextless" (skeleton: RID, first: int, ts: []Transform3D) {
	rs := rendering_server_singleton()
	bone_range(first, len(ts), rendering_server_skeleton_get_bone_count(rs, skeleton), "server_skeleton_set_bones: bones out of range")
	for t, i in ts { rendering_server_skeleton_bone_set_transform(rs, skeleton, i64(first + i), t) }
}

server_skeleton_get_bones :: proc "contextless" (skeleton: RID, first: int, out: []Transform3D) {
	rs := rendering_server_singleton()
	bone_range(first, len(out), rendering_server_skeleton_get_bone_count(rs, skeleton), "server_skeleton_get_bones: bones out of range")
	for &t, i in out { t = rendering_server_skeleton_bone_get_transform(rs, skeleton, i64(first + i)) }
}

// A Skeleton2D's bones are Bone2D nodes, each posed by its own Node2D position, rotation and scale.
// Fills `out` with bones `first` to `first + len(out) - 1`, in the skeleton's order, which the
// procedures below take: resolve them once, while the skeleton's bones stay as they are.
skeleton_get_bone_nodes_2d :: proc "contextless" (skeleton: Skeleton2D, first: int, out: []Bone2D) {
	bone_range(first, len(out), skeleton2d_get_bone_count(skeleton), "skeleton_get_bone_nodes_2d: bones out of range")
	for &b, i in out { b = skeleton2d_get_bone(skeleton, i64(first + i)) }
}

// Each procedure below takes a slice of Bone2D nodes and one of values of the same length, the
// value at `i` for the bone at `i`. Each write is the node's own setter, so the bone tells its
// skeleton, which updates its server skeleton when next drawn. Rotations are in radians.

bones_set_positions_2d :: proc "contextless" (bones: []Bone2D, positions: []Vector2) {
	assert_contextless(len(bones) == len(positions), "bones_set_positions_2d: lengths differ")
	for b, i in bones { node2d_set_position(Node2D(b), positions[i]) }
}

bones_set_rotations_2d :: proc "contextless" (bones: []Bone2D, rotations: []f32) {
	assert_contextless(len(bones) == len(rotations), "bones_set_rotations_2d: lengths differ")
	for b, i in bones { node2d_set_rotation(Node2D(b), f64(rotations[i])) }
}

bones_set_scales_2d :: proc "contextless" (bones: []Bone2D, scales: []Vector2) {
	assert_contextless(len(bones) == len(scales), "bones_set_scales_2d: lengths differ")
	for b, i in bones { node2d_set_scale(Node2D(b), scales[i]) }
}

bones_get_positions_2d :: proc "contextless" (bones: []Bone2D, out: []Vector2) {
	assert_contextless(len(bones) == len(out), "bones_get_positions_2d: lengths differ")
	for b, i in bones { out[i] = node2d_get_position(Node2D(b)) }
}

bones_get_rotations_2d :: proc "contextless" (bones: []Bone2D, out: []f32) {
	assert_contextless(len(bones) == len(out), "bones_get_rotations_2d: lengths differ")
	for b, i in bones { out[i] = f32(node2d_get_rotation(Node2D(b))) }
}

bones_get_scales_2d :: proc "contextless" (bones: []Bone2D, out: []Vector2) {
	assert_contextless(len(bones) == len(out), "bones_get_scales_2d: lengths differ")
	for b, i in bones { out[i] = node2d_get_scale(Node2D(b)) }
}

// A bare 2D server skeleton (`rendering_server_skeleton_allocate_data` with `is_2d_skeleton`),
// attached to canvas items with `rendering_server_canvas_item_attach_skeleton`, takes each bone's
// final skinning transform. These set and read a range of them.
server_skeleton_set_bones_2d :: proc "contextless" (skeleton: RID, first: int, ts: []Transform2D) {
	rs := rendering_server_singleton()
	bone_range(first, len(ts), rendering_server_skeleton_get_bone_count(rs, skeleton), "server_skeleton_set_bones_2d: bones out of range")
	for t, i in ts { rendering_server_skeleton_bone_set_transform_2d(rs, skeleton, i64(first + i), t) }
}

server_skeleton_get_bones_2d :: proc "contextless" (skeleton: RID, first: int, out: []Transform2D) {
	rs := rendering_server_singleton()
	bone_range(first, len(out), rendering_server_skeleton_get_bone_count(rs, skeleton), "server_skeleton_get_bones_2d: bones out of range")
	for &t, i in out { t = rendering_server_skeleton_bone_get_transform_2d(rs, skeleton, i64(first + i)) }
}
