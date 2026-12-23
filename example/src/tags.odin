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
	// The tag's own names, over the enum's.
	shown:   Temper `hint:"enum:Quiet:0,Loud:1"`,
	picked:  bit_set[Trait] `hint:"flags:Timid:1"`,
	// Two classes that name each other: both are registered before the fields of either.
	peer:    godot.Object `class:"TaggedPeer"`,
	peers:   godot.Array `array:"TaggedPeer"`,
}

Tagged_Peer :: struct {
	owned_by: godot.Object `class:"Tagged"`,
	by_owner: godot.Dictionary `dict:"Tagged,TaggedPeer"`,
}

// A resource, which a file saves away from any scene: a node in its fields has no path there.
Tagged_Card :: struct {
	curve:   godot.Curve,
	curves:  godot.Array `array:"Curve"`,
	who:     godot.Node2D,
	all:     godot.Array `array:"Node2D"`,
	by_name: godot.Dictionary `dict:"String,Node2D"`,
	by_node: godot.Dictionary `dict:"Node2D,int"`,
	// Of no class an inspector can pick from.
	any:     godot.Object,
	refs:    godot.Array `array:"RefCounted"`,
	// The author's own word for it.
	forced:  godot.Node2D `godot:"storage"`,
	hidden:  godot.Curve `godot:"storage"`,
	seen:    godot.Node2D `godot:"readonly"`,
}

register_tags :: proc() {
	t := godot.class(Tagged, "Tagged", "Node")
	p := godot.class(Tagged_Peer, "TaggedPeer", "Node")
	c := godot.class(Tagged_Card, "TaggedCard", "Resource")
	godot.enumerate(t, "Temper", Temper)
	godot.enumerate_flags(t, "Trait", Trait)
	godot.fields(t)
	godot.fields(p)
	godot.fields(c)
}
