// Bulk work on bare RenderingServer lights: one light RID and one instance RID per light, with no
// OmniLight3D, SpotLight3D or DirectionalLight3D node, or one canvas light RID per 2D light, made,
// recolored, re-powered and freed over slices. A 3D light's look (color, energy, range, angles,
// shadow settings) belongs to the light; where it stands belongs to its instance, which
// `instances_set_transforms` (instances.odin) moves.
//
// The RenderingServer has no call that takes many lights at once, so each proc is one server call
// per light; what it saves is the node, whose every move or energy change goes through the node's
// own setters and transform notifications before the server hears of it. On 4.7-stable, moving a
// light and setting its energy each frame costs about 125 cycles a light here against 1515 for
// OmniLight3D nodes driven from GDScript at 1000 lights, and 320 against 1780 at 10000. Doing the
// same to bare canvas lights costs about 80 cycles a light against 1200 for PointLight2D nodes at
// 1000, and 120 against 1950 at 10000 (`bench/project/light_bench.gd`).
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

canvas_lights_free :: proc "contextless" (lights: []RID) {
	rs := rendering_server_singleton()
	for l in lights { rendering_server_free_rid(rs, l) }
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
