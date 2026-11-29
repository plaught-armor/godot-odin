# Lights, lightmaps, probes and voxel GI

Part of the [API outline](../api.md). The doc comment above each proc in the source is the full contract.

## Server lights

`godot/lights.odin` makes and drives bare RenderingServer lights over slices: one light RID and one
instance RID per light, with no OmniLight3D, SpotLight3D, DirectionalLight3D or AreaLight3D node. The light holds
its look (color, energy, range, angles, shadow settings); its instance holds where it stands, moved
with `instances_set_transforms` (above). Moving each light and setting its energy every frame costs,
on 4.7-stable, about 125 cycles a light against 1515 for OmniLight3D nodes driven from GDScript at
1000 lights, and 320 against 1780 at 10000 (on the 4.8 debug build, 170 against 1455 and 305 against
1700). The numbers are `perf stat -e cycles:u` over a run of each mode less a run of the same lights
standing still, from `bench/project/light_bench.gd`, by hand, as it needs a window.

| Proc | Use |
|---|---|
| `lights_make(type, scenario, lights, instances)` | Fills `lights` with new directional, omni, spot or area lights, with the server's defaults (white, energy 1, range 1, and for an area light a 1 by 1 rectangle, normalized), and `instances` with an instance of each in `scenario`, at the identity transform. Any other type fails loudly. |
| `lights_free(lights, instances)` | Frees each instance, then each light. |
| `lights_set_colors(lights, colors)` | Each light's color. |
| `lights_set_params(lights, param, values)` | Each light's `param` (energy, range, spot angle, attenuation and the rest). |
| `lights_set_negatives(lights, negative)` | Whether each light takes its light away instead of adding it: a negative light of the same color and energy as a light beside it cancels it. |
| `lights_set_cull_masks(lights, masks)` | The render layers each light lights, one bit a layer: it lights an instance whose layers share a bit with the mask. Each starts on every layer. |
| `lights_set_distance_fades(lights, enabled, begins, shadows, lengths)` | Whether each omni or spot light fades with its distance from the camera: from `begins[i]` units out over `lengths[i]` more, and past them it is not drawn; its shadow fades from `shadows[i]` out over the same length. A directional light does not fade. |
| `lights_set_directional_sky_modes(lights, modes)` | What each directional light lights: the scene and the sky, the default; the scene only; or the sky only, drawn into sky shaders and lighting nothing. |
| `lights_set_area_sizes(lights, sizes)` | The width and height of each area light's rectangle, across its instance's X and Y; it shines along -Z. |
| `lights_set_area_normalize_energies(lights, normalize)` | Whether each area light divides its energy by its rectangle's area, so a larger one gives out no more light than a smaller one of the same energy. Each starts normalized. |
| `lights_set_shadows(lights, enabled)` | Whether each light casts shadows. Each starts without. A bare omni light starts in dual paraboloid shadow mode, which the Compatibility renderer does not draw and logs an error for every frame; set it to cube, as an OmniLight3D node starts. |
| `lights_set_shadow_caster_masks(lights, masks)` | The render layers whose instances cast each light's shadows, one bit a layer. Each starts on every layer. |
| `lights_set_reverse_cull_faces(lights, reverse)` | Whether each light's shadows are cast by the faces turned away from it instead of by the faces that face it, the default. The Mobile renderer ignores it. |
| `lights_set_projectors(lights, textures)` | The texture each omni or spot light projects, tinting what it lights; a zero RID projects none. On Forward+ and Mobile a spot light's projector draws only while the light casts shadows; the Compatibility renderer ignores projectors. |
| `lights_set_omni_shadow_modes(lights, modes)` | How each omni light draws its shadows: into two paraboloids, split along the plane through the light across its Z axis, or into a cube. A bare omni light starts dual paraboloid. |
| `lights_set_directional_shadow_modes(lights, modes)` | How each directional light splits its shadow: one orthogonal map over the whole shadow distance, or 2 or 4 splits sharper near the camera. A bare directional light starts orthogonal, where a DirectionalLight3D node starts with 4 splits. |
| `lights_set_directional_blend_splits(lights, blend)` | Whether each directional light blends its shadow splits into each other instead of switching sharply. |
| `lights_set_bake_modes(lights, modes)` | Which global illumination takes in each light: none, static (bakes, and SDFGI as it voxelizes its cascades), or dynamic (SDFGI frame by frame). |
| `lights_set_max_sdfgi_cascades(lights, cascades)` | The last SDFGI cascade each light bounces into, counted from 0; each starts at 2. |

The lengths must match in every proc. The server has no call that takes many lights at once, so each
proc is one call per light; what it saves is the node's setters and transform notifications. The
server has no light getters, so `example/project/light_render_test.gd`, which build.sh runs per
rendering method in a window, reads back what the lights lit: five omni lights over a white plane,
colored red, green and blue, one set to energy 0 and one moved away, each checked at its pixel. A
node light beside them proves the readback works; where it reads nothing, as on Compatibility, the
test reports SKIP. This test and every other readback render test below print their verdict through
`example/project/render_verdict.gd`, which also fails the test when the window drew fewer than half
the frames the scene tree processed. A minimized window, or one whose display has gone to sleep,
keeps processing frames without drawing them, and its readback is a stale frame that could fail or
pass the checks on its own. `example/project/area_light_render_test.gd` looks down on white floors,
each lit by one area light alone through render layers: a bare one at the defaults must light its
floor as an AreaLight3D node does, a 4 by 4 one not normalized must light more near the floor's
edge, and a normalized 4 by 4 one less in the middle than that. Every renderer draws area lights;
the server gives GDExtension no call to set an area light's texture.

The same file makes and drives bare canvas lights, the 2D kind, with no PointLight2D or
DirectionalLight2D node. A canvas light needs no instance: it stands where its own transform puts
it, on the canvas it is attached to. Moving each point light and setting its energy every frame
costs, on 4.7-stable, about 80 cycles a light against 1200 for PointLight2D nodes driven from
GDScript at 1000 lights, and 120 against 1950 at 10000 (on the 4.8 debug build, 80 against 1150 and
25 against 1300). The numbers come from the `2d` modes of the same bench, two runs each, every light
lighting a small white texture over a white rectangle.

| Proc | Use |
|---|---|
| `canvas_lights_make(mode, canvas, texture, lights)` | Fills `lights` with new point or directional canvas lights attached to `canvas`, at the identity transform, with the server's defaults (white, energy 1, texture scale 1). A point light lights only where `texture` covers; pass a zero RID for a directional light. |
| `canvas_lights_free(lights)` | Detaches each light from its canvas, then frees it: freeing an attached directional canvas light leaves it on the canvas's list of directional lights, which the next frame reads. |
| `canvas_lights_set_transforms(lights, ts)` | Where each light stands on its canvas. |
| `canvas_lights_set_colors(lights, colors)` | Each light's color. |
| `canvas_lights_set_energies(lights, energies)` | Each light's energy. |
| `canvas_lights_set_texture_scales(lights, scales)` | How far each point light's texture reaches, as a multiple of its pixel size. |
| `canvas_lights_set_enabled(lights, enabled)` | Whether each light shines. |

`example/project/canvas_light_render_test.gd` reads back what these lit, as the 3D test does: five
point lights over a white rectangle that a CanvasModulate turns black, colored red, green and blue,
one set to energy 0 and one turned off, each checked at its center, with one pixel past the first
light's reach that must stay black. A PointLight2D node beside them proves the readback works.

Bare canvas light occluders cast shadows from those lights with no LightOccluder2D node: each
occluder casts an occluder polygon, which many can share, where it stands on its canvas, for each
light with shadows on. Moving each occluder every frame costs, on 4.7-stable, about 10 ns an
occluder against 205 for LightOccluder2D nodes moved from GDScript at 1000 occluders, and 9.5
against 240 at 10000 (on the 4.8 debug build, 10 against 175 and 8.5 against 235). The shadow
redraw costs far more than the moves and varies between runs, so `bench/project/occluder_bench.gd`
times the moves alone, two runs each, under four shadowed lights.

| Proc | Use |
|---|---|
| `canvas_lights_set_shadows_enabled(lights, enabled)` | Whether each light casts shadows from the occluders on its canvas. |
| `canvas_occluder_polygon_make(shape, closed, cull)` | Makes one occluder polygon of `shape`'s points, closed back to the first when `closed`, `cull` picking which sides cast shadows. Free it with `rendering_server_free_rid` once no occluder uses it. |
| `canvas_occluders_make(canvas, polygon, occluders)` | Fills `occluders` with new occluders attached to `canvas`, each casting `polygon` at the identity transform. |
| `canvas_occluders_free(occluders)` | Frees each occluder, leaving its polygon. |
| `canvas_occluders_set_transforms(occluders, ts)` | Where each occluder stands on its canvas. |
| `canvas_occluders_set_polygons(occluders, polygons)` | The polygon each occluder casts. |
| `canvas_occluders_set_enabled(occluders, enabled)` | Whether each occluder casts. |

`example/project/canvas_occluder_render_test.gd` reads back the shadows: three red point lights
with an occluder bar beside each, which must shadow the rectangle behind it only where the bar is
on and its light has shadows on, while the side away from each bar stays lit. A PointLight2D node
beside them proves the readback works.

`example/project/light_kinds_render_test.gd` reads back the other kinds, each in a view of its
own: a red spot light pointing down must light the plane below it and not 2.5 units aside, and a
green one pointing up must leave the plane black; a blue directional light shining down must light
the plane blue and a red one shining up not at all; and a red directional canvas light must light
the rectangle red while a green one, turned off, adds nothing.

`example/project/light_looks_render_test.gd` reads back a white plane under omni lights seen from
above: a white one with a negative green one of the same energy beside it must light it magenta; a
red one on no render layer, and a red one fading from 2 units off the camera over 1 more, about 12
units off it, must leave it black. In a view of its own, a blue directional light shining down that
lights the sky only must leave the plane black.

`example/project/light_shadows_render_test.gd` reads back a white plane under omni lights in cube
shadow mode, over occluders drawn into shadows only: one casting shadows over a box must leave it
black; one casting only from layer 2, over a box on layer 1, must light it; one casting from faces
turned away from it, over a one-sided plane facing it, must light it, except on Mobile; one
projecting a green texture must light it green, except on Compatibility. In views of their own, an
omni light casting in cube mode past a pole must cast one unbroken shadow where dual paraboloid
mode splits it, and a directional light in 2 splits and one in 4 must shade the plane behind a
pole 0.5 units across that the orthogonal mode is too coarse to see. Blending the splits shows
nowhere a readback can tell, so `lights_set_directional_blend_splits` goes unchecked.

`example/project/light_gi_render_test.gd` reads back, on Forward+ only, a white ceiling that only
light bounced through SDFGI off a box below reaches: a spot light taking no global illumination
must leave it black, and so must one bouncing into cascade 0 only. One taking only static global
illumination, turned off once the bounce settles, must keep it lit, while a dynamic control light
turned off with it fades to black.

## Server lightmaps

`godot/lightmaps.odin` makes bare RenderingServer lightmaps over slices: one lightmap RID and one
instance RID per baked lightmap, with no LightmapGI node, and points geometry instances at them. A
geometry instance shows a lightmap only through `instances_set_lightmaps`, which names the
lightmap's instance, the part of its texture the geometry's UV2 spans, and the layer it reads. Static
geometry needs no probe bounds or probe data; those light dynamic objects: geometry instances with
dynamic GI on and no lightmap of their own. Such an instance whose box stands in a lightmap's probe
bounds takes, as its ambient light, the light the probes hold at its box's middle; under several, it
blends them, or takes an interior one's alone.

| Proc | Use |
|---|---|
| `lightmaps_make(scenario, lightmaps, instances)` | Fills `lightmaps` with new lightmaps, with no textures, and `instances` with an instance of each in `scenario`. |
| `lightmaps_free(lightmaps, instances)` | Frees each instance, then each lightmap. |
| `lightmaps_set_textures(lightmaps, textures, uses_sh)` | The Texture2DArray each lightmap holds, one layer per slice, or four layers to a slice of spherical harmonics when `uses_sh`. |
| `lightmaps_set_baked_exposure_normalizations(lightmaps, exposures)` | The exposure each lightmap was baked at: where the world's camera attributes set an exposure, the lightmap's light scales by that over this. Without camera attributes it changes nothing. |
| `lightmaps_set_probe_capture_data(lightmaps, points, point_sh, tetrahedra, bsp_tree)` | Gives every lightmap the same probe data, as LightmapGIData holds it: the points, 9 spherical harmonics colors a point, the tetrahedra they make, 4 point indices each, and the `LightmapProbeBSPNode` tree that finds a spot's tetrahedron; a sub-slice takes data of its own. |
| `lightmaps_set_probe_bounds(lightmaps, bounds)` | The box each lightmap's probes cover; a new lightmap's is empty, so lights no dynamic geometry. |
| `lightmaps_set_probe_interiors(lightmaps, interiors)` | Whether each lightmap is indoors: a dynamic instance under an interior lightmap takes its light alone, not blended with exterior ones. |
| `instances_set_lightmaps(instances, lightmaps, uv_scales, slices)` | Points each geometry instance at a lightmap's instance, reading the `uv_scales[i]` part of its texture, in 0 to 1, over UV2 0 to 1, from layer `slices[i]`. A zero RID takes it off its lightmap. |

The lengths must match in every proc. `example/project/lightmap_render_test.gd`, which build.sh runs
per rendering method in a window, reads back white planes with UV2 under no light, lit only by a
lightmap whose layer 0 is red on its left half and green on its right, and whose layer 1 is blue: a
plane reading all of layer 0 must show both colors, one reading its left half only red, and one on
layer 1 blue. In a view of its own with camera attributes, a plane reading a lightmap baked at
exposure 2 must show its red dimmed. An unshaded node-drawn plane proves the readback works.

A `LightmapProbeBSPNode` is a plane, normal then distance, and the nodes a point over it and under
it go to; a leaf is `-(t + 1)` for tetrahedron `t`, or `LIGHTMAP_PROBE_BSP_EMPTY_LEAF`.
`lightmaps_set_probe_capture_data` builds the packed arrays once for the whole slice; the server's
probe update speed is one setting for every lightmap, so no proc sets it.
`example/project/lightmap_probe_render_test.gd`, which build.sh runs per rendering method in a
window, reads back white boxes with dynamic GI under no light, lit only by probes: a box under one
red lightmap's probe bounds must show red, one under none nothing, one under a red and an interior
blue lightmap blue alone, and one under a red and an exterior blue lightmap both.

## Server reflection probes

`godot/reflection_probes.odin` makes bare RenderingServer reflection probes over slices: one probe
RID and one instance RID per probe, with no ReflectionProbe node. A probe's look belongs to the
probe; where it stands belongs to its instance, which `instances_set_transforms` moves. The Mobile
renderer reflects at most 8 probes on one geometry instance and drops the rest. The Compatibility
renderer draws no reflection probes. There is no bulk `reflection_probe_set_resolution`: the server
ignores it, since every probe takes its resolution from the reflection atlas.

| Proc | Does |
|---|---|
| `reflection_probes_make(scenario, probes, instances)` | Fills `probes` with new probes, with the server's defaults (a 20 by 20 by 20 box, updated once), and `instances` with an instance of each in `scenario`. |
| `reflection_probes_free(probes, instances)` | Frees each instance, then each probe. |
| `reflection_probes_set_update_modes(probes, modes)` | Whether each probe captures once or every frame. |
| `reflection_probes_set_intensities(probes, intensities)` | How strongly each probe's reflection shows, 0 to 1. |
| `reflection_probes_set_blend_distances(probes, distances)` | How far in from each box's faces its reflection fades out. |
| `reflection_probes_set_ambient_modes(probes, modes)` | Where each probe's ambient light comes from: none, the environment or its own color. |
| `reflection_probes_set_ambient_colors(probes, colors)` | Each probe's ambient color, for the color ambient mode. |
| `reflection_probes_set_ambient_energies(probes, energies)` | How bright each probe's ambient color shines. |
| `reflection_probes_set_max_distances(probes, distances)` | How far each probe captures; it always reaches its box faces, so this only reaches past them. |
| `reflection_probes_set_sizes(probes, sizes)` | Each probe's box, full width, height and depth; only geometry inside it reflects the probe. |
| `reflection_probes_set_origin_offsets(probes, offsets)` | Where each probe captures from, off its instance's origin; the box stays put. |
| `reflection_probes_set_as_interiors(probes, interiors)` | Whether each probe is indoors, capturing no sky or background. |
| `reflection_probes_set_box_projections(probes, enabled)` | Whether each probe projects its reflection onto its box. |
| `reflection_probes_set_shadows(probes, enabled)` | Whether each probe's capture draws shadows. |
| `reflection_probes_set_cull_masks(probes, masks)` | The render layers each probe captures. |
| `reflection_probes_set_reflection_masks(probes, masks)` | The render layers each probe lends its reflection to. |
| `reflection_probes_set_mesh_lod_thresholds(probes, thresholds)` | How coarse a mesh LOD each probe's capture may draw, in pixels. |

The lengths must match in every proc. `example/project/reflection_probe_render_test.gd`, which
build.sh runs per rendering method in a window, reads back 3 by 3 planes, one under each probe, most
of them mirrors under a red ceiling. It checks each setter by what the mirror shows: full red from
the plain probe and a dimmer red at intensity 0.25; black from a probe that captures no ceiling
layer, lends to no layer, sits in a box that misses its plane or captures from above its ceiling;
red past a short box only with max distance 10; a dimmer edge with blend distance 3; red on one side
only with box projection; blue ambient on rough planes, dimmer at energy 0.25; the old color from a
probe that updates once and the new one from a probe that updates always after the ceiling changes;
no background from an interior probe; the background through a ceiling whose coarse LOD is empty at
LOD threshold 1e6; and a dark ceiling, shadowed by the mirror, only from the probe that captures
shadows. A ReflectionProbe node proves probes draw and the readback works; without it the test
prints SKIP, which build.sh takes only from the Compatibility renderer. Reflection probes on
4.7-stable leak 7 Texture RIDs per view at exit (engine issue #122461); build.sh drops that one
warning on 4.7-stable alone.

## Server voxel GI

`godot/voxel_gis.odin` makes bare RenderingServer voxel GIs over slices: one voxel GI RID and one
instance RID per voxel GI, with no VoxelGI node. A voxel GI's data and look belong to the voxel GI;
where it stands belongs to its instance, which `instances_set_transforms` moves. Only the Forward+
renderer draws voxel GI, only through a perspective camera, and at most 8 voxel GIs in a view; it
drops the rest. Only a VoxelGI node bakes: copy its VoxelGIData through the server's
`voxel_gi_get_*` getters into `voxel_gis_allocate_data`.

| Proc | Does |
|---|---|
| `voxel_gis_make(scenario, gis, instances)` | Fills `gis` with new voxel GIs, with no data and the server's defaults (dynamic range 2, energy 1, propagation 0.5, bias 1.4, normal bias 0, baked exposure 1, not interior, two bounces), and `instances` with an instance of each in `scenario`. |
| `voxel_gis_free(gis, instances)` | Frees each instance, then each voxel GI. |
| `voxel_gis_allocate_data(gis, to_cell_xform, bounds, octree_size, octree_cells, data_cells, distance_field, level_counts)` | Gives every voxel GI the same baked data, as VoxelGIData's `allocate`; a sub-slice takes data of its own. |
| `voxel_gis_set_dynamic_ranges(gis, ranges)` | The brightest light each holds. |
| `voxel_gis_set_propagations(gis, amounts)` | How far each one's light spreads from cell to cell, 0 to 1. |
| `voxel_gis_set_energies(gis, energies)` | How bright each one's light shines. |
| `voxel_gis_set_baked_exposure_normalizations(gis, exposures)` | The camera exposure each was baked at; it shows only through a camera with attributes, the lower the brighter. |
| `voxel_gis_set_biases(gis, biases)` | How far, in cells, each one's lookups start off the surface. |
| `voxel_gis_set_normal_biases(gis, biases)` | How far, in cells, each one's lookups start out along the normal. |
| `voxel_gis_set_interiors(gis, interiors)` | Whether each is indoors, not blending into the ambient light. |
| `voxel_gis_set_use_two_bounces(gis, enabled)` | Whether each bounces its light twice. |

The lengths must match in every proc; `octree_cells` must hold whole 32-byte cells and
`data_cells` 16 bytes for each. `voxel_gis_allocate_data` builds the packed arrays once for the
whole slice. There is no bulk `voxel_gi_set_quality`: the server's quality is one setting for every
voxel GI. `example/project/voxel_gi_render_test.gd`, which build.sh runs per rendering method in a
window, looks down through two views, since one draws at most 8, on ten cells, each a white floor
beside a red wall a sideways sun lights, so a floor shows only the red its voxel GI bounces. A
VoxelGI node bakes one cell; Bag copies its data into a bare voxel GI in each other cell. The one
at the node's defaults must light its floor as the node does; lower energy, dynamic range and
propagation, higher biases and one bounce must each light it less near the wall; interior and a
lower baked exposure must light it more. Without the node's light the test prints SKIP, which
build.sh takes only from the Mobile and Compatibility renderers.
