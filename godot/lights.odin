// Bulk work on bare RenderingServer lights: one light RID and one instance RID per light, with no
// OmniLight3D, SpotLight3D, DirectionalLight3D or AreaLight3D node, or one canvas light RID per 2D light, made,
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

// Fills `lights` with new lights of `type`, directional, omni, spot or area, each with the server's
// defaults (white, energy 1, range 1, and for an area light a 1 by 1 rectangle, normalized), and `instances` with an instance of each in `scenario` (a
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
		case .LIGHT_AREA:        l = rendering_server_area_light_create(rs)
		case:                    fail("odin: lights_make", "the type is not a directional, omni, spot or area light")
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

// The width and height of each area light's rectangle, as AreaLight3D's `area_size` says: it spans
// its instance's X and Y and shines along its -Z. A negative side counts as 0.
lights_set_area_sizes :: proc "contextless" (lights: []RID, sizes: []Vector2) {
	assert_contextless(len(lights) == len(sizes), "lights_set_area_sizes: lengths differ")
	rs := rendering_server_singleton()
	for l, i in lights { rendering_server_light_area_set_size(rs, l, sizes[i]) }
}

// Whether each area light divides its energy by its rectangle's area, as AreaLight3D's
// `area_normalize_energy` says, so a larger one gives out as much light as a smaller one of the same
// energy, not more. Each starts normalized.
lights_set_area_normalize_energies :: proc "contextless" (lights: []RID, normalize: []bool) {
	assert_contextless(len(lights) == len(normalize), "lights_set_area_normalize_energies: lengths differ")
	rs := rendering_server_singleton()
	for l, i in lights { rendering_server_light_area_set_normalize_energy(rs, l, normalize[i]) }
}

// Whether each light casts shadows, as Light3D's `shadow_enabled` says. Each starts without. A bare
// omni light starts in dual paraboloid shadow mode, which the Compatibility renderer does not draw
// and logs an error for every frame; give it `lights_set_omni_shadow_modes` cube, as an
// OmniLight3D node starts.
lights_set_shadows :: proc "contextless" (lights: []RID, enabled: []bool) {
	assert_contextless(len(lights) == len(enabled), "lights_set_shadows: lengths differ")
	rs := rendering_server_singleton()
	for l, i in lights { rendering_server_light_set_shadow(rs, l, enabled[i]) }
}

// The render layers whose instances cast each light's shadows, one bit per layer, as Light3D's
// `shadow_caster_mask` says: an instance casts when its layers share a bit with the mask. Each
// starts on every layer.
lights_set_shadow_caster_masks :: proc "contextless" (lights: []RID, masks: []u32) {
	assert_contextless(len(lights) == len(masks), "lights_set_shadow_caster_masks: lengths differ")
	rs := rendering_server_singleton()
	for l, i in lights { rendering_server_light_set_shadow_caster_mask(rs, l, i64(masks[i])) }
}

// Whether each light's shadows are cast by the faces turned away from it, as Light3D's
// `shadow_reverse_cull_face` says, instead of by the faces that face it, the default: a one-sided
// surface facing the light casts a shadow only when this is off. The Mobile renderer ignores it
// and keeps the default.
lights_set_reverse_cull_faces :: proc "contextless" (lights: []RID, reverse: []bool) {
	assert_contextless(len(lights) == len(reverse), "lights_set_reverse_cull_faces: lengths differ")
	rs := rendering_server_singleton()
	for l, i in lights { rendering_server_light_set_reverse_cull_face_mode(rs, l, reverse[i]) }
}

// The texture each omni or spot light projects, as Light3D's `light_projector` says, tinting what
// it lights; a zero RID projects none. On Forward+ and Mobile a spot light's projector draws only
// while the light casts shadows (without, the light draws black); the Compatibility renderer
// ignores projectors and draws the plain light.
lights_set_projectors :: proc "contextless" (lights: []RID, textures: []RID) {
	assert_contextless(len(lights) == len(textures), "lights_set_projectors: lengths differ")
	rs := rendering_server_singleton()
	for l, i in lights { rendering_server_light_set_projector(rs, l, textures[i]) }
}

// How each omni light draws its shadows, as OmniLight3D's `omni_shadow_mode` says: into two
// paraboloids, faster but split along the plane through the light across its Z axis, or into a
// cube. A bare omni light starts dual paraboloid, which the Compatibility renderer does not draw.
lights_set_omni_shadow_modes :: proc "contextless" (lights: []RID, modes: []RenderingServer_LightOmniShadowMode) {
	assert_contextless(len(lights) == len(modes), "lights_set_omni_shadow_modes: lengths differ")
	rs := rendering_server_singleton()
	for l, i in lights { rendering_server_light_omni_set_shadow_mode(rs, l, modes[i]) }
}

// How each directional light splits its shadow, as DirectionalLight3D's
// `directional_shadow_mode` says: one orthogonal map over the whole shadow distance, or 2 or 4
// splits sharper near the camera. A bare directional light starts orthogonal, where a
// DirectionalLight3D node starts with 4 splits.
lights_set_directional_shadow_modes :: proc "contextless" (lights: []RID, modes: []RenderingServer_LightDirectionalShadowMode) {
	assert_contextless(len(lights) == len(modes), "lights_set_directional_shadow_modes: lengths differ")
	rs := rendering_server_singleton()
	for l, i in lights { rendering_server_light_directional_set_shadow_mode(rs, l, modes[i]) }
}

// Whether each directional light blends its shadow splits into each other, as DirectionalLight3D's
// `directional_shadow_blend_splits` says, instead of switching sharply. An orthogonal light has
// no splits to blend.
lights_set_directional_blend_splits :: proc "contextless" (lights: []RID, blend: []bool) {
	assert_contextless(len(lights) == len(blend), "lights_set_directional_blend_splits: lengths differ")
	rs := rendering_server_singleton()
	for l, i in lights { rendering_server_light_directional_set_blend_splits(rs, l, blend[i]) }
}

// Which global illumination takes in each light, as Light3D's `light_bake_mode` says: none when
// disabled; when static, baked lightmaps and VoxelGI bakes, and SDFGI as it voxelizes its
// cascades, keeping that bounce after the light changes or turns off until they voxelize again;
// when dynamic, the default, SDFGI frame by frame. Direct lighting is the same in all three. Only
// the Forward+ renderer draws SDFGI.
lights_set_bake_modes :: proc "contextless" (lights: []RID, modes: []RenderingServer_LightBakeMode) {
	assert_contextless(len(lights) == len(modes), "lights_set_bake_modes: lengths differ")
	rs := rendering_server_singleton()
	for l, i in lights { rendering_server_light_set_bake_mode(rs, l, modes[i]) }
}

// The last SDFGI cascade each light bounces into, counted from 0, the finest, as the engine's
// `max_sdfgi_cascade` says; Light3D does not expose it. Each starts at 2. A light kept to cascade
// 0 bounces nothing a readback sees, even 3 units off the camera, where 1 bounces as 2 does.
lights_set_max_sdfgi_cascades :: proc "contextless" (lights: []RID, cascades: []u32) {
	assert_contextless(len(lights) == len(cascades), "lights_set_max_sdfgi_cascades: lengths differ")
	rs := rendering_server_singleton()
	for l, i in lights { rendering_server_light_set_max_sdfgi_cascade(rs, l, i64(cascades[i])) }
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
