// Bulk work on bare NavigationServer avoidance agents: one RID per unit of a crowd, with no
// NavigationAgent3D (or 2D) node. A NavigationAgent node hears its safe velocity from the server
// through an avoidance callback, a Callable the server calls with one Variant per agent each
// physics step, and then emits `velocity_computed`. The agents made here hear through a custom
// Callable of this library instead, which writes each agent's safe velocity into a slice the caller
// owns, at the agent's index, with no signal, no node and no allocation; the caller reads the slice
// once a tick.
//
// Each agent's velocity costs the main thread about 75 cycles a tick at 1000 agents on 4.7-stable,
// beyond what bare agents with no callback cost, against 370 for a GDScript avoidance callback on a
// bare agent and 880 for NavigationAgent3D nodes whose `velocity_computed` reaches a GDScript method
// (`bench/project/agent_bench.gd`).
//
// The server calls the callbacks on the main thread, in its physics step after `_physics_process`,
// so the velocities read in a tick's `_physics_process` are those of the step before it.
package godot

import gde "../gdextension"

// Where the agents' callbacks write: `velocities[i]` is the safe velocity of agent `i`, from the
// last step that computed it. `written` counts the callbacks since the caller last set it to 0; at
// one per agent per step, it tells a step that ran from one that did not. The slice must outlive
// every agent that writes to it.
Agent_Velocities_3D :: struct {
	velocities: []Vector3,
	written:    int,
}

Agent_Velocities_2D :: struct {
	velocities: []Vector2,
	written:    int,
}

// What one agent's callback carries: its sink, an Agent_Velocities_3D or _2D as the callback's
// dimension says, and its index there.
@(private)
Agent_Slot :: struct {
	sink:  rawptr,
	agent: i32,
}

// Fills `out` with new agents on `map_`, avoidance on, agent `i` at `at[i]`, each of `radius` and
// `max_speed`, writing its safe velocity to `sink.velocities[i]`. The lengths of `at`, `out` and
// `sink.velocities` must match. The agents avoid each other on the xz plane, as the server's default
// is; `navigation_server3d_agent_set_use_3d_avoidance` turns on full 3D. Their other settings
// (neighbors, time horizons, layers, priority) are the server's own `agent_set_*` calls. Free with
// `navigation_agents_free_3d`.
navigation_agents_make_3d :: proc(map_: RID, at: []Vector3, radius, max_speed: f32, sink: ^Agent_Velocities_3D, out: []RID) {
	assert(sink != nil, "navigation_agents_make_3d: no sink")
	assert(len(at) == len(out) && len(out) == len(sink.velocities), "navigation_agents_make_3d: lengths differ")
	ns := navigation_server3d_singleton()
	for &a, i in out {
		a = navigation_server3d_agent_create(ns)
		navigation_server3d_agent_set_radius(ns, a, f64(radius))
		navigation_server3d_agent_set_max_speed(ns, a, f64(max_speed))
		navigation_server3d_agent_set_position(ns, a, at[i])
		callback := agent_callable(sink, i32(i), agent_call_3d)
		navigation_server3d_agent_set_avoidance_callback(ns, a, callback)
		destroy[.CALLABLE](&callback)
		navigation_server3d_agent_set_avoidance_enabled(ns, a, true)
		navigation_server3d_agent_set_map(ns, a, map_)
	}
}

navigation_agents_make_2d :: proc(map_: RID, at: []Vector2, radius, max_speed: f32, sink: ^Agent_Velocities_2D, out: []RID) {
	assert(sink != nil, "navigation_agents_make_2d: no sink")
	assert(len(at) == len(out) && len(out) == len(sink.velocities), "navigation_agents_make_2d: lengths differ")
	ns := navigation_server2d_singleton()
	for &a, i in out {
		a = navigation_server2d_agent_create(ns)
		navigation_server2d_agent_set_radius(ns, a, f64(radius))
		navigation_server2d_agent_set_max_speed(ns, a, f64(max_speed))
		navigation_server2d_agent_set_position(ns, a, at[i])
		callback := agent_callable(sink, i32(i), agent_call_2d)
		navigation_server2d_agent_set_avoidance_callback(ns, a, callback)
		destroy[.CALLABLE](&callback)
		navigation_server2d_agent_set_avoidance_enabled(ns, a, true)
		navigation_server2d_agent_set_map(ns, a, map_)
	}
}

// Frees each of `rids`, and their callbacks with them. The server frees them before its next step,
// so a freed agent writes nothing after.
navigation_agents_free_3d :: proc "contextless" (rids: []RID) {
	ns := navigation_server3d_singleton()
	for r in rids { navigation_server3d_free_rid(ns, r) }
}

navigation_agents_free_2d :: proc "contextless" (rids: []RID) {
	ns := navigation_server2d_singleton()
	for r in rids { navigation_server2d_free_rid(ns, r) }
}

// Moves each of `rids` to `at[i]` and gives it the velocity it wants, `velocities[i]`. The lengths
// must match. The server takes them at its next step, which writes the safe velocities.
navigation_agents_set_3d :: proc "contextless" (rids: []RID, at, velocities: []Vector3) {
	assert_contextless(len(rids) == len(at) && len(rids) == len(velocities), "navigation_agents_set_3d: lengths differ")
	ns := navigation_server3d_singleton()
	for r, i in rids {
		navigation_server3d_agent_set_position(ns, r, at[i])
		navigation_server3d_agent_set_velocity(ns, r, velocities[i])
	}
}

navigation_agents_set_2d :: proc "contextless" (rids: []RID, at, velocities: []Vector2) {
	assert_contextless(len(rids) == len(at) && len(rids) == len(velocities), "navigation_agents_set_2d: lengths differ")
	ns := navigation_server2d_singleton()
	for r, i in rids {
		navigation_server2d_agent_set_position(ns, r, at[i])
		navigation_server2d_agent_set_velocity(ns, r, velocities[i])
	}
}

// A custom Callable that writes each call to agent `agent` of `sink` through `call`. Destroy it
// once set.
@(private)
agent_callable :: proc(sink: rawptr, agent: i32, call: gde.CallableCustomCall) -> (out: Callable) {
	slot := new(Agent_Slot, kept_allocator())
	slot^ = {sink = sink, agent = agent}
	info := gde.CallableCustomInfo2 {
		callable_userdata       = slot,
		token                   = library,
		call_func               = call,
		free_func               = agent_slot_free,
		get_argument_count_func = agent_argument_count,
	}
	gde.callable_custom_create2(&out, &info)
	return
}

// The server calls an avoidance callback with the agent's safe velocity, as NavigationServer3D's
// `agent_set_avoidance_callback` documents. Stops the process when a call is not that: the engine's
// callback is not the one read here.
@(private)
agent_velocity :: #force_inline proc "contextless" (args: [^]gde.ConstVariantPtr, count: gde.Int, type: gde.VariantType, err: ^gde.CallError) -> ^Variant {
	if count != 1 { fail("odin: unexpected avoidance callback", "it did not pass one argument") }
	v := (^Variant)(args[0])
	if variant_tag(v) != type { fail("odin: unexpected avoidance callback", "its argument is of another type") }
	err.error = .OK
	return v
}

@(private)
agent_call_3d :: proc "c" (userdata: rawptr, args: [^]gde.ConstVariantPtr, count: gde.Int, ret: gde.VariantPtr, err: ^gde.CallError) {
	v := agent_velocity(args, count, .VECTOR3, err)
	slot := (^Agent_Slot)(userdata)
	sink := (^Agent_Velocities_3D)(slot.sink)
	sink.velocities[slot.agent] = variant_value(Vector3, v)
	sink.written += 1
}

@(private)
agent_call_2d :: proc "c" (userdata: rawptr, args: [^]gde.ConstVariantPtr, count: gde.Int, ret: gde.VariantPtr, err: ^gde.CallError) {
	v := agent_velocity(args, count, .VECTOR2, err)
	slot := (^Agent_Slot)(userdata)
	sink := (^Agent_Velocities_2D)(slot.sink)
	sink.velocities[slot.agent] = variant_value(Vector2, v)
	sink.written += 1
}

@(private)
agent_slot_free :: proc "c" (userdata: rawptr) {
	context = here()
	free((^Agent_Slot)(userdata), ctx.allocator)
}

@(private)
agent_argument_count :: proc "c" (userdata: rawptr, is_valid: ^gde.Bool) -> gde.Int {
	is_valid^ = 1
	return 1
}
