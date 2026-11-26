// Bulk writes to a MultiMesh: every instance's transform, color and custom data written into one
// Odin-side float buffer, then sent to the RenderingServer in one `multimesh_set_buffer` call,
// instead of one `multimesh_instance_set_transform` (and its locking, checks and dirty marking)
// per instance.
//
// For instances moved on the physics tick, `interpolated` in `multimesh_batch_make` turns on the
// server's physics interpolation for the multimesh: each send in `_physics_process` is then the
// tick's current state, the server keeps the tick before it, and each drawn frame shows the two
// blended by the frame's place between ticks, as a MultiMeshInstance3D with physics interpolation
// does. It needs `physics/common/physics_interpolation` on in the project (or
// `SceneTree.physics_interpolation`), and sends from `_physics_process` alone; the editor build
// warns about a send outside it. An instance that jumps, a spawn or a teleport, is sent with
// `teleport` or followed by `multimesh_batch_teleport`, so it is drawn at its new place at once
// instead of sliding there over one tick.
package godot

// The buffer layout `multimesh_set_buffer` takes, the same for the Forward+, Mobile and
// Compatibility renderers in Godot 4.7-stable and 4.8 (servers/rendering/renderer_rd/storage_rd/
// mesh_storage.cpp, drivers/gles3/storage/mesh_storage.cpp): per instance, a 3D transform as the
// three rows of its basis, each followed by that row's origin component (12 floats), or a 2D
// transform as x.x, y.x, 0, origin.x, x.y, y.y, 0, origin.y (8 floats); then the color's r, g, b,
// a when the multimesh uses colors, then the 4 custom floats when it uses custom data.
MULTIMESH_3D_FLOATS :: 12
MULTIMESH_2D_FLOATS :: 8

// One MultiMesh and the buffer its instances are written into. `floats` is the buffer's own
// storage while it is held alone; the server copies what it is sent, so the same buffer is
// written again every frame with no allocation.
Multimesh_Batch :: struct {
	multimesh: RID,
	buffer:    PackedFloat32Array,
	floats:    []f32,
	count:     int, // instances
	stride:    int, // floats per instance
	color_at:  int, // float offset of the color in an instance, -1 without colors
	custom_at: int, // float offset of the custom data, -1 without it
	is_2d:     bool,
}

// A batch for `count` instances of `multimesh`, with every transform zeroed, every color and
// custom value 0. With `allocate`, it first sets the multimesh's data to that count and format,
// as `RenderingServer.multimesh_allocate_data` does; without it, the multimesh must already hold
// that count and format, as a MultiMesh resource set up in the editor does, or the server
// rejects each `multimesh_batch_send` with an error. With `interpolated`, it then turns on the
// multimesh's physics interpolation, as described at the top of this file; without it, the
// multimesh's setting is left as it is. Destroy with `multimesh_batch_destroy`.
multimesh_batch_make :: proc "contextless" (multimesh: RID, count: int, is_2d := false, colors := false, custom := false, allocate := true, interpolated := false) -> (b: Multimesh_Batch) {
	assert_contextless(count >= 0, "multimesh_batch_make: negative instance count")
	b.multimesh = multimesh
	b.count = count
	b.is_2d = is_2d
	b.stride = MULTIMESH_2D_FLOATS if is_2d else MULTIMESH_3D_FLOATS
	b.color_at, b.custom_at = -1, -1
	if colors { b.color_at = b.stride; b.stride += 4 }
	if custom { b.custom_at = b.stride; b.stride += 4 }
	if allocate {
		format := RenderingServer_MultimeshTransformFormat.MULTIMESH_TRANSFORM_2D if is_2d else .MULTIMESH_TRANSFORM_3D
		rendering_server_multimesh_allocate_data(rendering_server_singleton(), multimesh, i64(count), format, colors, custom, false)
	}
	// After the allocation, which sizes the server's interpolation buffers.
	if interpolated { rendering_server_multimesh_set_physics_interpolated(rendering_server_singleton(), multimesh, true) }
	b.buffer = packed_float32_array_new()
	packed_float32_array_resize(&b.buffer, i64(count * b.stride))
	b.floats = packed_write(&b.buffer)
	return
}

// Frees the batch's buffer. The multimesh is the caller's, and keeps what it was last sent.
multimesh_batch_destroy :: proc "contextless" (b: ^Multimesh_Batch) {
	destroy[.PACKED_FLOAT32_ARRAY](&b.buffer)
	b^ = {}
}

// Sends every instance written so far to the server, in one call. With `visible` of 0 or more,
// only that many instances, the first ones, are drawn; -1 leaves the visible count as it is.
// The server copies the buffer, so writes for the next frame may start at once. On an
// interpolated multimesh, `teleport` draws every instance where this send puts it from the next
// frame on, with no blend from the tick before: for the first send, whose tick before is all
// zeros, or a scene reset.
multimesh_batch_send :: proc "contextless" (b: ^Multimesh_Batch, visible := -1, teleport := false) {
	rs := rendering_server_singleton()
	rendering_server_multimesh_set_buffer(rs, b.multimesh, b.buffer)
	// The server's reset copies the current state over the one before, so it follows the send.
	if teleport { rendering_server_multimesh_instances_reset_physics_interpolation(rs, b.multimesh) }
	if visible >= 0 { rendering_server_multimesh_set_visible_instances(rs, b.multimesh, i64(visible)) }
	// A threaded server, or one that keeps the buffer, may still hold a reference: write to the
	// buffer's own storage again, a copy when it is shared, as `packed_write` makes.
	b.floats = packed_write(&b.buffer)
}

// On an interpolated multimesh, draws instance `i` where the last send put it from the next frame
// on, with no blend from the tick before: call it after the send that moved the instance.
multimesh_batch_teleport :: proc "contextless" (b: ^Multimesh_Batch, i: int) {
	assert_contextless(i >= 0 && i < b.count, "multimesh_batch_teleport: out of range")
	rendering_server_multimesh_instance_reset_physics_interpolation(rendering_server_singleton(), b.multimesh, i64(i))
}

// The floats of instance `i`. Each put below writes through it.
@(private)
multimesh_instance :: #force_inline proc "contextless" (b: ^Multimesh_Batch, i: int) -> []f32 {
	return b.floats[i * b.stride:][:b.stride]
}

// Instance `i`'s transform. The batch must be 3D.
multimesh_put_transform :: #force_inline proc "contextless" (b: ^Multimesh_Batch, i: int, t: Transform3D) {
	assert_contextless(!b.is_2d, "multimesh_put_transform: 2D batch")
	w := multimesh_instance(b, i)
	// The struct's x, y and z are the basis's rows, as the engine stores it.
	w[0], w[1], w[2], w[3] = t.basis.x.x, t.basis.x.y, t.basis.x.z, t.origin.x
	w[4], w[5], w[6], w[7] = t.basis.y.x, t.basis.y.y, t.basis.y.z, t.origin.y
	w[8], w[9], w[10], w[11] = t.basis.z.x, t.basis.z.y, t.basis.z.z, t.origin.z
}

// Instance `i`'s 2D transform. The batch must be 2D.
multimesh_put_transform_2d :: #force_inline proc "contextless" (b: ^Multimesh_Batch, i: int, t: Transform2D) {
	assert_contextless(b.is_2d, "multimesh_put_transform_2d: 3D batch")
	w := multimesh_instance(b, i)
	w[0], w[1], w[2], w[3] = t.x.x, t.y.x, 0, t.origin.x
	w[4], w[5], w[6], w[7] = t.x.y, t.y.y, 0, t.origin.y
}

// Instance `i`'s origin alone, its basis left as last written: for instances that only move.
multimesh_put_origin :: #force_inline proc "contextless" (b: ^Multimesh_Batch, i: int, origin: Vector3) {
	assert_contextless(!b.is_2d, "multimesh_put_origin: 2D batch")
	w := multimesh_instance(b, i)
	w[3], w[7], w[11] = origin.x, origin.y, origin.z
}

// Instance `i`'s 2D origin alone.
multimesh_put_origin_2d :: #force_inline proc "contextless" (b: ^Multimesh_Batch, i: int, origin: Vector2) {
	assert_contextless(b.is_2d, "multimesh_put_origin_2d: 3D batch")
	w := multimesh_instance(b, i)
	w[3], w[7] = origin.x, origin.y
}

// Instance `i`'s color. The batch must use colors.
multimesh_put_color :: #force_inline proc "contextless" (b: ^Multimesh_Batch, i: int, c: Color) {
	assert_contextless(b.color_at >= 0, "multimesh_put_color: batch without colors")
	w := multimesh_instance(b, i)[b.color_at:]
	w[0], w[1], w[2], w[3] = c.r, c.g, c.b, c.a
}

// Instance `i`'s custom data. The batch must use custom data.
multimesh_put_custom :: #force_inline proc "contextless" (b: ^Multimesh_Batch, i: int, v: Color) {
	assert_contextless(b.custom_at >= 0, "multimesh_put_custom: batch without custom data")
	w := multimesh_instance(b, i)[b.custom_at:]
	w[0], w[1], w[2], w[3] = v.r, v.g, v.b, v.a
}

// The slice puts write instances `first ..< first + len(xs)`, one element each. They take plain
// slices, so a field of an `#soa` slice serves as `entities.transform[:len(entities)]`, and
// disjoint ranges may be written from different `run_group` items at once.

multimesh_put_transforms :: proc "contextless" (b: ^Multimesh_Batch, first: int, ts: []Transform3D) {
	assert_contextless(first >= 0 && first + len(ts) <= b.count, "multimesh_put_transforms: out of range")
	for t, k in ts { multimesh_put_transform(b, first + k, t) }
}

multimesh_put_transforms_2d :: proc "contextless" (b: ^Multimesh_Batch, first: int, ts: []Transform2D) {
	assert_contextless(first >= 0 && first + len(ts) <= b.count, "multimesh_put_transforms_2d: out of range")
	for t, k in ts { multimesh_put_transform_2d(b, first + k, t) }
}

multimesh_put_origins :: proc "contextless" (b: ^Multimesh_Batch, first: int, origins: []Vector3) {
	assert_contextless(first >= 0 && first + len(origins) <= b.count, "multimesh_put_origins: out of range")
	for o, k in origins { multimesh_put_origin(b, first + k, o) }
}

multimesh_put_origins_2d :: proc "contextless" (b: ^Multimesh_Batch, first: int, origins: []Vector2) {
	assert_contextless(first >= 0 && first + len(origins) <= b.count, "multimesh_put_origins_2d: out of range")
	for o, k in origins { multimesh_put_origin_2d(b, first + k, o) }
}

multimesh_put_colors :: proc "contextless" (b: ^Multimesh_Batch, first: int, cs: []Color) {
	assert_contextless(first >= 0 && first + len(cs) <= b.count, "multimesh_put_colors: out of range")
	for c, k in cs { multimesh_put_color(b, first + k, c) }
}

multimesh_put_customs :: proc "contextless" (b: ^Multimesh_Batch, first: int, vs: []Color) {
	assert_contextless(first >= 0 && first + len(vs) <= b.count, "multimesh_put_customs: out of range")
	for v, k in vs { multimesh_put_custom(b, first + k, v) }
}
