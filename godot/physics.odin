// Bulk reads and writes of physics bodies through their direct states. A body's
// PhysicsDirectBodyState3D (or 2D) is an object the body owns for its whole life, so it is fetched
// once into a slice; each read or write after that is one ptrcall on it, with no RID lookup and no
// Variant, where `body_get_state` and `body_set_state` pack every value into a Variant. Per body, a
// transform read costs about 7 ns through a fetched state against 22 ns through `body_get_state`
// with Godot Physics, and 18 ns against 38 ns with Jolt.
//
// A state is only valid while its body exists: fetch the states again after freeing a body. With
// physics on a thread of its own (`physics/3d/run_on_separate_thread`), use the states only where
// the engine allows direct state access, in `_physics_process` or a state sync callback.
package godot

// Fills `out` with new bodies of `mode` in `space`, each with `shape` at its origin, the body at `i`
// placed at `at[i]`; the lengths must match. Each transform is written through the body's direct
// state, with no Variant. Free with `physics_bodies_free_3d`.
physics_bodies_make_3d :: proc "contextless" (space, shape: RID, mode: PhysicsServer3D_BodyMode, at: []Transform3D, out: []RID) {
	assert_contextless(len(at) == len(out), "physics_bodies_make_3d: lengths differ")
	ps := physics_server3d_singleton()
	origin := Transform3D{basis = {{1, 0, 0}, {0, 1, 0}, {0, 0, 1}}}
	for &b, i in out {
		b = physics_server3d_body_create(ps)
		physics_server3d_body_set_mode(ps, b, mode)
		physics_server3d_body_add_shape(ps, b, shape, origin, false)
		physics_server3d_body_set_space(ps, b, space)
		s := physics_server3d_body_get_direct_state(ps, b)
		assert_contextless(s != nil, "physics_bodies_make_3d: not a space")
		physics_direct_body_state3d_set_transform(s, at[i])
	}
}

physics_bodies_make_2d :: proc "contextless" (space, shape: RID, mode: PhysicsServer2D_BodyMode, at: []Transform2D, out: []RID) {
	assert_contextless(len(at) == len(out), "physics_bodies_make_2d: lengths differ")
	ps := physics_server2d_singleton()
	for &b, i in out {
		b = physics_server2d_body_create(ps)
		physics_server2d_body_set_mode(ps, b, mode)
		physics_server2d_body_add_shape(ps, b, shape, {x = {1, 0}, y = {0, 1}}, false)
		physics_server2d_body_set_space(ps, b, space)
		s := physics_server2d_body_get_direct_state(ps, b)
		assert_contextless(s != nil, "physics_bodies_make_2d: not a space")
		physics_direct_body_state2d_set_transform(s, at[i])
	}
}

// Frees each of `rids`. Their direct states go with them.
physics_bodies_free_3d :: proc "contextless" (rids: []RID) {
	ps := physics_server3d_singleton()
	for r in rids { physics_server3d_free_rid(ps, r) }
}

physics_bodies_free_2d :: proc "contextless" (rids: []RID) {
	ps := physics_server2d_singleton()
	for r in rids { physics_server2d_free_rid(ps, r) }
}

// Fills `states` with the direct state of each of `bodies`, which must each be in a space; the
// server has no state for a body that is not.
physics_body_states_3d :: proc "contextless" (bodies: []RID, states: []PhysicsDirectBodyState3D) {
	assert_contextless(len(bodies) == len(states), "physics_body_states_3d: lengths differ")
	ps := physics_server3d_singleton()
	for b, i in bodies {
		states[i] = physics_server3d_body_get_direct_state(ps, b)
		assert_contextless(states[i] != nil, "physics_body_states_3d: a body with no space")
	}
}

physics_body_states_2d :: proc "contextless" (bodies: []RID, states: []PhysicsDirectBodyState2D) {
	assert_contextless(len(bodies) == len(states), "physics_body_states_2d: lengths differ")
	ps := physics_server2d_singleton()
	for b, i in bodies {
		states[i] = physics_server2d_body_get_direct_state(ps, b)
		assert_contextless(states[i] != nil, "physics_body_states_2d: a body with no space")
	}
}

// Each proc below takes a slice of states and a slice of values of the same length, the value at
// `i` for the body at `i`. Sub-slices of both serve for a range of bodies.

physics_get_transforms_3d :: proc "contextless" (states: []PhysicsDirectBodyState3D, out: []Transform3D) {
	assert_contextless(len(states) == len(out), "physics_get_transforms_3d: lengths differ")
	for s, i in states { out[i] = physics_direct_body_state3d_get_transform(s) }
}

physics_set_transforms_3d :: proc "contextless" (states: []PhysicsDirectBodyState3D, ts: []Transform3D) {
	assert_contextless(len(states) == len(ts), "physics_set_transforms_3d: lengths differ")
	for s, i in states { physics_direct_body_state3d_set_transform(s, ts[i]) }
}

physics_get_linear_velocities_3d :: proc "contextless" (states: []PhysicsDirectBodyState3D, out: []Vector3) {
	assert_contextless(len(states) == len(out), "physics_get_linear_velocities_3d: lengths differ")
	for s, i in states { out[i] = physics_direct_body_state3d_get_linear_velocity(s) }
}

physics_set_linear_velocities_3d :: proc "contextless" (states: []PhysicsDirectBodyState3D, vs: []Vector3) {
	assert_contextless(len(states) == len(vs), "physics_set_linear_velocities_3d: lengths differ")
	for s, i in states { physics_direct_body_state3d_set_linear_velocity(s, vs[i]) }
}

physics_get_angular_velocities_3d :: proc "contextless" (states: []PhysicsDirectBodyState3D, out: []Vector3) {
	assert_contextless(len(states) == len(out), "physics_get_angular_velocities_3d: lengths differ")
	for s, i in states { out[i] = physics_direct_body_state3d_get_angular_velocity(s) }
}

physics_set_angular_velocities_3d :: proc "contextless" (states: []PhysicsDirectBodyState3D, vs: []Vector3) {
	assert_contextless(len(states) == len(vs), "physics_set_angular_velocities_3d: lengths differ")
	for s, i in states { physics_direct_body_state3d_set_angular_velocity(s, vs[i]) }
}

physics_apply_central_impulses_3d :: proc "contextless" (states: []PhysicsDirectBodyState3D, impulses: []Vector3) {
	assert_contextless(len(states) == len(impulses), "physics_apply_central_impulses_3d: lengths differ")
	for s, i in states { physics_direct_body_state3d_apply_central_impulse(s, impulses[i]) }
}

physics_get_transforms_2d :: proc "contextless" (states: []PhysicsDirectBodyState2D, out: []Transform2D) {
	assert_contextless(len(states) == len(out), "physics_get_transforms_2d: lengths differ")
	for s, i in states { out[i] = physics_direct_body_state2d_get_transform(s) }
}

physics_set_transforms_2d :: proc "contextless" (states: []PhysicsDirectBodyState2D, ts: []Transform2D) {
	assert_contextless(len(states) == len(ts), "physics_set_transforms_2d: lengths differ")
	for s, i in states { physics_direct_body_state2d_set_transform(s, ts[i]) }
}

physics_get_linear_velocities_2d :: proc "contextless" (states: []PhysicsDirectBodyState2D, out: []Vector2) {
	assert_contextless(len(states) == len(out), "physics_get_linear_velocities_2d: lengths differ")
	for s, i in states { out[i] = physics_direct_body_state2d_get_linear_velocity(s) }
}

physics_set_linear_velocities_2d :: proc "contextless" (states: []PhysicsDirectBodyState2D, vs: []Vector2) {
	assert_contextless(len(states) == len(vs), "physics_set_linear_velocities_2d: lengths differ")
	for s, i in states { physics_direct_body_state2d_set_linear_velocity(s, vs[i]) }
}

// In 2D a body turns about one axis, so its angular velocity is one number, in radians a second.
physics_get_angular_velocities_2d :: proc "contextless" (states: []PhysicsDirectBodyState2D, out: []f32) {
	assert_contextless(len(states) == len(out), "physics_get_angular_velocities_2d: lengths differ")
	for s, i in states { out[i] = f32(physics_direct_body_state2d_get_angular_velocity(s)) }
}

physics_set_angular_velocities_2d :: proc "contextless" (states: []PhysicsDirectBodyState2D, vs: []f32) {
	assert_contextless(len(states) == len(vs), "physics_set_angular_velocities_2d: lengths differ")
	for s, i in states { physics_direct_body_state2d_set_angular_velocity(s, f64(vs[i])) }
}

physics_apply_central_impulses_2d :: proc "contextless" (states: []PhysicsDirectBodyState2D, impulses: []Vector2) {
	assert_contextless(len(states) == len(impulses), "physics_apply_central_impulses_2d: lengths differ")
	for s, i in states { physics_direct_body_state2d_apply_central_impulse(s, impulses[i]) }
}
