# Server particles

Part of the [API outline](../api.md). The doc comment above each proc in the source is the full contract.

## Server particles

`godot/particles.odin` makes and drives bare RenderingServer GPU particle systems over slices: one
particles RID and one instance RID per emitter, with no GPUParticles3D node. The server hands each
instance's transform to its system as where it emits from, so `instances_set_transforms` (above)
moves emitters; in world coordinates, the default, particles already out stay where they were
emitted. Moving each emitter every frame costs, on 4.7-stable, about 25 ns an emitter against 220
for GPUParticles3D nodes moved from GDScript at 1000 emitters (on the 4.8 debug build, 33 against
195). At 10000 the two land within run-to-run noise of each other (35 against 55 on 4.7, 70
against 50 on 4.8), the particle update of that many systems swamping the moves.
`bench/project/particle_bench.gd` times each frame from the script's `_process` to
`RenderingServer.frame_pre_draw`, which takes in the transform flush where a moved node reaches the
server, less a run of the same emitters standing still, two runs each.

| Proc | Use |
|---|---|
| `particles_make(scenario, process_material, mesh, amount, particles, instances)` | Fills `particles` with new 3D systems, each running `process_material` (a ParticleProcessMaterial's or particles shader's RID), keeping `amount` particles and drawing `mesh` once per particle, and `instances` with an instance of each in `scenario`, at the identity transform. Each starts not emitting, with a lifetime of 1 second. |
| `particles_free(particles, instances)` | Frees each instance, then each system. |
| `particles_set_amounts(particles, amounts)` | How many particles each system keeps out. A changed amount clears the particles it has out. |
| `particles_set_lifetimes(particles, lifetimes)` | How long each particle lives, in seconds. |
| `particles_set_emitting(particles, emitting)` | Whether each system emits; particles already out live out their lifetimes. |
| `particles_restart(particles)` | Clears each system's particles and starts its emission cycle again, so an emitting one emits afresh and a one-shot one bursts again; a stopped one stays empty. GPUParticles3D's and GPUParticles2D's `restart` also start the node emitting. |
| `particles_set_speed_scales(particles, scales)` | How fast each system's particles live: 2 is twice the speed, 0 freezes them. |
| `particles_request_process_times(particles, times)` | Runs each system `times[i]` seconds ahead on its next frame, at speed 1 whatever its speed scale, then goes on as before. GPUParticles3D's `request_particles_process` also turns emitting on; this leaves that to `particles_set_emitting`, so a stopped system moves only the particles already out. |
| `particles_request_process(particles)` | Has each system run a step on the next frame. The server runs a system only when a camera sees its instance, or when asked; one out of sight holds still until asked again, one frame at a time, as GPUParticles3D asks every frame it is visible in the tree. An inactive system is left alone. |
| `particles_get_emitting(particles, out)` | Fills `out` with whether each system is set emitting. |
| `particles_are_inactive(particles, out)` | Fills `out` with whether each system is inactive: not emitting, and run for over 1.2 lifetimes, at its speed scale, since it stopped or never started. The server neither runs nor draws an inactive system; setting it emitting starts it afresh. |
| `particles_get_current_aabbs(particles, out)` | Fills `out` with the box around each system's live particles, relative to its emission transform, grown by half the longest side of its largest draw pass mesh, as GPUParticles3D's `capture_aabb` reads it. Each read stalls for the GPU's particle buffer: for tools and tests. Compatibility fails on a system the server has never run. |
| `particles_set_one_shots(particles, one_shot)` | Whether each system emits for one cycle only, a lifetime long, as the nodes' `one_shot` say; the particles out live out their lifetimes. `particles_restart`, or emitting turned back on, runs another cycle. |
| `particles_set_pre_process_times(particles, times)` | How many seconds each system runs ahead when it starts afresh: when made, restarted, or given a new amount, fixed fps or trail setting, at its fixed fps or 30 steps a second and at speed 1. A system not emitting then runs nothing out. |
| `particles_set_explosiveness_ratios(particles, ratios)` | How much of each cycle's particles come out together, from 0, spread over the lifetime, to 1, all at its start. |
| `particles_set_randomness_ratios(particles, ratios)` | How far, from 0 to 1, each particle's emission is pushed later within its share of the cycle, by a fraction taken anew each cycle. |
| `particles_set_amount_ratios(particles, ratios)` | The share of each system's amount that emits, from 0 to 1, without clearing the particles out as a new amount does. A ParticleProcessMaterial drops each particle with the chance of `1 - ratio`; a particles shader reads it as AMOUNT_RATIO. |
| `particles_set_fixed_fps(particles, fps)` | How many steps a second each system runs at, whatever the frame rate; 0 runs one a frame. A bare system starts at 30. A change clears the particles out and starts afresh. |
| `particles_set_interpolations(particles, interpolate)` | Whether each system draws its particles moved on by their velocities between fixed-fps steps; otherwise they stand still from step to step. A bare system starts with it on. |
| `particles_set_fractional_deltas(particles, fractional)` | Whether a particle emitted within a step runs only the part of the step after its emission time, keeping particles emitted apart in time apart in space. A bare system starts with it off, where the nodes start with it on. |
| `particles_set_interp_to_ends(particles, factors)` | How far, from 0 to 1, each system's particles are pulled toward the end of their lives every step; 1 sets them there at once. A ParticleProcessMaterial shows them as its curves and ramps have them at that age; a particles shader reads it as INTERPOLATE_TO_END. |
| `particles_set_draw_orders(particles, orders)` | The order each system draws its particles in, which shows where they overlap under a material that writes no depth: by index, the default; by lifetime, oldest first, so the newest shows on top; by reverse lifetime, newest first; or by view depth, farthest first. |
| `particles_set_transform_aligns(particles, aligns)` | How each system turns its particles' bases as it draws them, keeping their scale: not at all, the default; z toward the camera; y along the velocity; both; or one axis kept, turning about it to face the camera. |
| `particles_set_transform_align_axes(particles, axes)` | Which axis, x or y (the default), a local-billboard system keeps. Forward+ and Mobile also turn it along the velocity under y-to-velocity alignment; Compatibility does not. |
| `particles_set_transform_align_channel_filters(particles, filters)` | Which CUSTOM channel, in radians, a z-billboard system turns each particle by about the view axis: x, the default, where a ParticleProcessMaterial keeps its angle, y, z, w, or none. |
| `particles_set_collision_base_sizes(particles, sizes)` | How large each system's particles are to its colliders, in units, as GPUParticles3D's `collision_base_size` says: a particle touches a sphere when its middle comes within that distance of the surface. Starts at 0.01; a process material's collision scale scales it by particle scale. |
| `particles_set_emitter_velocities(particles, velocities)` | How fast each system's emitter moves, which a process material's inherit velocity ratio adds to each particle's velocity as it is emitted. The nodes work it out from how far they moved each frame; a bare system keeps the last one given. A 2D system takes x and y. |
| `particles_set_local_coordinates(particles, local)` | Whether each system runs in local coordinates, the nodes' `local_coords`: its particles already out then move with its instance or item, where in world coordinates, the default, they stay where they were emitted. |
| `particles_set_draw_pass_counts(particles, counts, poses)` | How many meshes each system draws per particle, at least 1, the nodes' `draw_passes`: pass 0 is the mesh `particles_make` gave, and each further pass draws its own mesh over the same particles. Then resets the trail bind poses to `poses`, as `particles_set_draw_pass_meshes` does. |
| `particles_set_draw_pass_meshes(particles, pass, meshes, poses)` | The mesh each system draws in draw pass `pass`, which must be below its count; a zero RID draws nothing there. `poses` are the trail bind poses of the trail mesh the systems draw, or none. The server's draw pass setters do not tell the systems' instances, which would go on drawing the old meshes; resetting the bind poses does, which is how GPUParticles3D gets away with it, so this resets them too. |
| `particles_set_trails(particles, enabled, lifetimes)` | Whether each system draws trails, and how many seconds of each particle's path a trail covers, from 0.01 to 10, the nodes' `trail_enabled` and `trail_lifetime`. Either change clears the particles the system has out. A trail bends a TubeTrailMesh or RibbonTrailMesh whose material has `use_particle_trails` on along the path, through the bind poses. The Compatibility renderer draws no trails. |
| `particles_set_trail_bind_poses(particles, poses)` | Gives every system the trail bind poses `poses`, one per section boundary of its trail mesh. GPUParticles3D reads them off the mesh, which an extension cannot. |
| `particle_trail_bind_poses(section_length, poses)` | Fills `poses` with the bind poses of a TubeTrailMesh or RibbonTrailMesh of `len(poses) - 1` sections each `section_length` long, as the mesh would give them. |
| `particles_set_visibility_aabbs(particles, aabbs)` | Sets each system's visibility box, in its own space, GPUParticles3D's `visibility_aabb`. The server's default is 8 units wide around the emitter; particles that go further vanish when that box is out of view. |
| `particles_set_subemitters(particles, subemitters)` | Sets the system each system's particles spawn particles in, as its process material's sub-emitter mode says, GPUParticles3D's `sub_emitter`. A zero RID detaches; a system must not be its own. A sub-emitter stops its own emission and clears the first time it is handed particles. None on the Compatibility renderer. |
| `particles_emit(particles, flags, transforms, velocities, colors, customs)` | Emits one particle from each system, GPUParticles3D's `emit_particle`, taking what the `Particle_Emit_Flags` name from the value at each index: transform (in world space unless the system runs in local coordinates), velocity, color, custom data. A slice `flags` does not name must be empty, each other as long as `particles`. Stops and clears a system's own emission. Nothing on the Compatibility renderer. |

The lengths must match in every proc. Every amount must be at least 1, as GPUParticles3D demands, and
the procs fail loudly on less: the server makes a system with none, and on 4.8 Forward+ one that
emits so dies of a divide by zero in the next frame's particle update.

`example/project/particles_render_test.gd` reads back what four still systems drew, red unshaded
boxes over black seen from above: the three started must draw over themselves and the one never
started nothing; once the three are stopped, the one whose particles live 0.2 seconds must be gone
0.6 seconds later while one whose particles live 100 remains, and the other, given a new amount as
it stops, must be cleared. A GPUParticles3D node beside them
proves the readback works.

`example/project/particle_timing_render_test.gd` reads back four emitters each sending one box
right at 2 units a second: once the first is frozen at speed 0, the second sped to 3 and the third
run 3 seconds ahead, the first's box must not move, the second's must go about 3 times as far as
the fourth's, at speed 1, and the third's must lead the fourth's by about 6 units.
`example/project/particle_cycles_render_test.gd` reads back five emitters sending boxes right at 1
unit a second, each with one emission setting. Early on, the one-shot, explosive and random ones
must have a box half a unit out, the one preprocessed 3 seconds must have its box 3 units further,
and the one with an amount ratio of 0 must draw nothing. About 2.3 seconds in, where each of the
first three would otherwise have a fresh box a third of a unit out, none may; the explosive one's
two boxes must lie together, the preprocessed one's must still lead by 3 units, and the amount
ratio 0 one must still draw nothing.
`example/project/particle_steps_render_test.gd` reads back four emitters sending boxes right at 1
unit a second. Read every frame for a second, the box of one at 2 fixed steps a second, not
interpolated, must stand at 3 places at most, and that of one at 2 steps interpolated at 6 or more.
At 2.5 seconds, one at 1 step a second with fractional deltas must have its second box half a unit
clear of its first, and one interpolated to the end of its life under a scale curve ending at 0
must draw nothing.

`example/project/particle_orders_render_test.gd` reads back seven emitters seen from above. Three
draw a bar 2 units long along its y, turned 90 degrees by the process material's angle: aligned y
to velocity, it must lie along x; as a local billboard keeping x, and as a z billboard turned by no
CUSTOM channel, it must stand up the screen. Four draw two overlapping cubes rising toward the
camera under a blended material that writes no depth, red for the first half of their lives and
green for the second, the second emitted a second after the first: the cube drawn last must show
the colour each draw order puts on top, at 1.5 seconds and again at 2.5, after the first has been
emitted anew.

`example/project/particle_queries_render_test.gd` reads back seven emitters 1.5 seconds in. The
server must say the one set emitting is emitting and not inactive, and the one never set emitting
the reverse. One out of the camera's sight, sending its particle right at 1 unit a second and
asked to run every frame, must have a current box reaching over 1 unit right. Of two whose
particles vanish on contact beside a sphere 1.5 units off, the one 2 units large to colliders must
draw nothing and the one at the starting size red; of two inside a sphere, the one whose sphere
acts on no render layer must draw red and the other nothing.

`example/project/particle_emission_render_test.gd` reads back four emitters each emitting one
still box under a process material that hands each particle its emitter's whole velocity: once the
first two are moved 6 units, the first's box, in world coordinates, must stay where it was emitted
and the second's, in local coordinates, must go with its emitter; the third's, its emitter given a
velocity of 2 units a second, must leave the emitter going right, and the fourth's, its emitter
still, must stay on it.

`example/project/particle_draw_render_test.gd` reads back three emitters, each emitting one
particle: once the first's mesh is swapped for a green box, the second given a second draw pass
drawing that box, and the third's trails turned on, the first must draw green, the second green
past the edge of its first mesh, and the third's tube mesh, its particle moving at 4 units a second,
must stretch over 2.5 to 4.5 units of the path its 1-second trail covers. Its process material
aligns each particle's Y with its path, so that bind poses in the wrong place stretch the tube past
5 units, as seen from above. The Compatibility renderer, which has no trails and warns when asked for
them, gets none and skips the trail check.

`example/project/particle_subemit_render_test.gd` reads back two emitters that spawn particles into
sub-emitters, which send green boxes right: once the first is linked to its sub-emitter and the
second detached from its own, green must lie right of the first and not the second. Two more
emitters, placed off the view, are handed one particle each: one at a given position, which must
stand there, one with a position and a velocity, which must have gone that far a second on. Both
lie inside the visibility boxes the test gives those emitters, without which they go undrawn. The
Compatibility renderer, which has neither sub-emitters nor emitting, skips the test.

Bare particle colliders and attractors stand in for GPUParticlesCollisionSphere3D,
GPUParticlesCollisionBox3D, GPUParticlesCollisionHeightField3D, GPUParticlesCollisionSDF3D,
GPUParticlesAttractorSphere3D, GPUParticlesAttractorBox3D and GPUParticlesAttractorVectorField3D
nodes: one collision RID and one instance RID each. A collider acts on the 3D particles that touch it, as
their process material's collision mode says (bounce, stop, or vanish on contact). An attractor
pulls the particles inside it toward its center, or along its instance's -Z as its directionality
goes to 1, with a pull of its strength times `(1 - d)` raised to its attenuation, where `d` is how
far out toward its edge a particle is. A height field takes in, from above, the geometry inside
its box on the render layers its mask names, and a particle in the box collides where it lies
under that height; each system collides with one height field at most. An SDF collider reads a
3D texture over its box whose red channel is the signed distance to the surface, in units, 0 or
below inside, and a vector field attractor reads a 3D texture over its box whose color `c` pushes
along the instance's axes by `2c - 1` times its strength; both start with no texture, and the
Compatibility renderer has neither. The server takes the
geometry in when the height field's instance moves or its box changes, and when told to, but not
when the geometry moves. `instances_set_transforms` moves every kind and `instances_set_visible`
turns them off and on, as for emitters.

| Proc | Use |
|---|---|
| `particle_colliders_make(type, scenario, colliders, instances)` | Fills `colliders` with new sphere or box colliders or attractors (`PARTICLES_COLLISION_TYPE_SPHERE_COLLIDE`, `_BOX_COLLIDE`, `_SPHERE_ATTRACT`, `_BOX_ATTRACT`, `_HEIGHTFIELD_COLLIDE`, `_SDF_COLLIDE` or `_VECTOR_FIELD_ATTRACT`; other types fail loudly) and `instances` with an instance of each in `scenario`, at the identity transform. Each starts with a radius of 1 or half extents of 1, an attractor with a strength of 1, an attenuation of 1 and a directionality of 0, and a height field with a resolution of 1024 and a mask of the first 20 render layers. |
| `particle_colliders_free(colliders, instances)` | Frees each instance, then each collider. |
| `particle_colliders_set_sphere_radii(colliders, radii)` | Each sphere's radius, in units. |
| `particle_colliders_set_box_extents(colliders, extents)` | Each box's, height field's, SDF's or vector field's half extents, in units: half the node's size. A height field takes the geometry in anew. |
| `particle_height_fields_update(height_fields)` | Has each height field take in the geometry anew, as after the geometry moved. |
| `particle_height_fields_set_resolutions(height_fields, resolutions)` | Each height field's texture size, `PARTICLES_COLLISION_HEIGHTFIELD_RESOLUTION_256` to `_8192` (others fail loudly), then takes the geometry in anew at that size. |
| `particle_height_fields_set_masks(height_fields, masks)` | The render layers each height field takes in, one bit a layer from layer 1, then takes the geometry in anew, which the node leaves to its next update. |
| `particle_colliders_set_cull_masks(colliders, masks)` | The render layers whose systems each collider, attractor or field acts on, one bit a layer: a system feels it when its instance's layers share a bit with the mask. Each starts on every layer. |
| `particle_colliders_set_field_textures(colliders, textures)` | Each SDF collider's or vector field's 3D texture. The caller keeps the textures alive. Forward+ and Mobile take a system's field textures in once and again only when one of them is freed, so free a collider's old texture after setting its new one. |
| `particle_attractors_set_strengths(attractors, strengths)` | Each attractor's pull at its center, in units a second squared; negative pushes. |
| `particle_attractors_set_attenuations(attractors, attenuations)` | How fast each attractor's pull falls off toward its edge: the power `1 - d` is raised to. |
| `particle_attractors_set_directionalities(attractors, directionalities)` | From 0, pulling toward the center, to 1, pushing along the instance's -Z. |

`example/project/particle_colliders_render_test.gd` reads back four emitters whose particles vanish
on contact: one under a box must draw nothing and three beside a small sphere, a small box or
nothing must draw red; once the box moves to the emitter that had none and the sphere and the
other box grow to reach theirs, only the emitter the box left must draw red.
`example/project/particle_attractors_render_test.gd` reads back four emitters whose particles are
damped, under attractors at strength 0 that each emitter must still draw red over; once they pull
at 100, the particles under a sphere and a box 2 units off must have moved to their centers, the
one under a sphere of directionality 1 must have been pushed off it, and the one under a box of
attenuation 30, which all but zeroes the pull 2 units out, must have stayed.
`example/project/particle_height_fields_render_test.gd` reads back four emitters whose particles
vanish on contact, over height fields and walls on a layer the camera does not draw: at first the
one whose height field takes in its wall must draw nothing, and the one whose mask leaves its wall
out, and the two whose walls stand away, must draw red. Once both walls move in and the first
height field's resolution drops, the second's mask takes in its wall and the third is told to take
the geometry in, only the fourth, not told, must still draw red.
`example/project/particle_fields_render_test.gd` reads back three emitters whose particles vanish
on contact: one in an SDF collider whose texture lies all outside must draw red and one in an SDF
whose texture lies all inside must not, and the third, in a vector field pushing nowhere, must
draw nothing 1 unit beside itself. Once the first SDF's texture is swapped for one all inside and
its old one freed, the second's for one all outside with its old one kept, and the vector field's
for one pushing along -x, the first must draw nothing, the second, still reading its old texture,
nothing, and the third's particles must lie 1 unit left of it. The Compatibility renderer skips
the test.

Bare 2D systems, the GPUParticles2D kind, draw on a canvas item each. The server does not hand an
item's transform to its system, so `canvas_particles_set_transforms` sets both, as the node does:
the item's transform, and the same transform as the system's emission transform. Moving each 2D
emitter every frame costs, on 4.7-stable, about 44 ns an emitter against 275 for GPUParticles2D
nodes moved from GDScript at 1000 emitters, and 65 against 340 at 10000 (on the 4.8 debug build, 32
against 233 and 58 against 312), timed as above by `bench/project/canvas_particle_bench.gd`, one
run each.

| Proc | Use |
|---|---|
| `canvas_particles_make(canvas, process_material, mesh, texture, amount, particles, items)` | Fills `items` with new canvas items under `canvas` and `particles` with a 2D system drawn on each, running `process_material`, keeping `amount` particles and drawing `mesh`, in pixels, with `texture` (a zero RID for none). Each gets GPUParticles2D's default visibility rect, 100 pixels about its emitter. |
| `canvas_particles_free(particles, items)` | Frees each item, then each system. |
| `canvas_particles_set_transforms(particles, items, ts)` | Where each emitter stands on its canvas; particles already out stay where they were emitted. |

`particles_set_amounts`, `particles_set_lifetimes`, `particles_set_emitting` and `particles_restart`
serve 2D systems too. The items are plain canvas items, so `canvas_items_set_modulates` and `canvas_items_set_visible`
(above) tint and hide each system's particles. `example/project/canvas_particles_render_test.gd`
reads back four 2D systems' white squares, tinted through their items: the three started must draw
over themselves, two tinted red and green, and the one never started nothing; once the three are
stopped, the first moved away and the fourth restarted, the first's particles must stay where they
were emitted, the green one's, which live 0.2 seconds, must be gone, and the fourth's, which live
100, must be cleared. A GPUParticles2D node beside them proves the
readback works.
