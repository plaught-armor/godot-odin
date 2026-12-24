// Fields with an `on_set` hook, one of each kind of value a field holds.
package example

import "../../godot"
import gde "../../gdextension"
import "../../godot/Curve"
import "../../godot/Resource"

Gauge :: struct {
	level:  i64 `range:"0,100"`,
	label:  godot.String,
	curve:  godot.Curve,
	marks:  godot.Array `array:"int"`,
	target: godot.Weak(godot.Node),
	any:    godot.Object,
	turn:   godot.Transform3D,
	// What the hooks saw: how often one ran, and the value before the last write, as text.
	runs:   i64 `godot:"readonly"`,
	was:    godot.String `godot:"readonly"`,
}

register_gauge :: proc() {
	g := godot.class(Gauge, "Gauge", "Resource")
	godot.on_set(g, "level", gauge_level_set)
	godot.on_set(g, "label", proc(self: ^Gauge, old: godot.String) { gauge_saw(self, godot.variant(old)) })
	godot.on_set(g, "curve", gauge_curve_set)
	godot.on_set(g, "marks", proc(self: ^Gauge, old: godot.Array) { gauge_saw(self, godot.variant(old)) })
	godot.on_set(g, "target", proc(self: ^Gauge, old: godot.Weak(godot.Node)) { gauge_saw(self, godot.variant(godot.weak_get(old) != nil)) })
	godot.on_set(g, "any", proc(self: ^Gauge, old: godot.Object) { gauge_saw(self, godot.variant(old != nil)) })
	godot.on_set(g, "turn", proc(self: ^Gauge, old: godot.Transform3D) { gauge_saw(self, godot.variant(old)) })
	godot.fields(g, &Gauge{level = 10})
}

// Keeps the level on the scale, as a GDScript setter would.
gauge_level_set :: proc(self: ^Gauge, old: i64) {
	self.level = clamp(self.level, 0, 100)
	gauge_saw(self, godot.variant(old))
}

// Follows the curve it holds and no other.
gauge_curve_set :: proc(self: ^Gauge, old: godot.Curve) {
	if old == self.curve { return }
	if old != nil { godot.disconnect(old, Resource.signal_changed(), self, gauge_on_curve) }
	if self.curve != nil {
		err := godot.connect(self.curve, Resource.signal_changed(), self, gauge_on_curve)
		assert(err == .OK, "the engine refused the connection to a Gauge's curve")
	}
	gauge_saw(self, godot.variant(Curve.get_point_count(old) if old != nil else -1))
}

gauge_on_curve :: proc(self: ^Gauge) {
	gauge_saw(self, godot.variant(Curve.get_point_count(self.curve)))
}

// Counts a hook's run and writes down `old`, which it takes.
gauge_saw :: proc(self: ^Gauge, old: godot.Variant) {
	old := old
	defer gde.variant_destroy(&old)
	self.runs += 1
	godot.string_destroy(&self.was)
	self.was = godot.variant_stringify(&old)
}
