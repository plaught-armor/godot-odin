// A compute shader round trip through godot/compute.odin, for compute_render_test.gd: std430
// structs with every kind of field odin_gpugen.py maps, uploaded, transformed on the GPU by
// res://compute_probe.glsl, read back and checked bit for bit.
package example

import "base:intrinsics"
import "core:fmt"
import "../../godot"

// One nested element: a scalar, a pad, then a 2-vector, which std430 aligns to 8.
// std430
Gpu_Leaf :: struct {
	id: u32,
	_:  f32,
	uv: godot.Vector2,
}

// Every kind of field: a 3-vector with a scalar in its last 4 bytes, a mat4, a Color, an integer
// 4-vector, an array of nested structs, an array of scalars, and bools.
// std430
Gpu_Probe :: struct {
	pos:     godot.Vector3,
	mass:    f32,
	xform:   matrix[4, 4]f32,
	tint:    godot.Color,
	flags:   [4]u32,
	leaves:  [2]Gpu_Leaf,
	weights: [5]f32,
	hits:    i32,
	alive:   b32,
	_:       f32,
}

COMPUTE_PROBES :: 128

// Probe `i` as uploaded: whole numbers only, so the GPU's arithmetic on them is exact and the
// readback can be compared bit for bit. Every element of the matrix differs.
compute_probe :: proc(i: int) -> (p: Gpu_Probe) {
	f := f32(i)
	p.pos = {f, 2 * f, -f}
	p.mass = f + 1
	for r in 0 ..< 4 { for c in 0 ..< 4 { p.xform[r, c] = f32(r * 4 + c + 1) + f } }
	p.tint = {1, 2, 3, f}
	p.flags = {u32(i), u32(i) + 1, 7, 9}
	for &l, k in p.leaves { l = {id = u32(i * 2 + k), uv = {f32(k), f}} }
	for &w, k in p.weights { w = f32(k) - f }
	p.hits = i32(i) - 50
	p.alive = b32(i % 3 == 0)
	return
}

// What compute_probe.glsl makes of `p`, as Odin's matrix and vector arithmetic gives it: matching
// it bit for bit checks the column-major order of the mat4 as well as every offset.
compute_probe_shaded :: proc(p: Gpu_Probe, i: int) -> (q: Gpu_Probe) {
	q = p
	v := p.xform * [4]f32{p.pos.x, p.pos.y, p.pos.z, 1}
	q.pos = {v.x, v.y, v.z}
	q.mass = p.mass * 2 + f32(i)
	col := [4]f32{p.xform[0, 1], p.xform[1, 1], p.xform[2, 1], p.xform[3, 1]}
	q.tint = {p.tint.b + col[0], p.tint.g + col[1], p.tint.r + col[2], p.tint.a + col[3]}
	q.xform[1, 2] += 100
	q.flags = p.flags * 3 + {1, 2, 3, 4}
	for &l, k in q.leaves { l.id = p.leaves[k].id ~ 0xff; l.uv = {p.leaves[k].uv.y, p.leaves[k].uv.x} }
	for &w, k in q.weights { w = p.weights[k] + f32(k) }
	q.hits = -p.hits
	q.alive = !p.alive
	return
}

// Uploads COMPUTE_PROBES probes to `rd`, runs compute_probe.glsl over them, and checks the
// readback against compute_probe_shaded, through gpu_buffer_read and gpu_buffer_view. Then
// rewrites the first half with gpu_buffer_update, runs again, and checks both halves. Last it
// makes one buffer and frees its RID past gpu_buffer_free, so unload reports it: the errors golden
// holds that report. It prints the least alignment PackedByteArray data had. Returns "PASS" or what failed.
bag_compute_check :: proc(self: ^Bag, rd: godot.RenderingDevice) -> godot.String {
	if rd == nil { return godot.string_of("FAIL: no RenderingDevice") }
	result := compute_run(rd)
	return godot.string_of(result)
}

@(private = "file")
compute_run :: proc(rd: godot.RenderingDevice) -> string {
	probes: [COMPUTE_PROBES]Gpu_Probe
	for &p, i in probes { p = compute_probe(i) }
	shader := godot.gpu_shader_load(rd, "res://compute_probe.glsl")
	if shader.rid == {} { return "FAIL: no shader" }
	defer godot.gpu_shader_free(rd, &shader)
	buf := godot.gpu_buffer_make(rd, gpu_probe_std430, probes[:])
	if buf.rid == {} { return "FAIL: no buffer" }
	defer godot.gpu_buffer_free(rd, &buf)
	constants := godot.array_typed_of([]godot.RDPipelineSpecializationConstant{})
	pipeline := godot.rendering_device_compute_pipeline_create(rd, shader.rid, constants)
	godot.destroy[.ARRAY](&constants.untyped)
	set := godot.gpu_storage_set(rd, shader, 0, {buf.rid})
	if pipeline == {} || set == {} { return "FAIL: no pipeline or uniform set" }
	run :: proc(rd: godot.RenderingDevice, pipeline, set: godot.RID) {
		list := godot.rendering_device_compute_list_begin(rd)
		godot.rendering_device_compute_list_bind_compute_pipeline(rd, list, pipeline)
		godot.rendering_device_compute_list_bind_uniform_set(rd, list, set, 0)
		godot.rendering_device_compute_list_dispatch(rd, list, COMPUTE_PROBES / 64, 1, 1)
		godot.rendering_device_compute_list_end(rd)
		godot.rendering_device_submit(rd)
		godot.rendering_device_sync(rd)
	}
	run(rd, pipeline, set)
	want: [COMPUTE_PROBES]Gpu_Probe
	for &w, i in want { w = compute_probe_shaded(probes[i], i) }
	got: [COMPUTE_PROBES]Gpu_Probe
	if !godot.gpu_buffer_read(rd, buf, got[:]) { return "FAIL: read" }
	if bad := compute_differs(got[:], want[:]); bad >= 0 { return fmt.tprintf("FAIL: probe %d read back %v, not %v", bad, got[bad], want[bad]) }
	view, bytes := godot.gpu_buffer_view(rd, buf)
	defer godot.destroy[.PACKED_BYTE_ARRAY](&bytes)
	if view == nil { return "FAIL: view" }
	fmt.printf("compute data alignment: %d\n", min(compute_align(), compute_align_of(raw_data(view))))
	if bad := compute_differs(view, want[:]); bad >= 0 { return fmt.tprintf("FAIL: probe %d viewed %v, not %v", bad, view[bad], want[bad]) }
	// The first half again from scratch: one more run shades it once and the second half twice.
	if !godot.gpu_buffer_update(rd, buf, 0, probes[:COMPUTE_PROBES / 2]) { return "FAIL: update" }
	run(rd, pipeline, set)
	for &w, i in want {
		w = compute_probe_shaded(i < COMPUTE_PROBES / 2 ? probes[i] : compute_probe_shaded(probes[i], i), i)
	}
	if !godot.gpu_buffer_read(rd, buf, got[:]) { return "FAIL: read after update" }
	if bad := compute_differs(got[:], want[:]); bad >= 0 { return fmt.tprintf("FAIL: probe %d after update read back %v, not %v", bad, got[bad], want[bad]) }
	lost := godot.gpu_buffer_make(rd, gpu_probe_std430, probes[:1])
	godot.rendering_device_free_rid(rd, lost.rid)
	return "PASS"
}

// The least alignment PackedByteArray data had over byte arrays of 1 to 256 bytes.
@(private = "file")
compute_align :: proc() -> int {
	least := 4096
	xs: [256]u8
	for n in 1 ..= len(xs) {
		a := godot.packed_of_byte(xs[:n])
		least = min(least, compute_align_of(raw_data(godot.packed_read_byte(&a))))
		godot.destroy[.PACKED_BYTE_ARRAY](&a)
	}
	return least
}

@(private = "file")
compute_align_of :: proc(p: rawptr) -> int { return min(1 << uint(intrinsics.count_trailing_zeros(uintptr(p))), 4096) }

// The first probe of `got` whose bytes differ from `want`'s, or -1.
@(private = "file")
compute_differs :: proc(got, want: []Gpu_Probe) -> int {
	for i in 0 ..< len(want) {
		a := transmute([size_of(Gpu_Probe)]u8)got[i]
		b := transmute([size_of(Gpu_Probe)]u8)want[i]
		if a != b { return i }
	}
	return -1
}
