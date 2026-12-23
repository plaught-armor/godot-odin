package demos

import "../../godot"

// Particles stepped by a compute shader, `project/compute/particles.glsl`: gravity, a bounce off
// the floor at half speed, and a respawn from an integer hash when a particle's life runs out. The
// Odin side keeps them as a `[]Particle` and moves them to and from the GPU in one copy each way
// through `godot.gpu_buffer_*`; `project/compute/compute_particles_gd.gd` packs and unpacks the
// same bytes field by field with `encode_float` and `encode_u32`. Both run the same shader.
Compute_Particles :: struct {
	rd:        godot.RenderingDevice `godot:"-"`,
	shader:    godot.Gpu_Shader `godot:"-"`,
	buffer:    godot.Gpu_Buffer(Particle) `godot:"-"`,
	pipeline:  godot.RID `godot:"-"`,
	set:       godot.RID `godot:"-"`,
	particles: []Particle `godot:"-"`,
	frame:     u32 `godot:"-"`,
}

// One particle as the shader sees it.
// std430
Particle :: struct {
	pos:  godot.Vector3,
	life: f32,
	vel:  godot.Vector3,
	seed: u32,
}

// The shader's push constants: 16 bytes, as the engine requires a multiple of.
Particle_Push :: struct {
	dt:      f32,
	gravity: f32,
	floor:   f32,
	frame:   u32,
}

PARTICLE_GRAVITY :: 9.8
PARTICLE_FLOOR :: 0.0
// Threads in one shader work group: `local_size_x` in particles.glsl.
PARTICLE_GROUP :: 64

register_compute :: proc() {
	c := godot.class(Compute_Particles, "ComputeParticlesOdin", "RefCounted", compute_notification)
	godot.method(c, "setup", compute_setup, {"rd", "count", "seed"})
	godot.method(c, "clear", compute_free)
	godot.method(c, "step", compute_step, {"frames", "delta"})
	godot.method(c, "read", compute_read)
	godot.method(c, "bytes", compute_bytes)
}

compute_notification :: proc(self: ^Compute_Particles, what: i64) {
	if what == godot.Object_NOTIFICATION_PREDELETE { compute_free(self) }
}

// Frees the shader, buffer and particles. The device is the caller's.
compute_free :: proc(self: ^Compute_Particles) {
	if self.rd != nil {
		godot.gpu_buffer_free(self.rd, &self.buffer)
		godot.gpu_shader_free(self.rd, &self.shader)
	}
	delete(self.particles)
	self^ = {}
}

// The hash the shader respawns with (a 32-bit integer mix), and a value in [0, 1) from its top 24
// bits, which a float holds exactly.
particle_hash :: #force_inline proc "contextless" (x: u32) -> u32 {
	x := x
	x ~= x >> 16
	x *= 0x7feb352d
	x ~= x >> 15
	x *= 0x846ca68b
	x ~= x >> 16
	return x
}
particle_unit :: #force_inline proc "contextless" (h: u32) -> f32 { return f32(h >> 8) * (1.0 / 16777216.0) }

// A new particle from hash `h`, as the shader makes one: each value one rounding from exact, so
// GDScript's doubles round to the same floats.
particle_spawn :: proc "contextless" (h: u32) -> Particle {
	return {
		pos  = {particle_unit(particle_hash(h)) * 2 - 1, 4, particle_unit(particle_hash(h + 1)) * 2 - 1},
		vel  = {particle_unit(particle_hash(h + 2)) * 2 - 1, particle_unit(particle_hash(h + 3)) * 3, particle_unit(particle_hash(h + 4)) * 2 - 1},
		life = 1 + particle_unit(particle_hash(h + 5)) * 2,
		seed = h,
	}
}

// Makes `count` particles from `seed` (a multiple of PARTICLE_GROUP), uploads them to `rd`, and
// loads the shader. Logs an engine error and leaves it empty when the device refuses any of it.
compute_setup :: proc(self: ^Compute_Particles, rd: godot.RenderingDevice, count: int, seed: int) {
	compute_free(self)
	if rd == nil || count <= 0 || count % PARTICLE_GROUP != 0 {
		godot.error("ComputeParticlesOdin.setup needs a RenderingDevice and a count that is a positive multiple of %d, not %d", PARTICLE_GROUP, count)
		return
	}
	self.rd = rd
	self.particles = make([]Particle, count)
	for &p, i in self.particles { p = particle_spawn(particle_hash(u32(seed) + u32(i))) }
	self.shader = godot.gpu_shader_load(rd, "res://compute/particles.glsl")
	self.buffer = godot.gpu_buffer_make(rd, particle_std430, self.particles)
	if self.shader.rid == {} || self.buffer.rid == {} {
		compute_free(self)
		return
	}
	constants := godot.array_typed_of([]godot.RDPipelineSpecializationConstant{})
	self.pipeline = godot.rendering_device_compute_pipeline_create(rd, self.shader.rid, constants)
	godot.destroy[.ARRAY](&constants.untyped)
	self.set = godot.gpu_storage_set(rd, self.shader, 0, {self.buffer.rid})
	if self.pipeline == {} || self.set == {} {
		godot.error("ComputeParticlesOdin.setup: the device made no pipeline or uniform set")
		compute_free(self)
	}
}

// Runs `frames` steps of `delta` seconds on the GPU, one dispatch and wait each.
compute_step :: proc(self: ^Compute_Particles, frames: int, delta: f64) {
	if self.pipeline == {} { return }
	groups := i64(len(self.particles) / PARTICLE_GROUP)
	for _ in 0 ..< frames {
		self.frame += 1
		push := Particle_Push{f32(delta), PARTICLE_GRAVITY, PARTICLE_FLOOR, self.frame}
		bytes := godot.packed_of_byte(([^]u8)(&push)[:size_of(push)])
		list := godot.rendering_device_compute_list_begin(self.rd)
		godot.rendering_device_compute_list_bind_compute_pipeline(self.rd, list, self.pipeline)
		godot.rendering_device_compute_list_bind_uniform_set(self.rd, list, self.set, 0)
		godot.rendering_device_compute_list_set_push_constant(self.rd, list, bytes, size_of(push))
		godot.rendering_device_compute_list_dispatch(self.rd, list, groups, 1, 1)
		godot.rendering_device_compute_list_end(self.rd)
		godot.destroy[.PACKED_BYTE_ARRAY](&bytes)
		godot.rendering_device_submit(self.rd)
		godot.rendering_device_sync(self.rd)
	}
}

// Reads every particle back from the GPU into the Odin slice.
compute_read :: proc(self: ^Compute_Particles) {
	if self.buffer.rid == {} { return }
	godot.gpu_buffer_read(self.rd, self.buffer, self.particles)
}

// The Odin slice's bytes, as last read, to compare with the GDScript side's.
compute_bytes :: proc(self: ^Compute_Particles) -> godot.PackedByteArray {
	return godot.packed_of_byte(([^]u8)(raw_data(self.particles))[:len(self.particles) * size_of(Particle)])
}

#assert(size_of(Particle_Push) == 16)
