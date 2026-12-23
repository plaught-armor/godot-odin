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
	// A hint for each element.
	steps:   godot.Array `array:"int" range:"0.0,10.0,1.0"`,
	picks:   godot.Array `array:"StringName" hint:"enum:Red,Green"`,
	weights: godot.PackedFloat32Array `range:"0.0,1.0,0.1,or_greater"`,
	images:  godot.PackedStringArray `hint:"file:*.png"`,
	pages:   godot.PackedStringArray `hint:"multiline:monospace,no_wrap"`,
	// The same hints on one value.
	pick:    godot.StringName `hint:"enum:Red,Green"`,
	page:    godot.String `hint:"multiline:monospace"`,
	table:   godot.Dictionary `hint:"multiline"`,
	// Any hint and any usage, as they are.
	ratio:   f64 `hint:"custom:PROPERTY_HINT_RANGE:0,1,0.1,suffix:m:s" usage:"PROPERTY_USAGE_EDITOR, PROPERTY_USAGE_READ_ONLY"`,
	slots:   godot.Array `array:"int" hint:"custom:PROPERTY_HINT_ARRAY_TYPE:int"`,
	chain:   f64 `hint:"custom:PROPERTY_HINT_LINK"`,
	hue:     Temper `usage:"PROPERTY_USAGE_STORAGE"`,
	// Groups whose prefix the inspector leaves off.
	fur_len: f64 `group:"Fur, and skin,fur_"`,
	fur_top: f64 `subgroup:"Top,fur_t"`,
	bare:    f64 `group:"Bare"`,
	comma:   f64 `group:"Salt, pepper,"`,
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

// Objects that a `Weak` names and does not keep.
Tagged_Watch :: struct {
	target: godot.Weak(godot.Node2D),
	peer:   godot.Weak(godot.Object) `class:"TaggedPeer"`,
	any:    godot.Weak(godot.Object),
	seen:   godot.Weak(godot.Node2D) `godot:"readonly"`,
}

// Points `seen` at `to` from Odin.
tagged_watch_look :: proc(self: ^Tagged_Watch, to: godot.Node2D) {
	self.seen = godot.weak(to)
}

// What Odin reads in `target`.
tagged_watch_target :: proc(self: ^Tagged_Watch) -> godot.Node2D {
	return godot.weak_get(self.target)
}

tagged_peer_renamed :: proc(self: ^Tagged_Peer) {}

register_tags :: proc() {
	t := godot.class(Tagged, "Tagged", "Node")
	p := godot.class(Tagged_Peer, "TaggedPeer", "Node", nil, {
		connects = {{".", "renamed", "on_renamed", godot.Object_ConnectFlags_CONNECT_DEFERRED | godot.Object_ConnectFlags_CONNECT_ONE_SHOT}},
	})
	godot.method(p, "on_renamed", tagged_peer_renamed)
	c := godot.class(Tagged_Card, "TaggedCard", "Resource")
	w := godot.class(Tagged_Watch, "TaggedWatch", "Node")
	godot.method(w, "look", tagged_watch_look, {"to"})
	godot.method(w, "read_target", tagged_watch_target)
	godot.enumerate(t, "Temper", Temper)
	godot.enumerate_flags(t, "Trait", Trait)
	godot.fields(t)
	godot.fields(p)
	godot.fields(c)
	godot.fields(w)
}
