// Bulk work on bare RenderingServer decals: one decal RID and one instance RID per decal, with no
// Decal node, made, given their textures, sized, tinted, faded and freed over slices. A decal's look
// (size, textures, tint, fades) belongs to the decal; where it stands belongs to its instance, which
// `instances_set_transforms` (instances.odin) moves. A decal projects along its instance's -Y onto
// whatever geometry its box holds.
//
// The Mobile renderer draws at most 8 decals on one geometry instance and drops the rest; Forward+
// has no such limit. The Compatibility renderer on 4.7-stable draws no decals at all.
package godot

// Fills `decals` with new decals, each with the server's defaults (a 2 by 2 by 2 box, no textures,
// white tint, albedo mix 1, fades 0.3 above and below), and `instances` with an instance of each
// in `scenario` (a World3D's `scenario`), at the identity transform, decal `i` in instance `i`. The
// lengths must match. Free with `decals_free`.
decals_make :: proc "contextless" (scenario: RID, decals, instances: []RID) {
	assert_contextless(len(decals) == len(instances), "decals_make: lengths differ")
	rs := rendering_server_singleton()
	for &d, i in decals {
		d = rendering_server_decal_create(rs)
		instances[i] = rendering_server_instance_create2(rs, d, scenario)
	}
}

// Frees each instance, then each decal. The lengths must match.
decals_free :: proc "contextless" (decals, instances: []RID) {
	assert_contextless(len(decals) == len(instances), "decals_free: lengths differ")
	rs := rendering_server_singleton()
	for r in instances { rendering_server_free_rid(rs, r) }
	for r in decals { rendering_server_free_rid(rs, r) }
}

// Each procedure below takes a slice of decals and a slice of values of the same length, the value
// at `i` for the decal at `i`. Sub-slices of both serve for a range of decals.

// Each decal's box, full width, height and depth, as Decal's `size`. The decal projects down its
// height.
decals_set_sizes :: proc "contextless" (decals: []RID, sizes: []Vector3) {
	assert_contextless(len(decals) == len(sizes), "decals_set_sizes: lengths differ")
	rs := rendering_server_singleton()
	for d, i in decals { rendering_server_decal_set_size(rs, d, sizes[i]) }
}

// Each decal's texture of `type`, albedo, normal, ORM or emission: a Texture2D's RID, or an empty
// RID for none. A decal with no albedo texture draws no albedo.
decals_set_textures :: proc "contextless" (type: RenderingServer_DecalTexture, decals, textures: []RID) {
	assert_contextless(len(decals) == len(textures), "decals_set_textures: lengths differ")
	assert_contextless(type < .DECAL_TEXTURE_MAX, "decals_set_textures: the type is not a texture")
	rs := rendering_server_singleton()
	for d, i in decals { rendering_server_decal_set_texture(rs, d, type, textures[i]) }
}

// How bright each decal's emission texture shines, as Decal's `emission_energy`.
decals_set_emission_energies :: proc "contextless" (decals: []RID, energies: []f32) {
	assert_contextless(len(decals) == len(energies), "decals_set_emission_energies: lengths differ")
	rs := rendering_server_singleton()
	for d, i in decals { rendering_server_decal_set_emission_energy(rs, d, f64(energies[i])) }
}

// How much of each decal's albedo covers what it lands on, 0 to 1, as Decal's `albedo_mix`: at 0
// the albedo is gone while the normal and ORM textures still apply.
decals_set_albedo_mixes :: proc "contextless" (decals: []RID, mixes: []f32) {
	assert_contextless(len(decals) == len(mixes), "decals_set_albedo_mixes: lengths differ")
	rs := rendering_server_singleton()
	for d, i in decals { rendering_server_decal_set_albedo_mix(rs, d, f64(mixes[i])) }
}

// The tint each decal's albedo and emission are multiplied by, as Decal's `modulate`.
decals_set_modulates :: proc "contextless" (decals: []RID, colors: []Color) {
	assert_contextless(len(decals) == len(colors), "decals_set_modulates: lengths differ")
	rs := rendering_server_singleton()
	for d, i in decals { rendering_server_decal_set_modulate(rs, d, colors[i]) }
}

// The render layers each decal lands on, as Decal's `cull_mask`: geometry on none of them shows
// no decal.
decals_set_cull_masks :: proc "contextless" (decals: []RID, masks: []u32) {
	assert_contextless(len(decals) == len(masks), "decals_set_cull_masks: lengths differ")
	rs := rendering_server_singleton()
	for d, i in decals { rendering_server_decal_set_cull_mask(rs, d, i64(masks[i])) }
}

// Whether each decal fades with its distance from the camera, as Decal's `distance_fade_enabled`:
// it starts fading at `begins[i]` and is gone `lengths[i]` past that.
decals_set_distance_fades :: proc "contextless" (decals: []RID, enabled: []bool, begins, lengths: []f32) {
	assert_contextless(len(decals) == len(enabled) && len(enabled) == len(begins) && len(begins) == len(lengths), "decals_set_distance_fades: lengths differ")
	rs := rendering_server_singleton()
	for d, i in decals { rendering_server_decal_set_distance_fade(rs, d, enabled[i], f64(begins[i]), f64(lengths[i])) }
}

// How each decal fades toward the top and bottom of its box, as Decal's `upper_fade` and
// `lower_fade`: the higher, the sooner it fades away from the box's middle; 0 draws it at full
// strength to the box's edge.
decals_set_fades :: proc "contextless" (decals: []RID, aboves, belows: []f32) {
	assert_contextless(len(decals) == len(aboves) && len(aboves) == len(belows), "decals_set_fades: lengths differ")
	rs := rendering_server_singleton()
	for d, i in decals { rendering_server_decal_set_fade(rs, d, f64(aboves[i]), f64(belows[i])) }
}

// How each decal fades on surfaces that turn away from its projection, 0 to 1, as Decal's
// `normal_fade`: at 0 it draws on every surface its box holds; near 1 only on surfaces that face it
// head on.
decals_set_normal_fades :: proc "contextless" (decals: []RID, fades: []f32) {
	assert_contextless(len(decals) == len(fades), "decals_set_normal_fades: lengths differ")
	rs := rendering_server_singleton()
	for d, i in decals { rendering_server_decal_set_normal_fade(rs, d, f64(fades[i])) }
}
