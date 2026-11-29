// Bulk work on bare RenderingServer visibility notifiers: one notifier RID and one instance RID per
// notifier, with no VisibleOnScreenNotifier3D node, made, sized, given callbacks and freed over
// slices. A notifier's box and callbacks belong to the notifier; where it stands belongs to its
// instance, which `instances_set_transforms` (instances.odin) moves.
//
// A notifier draws nothing. When its box first lands in some camera's view, the server calls its
// enter callback; on the first frame no camera sees it after that, its exit callback. The server
// culls notifiers on the CPU, the same under every renderer, and calls them on the main thread
// unless it renders on a thread of its own, when it defers them.
package godot

// Fills `notifiers` with new visibility notifiers, each with an empty box at its origin and no
// callbacks, and `instances` with an instance of each in `scenario` (a World3D's `scenario`), at
// the identity transform, notifier `i` in instance `i`. The lengths must match. Free with
// `visibility_notifiers_free`.
visibility_notifiers_make :: proc "contextless" (scenario: RID, notifiers, instances: []RID) {
	assert_contextless(len(notifiers) == len(instances), "visibility_notifiers_make: lengths differ")
	rs := rendering_server_singleton()
	for &n, i in notifiers {
		n = rendering_server_visibility_notifier_create(rs)
		instances[i] = rendering_server_instance_create2(rs, n, scenario)
	}
}

// Frees each instance, then each notifier. The lengths must match.
visibility_notifiers_free :: proc "contextless" (notifiers, instances: []RID) {
	assert_contextless(len(notifiers) == len(instances), "visibility_notifiers_free: lengths differ")
	rs := rendering_server_singleton()
	for r in instances { rendering_server_free_rid(rs, r) }
	for r in notifiers { rendering_server_free_rid(rs, r) }
}

// Each procedure below takes a slice of notifiers and slices of values of the same length, the
// value at `i` for the notifier at `i`. Sub-slices of all serve for a range of notifiers.

// Each notifier's box, in its instance's space, as VisibleOnScreenNotifier3D's `aabb`: the notifier
// is seen while any of it lands in a camera's view.
visibility_notifiers_set_aabbs :: proc "contextless" (notifiers: []RID, aabbs: []AABB) {
	assert_contextless(len(notifiers) == len(aabbs), "visibility_notifiers_set_aabbs: lengths differ")
	rs := rendering_server_singleton()
	for n, i in notifiers { rendering_server_visibility_notifier_set_aabb(rs, n, aabbs[i]) }
}

// What each notifier calls, with no arguments, when it comes into view (`enters[i]`) and when it
// leaves it (`exits[i]`). The server keeps a copy of each Callable, so the caller may destroy its
// own once this returns. A null Callable calls nothing.
visibility_notifiers_set_callbacks :: proc "contextless" (notifiers: []RID, enters, exits: []Callable) {
	assert_contextless(len(notifiers) == len(enters), "visibility_notifiers_set_callbacks: lengths differ")
	assert_contextless(len(notifiers) == len(exits), "visibility_notifiers_set_callbacks: lengths differ")
	rs := rendering_server_singleton()
	for n, i in notifiers { rendering_server_visibility_notifier_set_callbacks(rs, n, enters[i], exits[i]) }
}
