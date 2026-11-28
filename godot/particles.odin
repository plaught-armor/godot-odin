// Bulk work on bare RenderingServer GPU particle systems: one particles RID and one instance RID
// per emitter, with no GPUParticles3D node, made, started, stopped, retuned and freed over slices.
// An emitter emits from where its instance stands: the server hands the instance's transform to its
// particle system as the emission transform, so `instances_set_transforms` (instances.odin) moves
// emitters, as it moves meshes and lights. In world coordinates, the default, particles already out
// stay where they were emitted. Bare particle colliders and attractors, spheres and boxes, stand in
// instances too, and act on the particles that touch them.
//
// The RenderingServer has no call that takes many particle systems at once, so each proc is one
// server call per emitter; what it saves is the node, whose every move goes through its transform
// notifications before the server hears of it. On 4.7-stable, moving each emitter every frame costs
// about 25 ns an emitter here against 220 for GPUParticles3D nodes moved from GDScript at 1000
// emitters; at 10000 the two land within run-to-run noise of each other, the particle update of
// that many systems swamping the moves (`bench/project/particle_bench.gd`).
//
// Bare 2D systems, the GPUParticles2D kind, draw on a canvas item each, made and moved with
// `canvas_particles_make` and `canvas_particles_set_transforms`, which also hand each system its
// emission transform, as the node does. Moving each 2D emitter every frame costs about 44 ns here
// against 275 for GPUParticles2D nodes moved from GDScript at 1000 emitters, and 65 against 340 at
// 10000 (`bench/project/canvas_particle_bench.gd`).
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
		p = particles_system_make(rs, .PARTICLES_MODE_3D, process_material, mesh, amount)
		instances[i] = rendering_server_instance_create2(rs, p, scenario)
	}
}

// One particle system in `mode`, set up as `particles_make` and `canvas_particles_make` describe.
@(private = "file")
particles_system_make :: proc "contextless" (rs: RenderingServer, mode: RenderingServer_ParticlesMode, process_material, mesh: RID, amount: i32) -> RID {
	p := rendering_server_particles_create(rs)
	rendering_server_particles_set_mode(rs, p, mode)
	rendering_server_particles_set_amount(rs, p, i64(amount))
	rendering_server_particles_set_process_material(rs, p, process_material)
	rendering_server_particles_set_draw_passes(rs, p, 1)
	rendering_server_particles_set_draw_pass_mesh(rs, p, 0, mesh)
	return p
}

// Frees each instance, then each particle system. The lengths must match.
particles_free :: proc "contextless" (particles, instances: []RID) {
	assert_contextless(len(particles) == len(instances), "particles_free: lengths differ")
	rs := rendering_server_singleton()
	for r in instances { rendering_server_free_rid(rs, r) }
	for r in particles { rendering_server_free_rid(rs, r) }
}

// Each procedure below takes a slice of particle systems and a slice of values of the same length,
// the value at `i` for the system at `i`. Sub-slices of both serve for a range of systems. They
// serve 2D systems as well as 3D.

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

// Restarts each system: clears the particles it has out and starts its emission cycle again from
// the beginning, as GPUParticles3D's and GPUParticles2D's `restart` do. An emitting system emits
// afresh, a one-shot one bursts again; a stopped one stays empty, where the nodes' `restart` also
// starts it emitting.
particles_restart :: proc "contextless" (particles: []RID) {
	rs := rendering_server_singleton()
	for p in particles { rendering_server_particles_restart(rs, p) }
}

// How fast each system's particles live: 2 runs them at twice the speed, 0 freezes them where they
// are.
particles_set_speed_scales :: proc "contextless" (particles: []RID, scales: []f32) {
	assert_contextless(len(particles) == len(scales), "particles_set_speed_scales: lengths differ")
	rs := rendering_server_singleton()
	for p, i in particles { rendering_server_particles_set_speed_scale(rs, p, f64(scales[i])) }
}

// Runs each system `times[i]` seconds ahead on its next frame, at its fixed fps or 30 steps a
// second, at speed 1 whatever its speed scale, then goes on as before; a system not emitting moves
// only the particles already out. GPUParticles3D's `request_particles_process` does this and also
// turns emitting on, which this leaves to `particles_set_emitting`.
particles_request_process_times :: proc "contextless" (particles: []RID, times: []f32) {
	assert_contextless(len(particles) == len(times), "particles_request_process_times: lengths differ")
	rs := rendering_server_singleton()
	for p, i in particles { rendering_server_particles_request_process_time(rs, p, f64(times[i]), 0) }
}

// Has each system run a step on the next frame. The server runs a system only when a camera sees
// its instance, or when asked here; one out of sight, or in a scenario no camera looks into, holds
// still until asked again, one frame at a time, as GPUParticles3D asks every frame it is visible in
// the tree. A system the server has found inactive is left alone.
particles_request_process :: proc "contextless" (particles: []RID) {
	rs := rendering_server_singleton()
	for p in particles { rendering_server_particles_request_process(rs, p) }
}

// Fills `out` with whether each system is set emitting. The lengths must match.
particles_get_emitting :: proc "contextless" (particles: []RID, out: []bool) {
	assert_contextless(len(particles) == len(out), "particles_get_emitting: lengths differ")
	rs := rendering_server_singleton()
	for p, i in particles { out[i] = rendering_server_particles_get_emitting(rs, p) }
}

// Fills `out` with whether each system is inactive: not emitting, and run for over 1.2 lifetimes,
// at its speed scale, since it stopped, or never started. The server neither runs nor draws an
// inactive system; setting it emitting starts it afresh. The lengths must match.
particles_are_inactive :: proc "contextless" (particles: []RID, out: []bool) {
	assert_contextless(len(particles) == len(out), "particles_are_inactive: lengths differ")
	rs := rendering_server_singleton()
	for p, i in particles { out[i] = rendering_server_particles_is_inactive(rs, p) }
}

// Fills `out` with the box around each system's live particles where they stand now, relative to
// its emission transform, grown on every side by half the longest side of its largest draw pass
// mesh, as GPUParticles3D's `capture_aabb` reads it. Each read waits for the GPU to hand over the
// system's particle buffer, which stalls the frame: this is for tools and tests, not for every
// frame. A system the server has never run has nothing to read: Compatibility fails on it. The
// lengths must match.
particles_get_current_aabbs :: proc "contextless" (particles: []RID, out: []AABB) {
	assert_contextless(len(particles) == len(out), "particles_get_current_aabbs: lengths differ")
	rs := rendering_server_singleton()
	for p, i in particles { out[i] = rendering_server_particles_get_current_aabb(rs, p) }
}

// Whether each system emits for one emission cycle only, a lifetime long, as GPUParticles3D's and
// GPUParticles2D's `one_shot` say: at the cycle's end it stops emitting, and the particles already
// out live out their lifetimes. `particles_restart` runs the cycle again; turning emitting back on
// with `particles_set_emitting` emits again for one cycle.
particles_set_one_shots :: proc "contextless" (particles: []RID, one_shot: []bool) {
	assert_contextless(len(particles) == len(one_shot), "particles_set_one_shots: lengths differ")
	rs := rendering_server_singleton()
	for p, i in particles { rendering_server_particles_set_one_shot(rs, p, one_shot[i]) }
}

// How many seconds each system runs ahead when it starts afresh: when made, restarted, or given a
// new amount, fixed fps or trail setting. It runs them at its fixed fps or 30 steps a second, at
// speed 1 whatever its speed scale, as GPUParticles3D's `preprocess` does; a system not emitting
// then runs nothing out.
particles_set_pre_process_times :: proc "contextless" (particles: []RID, times: []f32) {
	assert_contextless(len(particles) == len(times), "particles_set_pre_process_times: lengths differ")
	rs := rendering_server_singleton()
	for p, i in particles { rendering_server_particles_set_pre_process_time(rs, p, f64(times[i])) }
}

// How much of each system's emission cycle its particles come out together, from 0, spread evenly
// over the lifetime, to 1, all at its start.
particles_set_explosiveness_ratios :: proc "contextless" (particles: []RID, ratios: []f32) {
	assert_contextless(len(particles) == len(ratios), "particles_set_explosiveness_ratios: lengths differ")
	rs := rendering_server_singleton()
	for p, i in particles { rendering_server_particles_set_explosiveness_ratio(rs, p, f64(ratios[i])) }
}

// How far, from 0 to 1, each particle's emission time is pushed later within its share of the
// cycle, by a random fraction taken anew each cycle.
particles_set_randomness_ratios :: proc "contextless" (particles: []RID, ratios: []f32) {
	assert_contextless(len(particles) == len(ratios), "particles_set_randomness_ratios: lengths differ")
	rs := rendering_server_singleton()
	for p, i in particles { rendering_server_particles_set_randomness_ratio(rs, p, f64(ratios[i])) }
}

// The share of each system's amount that emits, from 0 to 1, without clearing the particles out as
// a new amount does. A ParticleProcessMaterial drops each particle at random with the chance of
// `1 - ratio`; a particles shader reads the ratio as AMOUNT_RATIO and does as it likes.
particles_set_amount_ratios :: proc "contextless" (particles: []RID, ratios: []f32) {
	assert_contextless(len(particles) == len(ratios), "particles_set_amount_ratios: lengths differ")
	rs := rendering_server_singleton()
	for p, i in particles { rendering_server_particles_set_amount_ratio(rs, p, f64(ratios[i])) }
}

// How many steps a second each system runs its particles at, whatever the frame rate, as the
// nodes' `fixed_fps` say; 0 runs one step a frame. A bare system starts at 30. A changed rate
// clears the particles out and starts the system afresh, as a new amount does.
particles_set_fixed_fps :: proc "contextless" (particles: []RID, fps: []i32) {
	assert_contextless(len(particles) == len(fps), "particles_set_fixed_fps: lengths differ")
	rs := rendering_server_singleton()
	for p, i in particles { rendering_server_particles_set_fixed_fps(rs, p, i64(fps[i])) }
}

// Whether each system, between its fixed-fps steps, draws each particle moved on by its velocity
// times the time since the last step, as the nodes' `interpolate` say; otherwise its particles
// stand still from one step to the next. A bare system starts with it on.
particles_set_interpolations :: proc "contextless" (particles: []RID, interpolate: []bool) {
	assert_contextless(len(particles) == len(interpolate), "particles_set_interpolations: lengths differ")
	rs := rendering_server_singleton()
	for p, i in particles { rendering_server_particles_set_interpolate(rs, p, interpolate[i]) }
}

// Whether each system runs a particle emitted within a step only for the part of the step after
// its emission time, as the nodes' `fract_delta` say, keeping particles emitted apart in time
// apart in space; otherwise each runs the whole step. A bare system starts with it off, where the
// nodes start with it on.
particles_set_fractional_deltas :: proc "contextless" (particles: []RID, fractional: []bool) {
	assert_contextless(len(particles) == len(fractional), "particles_set_fractional_deltas: lengths differ")
	rs := rendering_server_singleton()
	for p, i in particles { rendering_server_particles_set_fractional_delta(rs, p, fractional[i]) }
}

// How far, from 0 to 1, each system's particles are pulled toward the end of their lives every
// step, as the nodes' `interp_to_end` say: 1 sets them there at once. A ParticleProcessMaterial
// mixes each particle's age toward its lifetime by the factor, and shows it as its curves and
// ramps have it at that age; a particles shader reads it as INTERPOLATE_TO_END. The nodes clamp
// it to 0 to 1; the server takes it as given.
particles_set_interp_to_ends :: proc "contextless" (particles: []RID, factors: []f32) {
	assert_contextless(len(particles) == len(factors), "particles_set_interp_to_ends: lengths differ")
	rs := rendering_server_singleton()
	for p, i in particles { rendering_server_particles_set_interp_to_end(rs, p, f64(factors[i])) }
}

// The order each system draws its particles in, as the nodes' `draw_order` says, which shows where
// they overlap under a material that does not write depth: by index, the default; by lifetime,
// oldest first, so the newest shows on top; by reverse lifetime, newest first; or by view depth,
// farthest from the camera first.
particles_set_draw_orders :: proc "contextless" (particles: []RID, orders: []RenderingServer_ParticlesDrawOrder) {
	assert_contextless(len(particles) == len(orders), "particles_set_draw_orders: lengths differ")
	rs := rendering_server_singleton()
	for p, i in particles { rendering_server_particles_set_draw_order(rs, p, orders[i]) }
}

// How each system turns each particle's basis as it draws it, keeping its scale, as
// GPUParticles3D's `transform_align` says: not at all, the default; z toward the camera with y up
// the screen; y along its velocity; both at once; or one axis kept, turning about it to face the
// camera, the axis `particles_set_transform_align_axes` gives.
particles_set_transform_aligns :: proc "contextless" (particles: []RID, aligns: []RenderingServer_ParticlesTransformAlign) {
	assert_contextless(len(particles) == len(aligns), "particles_set_transform_aligns: lengths differ")
	rs := rendering_server_singleton()
	for p, i in particles { rendering_server_particles_set_transform_align(rs, p, aligns[i]) }
}

// Which axis of each particle a system aligned with PARTICLES_TRANSFORM_ALIGN_LOCAL_BILLBOARD
// keeps, as GPUParticles3D's `transform_align_axis` says: x, or y, the default. Forward+ and
// Mobile also apply it under PARTICLES_TRANSFORM_ALIGN_Y_TO_VELOCITY, turning that axis along
// the velocity in place of y; Compatibility does not, and the node hides it there.
particles_set_transform_align_axes :: proc "contextless" (particles: []RID, axes: []RenderingServer_ParticlesTransformAlignAxis) {
	assert_contextless(len(particles) == len(axes), "particles_set_transform_align_axes: lengths differ")
	rs := rendering_server_singleton()
	for p, i in particles { rendering_server_particles_set_transform_align_axis(rs, p, axes[i]) }
}

// Which channel of each particle's CUSTOM a system aligned with
// PARTICLES_TRANSFORM_ALIGN_Z_BILLBOARD turns it by, in radians about the view axis, as
// GPUParticles3D's `transform_align_channel_filter` says: x, the default, where a
// ParticleProcessMaterial keeps its angle, y, z, w, or none.
particles_set_transform_align_channel_filters :: proc "contextless" (particles: []RID, filters: []RenderingServer_ParticlesTransformAlignCustomSrc) {
	assert_contextless(len(particles) == len(filters), "particles_set_transform_align_channel_filters: lengths differ")
	rs := rendering_server_singleton()
	for p, i in particles { rendering_server_particles_set_transform_align_channel_filter(rs, p, filters[i]) }
}

// How large each system's particles are to its colliders, in units, as GPUParticles3D's
// `collision_base_size` says: a particle touches a sphere collider when its middle comes within
// that distance of the surface. A bare system starts at 0.01, as the node does. A process
// material's collision scale scales it by each particle's scale.
particles_set_collision_base_sizes :: proc "contextless" (particles: []RID, sizes: []f32) {
	assert_contextless(len(particles) == len(sizes), "particles_set_collision_base_sizes: lengths differ")
	rs := rendering_server_singleton()
	for p, i in particles { rendering_server_particles_set_collision_base_size(rs, p, f64(sizes[i])) }
}

// How fast each system's emitter moves, which a process material's inherit velocity ratio adds to
// each particle's velocity as it is emitted: 1 sends particles off with the emitter's whole speed.
// GPUParticles3D and GPUParticles2D work this out from how far the node moved each frame; a bare
// system takes it from here, and keeps the last one given. A 2D system takes x and y, z left 0.
particles_set_emitter_velocities :: proc "contextless" (particles: []RID, velocities: []Vector3) {
	assert_contextless(len(particles) == len(velocities), "particles_set_emitter_velocities: lengths differ")
	rs := rendering_server_singleton()
	for p, i in particles { rendering_server_particles_set_emitter_velocity(rs, p, velocities[i]) }
}

// Whether each system runs in local coordinates, as GPUParticles3D's and GPUParticles2D's
// `local_coords` say: its particles already out then move with its instance or item, where in world
// coordinates, the default, they stay where they were emitted.
particles_set_local_coordinates :: proc "contextless" (particles: []RID, local: []bool) {
	assert_contextless(len(particles) == len(local), "particles_set_local_coordinates: lengths differ")
	rs := rendering_server_singleton()
	for p, i in particles { rendering_server_particles_set_use_local_coordinates(rs, p, local[i]) }
}

// How many meshes each system draws per particle, at least 1, as GPUParticles3D's `draw_passes`
// demands: pass 0 is the mesh `particles_make` gave, and each further pass draws its own mesh,
// set with `particles_set_draw_pass_meshes`, over the same particles. Lowering a count drops the
// passes past it. `poses` are the trail bind poses of the trail mesh the systems draw, as for
// `particles_set_draw_pass_meshes`.
particles_set_draw_pass_counts :: proc "contextless" (particles: []RID, counts: []i32, poses: []Transform3D) {
	assert_contextless(len(particles) == len(counts), "particles_set_draw_pass_counts: lengths differ")
	rs := rendering_server_singleton()
	for p, i in particles {
		assert_contextless(counts[i] >= 1, "particles_set_draw_pass_counts: a count below 1")
		rendering_server_particles_set_draw_passes(rs, p, i64(counts[i]))
	}
	particles_set_trail_bind_poses(particles, poses)
}

// The mesh each system draws in draw pass `pass`, which must be below its draw pass count (the
// server logs an error and leaves a system whose count it is not). A zero RID draws nothing in
// that pass. `poses` are the trail bind poses of the trail mesh the systems draw, as
// `particles_set_trail_bind_poses` takes them, or none where they draw no trail mesh.
//
// The server's draw pass setters do not tell the systems' instances, which go on drawing the
// meshes they had; GPUParticles3D gets away with it because every mesh change resets the trail
// bind poses, which does tell them. This does the same, so it resets the poses too.
particles_set_draw_pass_meshes :: proc "contextless" (particles: []RID, pass: i32, meshes: []RID, poses: []Transform3D) {
	assert_contextless(len(particles) == len(meshes), "particles_set_draw_pass_meshes: lengths differ")
	assert_contextless(pass >= 0, "particles_set_draw_pass_meshes: a negative pass")
	rs := rendering_server_singleton()
	for p, i in particles { rendering_server_particles_set_draw_pass_mesh(rs, p, i64(pass), meshes[i]) }
	particles_set_trail_bind_poses(particles, poses)
}

// Whether each system draws trails, and how many seconds of each particle's path a trail covers,
// from 0.01 to 10 (the server takes more as 10). A trail bends a trail mesh, a TubeTrailMesh or a
// RibbonTrailMesh whose material has `use_particle_trails` on, along the path, through the bind
// poses `particles_set_trail_bind_poses` gives. Either change clears the particles the system has
// out, as GPUParticles3D's `trail_enabled` and `trail_lifetime` do. The Compatibility renderer
// draws no trails.
particles_set_trails :: proc "contextless" (particles: []RID, enabled: []bool, lifetimes: []f32) {
	assert_contextless(len(particles) == len(enabled) && len(enabled) == len(lifetimes), "particles_set_trails: lengths differ")
	rs := rendering_server_singleton()
	for p, i in particles {
		assert_contextless(lifetimes[i] >= 0.01, "particles_set_trails: a lifetime below 0.01")
		rendering_server_particles_set_trails(rs, p, enabled[i], f64(lifetimes[i]))
	}
}

// Gives every system in `particles` the trail bind poses `poses`, one per section boundary of the
// trail mesh it draws, as `particle_trail_bind_poses` makes them. GPUParticles3D reads them off
// its trail mesh, which an extension cannot.
particles_set_trail_bind_poses :: proc "contextless" (particles: []RID, poses: []Transform3D) {
	rs := rendering_server_singleton()
	a := array_typed_of(poses)
	defer array_destroy(&a)
	for p in particles { rendering_server_particles_set_trail_bind_poses(rs, p, a) }
}

// Fills `poses` with the bind poses of a TubeTrailMesh or RibbonTrailMesh of `len(poses) - 1`
// sections each `section_length` long, as the mesh would give them: pose `i` moves section
// boundary `i`, counted from the mesh's top, to the origin.
particle_trail_bind_poses :: proc "contextless" (section_length: f32, poses: []Transform3D) {
	assert_contextless(len(poses) >= 2, "particle_trail_bind_poses: fewer than 2 poses")
	depth := section_length * f32(len(poses) - 1)
	for &t, i in poses {
		// The mesh's own sum: depth / 2 - section_length * i, negated, a bind being an inverse.
		t = {basis = {{1, 0, 0}, {0, 1, 0}, {0, 0, 1}}, origin = {0, -(depth / 2 - section_length * f32(i)), 0}}
	}
}

// The box, in each system's own space, outside which the renderer takes the system to have nothing
// to draw: GPUParticles3D's `visibility_aabb`. The server's default, for a bare system as for the
// node, is 8 units wide, centered on the emitter, so particles that travel or are emitted further
// off than that vanish whenever the box is out of view, unless it grows.
particles_set_visibility_aabbs :: proc "contextless" (particles: []RID, aabbs: []AABB) {
	assert_contextless(len(particles) == len(aabbs), "particles_set_visibility_aabbs: lengths differ")
	rs := rendering_server_singleton()
	for p, i in particles { rendering_server_particles_set_custom_aabb(rs, p, aabbs[i]) }
}

// The system each system's particles spawn particles in, GPUParticles3D's `sub_emitter`, when and
// how many as the spawning system's process material's sub-emitter mode says: constantly, or at
// each particle's start, end or collision. A zero RID detaches. A system must not be its own
// sub-emitter. A sub-emitter stops its own emission, clearing the particles it has out, the first
// time it is handed particles, as the node's does. The Compatibility renderer has no sub-emitters.
particles_set_subemitters :: proc "contextless" (particles, subemitters: []RID) {
	assert_contextless(len(particles) == len(subemitters), "particles_set_subemitters: lengths differ")
	rs := rendering_server_singleton()
	for p, i in particles {
		assert_contextless(p != subemitters[i], "particles_set_subemitters: a system its own sub-emitter")
		rendering_server_particles_set_subemitter(rs, p, subemitters[i])
	}
}

// What a particle `particles_emit` emits takes from the values it is handed, GPUParticles3D's
// `EmitFlags`; the process material starts the rest as it would any particle.
Particle_Emit_Flag :: enum u32 { POSITION, ROTATION_SCALE, VELOCITY, COLOR, CUSTOM }
Particle_Emit_Flags :: bit_set[Particle_Emit_Flag; u32]

// Emits one particle from each system, GPUParticles3D's `emit_particle`, taking from the value at
// `i` of each slice what `flags` names: position and rotation and scale from `transforms`, in the
// space the system's particles live in (the world, unless it runs in local coordinates), velocity
// from `velocities`, color from `colors` (a ParticleProcessMaterial keeps it only with
// `particle_flag_preserve_color` on) and custom data from `customs`. A slice whose values `flags`
// does not name must be empty; each other must be as long as `particles`. Emitting stops a system's
// own emission, clearing the particles it has out, as the node's does; a system takes no more in a
// frame than its amount. The Compatibility renderer emits nothing.
particles_emit :: proc "contextless" (particles: []RID, flags: Particle_Emit_Flags, transforms: []Transform3D, velocities: []Vector3, colors, customs: []Color) {
	n := len(particles)
	assert_contextless(len(transforms) == (n if flags & {.POSITION, .ROTATION_SCALE} != {} else 0), "particles_emit: transforms do not match the flags")
	assert_contextless(len(velocities) == (n if .VELOCITY in flags else 0), "particles_emit: velocities do not match the flags")
	assert_contextless(len(colors) == (n if .COLOR in flags else 0), "particles_emit: colors do not match the flags")
	assert_contextless(len(customs) == (n if .CUSTOM in flags else 0), "particles_emit: customs do not match the flags")
	rs := rendering_server_singleton()
	bits := i64(transmute(u32)flags)
	for p, i in particles {
		t: Transform3D
		v: Vector3
		c, u: Color
		if len(transforms) > 0 { t = transforms[i] }
		if len(velocities) > 0 { v = velocities[i] }
		if len(colors) > 0 { c = colors[i] }
		if len(customs) > 0 { u = customs[i] }
		rendering_server_particles_emit(rs, p, t, v, c, u, bits)
	}
}

// Bare particle colliders and attractors: one collision RID and one instance RID per
// GPUParticlesCollisionBox3D, GPUParticlesCollisionSphere3D, GPUParticlesCollisionHeightField3D,
// GPUParticlesCollisionSDF3D, GPUParticlesAttractorBox3D, GPUParticlesAttractorSphere3D or
// GPUParticlesAttractorVectorField3D a scene would hold, with no node; the server calls all these
// kinds particle collisions. A collider acts on the 3D particles that touch it, where its instance
// stands, as the particles' process material says: they bounce off it, stop on it, or vanish on
// contact. A height field is a box collider whose inside is the scene's geometry within it, as
// seen from above: everything under the highest surface over each point. An SDF collider is a box
// whose inside is where its field texture holds a distance of 0 or less. An attractor pulls the
// particles inside it toward its center, or pushes them along its -Z as its directionality goes to
// 1, harder the nearer its center they are; a vector field pushes them each the way its field
// texture says where they are. As for emitters, `instances_set_transforms` moves every kind, and
// `instances_set_visible` turns them off and on.

// Fills `colliders` with new colliders or attractors of `type`, a sphere or a box of either kind,
// a height field, an SDF collider or a vector field, and `instances` with an instance of each in
// `scenario` (a World3D's `scenario`), at the identity transform, collider `i` in instance `i`. The
// lengths must match. Each starts with the server's defaults: a radius of 1 for a sphere, half
// extents of 1 for the rest, for an attractor a strength of 1, an attenuation of 1 and a
// directionality of 0, for a height field a resolution of 1024 and a mask of the first 20 layers,
// and for an SDF collider or a vector field no field texture: give it one with
// `particle_colliders_set_field_textures` before it can act. Free with `particle_colliders_free`.
particle_colliders_make :: proc "contextless" (type: RenderingServer_ParticlesCollisionType, scenario: RID, colliders, instances: []RID) {
	assert_contextless(len(colliders) == len(instances), "particle_colliders_make: lengths differ")
	#partial switch type {
	case .PARTICLES_COLLISION_TYPE_SPHERE_COLLIDE, .PARTICLES_COLLISION_TYPE_BOX_COLLIDE, .PARTICLES_COLLISION_TYPE_SPHERE_ATTRACT, .PARTICLES_COLLISION_TYPE_BOX_ATTRACT, .PARTICLES_COLLISION_TYPE_HEIGHTFIELD_COLLIDE, .PARTICLES_COLLISION_TYPE_SDF_COLLIDE, .PARTICLES_COLLISION_TYPE_VECTOR_FIELD_ATTRACT:
	case: fail("odin: particle_colliders_make", "the type is not a known collider or attractor")
	}
	rs := rendering_server_singleton()
	for &c, i in colliders {
		c = rendering_server_particles_collision_create(rs)
		rendering_server_particles_collision_set_collision_type(rs, c, type)
		instances[i] = rendering_server_instance_create2(rs, c, scenario)
	}
}

// Frees each instance, then each collider. The lengths must match.
particle_colliders_free :: proc "contextless" (colliders, instances: []RID) {
	assert_contextless(len(colliders) == len(instances), "particle_colliders_free: lengths differ")
	rs := rendering_server_singleton()
	for r in instances { rendering_server_free_rid(rs, r) }
	for r in colliders { rendering_server_free_rid(rs, r) }
}

// As for emitters, each procedure below takes a slice of colliders and a slice of values of the
// same length.

// Each sphere collider's radius, in units.
particle_colliders_set_sphere_radii :: proc "contextless" (colliders: []RID, radii: []f32) {
	assert_contextless(len(colliders) == len(radii), "particle_colliders_set_sphere_radii: lengths differ")
	rs := rendering_server_singleton()
	for c, i in colliders { rendering_server_particles_collision_set_sphere_radius(rs, c, f64(radii[i])) }
}

// Each box's, height field's, SDF collider's or vector field's half extents, in units: half the
// node's size. A height field takes in the geometry anew. An SDF collider's or a vector field's
// texture stretches over the box.
particle_colliders_set_box_extents :: proc "contextless" (colliders: []RID, extents: []Vector3) {
	assert_contextless(len(colliders) == len(extents), "particle_colliders_set_box_extents: lengths differ")
	rs := rendering_server_singleton()
	for c, i in colliders { rendering_server_particles_collision_set_box_extents(rs, c, extents[i]) }
}

// Has each height field take in the geometry within it anew, as GPUParticlesCollisionHeightField3D
// does each frame in its "always" update mode. A height field takes it in when made, moved or
// resized, and through the procedures below, but not when the geometry itself moves or changes:
// then it needs this. A particle system collides with no more than one height field, the first
// the server finds over it.
particle_height_fields_update :: proc "contextless" (height_fields: []RID) {
	rs := rendering_server_singleton()
	for h in height_fields { rendering_server_particles_collision_height_field_update(rs, h) }
}

// The resolution of the map of heights each height field takes the geometry into, along its
// longer side, GPUParticlesCollisionHeightField3D's `resolution`. Each takes the geometry in anew,
// as the node does: a new resolution drops the old map.
particle_height_fields_set_resolutions :: proc "contextless" (height_fields: []RID, resolutions: []RenderingServer_ParticlesCollisionHeightfieldResolution) {
	assert_contextless(len(height_fields) == len(resolutions), "particle_height_fields_set_resolutions: lengths differ")
	rs := rendering_server_singleton()
	for h, i in height_fields {
		r := resolutions[i]
		assert_contextless(r >= .PARTICLES_COLLISION_HEIGHTFIELD_RESOLUTION_256 && r < .PARTICLES_COLLISION_HEIGHTFIELD_RESOLUTION_MAX, "particle_height_fields_set_resolutions: not a resolution")
		rendering_server_particles_collision_set_height_field_resolution(rs, h, r)
		rendering_server_particles_collision_height_field_update(rs, h)
	}
}

// The render layers whose geometry each height field takes in, one bit per layer,
// GPUParticlesCollisionHeightField3D's `heightfield_mask`. Each takes the geometry in anew, which
// the node leaves to its next update.
particle_height_fields_set_masks :: proc "contextless" (height_fields: []RID, masks: []u32) {
	assert_contextless(len(height_fields) == len(masks), "particle_height_fields_set_masks: lengths differ")
	rs := rendering_server_singleton()
	for h, i in height_fields {
		rendering_server_particles_collision_set_height_field_mask(rs, h, i64(masks[i]))
		rendering_server_particles_collision_height_field_update(rs, h)
	}
}

// The render layers whose particle systems each collider, attractor or field acts on, one bit per
// layer, as the nodes' `cull_mask` says: a system feels it when its instance's layers share a bit
// with the mask. Each starts acting on every layer.
particle_colliders_set_cull_masks :: proc "contextless" (colliders: []RID, masks: []u32) {
	assert_contextless(len(colliders) == len(masks), "particle_colliders_set_cull_masks: lengths differ")
	rs := rendering_server_singleton()
	for c, i in colliders { rendering_server_particles_collision_set_cull_mask(rs, c, i64(masks[i])) }
}

// The 3D texture (a Texture3D's RID, such as an ImageTexture3D's) each SDF collider or vector field
// reads, which the server does not hold a reference to: keep each alive while it is set. The
// Forward+ and Mobile renderers take in a particle system's field textures once, the first time
// it runs among the colliders, and keep them until one of them is freed: a texture set later
// reaches a system already running among them only once a texture it reads is freed, so free the
// old texture after setting the new one, as freeing a GPUParticlesCollisionSDF3D's old texture
// does. An SDF
// collider's red channel holds the signed distance to its surface at each point, in units, 0 or
// less inside, as GPUParticlesCollisionSDF3D bakes into a half-float texture. A value `c` in a
// vector field's red, green or blue channel pushes `2c - 1` times its strength along its instance's
// x, y or z axis: red at 0.5 does not push along x, at 1 pushes at full strength along +x, at 0
// along -x.
// The Compatibility renderer has neither kind.
particle_colliders_set_field_textures :: proc "contextless" (colliders: []RID, textures: []RID) {
	assert_contextless(len(colliders) == len(textures), "particle_colliders_set_field_textures: lengths differ")
	rs := rendering_server_singleton()
	for c, i in colliders { rendering_server_particles_collision_set_field_texture(rs, c, textures[i]) }
}

// How hard each attractor pulls, in units a second squared at its center; a negative strength
// pushes.
particle_attractors_set_strengths :: proc "contextless" (attractors: []RID, strengths: []f32) {
	assert_contextless(len(attractors) == len(strengths), "particle_attractors_set_strengths: lengths differ")
	rs := rendering_server_singleton()
	for a, i in attractors { rendering_server_particles_collision_set_attractor_strength(rs, a, f64(strengths[i])) }
}

// How each attractor's pull falls off toward its edge: the pull at a fraction `d` of the way out
// is `(1 - d)` raised to the attenuation, so 1 falls off evenly and more falls off faster.
particle_attractors_set_attenuations :: proc "contextless" (attractors: []RID, attenuations: []f32) {
	assert_contextless(len(attractors) == len(attenuations), "particle_attractors_set_attenuations: lengths differ")
	rs := rendering_server_singleton()
	for a, i in attractors { rendering_server_particles_collision_set_attractor_attenuation(rs, a, f64(attenuations[i])) }
}

// How much each attractor pushes along its instance's -Z rather than toward its center, from 0 to
// 1.
particle_attractors_set_directionalities :: proc "contextless" (attractors: []RID, directionalities: []f32) {
	assert_contextless(len(attractors) == len(directionalities), "particle_attractors_set_directionalities: lengths differ")
	rs := rendering_server_singleton()
	for a, i in attractors { rendering_server_particles_collision_set_attractor_directionality(rs, a, f64(directionalities[i])) }
}

// Bare 2D particle systems: one particles RID and one canvas item RID per emitter, with no
// GPUParticles2D node. The item draws the system where the item stands. The server does not hand
// an item's transform to the system it draws, as it does an instance's, so where a 2D system emits
// from is set apart, and `canvas_particles_set_transforms` sets both. The items are plain canvas
// items: `canvas_items_set_modulates` and `canvas_items_set_visible` (canvas_items.odin) tint and
// hide the particles each draws.

// Fills `particles` with new 2D particle systems, each running `process_material`, keeping
// `amount` particles (at least 1, as for `particles_make`) and drawing `mesh` once per particle
// with `texture` (a zero RID for none), and `items` with a canvas item under `canvas` (a World2D's
// `canvas`) drawing each, at the identity transform, system `i` on item `i`. The lengths must
// match. `mesh` is in pixels: GPUParticles2D draws a square of its texture's size, centered. Each
// is seen within 100 pixels of its item, GPUParticles2D's default visibility rect, in place of the
// server's 4 units, and starts with the server's other defaults, as for `particles_make`. Free with
// `canvas_particles_free`.
canvas_particles_make :: proc "contextless" (canvas, process_material, mesh, texture: RID, amount: i32, particles, items: []RID) {
	assert_contextless(len(particles) == len(items), "canvas_particles_make: lengths differ")
	assert_contextless(amount >= 1, "canvas_particles_make: an amount below 1")
	canvas_items_make(canvas, items)
	rs := rendering_server_singleton()
	for &p, i in particles {
		p = particles_system_make(rs, .PARTICLES_MODE_2D, process_material, mesh, amount)
		rendering_server_particles_set_custom_aabb(rs, p, {position = {-100, -100, 0}, size = {200, 200, 0}})
		rendering_server_canvas_item_add_particles(rs, items[i], p, texture)
	}
}

// Frees each item, then each particle system. The lengths must match.
canvas_particles_free :: proc "contextless" (particles, items: []RID) {
	assert_contextless(len(particles) == len(items), "canvas_particles_free: lengths differ")
	canvas_items_free(items)
	rs := rendering_server_singleton()
	for r in particles { rendering_server_free_rid(rs, r) }
}

// Moves each emitter: item `i` to `ts[i]` on its canvas, and system `i` to emit from there. In
// world coordinates, the default, particles already out stay where they were emitted, as the
// system draws them back through where it emits from. All three lengths must match.
canvas_particles_set_transforms :: proc "contextless" (particles, items: []RID, ts: []Transform2D) {
	assert_contextless(len(particles) == len(items) && len(items) == len(ts), "canvas_particles_set_transforms: lengths differ")
	canvas_items_set_transforms(items, ts)
	rs := rendering_server_singleton()
	for p, i in particles {
		t := ts[i]
		// The 2D transform's columns as the 3D basis's first two columns, its origin at z = 0.
		e := Transform3D{basis = {{t.x.x, t.y.x, 0}, {t.x.y, t.y.y, 0}, {0, 0, 1}}, origin = {t.origin.x, t.origin.y, 0}}
		rendering_server_particles_set_emission_transform(rs, p, e)
	}
}
