// Bulk work on bare RenderingServer voxel GIs: one voxel GI RID and one instance RID per voxel GI,
// with no VoxelGI node, made, given baked data, tuned and freed over slices. A voxel GI's data and
// look (energy, propagation, biases, interior, bounces) belong to the voxel GI; where it stands
// belongs to its instance, which `instances_set_transforms` (instances.odin) moves. A voxel GI
// lends the geometry inside its box the light its voxels hold, bounced off what it baked.
//
// Only the Forward+ renderer draws voxel GI, and only through a perspective camera: an orthogonal
// camera shows none. It draws at most 8 voxel GIs in a view and drops the rest. The data comes
// from a bake, which only a VoxelGI node makes: copy it from the node's VoxelGIData through the
// server's `voxel_gi_get_*` getters into `voxel_gis_allocate_data`.
//
// There is no bulk `voxel_gi_set_quality`: the server's quality is one setting for every voxel GI.
package godot

// Fills `gis` with new voxel GIs, each with no data, so lighting nothing, and the server's defaults
// (dynamic range 2, energy 1, propagation 0.5, bias 1.4, normal bias 0, baked exposure 1, not
// interior, two bounces), and `instances` with an instance of each in `scenario` (a World3D's
// `scenario`), at the identity transform, voxel GI `i` in instance `i`. The lengths must match.
// Give them data with `voxel_gis_allocate_data`. Free with `voxel_gis_free`.
voxel_gis_make :: proc "contextless" (scenario: RID, gis, instances: []RID) {
	assert_contextless(len(gis) == len(instances), "voxel_gis_make: lengths differ")
	rs := rendering_server_singleton()
	for &g, i in gis {
		g = rendering_server_voxel_gi_create(rs)
		instances[i] = rendering_server_instance_create2(rs, g, scenario)
	}
}

// Frees each instance, then each voxel GI. The lengths must match.
voxel_gis_free :: proc "contextless" (gis, instances: []RID) {
	assert_contextless(len(gis) == len(instances), "voxel_gis_free: lengths differ")
	rs := rendering_server_singleton()
	for r in instances { rendering_server_free_rid(rs, r) }
	for r in gis { rendering_server_free_rid(rs, r) }
}

// Gives every voxel GI in `gis` the same baked data, as VoxelGIData's `allocate`: `bounds` is the
// box it covers in the voxel GI's own space, `to_cell_xform` maps that space to cells, and the rest
// is the octree as a bake leaves it, 32 bytes an octree cell and 16 bytes of light data a cell.
// The server keeps a copy for each, so the slices may go once this returns; a sub-slice of `gis`
// takes data of its own. Allocating anew drops the light a voxel GI held.
voxel_gis_allocate_data :: proc "contextless" (gis: []RID, to_cell_xform: Transform3D, bounds: AABB, octree_size: Vector3i, octree_cells, data_cells, distance_field: []u8, level_counts: []i32) {
	assert_contextless(len(octree_cells) % 32 == 0, "voxel_gis_allocate_data: the octree cells are not whole")
	assert_contextless(len(data_cells) == len(octree_cells) / 32 * 16, "voxel_gis_allocate_data: the data cells do not match the octree cells")
	rs := rendering_server_singleton()
	octree := packed_of_byte(octree_cells)
	data := packed_of_byte(data_cells)
	field := packed_of_byte(distance_field)
	levels := packed_of_int32(level_counts)
	for g in gis { rendering_server_voxel_gi_allocate_data(rs, g, to_cell_xform, bounds, octree_size, octree, data, field, levels) }
	packed_int32_array_destroy(&levels)
	packed_byte_array_destroy(&field)
	packed_byte_array_destroy(&data)
	packed_byte_array_destroy(&octree)
}

// Each procedure below takes a slice of voxel GIs and a slice of values of the same length, the
// value at `i` for the voxel GI at `i`. Sub-slices of both serve for a range of voxel GIs.

// The brightest light each voxel GI holds, as VoxelGIData's `dynamic_range`: light above it clips,
// and the higher it is, the coarser the steps below it.
voxel_gis_set_dynamic_ranges :: proc "contextless" (gis: []RID, ranges: []f32) {
	assert_contextless(len(gis) == len(ranges), "voxel_gis_set_dynamic_ranges: lengths differ")
	rs := rendering_server_singleton()
	for g, i in gis { rendering_server_voxel_gi_set_dynamic_range(rs, g, f64(ranges[i])) }
}

// How far each voxel GI's light spreads from cell to cell, 0 to 1, as VoxelGIData's `propagation`.
voxel_gis_set_propagations :: proc "contextless" (gis: []RID, amounts: []f32) {
	assert_contextless(len(gis) == len(amounts), "voxel_gis_set_propagations: lengths differ")
	rs := rendering_server_singleton()
	for g, i in gis { rendering_server_voxel_gi_set_propagation(rs, g, f64(amounts[i])) }
}

// How bright each voxel GI's light shines on what it lights, as VoxelGIData's `energy`.
voxel_gis_set_energies :: proc "contextless" (gis: []RID, energies: []f32) {
	assert_contextless(len(gis) == len(energies), "voxel_gis_set_energies: lengths differ")
	rs := rendering_server_singleton()
	for g, i in gis { rendering_server_voxel_gi_set_energy(rs, g, f64(energies[i])) }
}

// The camera exposure each voxel GI was baked at, as a VoxelGI node sets it from its
// `camera_attributes`. It only shows through a camera with attributes, whose exposure it divides:
// the lower, the brighter.
voxel_gis_set_baked_exposure_normalizations :: proc "contextless" (gis: []RID, exposures: []f32) {
	assert_contextless(len(gis) == len(exposures), "voxel_gis_set_baked_exposure_normalizations: lengths differ")
	rs := rendering_server_singleton()
	for g, i in gis { rendering_server_voxel_gi_set_baked_exposure_normalization(rs, g, f64(exposures[i])) }
}

// How far, in cells, each voxel GI's lookups start off the surface they light, as VoxelGIData's
// `bias`: higher hides self-lit speckle and dims the light close in.
voxel_gis_set_biases :: proc "contextless" (gis: []RID, biases: []f32) {
	assert_contextless(len(gis) == len(biases), "voxel_gis_set_biases: lengths differ")
	rs := rendering_server_singleton()
	for g, i in gis { rendering_server_voxel_gi_set_bias(rs, g, f64(biases[i])) }
}

// How far, in cells, each voxel GI's lookups start out along the surface normal, as VoxelGIData's
// `normal_bias`.
voxel_gis_set_normal_biases :: proc "contextless" (gis: []RID, biases: []f32) {
	assert_contextless(len(gis) == len(biases), "voxel_gis_set_normal_biases: lengths differ")
	rs := rendering_server_singleton()
	for g, i in gis { rendering_server_voxel_gi_set_normal_bias(rs, g, f64(biases[i])) }
}

// Whether each voxel GI is indoors, as VoxelGIData's `interior`: an interior voxel GI does not blend
// into the environment's ambient light where its light runs out.
voxel_gis_set_interiors :: proc "contextless" (gis: []RID, interiors: []bool) {
	assert_contextless(len(gis) == len(interiors), "voxel_gis_set_interiors: lengths differ")
	rs := rendering_server_singleton()
	for g, i in gis { rendering_server_voxel_gi_set_interior(rs, g, interiors[i]) }
}

// Whether each voxel GI bounces its light twice, as VoxelGIData's `use_two_bounces`; once is
// darker and cheaper.
voxel_gis_set_use_two_bounces :: proc "contextless" (gis: []RID, enabled: []bool) {
	assert_contextless(len(gis) == len(enabled), "voxel_gis_set_use_two_bounces: lengths differ")
	rs := rendering_server_singleton()
	for g, i in gis { rendering_server_voxel_gi_set_use_two_bounces(rs, g, enabled[i]) }
}
