// Bulk work on bare RenderingServer canvas items: one RID per drawn 2D object, with no node, made,
// moved, tinted, shown, hidden and freed over slices. A Node2D moved every frame pays for the node's
// transform propagation and notification before its item is told where it is; an item moved here
// is told directly. On Godot 4.7-stable, at 10000 objects each moved every frame, that costs about 40
// cycles an object against 170 for Sprite2D nodes moved from Odin and 950 for the same nodes moved
// from GDScript (`bench/project/canvas_bench.gd`). The 3D counterpart is instances.odin.
//
// The RenderingServer has no call that takes many items at once, so each proc is one server call
// per item; what it saves is the node. An item draws what it is given once, with the server's
// `canvas_item_add_*` calls (a texture rect for a sprite), and keeps drawing it wherever it is moved.
// For many copies of one texture, a 2D MultiMesh batch (multimesh.odin) costs less again.
package godot

// Fills `out` with new canvas items under `parent`: a canvas (a World2D's `canvas`, or a Viewport's
// through `viewport_attach_canvas`) or another canvas item, each at the identity transform and
// drawing nothing yet. Free with `canvas_items_free`.
canvas_items_make :: proc "contextless" (parent: RID, out: []RID) {
	rs := rendering_server_singleton()
	for &r in out {
		r = rendering_server_canvas_item_create(rs)
		rendering_server_canvas_item_set_parent(rs, r, parent)
	}
}

// Frees each of `rids`.
canvas_items_free :: proc "contextless" (rids: []RID) {
	rs := rendering_server_singleton()
	for r in rids { rendering_server_free_rid(rs, r) }
}

// Each procedure below takes a slice of items and, where it sets a value per item, a slice of
// values of the same length, the value at `i` for the item at `i`. Sub-slices of both serve for a
// range of items.

canvas_items_set_transforms :: proc "contextless" (rids: []RID, ts: []Transform2D) {
	assert_contextless(len(rids) == len(ts), "canvas_items_set_transforms: lengths differ")
	rs := rendering_server_singleton()
	for r, i in rids { rendering_server_canvas_item_set_transform(rs, r, ts[i]) }
}

// Each item's modulate: the color its drawing, and its children's, is multiplied by.
canvas_items_set_modulates :: proc "contextless" (rids: []RID, colors: []Color) {
	assert_contextless(len(rids) == len(colors), "canvas_items_set_modulates: lengths differ")
	rs := rendering_server_singleton()
	for r, i in rids { rendering_server_canvas_item_set_modulate(rs, r, colors[i]) }
}

// Shows or hides every one of `rids`.
canvas_items_set_visible :: proc "contextless" (rids: []RID, visible: bool) {
	rs := rendering_server_singleton()
	for r in rids { rendering_server_canvas_item_set_visible(rs, r, visible) }
}
