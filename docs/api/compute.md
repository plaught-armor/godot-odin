# Compute shaders

Part of the [API outline](../api.md). The doc comment above each proc in the source is the full contract.

`godot/compute.odin` moves slices of Odin structs to and from GPU storage buffers on a
RenderingDevice, with no packing by hand. An Odin struct marked `// std430` is the one source of
an element's layout: `tools/odin_gpugen.py` checks at build time that Odin lays it out as GLSL's
std430 does, and writes the GLSL struct for the shader to `#include`. A struct the tool has not
checked cannot reach the GPU: the buffer procs take the proof value it generates.

## Std430 structs

Mark each struct with a `// std430` line just above it:

```odin
// std430
Particle :: struct {
	pos:  godot.Vector3, // 0: std430 aligns a vec3 to 16
	life: f32,           // 12: a scalar may fill a vec3's last 4 bytes
	vel:  godot.Vector3, // 16
	seed: u32,           // 28
}
```

Then generate the checks and the GLSL struct:

```sh
python3 tools/odin_gpugen.py --package game --glsl project/shaders/types.glslinc src src
```

This writes `src/gen_gpu.odin` and `project/shaders/types.glslinc`. Give the GLSL file an
extension other than `.glsl`, such as `.glslinc`, so the engine does not import it as a shader of
its own. Rerun the tool when a marked struct changes, as you would `tools/odin_scenegen.py`.

For each struct, `gen_gpu.odin` holds:

- `particle_std430 :: godot.Std430(Particle){}`, the proof value the buffer procs take;
- an `#assert` on the field count, so a field added after the last run fails the build;
- an `#assert` on each field's offset and size and on the struct's size, each against std430.

So a struct Odin lays out apart from the GPU fails `odin build`, naming the field:

```
Bad.uv: std430 puts it at byte 8, as std430 aligns a 2-vector to 8: pad before it
```

| Odin field type | GLSL |
|---|---|
| `f32`, `i32`, `u32`, `b32` | `float`, `int`, `uint`, `bool` |
| `[2]T`, `[3]T`, `[4]T` of those | `vec2` to `vec4`, `ivec`, `uvec`, `bvec` |
| `godot.Vector2`, `Vector3`, `Vector4`, `Color` | `vec2`, `vec3`, `vec4`, `vec4` |
| `godot.Vector2i`, `Vector3i`, `Vector4i` | `ivec2`, `ivec3`, `ivec4` |
| `matrix[4, 4]f32` | `mat4`: both are column-major, so Odin's `m[r, c]` is GLSL's `m[c][r]` |
| `[N]T` of any of these but a 3-vector, `N` other than 2 to 4 for a scalar | `T name[N]` |
| another `// std430` struct | that struct, written first |

Odin aligns a vector to 4 bytes; std430 aligns a 2-vector to 8 and a 3- or 4-vector or a mat4 to
16. Where that moves a field, add `_: f32` fields before it; each becomes `float _pad0;` and so
on in GLSL. An array of 3-vectors has a 16-byte stride in std430 and 12 in Odin, so the tool
refuses one: use an array of 4-vectors.

The tool fails, naming the file, struct and field, on anything it does not fully read: `#packed`,
`#align`, `#raw_union`, `using`, a generic or distinct struct, more than one field a line, a field
tag, a type it cannot map (`f64`, `bool`, 8- and 16-bit ints, pointers, slices, unmarked structs),
or a name GLSL reserves.

## GPU buffers

| Proc | Use |
|---|---|
| `gpu_buffer_make(rd, particle_std430, xs) -> Gpu_Buffer(Particle)` | A storage buffer holding `xs`, in one copy. |
| `gpu_buffer_update(rd, buf, first, xs) -> bool` | Writes `xs` over elements `first ..< first + len(xs)`. |
| `gpu_buffer_read(rd, buf, out, first = 0) -> bool` | Reads elements back into `out`, in one copy. |
| `gpu_buffer_view(rd, buf) -> (view, bytes)` | Every element as a slice over the bytes the device returns, with no copy. Destroy `bytes` when done with `view`. The engine aligns PackedByteArray data to 16 bytes (measured on 4.7, 4.8 and 4.9), so it takes only an element type aligned to 16 or less. |
| `gpu_buffer_free(rd, &buf)` | Frees the buffer. |
| `gpu_shader_load(rd, "res://x.glsl") -> Gpu_Shader` | The compute shader in an imported `.glsl` file, with the compiler's message as an engine error when it does not compile. |
| `gpu_shader_free(rd, &shader)` | Frees the shader, with the pipelines and uniform sets made from it. |
| `gpu_storage_set(rd, shader, set, {buf.rid, ...}) -> RID` | A uniform set binding each buffer as a storage buffer, at bindings 0, 1, ... in order. The engine frees it with its shader or buffers. |

The procs log an engine error and return false or an empty value when the device is nil, a range
is outside the buffer or the device refuses. Every buffer and shader they make is yours to free;
one still live when the extension unloads is reported as an engine error.

Pipelines and dispatch go through the generated bindings:

```odin
pipeline := godot.rendering_device_compute_pipeline_create(rd, shader.rid, constants)
list := godot.rendering_device_compute_list_begin(rd)
godot.rendering_device_compute_list_bind_compute_pipeline(rd, list, pipeline)
godot.rendering_device_compute_list_bind_uniform_set(rd, list, set, 0)
godot.rendering_device_compute_list_dispatch(rd, list, groups, 1, 1)
godot.rendering_device_compute_list_end(rd)
godot.rendering_device_submit(rd)
godot.rendering_device_sync(rd)
```

In the shader, include the generated file and write the buffer block:

```glsl
#include "types.glslinc"

layout(set = 0, binding = 0, std430) restrict buffer Particles {
	Particle particles[];
};
```

The Compatibility renderer has no RenderingDevice:
`rendering_server_create_local_rendering_device` returns nil there. See
`example/src/compute.odin` for a round trip of every field kind and `demos/src/compute.odin` for
a particle demo with its GDScript twin.
