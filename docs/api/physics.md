# Physics and navigation

Part of the [API outline](../api.md). The doc comment above each proc in the source is the full contract.

Every proc here works over slices, the value at `i` for the object at `i`. Where a proc takes
several slices, their lengths must match; the procs assert it. Sub-slices serve for a range of
objects. With physics on a thread of its own, call the physics procs only in `_physics_process` (or,
for body states, a state sync callback), where the engine allows direct state access.

## Physics bodies

`godot/physics.odin` reads and writes many physics bodies through their direct states. A body's
PhysicsDirectBodyState3D (or 2D) belongs to the body for its whole life, so it is fetched once into a
slice. Each read or write after that is one ptrcall, with no RID lookup and no Variant, where
`body_get_state` and `body_set_state` pack each value into one.

| Proc | Use |
|---|---|
| `physics_bodies_make_3d(space, shape, mode, at, out)`, `_2d` | Fills `out` with new bodies of `mode` in `space`, each with `shape` at its origin and body `i` at `at[i]`. A rigid body's basis comes back orthonormalized. |
| `physics_bodies_free_3d(rids)`, `_2d` | Frees each body; its direct state goes with it. |
| `physics_body_states_3d(bodies, states)`, `_2d` | Fills `states` with the direct state of each body. Each body must be in a space. |
| `physics_get_transforms_3d(states, out)`, `physics_set_transforms_3d(states, ts)`, `_2d` | Each body's transform, read into `out` or written from `ts`. |
| `physics_get_linear_velocities_3d(states, out)`, `physics_set_linear_velocities_3d(states, vs)`, `_2d` | The same for linear velocities. |
| `physics_get_angular_velocities_3d(states, out)`, `physics_set_angular_velocities_3d(states, ws)`, `_2d` | The same for angular velocities: a Vector3 in 3D, an `f32` in radians per second in 2D. |
| `physics_apply_central_impulses_3d(states, impulses)`, `_2d` | Applies one impulse to each body's center. |

- A state is only valid while its body exists, so fetch the states again after freeing a body.
- `Bag.physics_mismatches`, which test.gd runs, checks every proc against the server's own
  `body_set_state`, `body_get_state` and `body_apply_central_impulse` on a twin of each body, and
  that each made body sits where it was asked.

### Bodies drawn by a MultiMesh

A pass over server-only bodies, with no nodes, pairs with a MultiMesh batch: read every transform,
then put it with `multimesh_put_transforms`. `Swarm` in example/src/swarm.odin does this:

- A MultiMeshInstance3D owns `count` rigid spheres as server RIDs, with no node each.
- In `_physics_process` it reads their transforms through direct states into one slice, puts the
  slice into a Multimesh_Batch, and sends it.
- It turns on its multimesh's interpolation when physics interpolation is on, so the spheres draw
  smoothly between ticks; the first send goes with `teleport`.
- test.gd checks each instance a sync sends against the server's `body_get_state`.

### Cost

Nanoseconds per body:

| Work | Physics | Here | `body_get_state` from Odin | From GDScript |
|---|---|---|---|---|
| Read a transform (4.7 and 4.8) | Godot Physics | 7 | 22 | about 50 |
| Read a transform (4.8) | Jolt | about 18 | 38 | |

The transform read is from `bench/project/bench.gd`. The Swarm sync, per body and tick on a real
renderer, costs 7.5 to 8.9 ns with Godot Physics against 51 to 55 ns for `body_get_state` and
`multimesh_instance_set_transform`, and 32 ns against 69 ns with Jolt (`Bench.swarm_ns`, at 1000
and 10000 bodies, in `bench/project/multimesh_bench.gd`).

## Physics joints

`godot/joints.odin` makes, tunes and frees bare physics server joints: one joint RID per pair of
bodies, with no joint node. Angles are in radians. The server has no call that takes many joints at
once, so each proc is one call per joint; what it saves is the node's setter and, from GDScript, the
Variant call.

### 3D joints

No PinJoint3D, HingeJoint3D, SliderJoint3D, ConeTwistJoint3D or Generic6DOFJoint3D node.

| Proc | Use |
|---|---|
| `joints_make_3d(type, bodies_a, bodies_b, frames_a, frames_b, out)` | Fills `out` with new joints of `type` (pin, hinge, slider, cone twist or 6DOF), joint `i` between `bodies_a[i]` and `bodies_b[i]`, anchored at `frames_a[i]` and `frames_b[i]` in each body's own space. A pin joint takes only the frames' origins. Any other type fails loudly. |
| `joints_free_3d(joints)` | Frees each joint. |
| `joints_disable_collisions_3d(joints, disable)` | Whether each joint's two bodies may collide with each other. |
| `pin_joints_set_params_3d` / `pin_joints_get_params_3d(joints, param, values)` | A pin joint parameter of each joint. |
| `hinge_joints_set_params_3d` / `hinge_joints_get_params_3d(joints, param, values)` | A hinge joint parameter of each joint. |
| `hinge_joints_set_flags_3d(joints, flag, enabled)` | A hinge joint flag of each joint. |
| `slider_joints_set_params_3d` / `slider_joints_get_params_3d(joints, param, values)` | A slider joint parameter of each joint. |
| `cone_twist_joints_set_params_3d` / `cone_twist_joints_get_params_3d(joints, param, values)` | A cone twist joint parameter of each joint. |
| `generic_6dof_joints_set_params_3d` / `generic_6dof_joints_get_params_3d(joints, axis, param, values)` | A 6DOF joint parameter of each joint, on `axis` of the joint's frame. |
| `generic_6dof_joints_set_flags_3d(joints, axis, flag, enabled)` | A 6DOF joint flag of each joint, on `axis`. |

Godot Physics on 4.7 cannot read a slider joint's parameters: its getter checks for a cone twist
joint, logs an error and returns 0. 4.8 fixed it.

### 2D joints

Pins, grooves and damped springs, with no PinJoint2D, GrooveJoint2D or DampedSpringJoint2D node.

| Proc | Use |
|---|---|
| `joints_make_pins_2d(bodies_a, bodies_b, anchors, out)` | Fills `out` with pins, joint `i` holding `bodies_a[i]` to `bodies_b[i]` at `anchors[i]`. A zero `bodies_b[i]` pins the body to the point itself. |
| `joints_make_grooves_2d(bodies_a, bodies_b, groove_starts, groove_ends, anchors_b, out)` | Fills `out` with grooves, each holding `anchors_b[i]` of `bodies_b[i]` on the groove from `groove_starts[i]` to `groove_ends[i]` of `bodies_a[i]`. |
| `joints_make_springs_2d(bodies_a, bodies_b, anchors_a, anchors_b, out)` | Fills `out` with damped springs from `anchors_a[i]` of `bodies_a[i]` to `anchors_b[i]` of `bodies_b[i]`, each at rest at the distance between them. |
| `joints_free_2d(joints)` | Frees each joint. |
| `joints_disable_collisions_2d(joints, disable)` | Whether each joint's two bodies may collide with each other. |
| `joints_set_params_2d` / `joints_get_params_2d(joints, param, values)` | A bias or force parameter of each joint, of any type. |
| `pin_joints_set_params_2d` / `pin_joints_get_params_2d(joints, param, values)` | A pin joint parameter of each joint. |
| `pin_joints_set_flags_2d(joints, flag, enabled)` | A pin joint flag of each joint. |
| `spring_joints_set_params_2d` / `spring_joints_get_params_2d(joints, param, values)` | A damped spring parameter of each joint. |

Unlike the 3D makers, the 2D ones take every point in global coordinates, as the bodies stand when
the joint is made; the server keeps each in its body's own space from then on.

### Tests

- `Bag.joints_place` and `Bag.joints_done`, which test.gd runs over physics ticks, make two joints of
  each 3D type, each between a static anchor and a rigid body hung below it, and set a parameter and
  a flag through the bulk setters.
  - A twin of each joint, set through the server's own single calls, must then read the same through
    the bulk getters and the server's. The twins are freed before the space steps. The slider is
    read back on 4.8 only.
  - Every hung body starts falling at 5 units a second and must stay within a tenth of a unit of
    where it started, while a body with no joint must fall.
- `Bag.joints_place_2d` and `Bag.joints_done_2d` test the 2D procs the same way, with two joints of
  each type. Every hung body starts falling at 300 pixels a second and must stay within 5 pixels of
  where it started, while a body with no joint must fall at least 20.
- A pin's angular limit, enabled at its default bounds of 0 to 0, turned the test's hung bodies
  (circles half a pixel across) to NaN within a few ticks on Godot Physics, so the test sets the
  bounds wide first.

### Cost

Cycles per joint, giving each joint a new parameter every frame, against nodes tuned from GDScript:

| Work | Joints | 4.7-stable: here / nodes | 4.8 debug build: here / nodes |
|---|---|---|---|
| Hinge upper limit | 1000 | 50 / 320 | 46 / 300 |
| Hinge upper limit | 10000 | 50 / 320 | 46 / 340 |
| Damped spring stiffness | 1000 | 50 / 960 | 45 / 960 |
| Damped spring stiffness | 10000 | 50 / 1150 | 55 / 1025 |

The numbers are `perf stat -e cycles:u` over a run of each mode, less a run of the same joints left
alone, from `bench/project/joint_bench.gd` (its `2d` modes for springs). Every joint sits between
the same two static bodies, so the solver does no work.

## Ray casts

`godot/rays.odin` casts many rays through one query object. The caller sets the
PhysicsRayQueryParameters3D (or 2D) once, with its mask, exclusions and flags. Each ray then aims it
with two ptrcalls and reads the engine's answer Dictionary in place into a plain struct. The engine
still makes the Dictionary, as no other exposed call casts a ray.

| Proc | Use |
|---|---|
| `physics_intersect_rays_3d(space, query, from, to, out) -> int`, `_2d` | Casts a ray from `from[i]` to `to[i]` for each `i` and writes the answer to `out[i]`, a `Ray_Hit_3D` (or `_2D`): `hit`, `position`, `normal`, `collider` (its RID), `collider_id`, `shape`, and in 3D `face_index`. Returns how many rays hit. `space` is a World3D's `direct_space_state`, or `physics_server3d_space_get_direct_state` of a space. |

- `query` keeps the ends of the last ray.
- A miss leaves its struct zero, with `face_index` -1.
- `Bag.ray_mismatches`, which test.gd runs, checks each answer against the engine's own reading of
  its Dictionary, with rays that hit and rays that miss.

The cast itself costs most of the time: about 850 ns per ray at 1000 spheres with Godot Physics on
4.7-stable, most of it the broadphase and the engine building the answer. The batch takes 892 ns per
ray, a new query per ray from Odin 907 ns, and the usual GDScript loop (`create` and `intersect_ray`
per ray) 1140 ns (`bench/project/bench.gd`). What this proc mainly gives is the shape: rays and hits
as Odin slices.

## Shape queries

`godot/shapes.odin` runs many shape queries through one PhysicsShapeQueryParameters3D (or 2D), as
`physics_intersect_rays_3d` does for rays. The caller sets the query's shape, margin, mask,
exclusions and flags once. Each query moves it with one ptrcall (two for a sweep), and each answer
is read from the engine's Array, Dictionaries or PackedFloat32Array in place into plain structs.

| Proc | Use |
|---|---|
| `physics_intersect_shapes_3d(space, query, at, out, counts) -> int`, `_2d` | Places the query's shape at `at[i]` for each `i` and writes the bodies and areas it overlaps, up to `len(out) / len(at)` of them, as `Shape_Hit`s (`collider`, its RID; `collider_id`; `shape`) from `out[i * len(out) / len(at)]` on, with their count in `counts[i]`. `len(out)` must be a nonzero multiple of `len(at)`. Returns the count of all of them. |
| `physics_cast_motions_3d(space, query, at, motion, out)`, `_2d` | Sweeps the query's shape from `at[i]` along `motion[i]` and writes how far it gets to `out[i]`, a `Shape_Cast`: `safe`, the most of the motion it can travel touching nothing, and `unsafe`, the least at which it touches. Both are 1 when it meets nothing. |

- An answer that is not the shape the procs read stops the process with "odin: unexpected space
  query answer".
- `Bag.shape_mismatches`, which test.gd runs, places and sweeps a sphere on and beside each of 19
  static bodies, in 3D and 2D, and checks each answer against the engine's own.

The query itself dominates. Placing a sphere on each of 1000 spheres costs about 455 ns a query on
4.7-stable, with the batch or with the same calls written out from Odin, and about 680 ns from
GDScript with one query object (`bench/project/bench.gd`). The batch saves the GDScript cost and the
answer-reading code; against a hand-written Odin loop it saves nothing measurable.

## Areas

`godot/areas.odin` makes bare physics server areas, one RID per trigger, pickup or sensor, with no
Area3D (or Area2D) node. An Area node hears from the server through a monitor callback, a Callable
the server calls with five Variants per overlap change, and then emits a signal. These areas hear
through a custom Callable of this library instead, which writes each change as an `Area_Event` into
an `Area_Log` the caller owns: no signal, no node, no allocation per event.

| Proc | Use |
|---|---|
| `physics_areas_make_3d(space, shape, at, log, out)`, `_2d` | Fills `out` with new areas in `space`, each with `shape` at its origin and area `i` at `at[i]`, monitoring bodies and areas on its mask, monitorable by other areas, and writing to `log`. |
| `physics_areas_free_3d(rids)`, `_2d` | Frees each area and its callbacks. An area freed while others overlap it writes no event for them. |
| `physics_areas_set_transforms_3d(rids, ts)`, `_2d` | Moves each area. The overlaps it makes or ends are written at the next step. |
| `area_log_events(log)`, `area_log_clear(log)` | The events written since the last clear, as a slice; then empty the log. |

- An `Area_Event` names the other body or area (`other`, `other_id`, `other_shape`), the index of
  the area in the slice it was made into (`area`) and its shape (`area_shape`), whether the overlap
  began (`entered`), and whether the other is an area (`by_area`).
- `Area_Log.events` is the caller's storage; a change past its end is not kept, and `dropped` counts
  it. The log must outlive every area that writes to it.
- The server writes while it steps a space, on the physics thread when physics runs on a thread of
  its own, so read the log in `_physics_process` and clear it there.
- Other area settings (layer, mask, gravity and damping overrides) are the server's own `area_set_*`
  calls.
- test.gd makes areas with bodies in them and two areas that overlap each other, lets physics step,
  and checks every entry, then moves the areas apart and checks every exit (`Bag.areas_place`,
  `areas_move`, `areas_done`).

Main-thread cycles per overlap change, beyond what moving the body costs, with the server's own
pairing included, on Godot Physics:

| Heard through | 4.7-stable, 1000 areas | 4.7-stable, 10000 | 4.8 debug, 1000 | 4.8 debug, 10000 |
|---|---|---|---|---|
| `Area_Log` | 450 | 810 | 1060 | 3410 |
| Bare server area, GDScript monitor callback | 860 | 1170 | 2220 | 3980 |
| Area3D nodes, `body_entered` / `body_exited` to GDScript | 3650 | 9900 | 4490 | 13490 |

Measured by hand with `bench/project/area_bench.gd`: a run that moves a kinematic sphere in or out
of each area every tick, less a run that leaves them still, from the main thread's `cycles:u` in
`perf record`. Whole-process counts mislead here, as the worker threads spin while the main thread
works.

## Navigation paths

`godot/navigation.odin` finds many paths through one query object. The engine's `map_get_path`
makes a new NavigationPathQueryParameters3D (or 2D) and a new NavigationPathQueryResult3D per path,
and a GDScript loop that calls `query_path` itself usually does too. Here the caller sets one query
object's map, layers, algorithm, postprocessing and metadata flags once. It is aimed at each path in
turn with two ptrcalls and run into one result object, and each path's points are copied from the
result's packed array in place into one flat slice the caller owns.

| Proc | Use |
|---|---|
| `navigation_query_paths_3d(query, result, from, to, points, out)`, `_2d` | Finds the path from `from[i]` to `to[i]` for each `i` through `query` and `result`, writes its points to `points` after the last path's, and where they sit to `out[i]`. Returns how many points were written. |

- A `Nav_Path` holds `first` and `count`, where the path's points sit in `points`; `total`, how many
  points the path has (above `count` when `points` ran out of room); and `length`, as the engine
  measures the whole path. A path not found has no points and length 0.
- `query` keeps the ends of the last path; its other settings stay as the caller set them. With
  `metadata_flags` 0 the engine skips the path's types, RIDs and owner ids.
- The query runs on the calling thread and is done when the call returns.
- The server syncs a map on a later frame than its regions are set, and a region later than its
  map, so a map whose `map_get_iteration_id` is above 0 may still be empty. Wait until a point on the
  region finds it as `map_get_closest_point_owner`, or for the server's `map_changed` signal.
- test.gd makes an L of three squares in 3D and 2D and checks each path against the engine's own
  `map_get_path`, point for point, with a points slice too short for the last paths
  (`Bag.paths_place`, `paths_done`).

The search itself dominates. On a grid of 1-unit squares on 4.7-stable, a path across 4 squares a
side costs about 1410 ns through the batch, against 1730 for `map_get_path` per path from Odin, 1810
for GDScript reusing one query object and 2050 for GDScript's `map_get_path`. Across 16 squares a
side the search is about 17 µs, and the batch saves the same 300 to 600 ns. A 4.8 debug build gives
the same within a few percent (`bench/project/nav_bench.gd`, best of five rounds).

## Avoidance agents

`godot/agents.odin` makes bare NavigationServer avoidance agents, one RID per unit of a crowd, with
no NavigationAgent3D (or 2D) node. A NavigationAgent node hears its safe velocity from the server
through an avoidance callback, a Callable the server calls with one Variant per agent each physics
step, and then emits `velocity_computed`. These agents hear through a custom Callable of this
library instead, which writes each safe velocity into an `Agent_Velocities_3D` (or `_2D`) the caller
owns, at the agent's index: no signal, no node, no allocation per agent.

| Proc | Use |
|---|---|
| `navigation_agents_make_3d(map, at, radius, max_speed, sink, out)`, `_2d` | Fills `out` with new agents on `map`, avoidance on, agent `i` at `at[i]`, writing its safe velocity to `sink.velocities[i]`. |
| `navigation_agents_free_3d(rids)`, `_2d` | Frees each agent and its callback, before the server's next step. |
| `navigation_agents_set_3d(rids, at, velocities)`, `_2d` | Moves each agent and gives it the velocity it wants. The next step writes the safe velocities. |

- `Agent_Velocities_3D.velocities` is the caller's storage, as long as the agents. It must outlive
  every agent that writes to it.
- `written` counts the callbacks since the caller last set it to 0, one per agent per step, which
  tells a step that ran from one that did not.
- The server calls the callbacks on the main thread in its physics step, after `_physics_process`,
  so the velocities a tick reads are the step before it's.
- 3D agents avoid on the xz plane, as the server's default is; `agent_set_use_3d_avoidance` turns on
  full 3D.
- Other agent settings (neighbors, time horizons, layers, mask, priority) are the server's own
  `agent_set_*` calls.
- test.gd sets two agents to close on each other and one alone, lets the server step, and checks
  that every step wrote all three, that the lone one got the velocity it wants, and the pair another
  within its max speed (`Bag.agents_place`, `agents_done`).

Main-thread cycles per agent per tick, beyond what bare agents with avoidance on and no callback
cost:

| Heard through | 4.7-stable, 1000 agents | 4.7-stable, 10000 | 4.8 debug, 1000 | 4.8 debug, 10000 |
|---|---|---|---|---|
| `Agent_Velocities_3D` | 75 | 87 | 80 | 93 |
| Bare agent, GDScript avoidance callback | 372 | 406 | 363 | 416 |
| NavigationAgent3D nodes, `velocity_computed` to GDScript | 884 | 1216 | 909 | 1329 |

Measured by hand with `bench/project/agent_bench.gd`: 600 ticks of agents in rows 1.2 units apart
that press on each other, less the same run with no callbacks, from the main thread's `cycles:u` in
`perf record`, least of three runs.
