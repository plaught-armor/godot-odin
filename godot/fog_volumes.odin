// Bulk work on bare RenderingServer fog volumes: one fog volume RID and one instance RID per volume,
// with no FogVolume node, made, shaped, sized, given their materials and freed over slices. A
// volume's look (shape, size, material) belongs to the volume; where it stands belongs to its
// instance, which `instances_set_transforms` (instances.odin) moves.
//
// Fog volumes draw only in the volumetric fog of the Forward+ renderer, and only in a view whose
// environment has volumetric fog on. The Mobile and Compatibility renderers draw none.
package godot

// Fills `volumes` with new fog volumes, each with the server's defaults (a 2 by 2 by 2 box, the
// default fog material: density 1, white albedo, no emission), and `instances` with an instance of
// each in `scenario` (a World3D's `scenario`), at the identity transform, volume `i` in instance
// `i`. The lengths must match. Free with `fog_volumes_free`.
fog_volumes_make :: proc "contextless" (scenario: RID, volumes, instances: []RID) {
	assert_contextless(len(volumes) == len(instances), "fog_volumes_make: lengths differ")
	rs := rendering_server_singleton()
	for &v, i in volumes {
		v = rendering_server_fog_volume_create(rs)
		instances[i] = rendering_server_instance_create2(rs, v, scenario)
	}
}

// Frees each instance, then each fog volume. The lengths must match.
fog_volumes_free :: proc "contextless" (volumes, instances: []RID) {
	assert_contextless(len(volumes) == len(instances), "fog_volumes_free: lengths differ")
	rs := rendering_server_singleton()
	for r in instances { rendering_server_free_rid(rs, r) }
	for r in volumes { rendering_server_free_rid(rs, r) }
}

// Each procedure below takes a slice of fog volumes and a slice of values of the same length, the
// value at `i` for the volume at `i`. Sub-slices of both serve for a range of volumes.

// Each volume's shape, as FogVolume's `shape`: an ellipsoid, cone or cylinder fitting its box, the
// box itself, or the whole world, which ignores the size.
fog_volumes_set_shapes :: proc "contextless" (volumes: []RID, shapes: []RenderingServer_FogVolumeShape) {
	assert_contextless(len(volumes) == len(shapes), "fog_volumes_set_shapes: lengths differ")
	rs := rendering_server_singleton()
	for v, i in volumes { rendering_server_fog_volume_set_shape(rs, v, shapes[i]) }
}

// Each volume's box, full width, height and depth around its instance's origin, as FogVolume's
// `size`.
fog_volumes_set_sizes :: proc "contextless" (volumes: []RID, sizes: []Vector3) {
	assert_contextless(len(volumes) == len(sizes), "fog_volumes_set_sizes: lengths differ")
	rs := rendering_server_singleton()
	for v, i in volumes { rendering_server_fog_volume_set_size(rs, v, sizes[i]) }
}

// Each volume's material, as FogVolume's `material`: a FogMaterial's or fog ShaderMaterial's RID,
// or an empty RID for the default fog material.
fog_volumes_set_materials :: proc "contextless" (volumes, materials: []RID) {
	assert_contextless(len(volumes) == len(materials), "fog_volumes_set_materials: lengths differ")
	rs := rendering_server_singleton()
	for v, i in volumes { rendering_server_fog_volume_set_material(rs, v, materials[i]) }
}
