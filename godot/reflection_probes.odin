// Bulk work on bare RenderingServer reflection probes: one probe RID and one instance RID per probe,
// with no ReflectionProbe node, made, sized, tuned and freed over slices. A probe's look (box,
// intensity, ambient, masks, update mode) belongs to the probe; where it stands belongs to its
// instance, which `instances_set_transforms` (instances.odin) moves. A probe captures what lies
// around its capture point into a cubemap and lends it, as reflections, to the geometry its box
// holds.
//
// The Mobile renderer reflects at most 8 probes on one geometry instance and drops the rest;
// Forward+ has no such limit. On the Compatibility renderer of 4.9-dev a probe captures only in the
// root viewport and only when it updates once; elsewhere it reflects black.
//
// There is no bulk `reflection_probe_set_resolution`: the server ignores it, since every probe
// takes its resolution from the reflection atlas (the project setting
// rendering/reflections/reflection_atlas/reflection_size).
package godot

// Fills `probes` with new reflection probes, each with the server's defaults (a 20 by 20 by 20 box,
// updated once, intensity 1, blend distance 1, the environment's ambient light, all layers), and
// `instances` with an instance of each in `scenario` (a World3D's `scenario`), at the identity
// transform, probe `i` in instance `i`. The lengths must match. Free with `reflection_probes_free`.
reflection_probes_make :: proc "contextless" (scenario: RID, probes, instances: []RID) {
	assert_contextless(len(probes) == len(instances), "reflection_probes_make: lengths differ")
	rs := rendering_server_singleton()
	for &p, i in probes {
		p = rendering_server_reflection_probe_create(rs)
		instances[i] = rendering_server_instance_create2(rs, p, scenario)
	}
}

// Frees each instance, then each probe. The lengths must match.
reflection_probes_free :: proc "contextless" (probes, instances: []RID) {
	assert_contextless(len(probes) == len(instances), "reflection_probes_free: lengths differ")
	rs := rendering_server_singleton()
	for r in instances { rendering_server_free_rid(rs, r) }
	for r in probes { rendering_server_free_rid(rs, r) }
}

// Each procedure below takes a slice of probes and a slice of values of the same length, the value
// at `i` for the probe at `i`. Sub-slices of both serve for a range of probes.

// When each probe captures, as ReflectionProbe's `update_mode`: once, when it is made or changed,
// or again every frame, which shows moving things and costs a capture a frame.
reflection_probes_set_update_modes :: proc "contextless" (probes: []RID, modes: []RenderingServer_ReflectionProbeUpdateMode) {
	assert_contextless(len(probes) == len(modes), "reflection_probes_set_update_modes: lengths differ")
	rs := rendering_server_singleton()
	for p, i in probes { rendering_server_reflection_probe_set_update_mode(rs, p, modes[i]) }
}

// How strongly each probe's reflection shows, 0 to 1, as ReflectionProbe's `intensity`.
reflection_probes_set_intensities :: proc "contextless" (probes: []RID, intensities: []f32) {
	assert_contextless(len(probes) == len(intensities), "reflection_probes_set_intensities: lengths differ")
	rs := rendering_server_singleton()
	for p, i in probes { rendering_server_reflection_probe_set_intensity(rs, p, f64(intensities[i])) }
}

// How far in from each probe's box faces its reflection fades out, as ReflectionProbe's
// `blend_distance`. It changes nothing deeper in the box than that.
reflection_probes_set_blend_distances :: proc "contextless" (probes: []RID, distances: []f32) {
	assert_contextless(len(probes) == len(distances), "reflection_probes_set_blend_distances: lengths differ")
	rs := rendering_server_singleton()
	for p, i in probes { rendering_server_reflection_probe_set_blend_distance(rs, p, f64(distances[i])) }
}

// Where the ambient light each probe gives its box comes from, as ReflectionProbe's `ambient_mode`:
// none, the environment, or the probe's own color (`reflection_probes_set_ambient_colors`).
reflection_probes_set_ambient_modes :: proc "contextless" (probes: []RID, modes: []RenderingServer_ReflectionProbeAmbientMode) {
	assert_contextless(len(probes) == len(modes), "reflection_probes_set_ambient_modes: lengths differ")
	rs := rendering_server_singleton()
	for p, i in probes { rendering_server_reflection_probe_set_ambient_mode(rs, p, modes[i]) }
}

// Each probe's ambient color, as ReflectionProbe's `ambient_color`, used in the color ambient mode.
reflection_probes_set_ambient_colors :: proc "contextless" (probes: []RID, colors: []Color) {
	assert_contextless(len(probes) == len(colors), "reflection_probes_set_ambient_colors: lengths differ")
	rs := rendering_server_singleton()
	for p, i in probes { rendering_server_reflection_probe_set_ambient_color(rs, p, colors[i]) }
}

// How bright each probe's ambient color shines, as ReflectionProbe's `ambient_color_energy`.
reflection_probes_set_ambient_energies :: proc "contextless" (probes: []RID, energies: []f32) {
	assert_contextless(len(probes) == len(energies), "reflection_probes_set_ambient_energies: lengths differ")
	rs := rendering_server_singleton()
	for p, i in probes { rendering_server_reflection_probe_set_ambient_energy(rs, p, f64(energies[i])) }
}

// How far each probe captures, as ReflectionProbe's `max_distance`. The server always captures at
// least out to the box faces, so this only reaches past them; 0 keeps the box.
reflection_probes_set_max_distances :: proc "contextless" (probes: []RID, distances: []f32) {
	assert_contextless(len(probes) == len(distances), "reflection_probes_set_max_distances: lengths differ")
	rs := rendering_server_singleton()
	for p, i in probes { rendering_server_reflection_probe_set_max_distance(rs, p, f64(distances[i])) }
}

// Each probe's box, full width, height and depth around its instance's origin, as
// ReflectionProbe's `size`: only geometry inside it takes the probe's reflection.
reflection_probes_set_sizes :: proc "contextless" (probes: []RID, sizes: []Vector3) {
	assert_contextless(len(probes) == len(sizes), "reflection_probes_set_sizes: lengths differ")
	rs := rendering_server_singleton()
	for p, i in probes { rendering_server_reflection_probe_set_size(rs, p, sizes[i]) }
}

// Where each probe captures from, as an offset from its instance's origin, as ReflectionProbe's
// `origin_offset`. The box stays where it is.
reflection_probes_set_origin_offsets :: proc "contextless" (probes: []RID, offsets: []Vector3) {
	assert_contextless(len(probes) == len(offsets), "reflection_probes_set_origin_offsets: lengths differ")
	rs := rendering_server_singleton()
	for p, i in probes { rendering_server_reflection_probe_set_origin_offset(rs, p, offsets[i]) }
}

// Whether each probe is indoors, as ReflectionProbe's `interior`: an interior probe captures no sky
// or background.
reflection_probes_set_as_interiors :: proc "contextless" (probes: []RID, interiors: []bool) {
	assert_contextless(len(probes) == len(interiors), "reflection_probes_set_as_interiors: lengths differ")
	rs := rendering_server_singleton()
	for p, i in probes { rendering_server_reflection_probe_set_as_interior(rs, p, interiors[i]) }
}

// Whether each probe projects its reflection onto its box, as ReflectionProbe's `box_projection`,
// so what a surface reflects shifts with where on it the camera looks, as in a room.
reflection_probes_set_box_projections :: proc "contextless" (probes: []RID, enabled: []bool) {
	assert_contextless(len(probes) == len(enabled), "reflection_probes_set_box_projections: lengths differ")
	rs := rendering_server_singleton()
	for p, i in probes { rendering_server_reflection_probe_set_enable_box_projection(rs, p, enabled[i]) }
}

// Whether each probe's capture draws shadows, as ReflectionProbe's `enable_shadows`.
reflection_probes_set_shadows :: proc "contextless" (probes: []RID, enabled: []bool) {
	assert_contextless(len(probes) == len(enabled), "reflection_probes_set_shadows: lengths differ")
	rs := rendering_server_singleton()
	for p, i in probes { rendering_server_reflection_probe_set_enable_shadows(rs, p, enabled[i]) }
}

// The render layers each probe captures, as ReflectionProbe's `cull_mask`: geometry on none of
// them is left out of its reflection.
reflection_probes_set_cull_masks :: proc "contextless" (probes: []RID, masks: []u32) {
	assert_contextless(len(probes) == len(masks), "reflection_probes_set_cull_masks: lengths differ")
	rs := rendering_server_singleton()
	for p, i in probes { rendering_server_reflection_probe_set_cull_mask(rs, p, i64(masks[i])) }
}

// The render layers each probe lends its reflection to, as ReflectionProbe's `reflection_mask`:
// geometry on none of them reflects nothing from it.
reflection_probes_set_reflection_masks :: proc "contextless" (probes: []RID, masks: []u32) {
	assert_contextless(len(probes) == len(masks), "reflection_probes_set_reflection_masks: lengths differ")
	rs := rendering_server_singleton()
	for p, i in probes { rendering_server_reflection_probe_set_reflection_mask(rs, p, i64(masks[i])) }
}

// How coarse a mesh LOD each probe's capture may draw, in pixels, as ReflectionProbe's
// `mesh_lod_threshold`: the higher, the coarser; 0 draws full detail.
reflection_probes_set_mesh_lod_thresholds :: proc "contextless" (probes: []RID, thresholds: []f32) {
	assert_contextless(len(probes) == len(thresholds), "reflection_probes_set_mesh_lod_thresholds: lengths differ")
	rs := rendering_server_singleton()
	for p, i in probes { rendering_server_reflection_probe_set_mesh_lod_threshold(rs, p, f64(thresholds[i])) }
}
