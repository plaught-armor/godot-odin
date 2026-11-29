// Bulk work on bare RenderingServer cameras: one camera RID per camera, with no Camera3D node,
// made, aimed, given a projection, a cull mask, an environment and camera attributes, attached to
// viewports and freed over slices. A camera draws nothing until a viewport is attached to it; a
// viewport draws through the one camera attached to it last.
//
// A viewport with a current Camera3D node attaches that node's camera whenever the current camera
// changes, so attach a bare camera to a viewport (a SubViewport's `get_viewport_rid()`) that has no
// Camera3D in it.
//
// There is no bulk `camera_set_compositor`: an empty compositor changes nothing a test can see.
package godot

// Fills `cameras` with new cameras, each with the server's defaults: a perspective projection, 75
// degrees tall, from 0.05 to 4000 units out, at the identity transform, so looking down -Z, seeing
// every layer, with no environment and no camera attributes, its field of view held along the
// view's height. Free with `cameras_free`.
cameras_make :: proc "contextless" (cameras: []RID) {
	rs := rendering_server_singleton()
	for &c in cameras { c = rendering_server_camera_create(rs) }
}

// Frees each camera. Attach the viewports that use them to another camera, or to an empty RID,
// first.
cameras_free :: proc "contextless" (cameras: []RID) {
	rs := rendering_server_singleton()
	for c in cameras { rendering_server_free_rid(rs, c) }
}

// Attaches each viewport in `viewports` to the camera at the same index in `cameras`, which it then
// draws through; an empty RID detaches it. The lengths must match.
viewports_attach_cameras :: proc "contextless" (viewports, cameras: []RID) {
	assert_contextless(len(viewports) == len(cameras), "viewports_attach_cameras: lengths differ")
	rs := rendering_server_singleton()
	for v, i in viewports { rendering_server_viewport_attach_camera(rs, v, cameras[i]) }
}

// Each procedure below takes a slice of cameras and slices of values of the same length, the
// values at `i` for the camera at `i`. Sub-slices serve for a range of cameras.

// Where each camera stands and faces, as Camera3D's `global_transform`: it looks down its -Z with
// +Y up.
cameras_set_transforms :: proc "contextless" (cameras: []RID, transforms: []Transform3D) {
	assert_contextless(len(cameras) == len(transforms), "cameras_set_transforms: lengths differ")
	rs := rendering_server_singleton()
	for c, i in cameras { rendering_server_camera_set_transform(rs, c, transforms[i]) }
}

// Gives each camera a perspective projection, as Camera3D's PROJECTION_PERSPECTIVE: `fovs[i]`
// degrees across the view's height (or width, under `cameras_set_use_vertical_aspects`), seeing
// from `nears[i]` to `fars[i]` units out.
cameras_set_perspectives :: proc "contextless" (cameras: []RID, fovs, nears, fars: []f32) {
	assert_contextless(len(cameras) == len(fovs) && len(cameras) == len(nears) && len(cameras) == len(fars), "cameras_set_perspectives: lengths differ")
	rs := rendering_server_singleton()
	for c, i in cameras { rendering_server_camera_set_perspective(rs, c, f64(fovs[i]), f64(nears[i]), f64(fars[i])) }
}

// Gives each camera an orthogonal projection, as Camera3D's PROJECTION_ORTHOGONAL: `sizes[i]` units
// across the view's height (or width, under `cameras_set_use_vertical_aspects`), seeing from
// `nears[i]` to `fars[i]` units out.
cameras_set_orthogonals :: proc "contextless" (cameras: []RID, sizes, nears, fars: []f32) {
	assert_contextless(len(cameras) == len(sizes) && len(cameras) == len(nears) && len(cameras) == len(fars), "cameras_set_orthogonals: lengths differ")
	rs := rendering_server_singleton()
	for c, i in cameras { rendering_server_camera_set_orthogonal(rs, c, f64(sizes[i]), f64(nears[i]), f64(fars[i])) }
}

// Gives each camera a frustum projection, as Camera3D's PROJECTION_FRUSTUM: a perspective whose
// near plane is `sizes[i]` units across the view's height (or width), its center shifted by
// `offsets[i]` off the camera's axis, seeing from `nears[i]` to `fars[i]` units out.
cameras_set_frustums :: proc "contextless" (cameras: []RID, sizes: []f32, offsets: []Vector2, nears, fars: []f32) {
	assert_contextless(len(cameras) == len(sizes) && len(cameras) == len(offsets) && len(cameras) == len(nears) && len(cameras) == len(fars), "cameras_set_frustums: lengths differ")
	rs := rendering_server_singleton()
	for c, i in cameras { rendering_server_camera_set_frustum(rs, c, f64(sizes[i]), offsets[i], f64(nears[i]), f64(fars[i])) }
}

// The render layers each camera sees, as Camera3D's `cull_mask`: it draws only instances on a layer
// in its mask.
cameras_set_cull_masks :: proc "contextless" (cameras: []RID, masks: []u32) {
	assert_contextless(len(cameras) == len(masks), "cameras_set_cull_masks: lengths differ")
	rs := rendering_server_singleton()
	for c, i in cameras { rendering_server_camera_set_cull_mask(rs, c, i64(masks[i])) }
}

// The environment each camera draws with in place of its world's, as Camera3D's `environment` (an
// Environment's `get_rid()`); an empty RID draws with the world's.
cameras_set_environments :: proc "contextless" (cameras: []RID, environments: []RID) {
	assert_contextless(len(cameras) == len(environments), "cameras_set_environments: lengths differ")
	rs := rendering_server_singleton()
	for c, i in cameras { rendering_server_camera_set_environment(rs, c, environments[i]) }
}

// The camera attributes each camera draws with in place of its world's, as Camera3D's `attributes`
// (a CameraAttributes' `get_rid()`): exposure, auto exposure and depth of field. An empty RID draws
// with the world's.
cameras_set_attributes :: proc "contextless" (cameras: []RID, attributes: []RID) {
	assert_contextless(len(cameras) == len(attributes), "cameras_set_attributes: lengths differ")
	rs := rendering_server_singleton()
	for c, i in cameras { rendering_server_camera_set_camera_attributes(rs, c, attributes[i]) }
}

// Whether each camera holds its field of view, or its size, along the view's width rather than its
// height, as Camera3D's `keep_aspect` KEEP_WIDTH: a wide view then shows less above and below.
cameras_set_use_vertical_aspects :: proc "contextless" (cameras: []RID, vertical: []bool) {
	assert_contextless(len(cameras) == len(vertical), "cameras_set_use_vertical_aspects: lengths differ")
	rs := rendering_server_singleton()
	for c, i in cameras { rendering_server_camera_set_use_vertical_aspect(rs, c, vertical[i]) }
}
