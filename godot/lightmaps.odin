// Bulk work on bare RenderingServer lightmaps: one lightmap RID and one instance RID per baked
// lightmap, with no LightmapGI node, made, given their textures and freed over slices, and the
// geometry instances that read them. A lightmap shows on a geometry instance only through
// `instances_set_lightmaps`, which names the lightmap's instance, the part of the texture the
// geometry's UV2 spans, and the texture layer it reads. A lightmap needs no probe bounds or probe
// data to light static geometry: those light dynamic objects, geometry instances with dynamic GI on
// (GeometryInstance3D's `gi_mode` dynamic) and no lightmap of their own. Such an instance whose box
// stands in a lightmap's probe bounds takes, as its ambient light, the light the lightmap's probes
// hold at its box's middle; under several, it blends them, or takes an interior one's alone.
package godot

// A node of a lightmap's probe BSP tree, as LightmapGI bakes it and the server walks it: a point
// over `plane` (normal x, y, z, then distance) goes to `over`, any other to `under`. A node index
// is at least 0; a leaf is `-(t + 1)` for tetrahedron `t`, or `LIGHTMAP_PROBE_BSP_EMPTY_LEAF` for
// none. The walk starts at node 0, and a branch must lead to a later node.
LightmapProbeBSPNode :: struct {
	plane:       [4]f32,
	over, under: i32,
}
#assert(size_of(LightmapProbeBSPNode) == 24)

// The leaf of a probe BSP tree that lies in no tetrahedron: a point there takes no light.
LIGHTMAP_PROBE_BSP_EMPTY_LEAF :: min(i32)

// Fills `lightmaps` with new lightmaps, with no textures, and `instances` with an instance of each
// in `scenario` (a World3D's `scenario`), lightmap `i` in instance `i`. The lengths must match.
// Free with `lightmaps_free`.
lightmaps_make :: proc "contextless" (scenario: RID, lightmaps, instances: []RID) {
	assert_contextless(len(lightmaps) == len(instances), "lightmaps_make: lengths differ")
	rs := rendering_server_singleton()
	for &l, i in lightmaps {
		l = rendering_server_lightmap_create(rs)
		instances[i] = rendering_server_instance_create2(rs, l, scenario)
	}
}

// Frees each instance, then each lightmap. The lengths must match.
lightmaps_free :: proc "contextless" (lightmaps, instances: []RID) {
	assert_contextless(len(lightmaps) == len(instances), "lightmaps_free: lengths differ")
	rs := rendering_server_singleton()
	for r in instances { rendering_server_free_rid(rs, r) }
	for r in lightmaps { rendering_server_free_rid(rs, r) }
}

// Gives every lightmap in `lightmaps` the same probe data, as LightmapGIData holds it: the probe
// `points`, in the lightmap's own space; 9 spherical harmonics colors a point, in `point_sh`; the
// tetrahedra the points make, 4 point indices each; and the BSP tree that finds the tetrahedron a
// spot lies in. The server keeps a copy for each, so the slices may go once this returns; a
// sub-slice of `lightmaps` takes data of its own. No points clears the data.
lightmaps_set_probe_capture_data :: proc "contextless" (lightmaps: []RID, points: []Vector3, point_sh: []Color, tetrahedra: []i32, bsp_tree: []LightmapProbeBSPNode) {
	assert_contextless(len(point_sh) == len(points) * 9, "lightmaps_set_probe_capture_data: not 9 colors a point")
	assert_contextless(len(tetrahedra) % 4 == 0, "lightmaps_set_probe_capture_data: the tetrahedra are not whole")
	rs := rendering_server_singleton()
	pts := packed_of_vector3(points)
	sh := packed_of_color(point_sh)
	tets := packed_of_int32(tetrahedra)
	tree := packed_of_int32(([^]i32)(raw_data(bsp_tree))[:len(bsp_tree) * 6])
	for l in lightmaps { rendering_server_lightmap_set_probe_capture_data(rs, l, pts, sh, tets, tree) }
	packed_int32_array_destroy(&tree)
	packed_int32_array_destroy(&tets)
	packed_color_array_destroy(&sh)
	packed_vector3_array_destroy(&pts)
}

// Each procedure below takes a slice of lightmaps and a slice of values of the same length, the
// value at `i` for the lightmap at `i`. Sub-slices of both serve for a range of lightmaps.

// The baked light each lightmap holds: a Texture2DArray's RID, one layer per slice that geometry
// instances pick with `instances_set_lightmaps`. `uses_sh` says the layers hold spherical harmonics,
// four layers to a slice, as LightmapGI bakes with directional on; off, each layer is plain color.
lightmaps_set_textures :: proc "contextless" (lightmaps, textures: []RID, uses_sh: []bool) {
	assert_contextless(len(lightmaps) == len(textures), "lightmaps_set_textures: lengths differ")
	assert_contextless(len(lightmaps) == len(uses_sh), "lightmaps_set_textures: lengths differ")
	rs := rendering_server_singleton()
	for l, i in lightmaps { rendering_server_lightmap_set_textures(rs, l, textures[i], uses_sh[i]) }
}

// The exposure each lightmap was baked at, as LightmapGI keeps it: when the world's camera
// attributes set an exposure, the lightmap's light is scaled by that exposure over this one, so a
// lightmap baked at 2 under the default practical attributes draws dimmer. Without camera
// attributes it changes nothing.
lightmaps_set_baked_exposure_normalizations :: proc "contextless" (lightmaps: []RID, exposures: []f32) {
	assert_contextless(len(lightmaps) == len(exposures), "lightmaps_set_baked_exposure_normalizations: lengths differ")
	rs := rendering_server_singleton()
	for l, i in lightmaps { rendering_server_lightmap_set_baked_exposure_normalization(rs, l, f64(exposures[i])) }
}

// The box each lightmap's probes cover, in the lightmap's own space, as LightmapGIData's bounds:
// only a dynamic geometry instance whose box touches it takes the probes' light. A new lightmap's
// box is empty, so lights no dynamic geometry.
lightmaps_set_probe_bounds :: proc "contextless" (lightmaps: []RID, bounds: []AABB) {
	assert_contextless(len(lightmaps) == len(bounds), "lightmaps_set_probe_bounds: lengths differ")
	rs := rendering_server_singleton()
	for l, i in lightmaps { rendering_server_lightmap_set_probe_bounds(rs, l, bounds[i]) }
}

// Whether each lightmap is indoors, as LightmapGI's `interior`: a dynamic geometry instance under
// an interior lightmap's probes takes that lightmap's light alone, not blended with the exterior
// lightmaps' it stands under too.
lightmaps_set_probe_interiors :: proc "contextless" (lightmaps: []RID, interiors: []bool) {
	assert_contextless(len(lightmaps) == len(interiors), "lightmaps_set_probe_interiors: lengths differ")
	rs := rendering_server_singleton()
	for l, i in lightmaps { rendering_server_lightmap_set_probe_interior(rs, l, interiors[i]) }
}

// Points each geometry instance at a lightmap: `lightmaps[i]` is the lightmap's instance, from
// `lightmaps_make`, not the lightmap; `uv_scales[i]` the part of the lightmap texture, in 0 to 1,
// that the geometry's UV2 0 to 1 spans; `slices[i]` the texture layer it reads. An empty RID takes
// the instance off its lightmap. All four lengths must match.
instances_set_lightmaps :: proc "contextless" (instances, lightmaps: []RID, uv_scales: []Rect2, slices: []u32) {
	assert_contextless(len(instances) == len(lightmaps), "instances_set_lightmaps: lengths differ")
	assert_contextless(len(instances) == len(uv_scales), "instances_set_lightmaps: lengths differ")
	assert_contextless(len(instances) == len(slices), "instances_set_lightmaps: lengths differ")
	rs := rendering_server_singleton()
	for g, i in instances {
		rendering_server_instance_geometry_set_lightmap(rs, g, lightmaps[i], uv_scales[i], i64(slices[i]))
	}
}
