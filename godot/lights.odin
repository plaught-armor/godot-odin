// Bulk work on bare RenderingServer lights: one light RID and one instance RID per light, with no
// OmniLight3D, SpotLight3D or DirectionalLight3D node, or one canvas light RID per 2D light, made,
// recolored, re-powered and freed over slices, with the canvas light occluders that cast their
// shadows. A 3D light's look (color, energy, range, angles, shadow settings) belongs to the light;
// where it stands belongs to its instance, which `instances_set_transforms` (instances.odin) moves.
//
// The RenderingServer has no call that takes many lights at once, so each proc is one server call
// per light; what it saves is the node, whose every move or energy change goes through the node's
// own setters and transform notifications before the server hears of it. On 4.7-stable, moving a
// light and setting its energy each frame costs about 125 cycles a light here against 1515 for
// OmniLight3D nodes driven from GDScript at 1000 lights, and 320 against 1780 at 10000. Doing the
// same to bare canvas lights costs about 80 cycles a light against 1200 for PointLight2D nodes at
// 1000, and 120 against 1950 at 10000 (`bench/project/light_bench.gd`). Moving a bare canvas
// light occluder costs about 10 ns against 205 for a LightOccluder2D node at 1000 occluders, and
// 9.5 against 240 at 10000 (`bench/project/occluder_bench.gd`).
package godot

// Fills `lights` with new lights of `type`, directional, omni or spot, each with the server's
// defaults (white, energy 1, range 1), and `instances` with an instance of each in `scenario` (a
// World3D's `scenario`), at the identity transform, light `i` in instance `i`. The lengths must
// match. A light shines along its instance's -Z. Free with `lights_free`.
lights_make :: proc "contextless" (type: RenderingServer_LightType, scenario: RID, lights, instances: []RID) {
	assert_contextless(len(lights) == len(instances), "lights_make: lengths differ")
	rs := rendering_server_singleton()
	for &l, i in lights {
		#partial switch type {
		case .LIGHT_DIRECTIONAL: l = rendering_server_directional_light_create(rs)
		case .LIGHT_OMNI:        l = rendering_server_omni_light_create(rs)
		case .LIGHT_SPOT:        l = rendering_server_spot_light_create(rs)
		case:                    fail("odin: lights_make", "the type is not a directional, omni or spot light")
		}
		instances[i] = rendering_server_instance_create2(rs, l, scenario)
	}
}

// Frees each instance, then each light. The lengths must match.
lights_free :: proc "contextless" (lights, instances: []RID) {
	assert_contextless(len(lights) == len(instances), "lights_free: lengths differ")
	rs := rendering_server_singleton()
	for r in instances { rendering_server_free_rid(rs, r) }
	for r in lights { rendering_server_free_rid(rs, r) }
}

// Each procedure below takes a slice of lights and a slice of values of the same length, the value
// at `i` for the light at `i`. Sub-slices of both serve for a range of lights.

lights_set_colors :: proc "contextless" (lights: []RID, colors: []Color) {
	assert_contextless(len(lights) == len(colors), "lights_set_colors: lengths differ")
	rs := rendering_server_singleton()
	for l, i in lights { rendering_server_light_set_color(rs, l, colors[i]) }
}

// Sets `param` (energy, range, spot angle, attenuation and the rest of
// `RenderingServer_LightParam`) of each light. Range and angles are in units and degrees, as the
// server takes them.
lights_set_params :: proc "contextless" (lights: []RID, param: RenderingServer_LightParam, values: []f32) {
	assert_contextless(len(lights) == len(values), "lights_set_params: lengths differ")
	rs := rendering_server_singleton()
	for l, i in lights { rendering_server_light_set_param(rs, l, param, f64(values[i])) }
}

// Whether each light takes its light away instead of adding it, as Light3D's `light_negative`
// says: a negative light of the same color and energy as a light beside it cancels it.
lights_set_negatives :: proc "contextless" (lights: []RID, negative: []bool) {
	assert_contextless(len(lights) == len(negative), "lights_set_negatives: lengths differ")
	rs := rendering_server_singleton()
	for l, i in lights { rendering_server_light_set_negative(rs, l, negative[i]) }
}

// The render layers each light lights, one bit per layer, as Light3D's `light_cull_mask` says:
// it lights an instance whose layers share a bit with the mask. Each starts on every layer.
lights_set_cull_masks :: proc "contextless" (lights: []RID, masks: []u32) {
	assert_contextless(len(lights) == len(masks), "lights_set_cull_masks: lengths differ")
	rs := rendering_server_singleton()
	for l, i in lights { rendering_server_light_set_cull_mask(rs, l, i64(masks[i])) }
}

// Whether each omni or spot light fades with its distance from the camera, as Light3D's
// `distance_fade_*` say: from `begins[i]` units out it fades over `lengths[i]` more, and past them
// it is not drawn at all; its shadow fades from `shadows[i]` units out over the same length. A
// directional light does not fade. The lengths of the slices must match.
lights_set_distance_fades :: proc "contextless" (lights: []RID, enabled: []bool, begins, shadows, lengths: []f32) {
	assert_contextless(len(lights) == len(enabled) && len(enabled) == len(begins) && len(begins) == len(shadows) && len(shadows) == len(lengths), "lights_set_distance_fades: lengths differ")
	rs := rendering_server_singleton()
	for l, i in lights { rendering_server_light_set_distance_fade(rs, l, enabled[i], f64(begins[i]), f64(shadows[i]), f64(lengths[i])) }
}

// What each directional light lights, as DirectionalLight3D's `sky_mode` says: the scene and the
// sky, the default; the scene only; or the sky only, drawn into sky shaders and lighting nothing.
lights_set_directional_sky_modes :: proc "contextless" (lights: []RID, modes: []RenderingServer_LightDirectionalSkyMode) {
	assert_contextless(len(lights) == len(modes), "lights_set_directional_sky_modes: lengths differ")
	rs := rendering_server_singleton()
	for l, i in lights { rendering_server_light_directional_set_sky_mode(rs, l, modes[i]) }
}

// Bare canvas lights, the 2D kind: one light RID per light, with no PointLight2D or
// DirectionalLight2D node. A canvas light needs no instance; it stands where its own transform puts
// it, on the canvas it is attached to, and lights the canvas items whose light mask its item cull
// mask shares (by default, layer 1 on both).

// Fills `lights` with new canvas lights of `mode`, each attached to `canvas` (a World2D's `canvas`)
// at the identity transform, with the server's defaults (white, energy 1, texture scale 1). A point
// light lights only where `texture` covers, centered on its origin; a directional light takes no
// texture, so pass a zero RID. Free with `canvas_lights_free`.
canvas_lights_make :: proc "contextless" (mode: RenderingServer_CanvasLightMode, canvas, texture: RID, lights: []RID) {
	rs := rendering_server_singleton()
	for &l in lights {
		l = rendering_server_canvas_light_create(rs)
		rendering_server_canvas_light_set_mode(rs, l, mode)
		rendering_server_canvas_light_attach_to_canvas(rs, l, canvas)
		if texture != {} { rendering_server_canvas_light_set_texture(rs, l, texture) }
	}
}

// Detaches each light from its canvas, then frees it. Freeing an attached light takes it off its
// canvas's point lights only, so a directional one would stay on the canvas's directional lights,
// freed, and the next frame would read it (4.7 and 4.8 log "Condition \"!clight\" is true"); a
// DirectionalLight2D node detaches before it frees, as this does.
canvas_lights_free :: proc "contextless" (lights: []RID) {
	rs := rendering_server_singleton()
	for l in lights {
		rendering_server_canvas_light_attach_to_canvas(rs, l, {})
		rendering_server_free_rid(rs, l)
	}
}

// As for 3D, each procedure below takes a slice of lights and a slice of values of the same length.

// Where each light stands on its canvas.
canvas_lights_set_transforms :: proc "contextless" (lights: []RID, ts: []Transform2D) {
	assert_contextless(len(lights) == len(ts), "canvas_lights_set_transforms: lengths differ")
	rs := rendering_server_singleton()
	for l, i in lights { rendering_server_canvas_light_set_transform(rs, l, ts[i]) }
}

canvas_lights_set_colors :: proc "contextless" (lights: []RID, colors: []Color) {
	assert_contextless(len(lights) == len(colors), "canvas_lights_set_colors: lengths differ")
	rs := rendering_server_singleton()
	for l, i in lights { rendering_server_canvas_light_set_color(rs, l, colors[i]) }
}

canvas_lights_set_energies :: proc "contextless" (lights: []RID, energies: []f32) {
	assert_contextless(len(lights) == len(energies), "canvas_lights_set_energies: lengths differ")
	rs := rendering_server_singleton()
	for l, i in lights { rendering_server_canvas_light_set_energy(rs, l, f64(energies[i])) }
}

// How far each point light's texture reaches: 2 draws it twice its pixel size.
canvas_lights_set_texture_scales :: proc "contextless" (lights: []RID, scales: []f32) {
	assert_contextless(len(lights) == len(scales), "canvas_lights_set_texture_scales: lengths differ")
	rs := rendering_server_singleton()
	for l, i in lights { rendering_server_canvas_light_set_texture_scale(rs, l, f64(scales[i])) }
}

canvas_lights_set_enabled :: proc "contextless" (lights: []RID, enabled: []bool) {
	assert_contextless(len(lights) == len(enabled), "canvas_lights_set_enabled: lengths differ")
	rs := rendering_server_singleton()
	for l, i in lights { rendering_server_canvas_light_set_enabled(rs, l, enabled[i]) }
}

// Whether each light casts shadows from the occluders on its canvas.
canvas_lights_set_shadows_enabled :: proc "contextless" (lights: []RID, enabled: []bool) {
	assert_contextless(len(lights) == len(enabled), "canvas_lights_set_shadows_enabled: lengths differ")
	rs := rendering_server_singleton()
	for l, i in lights { rendering_server_canvas_light_set_shadow_enabled(rs, l, enabled[i]) }
}

// Bare canvas light occluders: one occluder RID per LightOccluder2D a scene would hold, with no
// node. An occluder casts the shadow of an occluder polygon, which many occluders can share, where
// it stands on its canvas; it blocks the lights whose item shadow cull mask its light mask shares
// (by default, layer 1 on both) and that have shadows enabled.

// Makes an occluder polygon of `shape`'s points, in the occluder's own space, closed back to the
// first point when `closed`. `cull` picks which of its sides cast shadows. Free it with
// `rendering_server_free_rid` once no occluder uses it.
canvas_occluder_polygon_make :: proc "contextless" (shape: []Vector2, closed: bool, cull: RenderingServer_CanvasOccluderPolygonCullMode) -> RID {
	rs := rendering_server_singleton()
	p := rendering_server_canvas_occluder_polygon_create(rs)
	points := packed_of_vector2(shape)
	rendering_server_canvas_occluder_polygon_set_shape(rs, p, points, closed)
	packed_vector2_array_destroy(&points)
	rendering_server_canvas_occluder_polygon_set_cull_mode(rs, p, cull)
	return p
}

// Fills `occluders` with new occluders attached to `canvas`, each casting `polygon` at the identity
// transform. Free with `canvas_occluders_free`, which leaves the polygon.
canvas_occluders_make :: proc "contextless" (canvas, polygon: RID, occluders: []RID) {
	rs := rendering_server_singleton()
	for &o in occluders {
		o = rendering_server_canvas_light_occluder_create(rs)
		rendering_server_canvas_light_occluder_attach_to_canvas(rs, o, canvas)
		rendering_server_canvas_light_occluder_set_polygon(rs, o, polygon)
	}
}

canvas_occluders_free :: proc "contextless" (occluders: []RID) {
	rs := rendering_server_singleton()
	for o in occluders { rendering_server_free_rid(rs, o) }
}

// As for lights, each procedure below takes a slice of occluders and a slice of values of the same
// length.

// Where each occluder stands on its canvas.
canvas_occluders_set_transforms :: proc "contextless" (occluders: []RID, ts: []Transform2D) {
	assert_contextless(len(occluders) == len(ts), "canvas_occluders_set_transforms: lengths differ")
	rs := rendering_server_singleton()
	for o, i in occluders { rendering_server_canvas_light_occluder_set_transform(rs, o, ts[i]) }
}

// The polygon each occluder casts.
canvas_occluders_set_polygons :: proc "contextless" (occluders: []RID, polygons: []RID) {
	assert_contextless(len(occluders) == len(polygons), "canvas_occluders_set_polygons: lengths differ")
	rs := rendering_server_singleton()
	for o, i in occluders { rendering_server_canvas_light_occluder_set_polygon(rs, o, polygons[i]) }
}

canvas_occluders_set_enabled :: proc "contextless" (occluders: []RID, enabled: []bool) {
	assert_contextless(len(occluders) == len(enabled), "canvas_occluders_set_enabled: lengths differ")
	rs := rendering_server_singleton()
	for o, i in occluders { rendering_server_canvas_light_occluder_set_enabled(rs, o, enabled[i]) }
}
