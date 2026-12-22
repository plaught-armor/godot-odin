// A node with a field for each tag that types a container, for example/project/tags_test.gd to hold
// against the same fields as GDScript exports.
package example

import "../../godot"

Temper :: enum {
	CALM,
	CROSS,
}

Trait :: enum {
	SHY,
	LOUD,
}

Tagged :: struct {
	nodes:   godot.Array `array:"Node2D"`,
	curves:  godot.Array `array:"Curve"`,
	ints:    godot.Array `array:"int"`,
	by_name: godot.Dictionary `dict:"String,Node2D"`,
	by_node: godot.Dictionary `dict:"Node2D,int"`,
	looks:   godot.Dictionary `dict:"String,Curve"`,
	loose:   godot.Dictionary `dict:"String,Variant"`,
	bytes:   godot.PackedByteArray,
	// A class with no picker, which GDScript does not export.
	refs:    godot.Array `array:"RefCounted"`,
	// Out of the inspector or out of the scene, an enum keeps its name.
	temper:  Temper `godot:"storage"`,
	seen:    Temper `godot:"readonly"`,
	traits:  bit_set[Trait] `godot:"storage"`,
	marked:  bit_set[Trait] `godot:"readonly"`,
}

register_tags :: proc() {
	t := godot.class(Tagged, "Tagged", "Node")
	godot.enumerate(t, "Temper", Temper)
	godot.enumerate_flags(t, "Trait", Trait)
	godot.fields(t)
}
