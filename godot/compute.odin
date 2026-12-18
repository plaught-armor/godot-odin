// Typed GPU storage buffers on a RenderingDevice, for compute shaders. An Odin struct marked
// `// std430` is the one source of a buffer element's layout: `tools/odin_gpugen.py` checks at
// build time that Odin lays it out as GLSL's std430 does, writes the matching GLSL struct for the
// shader to `#include`, and writes the `Std430` proof value these procs take, so a struct the tool
// has not checked cannot reach the GPU.
//
// Every buffer and shader made here is yours to free, with `gpu_buffer_free` and
// `gpu_shader_free`. One still live at unload is logged as an engine error.
package godot

import "base:intrinsics"
import "base:runtime"

// Proof that `T` passed `tools/odin_gpugen.py`'s std430 checks: only its generated code makes one,
// as `particle_std430 :: godot.Std430(Particle){}`. It holds nothing.
Std430 :: struct($T: typeid) {}

// A storage buffer of `count` elements of `T` on the RenderingDevice that made it.
Gpu_Buffer :: struct($T: typeid) {
	rid:   RID,
	count: int,
}

// A compute shader `gpu_shader_load` made.
Gpu_Shader :: struct {
	rid: RID,
}

// The alignment PackedByteArray data gets from the engine's allocator, measured on 4.7, 4.8 and
// 4.9: `gpu_buffer_view` takes only an element type whose Odin alignment it covers.
PACKED_BYTES_ALIGN :: 16

// Buffers and shaders made here and not yet freed, reported at unload.
@(private)
gpu_live: i64

@(private)
std430_sound :: proc "contextless" ($T: typeid) {
	#assert(size_of(T) > 0, "std430: an element must have a size")
	#assert(size_of(T) % align_of(T) == 0, "std430: an element's size must be a multiple of its alignment")
}

@(private)
bytes_of :: #force_inline proc "contextless" (xs: []$T) -> []u8 {
	return ([^]u8)(raw_data(xs))[:len(xs) * size_of(T)]
}

// A new storage buffer holding `xs`, which must not be empty. On failure it logs an engine error
// and returns a buffer with no RID.
gpu_buffer_make :: proc(rd: RenderingDevice, layout: Std430($T), xs: []T, loc := #caller_location) -> (buf: Gpu_Buffer(T)) {
	std430_sound(T)
	if rd == nil || len(xs) == 0 {
		error("odin: gpu_buffer_make of %v needs a RenderingDevice and at least one element", typeid_of(T), loc = loc)
		return
	}
	bytes := packed_of_byte(bytes_of(xs))
	defer destroy[.PACKED_BYTE_ARRAY](&bytes)
	buf.rid = rendering_device_storage_buffer_create(rd, i64(len(xs) * size_of(T)), bytes, 0, 0)
	if buf.rid == {} {
		error("odin: gpu_buffer_make of %d %v failed", len(xs), typeid_of(T), loc = loc)
		return
	}
	buf.count = len(xs)
	intrinsics.atomic_add(&gpu_live, 1)
	return
}

// Writes `xs` over elements `first ..< first + len(xs)` of `buf`. Logs an engine error and returns
// false when the range is outside the buffer or the device refuses.
gpu_buffer_update :: proc(rd: RenderingDevice, buf: Gpu_Buffer($T), first: int, xs: []T, loc := #caller_location) -> bool {
	if !gpu_has(rd, "gpu_buffer_update", loc) { return false }
	if first < 0 || first + len(xs) > buf.count {
		error("odin: gpu_buffer_update of %v writes %d ..< %d, past its %d elements", typeid_of(T), first, first + len(xs), buf.count, loc = loc)
		return false
	}
	if len(xs) == 0 { return true }
	bytes := packed_of_byte(bytes_of(xs))
	defer destroy[.PACKED_BYTE_ARRAY](&bytes)
	if err := rendering_device_buffer_update(rd, buf.rid, i64(first * size_of(T)), i64(len(xs) * size_of(T)), bytes); err != .OK {
		error("odin: gpu_buffer_update of %v failed: %v", typeid_of(T), err, loc = loc)
		return false
	}
	return true
}

// Reads elements `first ..< first + len(out)` of `buf` into `out`, in one copy. Logs an engine
// error and returns false when the range is outside the buffer or the device returns too little.
gpu_buffer_read :: proc(rd: RenderingDevice, buf: Gpu_Buffer($T), out: []T, first := 0, loc := #caller_location) -> bool {
	if !gpu_has(rd, "gpu_buffer_read", loc) { return false }
	if first < 0 || first + len(out) > buf.count {
		error("odin: gpu_buffer_read of %v reads %d ..< %d, past its %d elements", typeid_of(T), first, first + len(out), buf.count, loc = loc)
		return false
	}
	if len(out) == 0 { return true }
	bytes := rendering_device_buffer_get_data(rd, buf.rid, i64(first * size_of(T)), i64(len(out) * size_of(T)))
	defer destroy[.PACKED_BYTE_ARRAY](&bytes)
	got := packed_read_byte(&bytes)
	want := bytes_of(out)
	if len(got) != len(want) {
		error("odin: gpu_buffer_read of %v got %d bytes, not %d", typeid_of(T), len(got), len(want), loc = loc)
		return false
	}
	copy(want, got)
	return true
}

// Every element of `buf` as a slice over the bytes the device returns, with no copy. The slice
// lives as long as `bytes`, which you destroy (`destroy[.PACKED_BYTE_ARRAY](&bytes)`). On failure
// it logs an engine error and returns nil.
gpu_buffer_view :: proc(rd: RenderingDevice, buf: Gpu_Buffer($T), loc := #caller_location) -> (view: []T, bytes: PackedByteArray) {
	#assert(align_of(T) <= PACKED_BYTES_ALIGN, "gpu_buffer_view: the engine aligns PackedByteArray data to 16 bytes only; use gpu_buffer_read")
	if !gpu_has(rd, "gpu_buffer_view", loc) { return }
	bytes = rendering_device_buffer_get_data(rd, buf.rid, 0, i64(buf.count * size_of(T)))
	got := packed_read_byte(&bytes)
	if len(got) != buf.count * size_of(T) || uintptr(raw_data(got)) % align_of(T) != 0 {
		error("odin: gpu_buffer_view of %v got %d bytes at %p, not %d aligned to %d", typeid_of(T), len(got), raw_data(got), buf.count * size_of(T), align_of(T), loc = loc)
		return nil, bytes
	}
	return ([^]T)(raw_data(got))[:buf.count], bytes
}

// Frees `buf`'s RID and clears it. A buffer with no RID is left alone.
gpu_buffer_free :: proc(rd: RenderingDevice, buf: ^Gpu_Buffer($T), loc := #caller_location) {
	if buf.rid == {} || !gpu_has(rd, "gpu_buffer_free", loc) { return }
	rendering_device_free_rid(rd, buf.rid)
	intrinsics.atomic_sub(&gpu_live, 1)
	buf^ = {}
}

// The compute shader in the `.glsl` file at `path` (`"res://..."`), which the engine imports as an
// RDShaderFile. On a missing file or a compile error it logs an engine error with the compiler's
// message and returns a shader with no RID. Free with `gpu_shader_free`; that also frees every
// pipeline and uniform set made from it.
gpu_shader_load :: proc(rd: RenderingDevice, path: string, loc := #caller_location) -> (shader: Gpu_Shader) {
	if !gpu_has(rd, "gpu_shader_load", loc) { return }
	file := load(path, RDShaderFile)
	if file == nil {
		error("odin: gpu_shader_load found no RDShaderFile at %s", path, loc = loc)
		return
	}
	defer release(file)
	version: StringName
	spirv := rd_shader_file_get_spirv(file, version)
	if spirv == nil {
		error("odin: gpu_shader_load: %s has no SPIR-V", path, loc = loc)
		return
	}
	defer release(spirv)
	message := rd_shader_spirv_get_stage_compile_error(spirv, .SHADER_STAGE_COMPUTE)
	defer destroy[.STRING](&message)
	if !string_is_empty(&message) {
		error("odin: gpu_shader_load: %s does not compile: %s", path, utf8_string(message, context.temp_allocator), loc = loc)
		return
	}
	name := string_of(path)
	defer destroy[.STRING](&name)
	shader.rid = rendering_device_shader_create_from_spirv(rd, spirv, name)
	if shader.rid == {} {
		error("odin: gpu_shader_load: the device refused %s", path, loc = loc)
		return
	}
	intrinsics.atomic_add(&gpu_live, 1)
	return
}

// Frees `shader`'s RID, with the pipelines and uniform sets made from it, and clears it.
gpu_shader_free :: proc(rd: RenderingDevice, shader: ^Gpu_Shader, loc := #caller_location) {
	if shader.rid == {} || !gpu_has(rd, "gpu_shader_free", loc) { return }
	rendering_device_free_rid(rd, shader.rid)
	intrinsics.atomic_sub(&gpu_live, 1)
	shader^ = {}
}

// A uniform set for set `set` of `shader` binding each RID of `buffers` as a storage buffer, at
// bindings 0, 1, ... in order. The engine frees it with the first of its shader or buffers to be
// freed, so it needs no free of its own. On failure it logs an engine error and returns no RID.
gpu_storage_set :: proc(rd: RenderingDevice, shader: Gpu_Shader, set: int, buffers: []RID, loc := #caller_location) -> RID {
	if !gpu_has(rd, "gpu_storage_set", loc) { return {} }
	uniforms := make([]RDUniform, len(buffers), context.temp_allocator)
	for b, i in buffers {
		uniforms[i] = construct(RDUniform)
		rd_uniform_set_uniform_type(uniforms[i], .UNIFORM_TYPE_STORAGE_BUFFER)
		rd_uniform_set_binding(uniforms[i], i64(i))
		rd_uniform_add_id(uniforms[i], b)
	}
	list := array_typed_of(uniforms)
	for u in uniforms { release(u) }
	defer destroy[.ARRAY](&list.untyped)
	rid := rendering_device_uniform_set_create(rd, list, shader.rid, i64(set))
	if rid == {} { error("odin: gpu_storage_set of %d buffers for set %d failed", len(buffers), set, loc = loc) }
	return rid
}

// Whether `rd` is a device, with an engine error naming `name` when it is nil.
@(private)
gpu_has :: proc(rd: RenderingDevice, name: string, loc: runtime.Source_Code_Location) -> bool {
	if rd == nil { error("odin: %s needs a RenderingDevice, not nil", name, loc = loc) }
	return rd != nil
}

// Logs the buffers and shaders still live at unload.
@(private)
gpu_close :: proc() {
	if n := intrinsics.atomic_load(&gpu_live); n != 0 {
		error("odin: %d GPU buffers or shaders were never freed (gpu_buffer_free, gpu_shader_free)", n)
	}
}

