// Bulk work on bare PhysicsServer areas: one RID per trigger, pickup or sensor, with no Area3D (or
// Area2D) node. An Area node hears from the server through a monitor callback, a Callable it calls
// with five Variants each time a body or another area starts or stops overlapping, and then emits a
// signal per overlap. The areas made here hear through a custom Callable of this library instead,
// which writes each overlap change as a plain struct into a log the caller owns, with no signal, no
// node and no allocation; the caller reads the log once a tick and empties it.
//
// Each change costs the main thread about 450 cycles at 1000 areas on 4.7-stable with Godot Physics,
// the server's own pairing included, against 860 for a GDScript monitor callback on a bare area and
// 3650 for Area3D nodes with signals into GDScript (`bench/project/area_bench.gd`).
//
// The server calls the callbacks while it steps a space, so on the physics thread when physics runs
// on a thread of its own; read the log in `_physics_process` then.
package godot

import gde "../gdextension"

// One overlap change.
Area_Event :: struct {
	// The body or area that began or stopped overlapping, its object id (0 with none attached), and
	// the index of its shape that overlaps.
	other:       RID,
	other_id:    u64,
	other_shape: i32,
	// The index of the area, in the slice `physics_areas_make_3d` (or `_2d`) made it into, and of
	// its shape that overlaps.
	area:        i32,
	area_shape:  i32,
	// True when the overlap began, false when it ended.
	entered:     bool,
	// True when `other` is an area, false when a body.
	by_area:     bool,
}

// Where the areas' callbacks write. `events` is the caller's storage; `count` of them are written.
// A change past `len(events)` is not kept: `dropped` counts it. Empty the log with
// `area_log_clear` once its events are read. The log must outlive every area that writes to it.
Area_Log :: struct {
	events:  []Area_Event,
	count:   int,
	dropped: int,
}

area_log_clear :: proc "contextless" (log: ^Area_Log) {
	log.count = 0
	log.dropped = 0
}

// The written events of `log`.
area_log_events :: proc "contextless" (log: ^Area_Log) -> []Area_Event {
	return log.events[:log.count]
}

// What one area's callback carries. Each area has two: one for bodies, one for areas.
@(private)
Area_Slot :: struct {
	log:     ^Area_Log,
	area:    i32,
	by_area: bool,
}

// Fills `out` with new areas in `space`, each with `shape` at its origin and area `i` at `at[i]`,
// monitoring bodies and other areas on its collision mask, and monitorable by other areas. Each
// overlap change writes to `log`. The lengths must match. Free with `physics_areas_free_3d`.
physics_areas_make_3d :: proc(space, shape: RID, at: []Transform3D, log: ^Area_Log, out: []RID) {
	assert(len(at) == len(out), "physics_areas_make_3d: lengths differ")
	assert(log != nil, "physics_areas_make_3d: no log")
	ps := physics_server3d_singleton()
	origin := Transform3D{basis = {{1, 0, 0}, {0, 1, 0}, {0, 0, 1}}}
	for &a, i in out {
		a = physics_server3d_area_create(ps)
		physics_server3d_area_add_shape(ps, a, shape, origin, false)
		physics_server3d_area_set_transform(ps, a, at[i])
		physics_server3d_area_set_monitorable(ps, a, true)
		physics_server3d_area_set_space(ps, a, space)
		bodies, areas := area_callable(log, i32(i), false), area_callable(log, i32(i), true)
		physics_server3d_area_set_monitor_callback(ps, a, bodies)
		physics_server3d_area_set_area_monitor_callback(ps, a, areas)
		destroy[.CALLABLE](&bodies)
		destroy[.CALLABLE](&areas)
	}
}

physics_areas_make_2d :: proc(space, shape: RID, at: []Transform2D, log: ^Area_Log, out: []RID) {
	assert(len(at) == len(out), "physics_areas_make_2d: lengths differ")
	assert(log != nil, "physics_areas_make_2d: no log")
	ps := physics_server2d_singleton()
	for &a, i in out {
		a = physics_server2d_area_create(ps)
		physics_server2d_area_add_shape(ps, a, shape, {x = {1, 0}, y = {0, 1}}, false)
		physics_server2d_area_set_transform(ps, a, at[i])
		physics_server2d_area_set_monitorable(ps, a, true)
		physics_server2d_area_set_space(ps, a, space)
		bodies, areas := area_callable(log, i32(i), false), area_callable(log, i32(i), true)
		physics_server2d_area_set_monitor_callback(ps, a, bodies)
		physics_server2d_area_set_area_monitor_callback(ps, a, areas)
		destroy[.CALLABLE](&bodies)
		destroy[.CALLABLE](&areas)
	}
}

// Frees each of `rids`, and their callbacks with them. An area freed while others overlap it writes
// no event for those overlaps.
physics_areas_free_3d :: proc "contextless" (rids: []RID) {
	ps := physics_server3d_singleton()
	for r in rids { physics_server3d_free_rid(ps, r) }
}

physics_areas_free_2d :: proc "contextless" (rids: []RID) {
	ps := physics_server2d_singleton()
	for r in rids { physics_server2d_free_rid(ps, r) }
}

// Moves each of `rids` to `ts[i]`. The lengths must match. The overlaps it makes or ends write their
// events at the next step.
physics_areas_set_transforms_3d :: proc "contextless" (rids: []RID, ts: []Transform3D) {
	assert_contextless(len(rids) == len(ts), "physics_areas_set_transforms_3d: lengths differ")
	ps := physics_server3d_singleton()
	for r, i in rids { physics_server3d_area_set_transform(ps, r, ts[i]) }
}

physics_areas_set_transforms_2d :: proc "contextless" (rids: []RID, ts: []Transform2D) {
	assert_contextless(len(rids) == len(ts), "physics_areas_set_transforms_2d: lengths differ")
	ps := physics_server2d_singleton()
	for r, i in rids { physics_server2d_area_set_transform(ps, r, ts[i]) }
}

// A custom Callable that writes each call to `log` as area `area`'s event. Destroy it once set.
@(private)
area_callable :: proc(log: ^Area_Log, area: i32, by_area: bool) -> (out: Callable) {
	slot := new(Area_Slot, kept_allocator())
	slot^ = {log = log, area = area, by_area = by_area}
	info := gde.CallableCustomInfo2 {
		callable_userdata       = slot,
		token                   = library,
		call_func               = area_call,
		free_func               = area_slot_free,
		get_argument_count_func = area_argument_count,
	}
	gde.callable_custom_create2(&out, &info)
	return
}

// The server calls a monitor callback with the status (added 0, removed 1), the other's RID, its
// object id, its shape index, and the area's shape index, as PhysicsServer3D's
// `area_set_monitor_callback` documents. Stops the process when a call is not that: the engine's
// callback is not the one read here.
@(private)
area_call :: proc "c" (userdata: rawptr, args: [^]gde.ConstVariantPtr, count: gde.Int, ret: gde.VariantPtr, err: ^gde.CallError) {
	ARGS :: 5
	types := [ARGS]gde.VariantType{.INT, .RID, .INT, .INT, .INT}
	if count != ARGS { fail("odin: unexpected area monitor callback", "it did not pass five arguments") }
	vs: [ARGS]^Variant
	for i in 0 ..< ARGS {
		vs[i] = (^Variant)(args[i])
		if variant_tag(vs[i]) != types[i] { fail("odin: unexpected area monitor callback", "an argument is of another type") }
	}
	err.error = .OK
	slot := (^Area_Slot)(userdata)
	log := slot.log
	if log.count == len(log.events) {
		log.dropped += 1
		return
	}
	log.events[log.count] = {
		other       = variant_value(RID, vs[1]),
		other_id    = u64(variant_value(i64, vs[2])),
		other_shape = i32(variant_value(i64, vs[3])),
		area        = slot.area,
		area_shape  = i32(variant_value(i64, vs[4])),
		entered     = variant_value(i64, vs[0]) == 0,
		by_area     = slot.by_area,
	}
	log.count += 1
}

@(private)
area_slot_free :: proc "c" (userdata: rawptr) {
	context = here()
	free((^Area_Slot)(userdata), ctx.allocator)
}

@(private)
area_argument_count :: proc "c" (userdata: rawptr, is_valid: ^gde.Bool) -> gde.Int {
	is_valid^ = 1
	return 5
}
