# Rendering server, canvas and skeletons

Part of the [API outline](../api.md). The doc comment above each proc in the source is the full contract.

For compute shaders and GPU storage buffers on a RenderingDevice, see [compute](compute.md).

Every proc here works over slices. Where a proc takes several slices, their lengths must match; the
procs assert it.

## MultiMesh batches

`godot/multimesh.odin` writes every instance of a MultiMesh into one Odin-side float buffer and sends it
to the RenderingServer in one `multimesh_set_buffer` call, instead of one setter call per instance.

| Proc | Use |
|---|---|
| `multimesh_batch_make(multimesh, count, is_2d, colors, custom, allocate, interpolated) -> Multimesh_Batch` | A batch for `count` instances of `multimesh` (a RID: `rendering_server_multimesh_create`, or a MultiMesh resource's `get_rid`). With `allocate`, the default, it sets the multimesh's data to that count and format first. Without it, the multimesh must already hold them, as an editor-made MultiMesh resource does. With `interpolated`, it turns on the multimesh's physics interpolation (below). |
| `multimesh_put_transform(&b, i, t)`, `_transform_2d`, `_origin`, `_origin_2d`, `_color`, `_custom` | One instance's transform, its origin alone (the basis left as last written), its color or its custom data, written to the buffer. |
| `multimesh_put_transforms(&b, first, ts)`, `_transforms_2d`, `_origins`, `_origins_2d`, `_colors`, `_customs` | The same for instances `first ..< first + len(xs)`. They take plain slices, so an `#soa` field serves as `entities.transform[:len(entities)]`, and disjoint ranges may be written from different `run_group` items at once. |
| `multimesh_batch_send(&b, visible = -1, teleport = false)` | Sends the buffer in one call. With `visible` of 0 or more, only that many instances, the first ones, are drawn. Writing for the next frame may start at once: the server copies, and a buffer it still shares is copied first. On an interpolated multimesh, `teleport` draws every instance at its new place from the next frame, with no blend. |
| `multimesh_batch_teleport(&b, i)` | After a send on an interpolated multimesh, draws instance `i` at its new place from the next frame, with no blend: a spawn or a teleport. |
| `multimesh_batch_destroy(&b)` | Frees the buffer. The multimesh keeps what it was last sent. |

The puts assert the batch has the format they write and that the range fits.

### Physics interpolation

An interpolated batch draws instances moved on the physics tick smoothly at any frame rate:

- Each send in `_physics_process` is that tick's state. The server keeps the tick before it and
  blends the two by each frame's place between ticks, as a MultiMeshInstance3D with physics
  interpolation does. No second buffer is kept on the Odin side.
- It needs `physics/common/physics_interpolation` on in the project, and sends from
  `_physics_process` alone.
- Send the first fill with `teleport`, or every instance slides up from the origin over the first tick.

### Cost and tests

On Godot 4.7-stable a batch takes about 4.3 ns per instance on Forward+ and 5.5 ns on Compatibility,
upload included, against 12 ns for `multimesh_instance_set_transform` from Odin, which uploads later
at draw (`bench/project/multimesh_bench.gd`, run by hand, as it needs a window).

- `_check_multimesh_batch` in test.gd checks the layout headless, and that a buffer the server
  still holds is not written to.
- `multimesh_render_test.gd`, which example/build.sh runs on Forward+, Mobile and Compatibility when
  a display is there, checks the buffer the server hands back against the engine's own per-instance
  setters.
- `multimesh_interp_test.gd`, run with it, checks the blend, the first-fill teleport, and a teleport
  of one instance against another left to blend.

## Server instances

`godot/instances.odin` drives bare RenderingServer instances: one RID per drawn object, with no node.
A MeshInstance3D moved every frame pays for the node's transform propagation and notification before
its instance is told where it is; an instance moved here is told directly.

| Proc | Use |
|---|---|
| `instances_make(base, scenario, out)` | Fills `out` with new instances of `base` (a mesh's RID, or another instanceable resource's) in `scenario` (a World3D's `scenario`), each at the identity transform. |
| `instances_set_transforms(rids, ts)` | Each instance's transform, from `ts`. |
| `instances_set_visible(rids, visible)` | Shows or hides each instance. |
| `instances_free(rids)` | Frees each instance. |

- The server has no call that takes many instances at once, so each proc is one call per instance;
  what it saves is the node.
- For many copies of one mesh, a MultiMesh batch costs less again. Instances serve where objects
  differ in mesh, material, layer mask or visibility.
- The server keeps no previous transform per instance, so there is no physics interpolation here.
- `Bag.instance_mismatches`, which test.gd runs, places each instance and finds it again with
  `instances_cull_aabb`, shown and hidden. Headless, a mesh has an empty AABB and culls to nothing,
  so the test gives each instance a custom one.

Cycles per object at 10000 objects, each moved every frame:

| Moved by | 4.7-stable | 4.8 debug build |
|---|---|---|
| `instances_set_transforms` | 71 | 106 |
| MeshInstance3D nodes, from Odin | 316 | 155 |
| MeshInstance3D nodes, from GDScript | 1048 | 780 |

The numbers are `perf stat -e cycles:u` over a run of each mode, less a run of the same objects
standing still, from `bench/project/instance_bench.gd`, run by hand as it needs a window. Frame time
there is pinned by the engine's sleep and says nothing.

## Server-side objects with an instance

Decals, fog volumes, occluders and visibility notifiers share one shape. Each `_make` fills one
object RID and one instance RID per object, with no node. What the object looks like belongs to the
object; where it stands belongs to its instance, which `instances_set_transforms` moves. Each `_free`
frees each instance, then each object.

Each has a render test in `example/project/` that build.sh runs per rendering method in a window.
Where a renderer cannot draw the feature, a node-made control (a Decal, FogVolume or
OccluderInstance3D node) proves the feature draws and the readback works; without it the test
prints SKIP, which build.sh accepts only from the renderers named below.

## Server decals

`godot/decals.odin`. A decal projects along its instance's -Y onto the geometry its box holds. The
Mobile renderer draws at most 8 decals on one geometry instance and drops the rest. The
Compatibility renderer on 4.7-stable draws no decals.

| Proc | Use |
|---|---|
| `decals_make(scenario, decals, instances)` | New decals with the server's defaults (a 2 by 2 by 2 box, no textures), and an instance of each in `scenario`. |
| `decals_free(decals, instances)` | Frees each instance, then each decal. |
| `decals_set_sizes(decals, sizes)` | Each decal's box, full width, height and depth. |
| `decals_set_textures(type, decals, textures)` | Each decal's albedo, normal, ORM or emission texture; a zero RID for none. |
| `decals_set_emission_energies(decals, energies)` | How bright each decal's emission shines. |
| `decals_set_albedo_mixes(decals, mixes)` | How much of each decal's albedo covers what it lands on, 0 to 1. |
| `decals_set_modulates(decals, colors)` | The tint on each decal's albedo and emission. |
| `decals_set_cull_masks(decals, masks)` | The render layers each decal lands on. |
| `decals_set_distance_fades(decals, enabled, begins, lengths)` | Whether each decal fades with camera distance, from `begins[i]` over `lengths[i]`. |
| `decals_set_fades(decals, aboves, belows)` | How each decal fades toward the top and bottom of its box; 0 is full strength to the edge. |
| `decals_set_normal_fades(decals, fades)` | How each decal fades on surfaces turned from its projection, 0 to 1. |

`decal_render_test.gd` reads back white planes, one under each decal. SKIP is accepted only from
Compatibility.

- Under a light straight down, a red albedo decal must draw red out past where the default box
  ends, and one tinted green must draw green.
- Decals with no albedo mix, no layers or a distance fade must leave the plane white.
- Of two decals with no upper fade, the one with lower fade 1 must draw paler than the one with none.
- Of two tilted decals, only the one with normal fade 0.999 must leave its plane white.
- With no light, an emission decal at energy 0.25 must shine dimmer than one at 1.

## Server fog volumes

`godot/fog_volumes.odin`. Fog volumes draw only in the volumetric fog of the Forward+ renderer, in a
view whose environment has volumetric fog on; the Mobile and Compatibility renderers draw none.

| Proc | Does |
|---|---|
| `fog_volumes_make(scenario, volumes, instances)` | New fog volumes with the server's defaults (a 2 by 2 by 2 box, the default fog material: density 1, white albedo, no emission), and an instance of each in `scenario`. |
| `fog_volumes_free(volumes, instances)` | Frees each instance, then each volume. |
| `fog_volumes_set_shapes(volumes, shapes)` | Each volume's shape: an ellipsoid, cone or cylinder fitting its box, the box itself, or the whole world. |
| `fog_volumes_set_sizes(volumes, sizes)` | Each volume's box, full width, height and depth. |
| `fog_volumes_set_materials(volumes, materials)` | Each volume's FogMaterial or fog ShaderMaterial, or an empty RID for the default. |

`fog_volume_render_test.gd` looks down through volumetric fog of density 0, so only the volumes
draw, each by its material's emission. It sets the server's fog froxels to 256 by 64 with no
filter, so a volume's edge lands within a unit of where it is. SKIP is accepted only from Mobile and
Compatibility.

- A red 5 by 5 box must draw red 2.1 off its middle, which the default 2-wide box does not reach.
- A red 5 by 5 ellipsoid must draw nothing there.
- A blue volume at the default size must draw blue at its middle and nothing 1.6 off it.

## Server occluders

`godot/occluders.odin`. An occluder draws nothing: it hides from a view the geometry it fully
covers, only in a viewport with occlusion culling on, under any renderer.

| Proc | Does |
|---|---|
| `occluders_make(scenario, occluders, instances)` | New occluders with no mesh, and an instance of each in `scenario`. |
| `occluders_free(occluders, instances)` | Frees each instance, then each occluder. |
| `occluders_set_mesh(occluders, vertices, indices)` | Gives every occluder the same mesh, the triangles `indices` makes of `vertices`; a sub-slice takes a mesh of its own, and an empty mesh hides nothing. |

`indices` must make whole triangles of `vertices`. `occluders_set_mesh` builds the packed arrays
once for the whole slice.

`occluder_render_test.gd` looks down, with occlusion culling on, on red planes, one under each
occluder. The plane under a 4 by 4 occluder must be hidden; the planes under an occluder given a
1 by 1 mesh, or no mesh, after it must show. It reads back after 16 frames, past the 9 the server
waits with an instance covered before it hides it. SKIP is accepted from no renderer.

## Server visibility notifiers

`godot/visibility_notifiers.odin`. A notifier draws nothing, under any renderer. The server calls its
enter callback on the first frame its box lands in some camera's view, and its exit callback on the
first frame no camera sees it after that.

| Proc | Does |
|---|---|
| `visibility_notifiers_make(scenario, notifiers, instances)` | New notifiers with an empty box and no callbacks, and an instance of each in `scenario`. |
| `visibility_notifiers_free(notifiers, instances)` | Frees each instance, then each notifier. |
| `visibility_notifiers_set_aabbs(notifiers, aabbs)` | Each notifier's box, in its instance's space. |
| `visibility_notifiers_set_callbacks(notifiers, enters, exits)` | What each notifier calls, with no arguments, as it comes into view and leaves it. |

The server keeps a copy of each Callable, so the caller destroys its own once
`visibility_notifiers_set_callbacks` returns.

`visibility_notifier_render_test.gd` places four notifiers, three in an orthographic camera's view
and one out of it. The three must each call their enter callback once and none its exit callback.
Moving one out of view must then make it alone call its exit callback, once. Every renderer must pass.

## Server cameras

`godot/cameras.odin` makes bare RenderingServer cameras: one camera RID per camera, with no Camera3D
node. A camera draws nothing until a viewport is attached to it, and a viewport draws through the
camera attached to it last. A viewport with a current Camera3D node attaches that node's camera
whenever its current camera changes, so attach a bare camera to a viewport (a SubViewport's
`get_viewport_rid()`) with no Camera3D in it.

| Proc | Does |
|---|---|
| `cameras_make(cameras)` | Fills `cameras` with new cameras: perspective, 75 degrees tall, from 0.05 to 4000 units out, at the identity transform, seeing every layer, with no environment or camera attributes. |
| `cameras_free(cameras)` | Frees each camera. Detach the viewports that use them first. |
| `viewports_attach_cameras(viewports, cameras)` | Attaches each viewport to its camera; an empty RID detaches it. |
| `cameras_set_transforms(cameras, transforms)` | Where each camera stands; it looks down its -Z with +Y up. |
| `cameras_set_perspectives(cameras, fovs, nears, fars)` | A perspective projection, `fovs[i]` degrees tall, from `nears[i]` to `fars[i]` units out. |
| `cameras_set_orthogonals(cameras, sizes, nears, fars)` | An orthogonal projection, `sizes[i]` units tall. |
| `cameras_set_frustums(cameras, sizes, offsets, nears, fars)` | A frustum projection: a near plane `sizes[i]` units tall, its center shifted by `offsets[i]`. |
| `cameras_set_cull_masks(cameras, masks)` | The render layers each camera sees. |
| `cameras_set_environments(cameras, environments)` | The environment each camera draws with in place of its world's; an empty RID draws with the world's. |
| `cameras_set_attributes(cameras, attributes)` | The camera attributes (exposure, auto exposure, depth of field) each camera draws with in place of its world's. |
| `cameras_set_use_vertical_aspects(cameras, vertical)` | Whether each camera holds its field of view or size along the view's width, as Camera3D's `keep_aspect` KEEP_WIDTH. |

There is no bulk `camera_set_compositor`.

`example/project/camera_render_test.gd`, which build.sh runs per rendering method in a window, sets
up seven bare cameras (perspective, orthogonal, frustum, a cull mask, an environment, a vertical
aspect and camera attributes) and seven Camera3D nodes the same way over one world. Each bare
camera's view must match its node's within 0.02 mean difference a channel, and each setup must draw
other than the perspective one. Every renderer must pass.

## Skeleton bones

`godot/skeletons.odin` reads and writes bones over slices, one element per bone: a Skeleton3D's
poses, a Skeleton2D's Bone2D nodes, or a bare 3D or 2D RenderingServer skeleton's bone transforms.
Neither the nodes nor the server have a call that takes many bones at once, so each proc is one
ptrcall per bone; what it saves is GDScript's per-call dispatch and argument packing.

| Proc | Use |
|---|---|
| `skeleton_set_bone_positions(skeleton, first, positions)`, `_rotations`, `_scales` | Sets that part of the pose of bones `first` to `first + len - 1`, the value at `i` for bone `first + i`. |
| `skeleton_get_bone_positions(skeleton, first, out)`, `_rotations`, `_scales` | Reads that part of the pose of the same range into `out`. |
| `skeleton_get_bone_global_poses(skeleton, first, out)` | Reads each bone's pose relative to the skeleton, its parents' applied. |
| `server_skeleton_set_bones(skeleton, first, ts)`, `server_skeleton_get_bones` | Sets or reads the skinning transforms of a bare server skeleton's bones. |
| `skeleton_get_bone_nodes_2d(skeleton, first, out)` | Fills `out` with a Skeleton2D's Bone2D nodes from bone `first`, in the skeleton's order. |
| `bones_set_positions_2d(bones, positions)`, `_rotations_2d`, `_scales_2d` | Sets that part of each Bone2D's pose, the value at `i` for `bones[i]`; rotations in radians. |
| `bones_get_positions_2d(bones, out)`, `_rotations_2d`, `_scales_2d` | Reads that part of each Bone2D's pose into `out`. |
| `server_skeleton_set_bones_2d(skeleton, first, ts)`, `server_skeleton_get_bones_2d` | Sets or reads the skinning transforms of a bare 2D server skeleton's bones. |

### 3D

- The range must lie within the skeleton's bones; the procs assert it.
- A pose is set as the engine keeps it: a position, a rotation and a scale, each with its own
  setter, so a caller that animates only rotations sends only rotations.
- Each setter marks the bone's subtree dirty, once; the skeleton recomputes global poses when next
  asked.
- A bare server skeleton (`skeleton_create`, then `skeleton_allocate_data`, attached with
  `instance_attach_skeleton`) takes each bone's final skinning transform, its global pose times its
  inverse bind, with no Skeleton3D to compute it.

### 2D

- A Skeleton2D's bones are Bone2D nodes, each posed by its own Node2D position, rotation and scale.
  So the 2D procs take a slice of the nodes, resolved once with `skeleton_get_bone_nodes_2d` while
  the skeleton's bones stay as they are.
- A Skeleton2D finds its bones only inside the tree; its `get_bone_count` is 0 outside it.
- A bare 2D server skeleton is allocated with `is_2d_skeleton` and attached to canvas items with
  `canvas_item_attach_skeleton`.

### Tests

- test.gd hands `Bag.skeleton_mismatches` a chain of three bones and a lone one. It checks each bulk
  write against the node's per-bone getters, the reads against the writes, the global poses against
  the chain worked out by hand, and a range write against the bones outside it.
- test.gd hands `Bag.skeleton_mismatches_2d` a Skeleton2D of a chain of three Bone2D and a lone one
  on its first frame, once the skeleton is in the tree. It checks the resolved nodes against
  `get_bone`, the bulk writes against the node getters, the bulk reads against the writes, and a
  write to a slice of the bones against those outside it.
- The headless renderer keeps no skeleton data, so `skeleton_render_test.gd` runs
  `Bag.server_skeleton_mismatches`, which checks a bare 3D skeleton and then a 2D one, on each
  renderer with a window.

### Cost

Nanoseconds per bone, from `bench/project/skeleton_bench.gd` on a tree of fanout 3, best of five
rounds:

| Work | Bones | 4.7-stable: here / GDScript | 4.8 debug build: here / GDScript |
|---|---|---|---|
| Skeleton3D write: position, rotation, scale (`set_bone_pose_*`) | 60 and 1000 | 11.5 / 60 | 11.5 / 55 |
| Skeleton3D global pose read (`get_bone_global_pose`) | 60 and 1000 | 5 / 26 | 7 / 27 |
| Bone2D write: position, rotation, scale | 60 | 90 / 175 | 135 / 195 |
| Bone2D write: position, rotation, scale | 1000 | 135 / 220 | 185 / 255 |

- The reads are timed on a skeleton whose poses are clean, so the global update itself, which the
  first read after a write runs, is not in them.
- Most of a Bone2D write is the engine's own: each setter notifies the bone's subtree of the new
  transform. The saving per bone stays about 60 to 85 ns, and shrinks as a share as the tree grows.

## Canvas items

`godot/canvas_items.odin` is the 2D counterpart of server instances: bare RenderingServer canvas
items, one RID per drawn 2D object, with no node. A Node2D moved every frame pays for the node's
transform propagation and notification before its item is told where it is; an item moved here is
told directly.

| Proc | Use |
|---|---|
| `canvas_items_make(parent, out)` | Fills `out` with new items under `parent`: a canvas (a World2D's `canvas`, or a Viewport's through `viewport_attach_canvas`) or another canvas item. Each starts at the identity transform, drawing nothing. |
| `canvas_items_set_transforms(rids, ts)` | Each item's Transform2D, from `ts`. |
| `canvas_items_set_modulates(rids, colors)` | Each item's modulate, the color its drawing and its children's are multiplied by. |
| `canvas_items_set_visible(rids, visible)` | Shows or hides each item. |
| `canvas_items_set_visibility_notifiers(rids, areas, enters, exits)` | Gives each item a visibility notifier: `enters[i]` is called, with no arguments, on the first frame `areas[i]`, in the item's own space, lands in a viewport, and `exits[i]` on the first frame it does not after that. The server copies each Callable. |
| `canvas_items_clear_visibility_notifiers(rids)` | Takes away each item's notifier; one seen when it goes calls no exit callback. |
| `canvas_items_free(rids)` | Frees each item. |

An item draws what it is given once, through the server's `canvas_item_add_*` calls (a texture rect
for a sprite), and keeps drawing it wherever it is moved. Each proc is one server call per item; for
many copies of one texture, a 2D MultiMesh batch costs less again.

Cycles per object at 10000 objects, each moved every frame, from `bench/project/canvas_bench.gd`,
measured the same way as server instances:

| Moved by | 4.7-stable | 4.8 debug build |
|---|---|---|
| `canvas_items_set_transforms` | 40 | 40 |
| Sprite2D nodes, from Odin | 170 | 230 |
| Sprite2D nodes, from GDScript | 950 | 930 |

Render tests, which example/build.sh runs per rendering method when a display is there:

- `example/project/canvas_render_test.gd` makes 29 items through `Bag.canvas_place`, moves, tints,
  hides and shows them, and reads each spot back from a SubViewport. A node-drawn control square
  that does not read back makes it fail: on this host's Mesa with Wayland, the Compatibility
  renderer hands back an empty image for every viewport, but not under `tools/hidden_display.sh`.
- `example/project/canvas_notifier_render_test.gd` gives four items notifiers, three in a viewport
  and one out of it. The three must each call their enter callback once and none its exit callback.
  Then one item's notifier is cleared, and it and another move out of view: only the other may call
  its exit callback, once. Every renderer must pass.
