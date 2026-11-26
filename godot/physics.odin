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

physics_apply_central_impulses_2d :: proc "contextless" (states: []PhysicsDirectBodyState2D, impulses: []Vector2) {
	assert_contextless(len(states) == len(impulses), "physics_apply_central_impulses_2d: lengths differ")
	for s, i in states { physics_direct_body_state2d_apply_central_impulse(s, impulses[i]) }
}
