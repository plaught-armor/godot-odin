// Bulk work on bare RenderingServer lightmaps: one lightmap RID and one instance RID per baked
// lightmap, with no LightmapGI node, made, given their textures and freed over slices, and the
// geometry instances that read them. A lightmap shows on a geometry instance only through
// `instances_set_lightmaps`, which names the lightmap's instance, the part of the texture the
// geometry's UV2 spans, and the texture layer it reads. A lightmap needs no probe bounds or probe
// data to light static geometry: those light dynamic objects, which these procs leave alone.
package godot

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
