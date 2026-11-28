// Bulk work on bare RenderingServer GPU particle systems: one particles RID and one instance RID
// per emitter, with no GPUParticles3D node, made, started, stopped, retuned and freed over slices.
// An emitter emits from where its instance stands: the server hands the instance's transform to its
// particle system as the emission transform, so `instances_set_transforms` (instances.odin) moves
// emitters, as it moves meshes and lights. In world coordinates, the default, particles already out
// stay where they were emitted.
//
// The RenderingServer has no call that takes many particle systems at once, so each proc is one
// server call per emitter; what it saves is the node, whose every move goes through its transform
// notifications before the server hears of it. On 4.7-stable, moving each emitter every frame costs
// about 25 ns an emitter here against 220 for GPUParticles3D nodes moved from GDScript at 1000
// emitters; at 10000 the two land within run-to-run noise of each other, the particle update of
// that many systems swamping the moves (`bench/project/particle_bench.gd`).
package godot

// Fills `particles` with new 3D particle systems, each running `process_material` (a
// ParticleProcessMaterial's or a particles shader material's RID), keeping `amount` particles and
// drawing `mesh` once per particle, and `instances` with an instance of each in `scenario` (a
// World3D's `scenario`), at the identity transform, system `i` in instance `i`. The lengths must
// match. Each starts with the server's other defaults: a lifetime of 1 second, not emitting, in
// world coordinates. Free with `particles_free`.
//
// `amount` and every amount `particles_set_amounts` takes must be at least 1, as GPUParticles3D
// demands: the server makes a system with none, and on 4.8 Forward+ one that emits so dies of a
// divide by zero in the next frame's particle update.
particles_make :: proc "contextless" (scenario, process_material, mesh: RID, amount: i32, particles, instances: []RID) {
	assert_contextless(len(particles) == len(instances), "particles_make: lengths differ")
	assert_contextless(amount >= 1, "particles_make: an amount below 1")
	rs := rendering_server_singleton()
	for &p, i in particles {
		p = rendering_server_particles_create(rs)
		rendering_server_particles_set_amount(rs, p, i64(amount))
		rendering_server_particles_set_process_material(rs, p, process_material)
		rendering_server_particles_set_draw_passes(rs, p, 1)
		rendering_server_particles_set_draw_pass_mesh(rs, p, 0, mesh)
		instances[i] = rendering_server_instance_create2(rs, p, scenario)
	}
}

// Frees each instance, then each particle system. The lengths must match.
particles_free :: proc "contextless" (particles, instances: []RID) {
	assert_contextless(len(particles) == len(instances), "particles_free: lengths differ")
	rs := rendering_server_singleton()
	for r in instances { rendering_server_free_rid(rs, r) }
	for r in particles { rendering_server_free_rid(rs, r) }
}

// Each procedure below takes a slice of particle systems and a slice of values of the same length,
// the value at `i` for the system at `i`. Sub-slices of both serve for a range of systems.

// How many particles each system keeps alive at once, at least 1 (see `particles_make`). A changed
// amount clears the particles the system has out.
particles_set_amounts :: proc "contextless" (particles: []RID, amounts: []i32) {
	assert_contextless(len(particles) == len(amounts), "particles_set_amounts: lengths differ")
	rs := rendering_server_singleton()
	for p, i in particles {
		assert_contextless(amounts[i] >= 1, "particles_set_amounts: an amount below 1")
		rendering_server_particles_set_amount(rs, p, i64(amounts[i]))
	}
}

// How long each particle lives, in seconds.
particles_set_lifetimes :: proc "contextless" (particles: []RID, lifetimes: []f32) {
	assert_contextless(len(particles) == len(lifetimes), "particles_set_lifetimes: lengths differ")
	rs := rendering_server_singleton()
	for p, i in particles { rendering_server_particles_set_lifetime(rs, p, f64(lifetimes[i])) }
}

// Whether each system emits new particles; the ones already out live out their lifetimes.
particles_set_emitting :: proc "contextless" (particles: []RID, emitting: []bool) {
	assert_contextless(len(particles) == len(emitting), "particles_set_emitting: lengths differ")
	rs := rendering_server_singleton()
	for p, i in particles { rendering_server_particles_set_emitting(rs, p, emitting[i]) }
}
