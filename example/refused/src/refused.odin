// An extension library whose one class has field tags or overrides that registration refuses, or that
// hands over a pointer to no instance, loaded at run time
// by refused_test.gd only. The environment's `REFUSED` names the case: each stops the process, so
// the test runs once per case. `fits` is the case that registers, `singletons` the one that gives
// the engine two names it refuses beside one it takes, and `allocator` the one that registers a
// member of every kind where the caller's allocator allocates nothing.
package refused

import "base:runtime"
import "core:os"

import gde "../../../gdextension"
import "../../../godot"

@(export)
refused_init :: proc "c" (gpa: gde.InterfaceGetProcAddress, lib: gde.ClassLibraryPtr, init: ^gde.Initialization) -> gde.Bool {
	return godot.entry(gpa, lib, init, register)
}

Mood :: enum i64 {
	Calm,
	Angry,
}

Moods :: bit_set[Mood; u64]

// Every type the inspector reads a range on.
Fits :: struct {
	whole:       i64 `range:"0,9"`,
	small:       u8 `range:"0,9"`,
	real:        f64 `range:"0,9"`,
	single:      f32 `range:"0,9"`,
	vector2:     godot.Vector2 `range:"0,9"`,
	vector2i:    godot.Vector2i `range:"0,9"`,
	vector3:     godot.Vector3 `range:"0,9"`,
	vector3i:    godot.Vector3i `range:"0,9"`,
	vector4:     godot.Vector4 `range:"0,9"`,
	vector4i:    godot.Vector4i `range:"0,9"`,
	rect2:       godot.Rect2 `range:"0,9"`,
	rect2i:      godot.Rect2i `range:"0,9"`,
	transform2d: godot.Transform2D `range:"0,9"`,
	plane:       godot.Plane `range:"0,9"`,
	quaternion:  godot.Quaternion `range:"0,9"`,
	aabb:        godot.AABB `range:"0,9"`,
	basis:       godot.Basis `range:"0,9"`,
	transform3d: godot.Transform3D `range:"0,9"`,
	projection:  godot.Projection `range:"0,9"`,
}

// A class that `array_late` registers after a field that names it.
Later :: struct {
	n: i64,
}

register :: proc() {
	switch os.get_env("REFUSED", context.temp_allocator) {
	case "fits": refuse(Fits)
	case "range_string": refuse(struct { f: godot.String `range:"0,9"` })
	case "range_color": refuse(struct { f: godot.Color `range:"0,1"` })
	case "range_bool": refuse(struct { f: bool `range:"0,1"` })
	case "range_enum": refuse(struct { f: Mood `range:"0,1"` })
	case "range_flags": refuse(struct { f: Moods `range:"0,1"` })
	case "range_packed": refuse(struct { f: godot.PackedStringArray `range:"0,1"` })
	case "range_plain_array": refuse(struct { f: godot.Array `range:"0,1"` })
	case "range_object": refuse(struct { f: godot.Object `class:"Curve" range:"0,1"` })
	case "range_array": refuse(struct { f: godot.Array `range:"0,1" array:"String"` })
	case "range_dict": refuse(struct { f: godot.Dictionary `range:"0,1" dict:"String,float"` })
	case "range_hint": refuse(struct { f: f64 `range:"0,1" hint:"exp_easing"` })
	case "hint_array": refuse(struct { f: godot.Array `hint:"dir" array:"int"` })
	case "button_array": refuse(struct { f: godot.Array `hint:"tool_button:Go" array:"Callable"` })
	case "custom_range": refuse(struct { f: f64 `hint:"custom:PROPERTY_HINT_LINK" range:"0,1"` })
	case "custom_unknown": refuse(struct { f: f64 `hint:"custom:LINK"` })
	case "usage_unknown": refuse(struct { f: f64 `usage:"PROPERTY_USAGE_EDITOR,STORAGE"` })
	case "usage_storage": refuse(struct { f: f64 `usage:"PROPERTY_USAGE_EDITOR" godot:"storage"` })
	case "group_comma": refuse(struct { f: f64 `group:"Salt, pepper"` })
	case "hint_dict": refuse(struct { f: godot.Dictionary `hint:"dir" dict:"int,String"` })
	case "array_dict": refuse(struct { f: godot.Array `array:"int" dict:"int,int"` })
	case "array_packed": refuse(struct { f: godot.PackedInt32Array `array:"int"` })
	case "array_object": refuse(struct { f: godot.Object `class:"Curve" array:"Curve"` })
	case "dict_packed": refuse(struct { f: godot.PackedInt32Array `dict:"int,int"` })
	case "dict_object": refuse(struct { f: godot.Object `class:"Curve" dict:"int,int"` })
	case "weak_counted": refuse(struct { f: godot.Weak(godot.Curve) })
	case "class_unknown": refuse(struct { f: godot.Object `class:"Later"` })
	case "array_unknown": refuse(struct { f: godot.Array `array:"Later"` })
	case "dict_key_unknown": refuse(struct { f: godot.Dictionary `dict:"Later,int"` })
	case "dict_value_unknown": refuse(struct { f: godot.Dictionary `dict:"String, Later"` })
	case "array_late":
		refuse(struct { f: godot.Array `array:"Later"` })
		godot.fields(godot.class(Later, "Later", "Node"))
	case "override_class":
		godot.override_node_process(godot.class(Later, "Refused", "RefCounted"), proc(self: ^Later, delta: f64) {})
	case "override_twice":
		c := godot.class(Later, "Refused", "Node")
		godot.override_node_process(c, proc(self: ^Later, delta: f64) {})
		godot.override_node_process(c, proc(self: ^Later, delta: f64) { self.n += 1 })
	case "variant_new":
		godot.class(Later, "Refused", "RefCounted")
		v := godot.variant(new(Later))
		gde.variant_destroy(&v)
	case "variant_unregistered":
		v := godot.variant(new(Later))
		gde.variant_destroy(&v)
	case "singletons":
		os_object := godot.Object(godot.os_singleton())
		for name in ([?]cstring{"ExampleTally", "no name", "RefusedOwn"}) { godot.register_singleton(name, os_object) }
	case "allocator": every_kind()
	case: panic("refused: REFUSED names no case")
	}
}

refuse :: proc($T: typeid) {
	c := godot.class(T, "Refused", "RefCounted")
	godot.fields(c)
}

Every_Grade :: enum i64 {
	LOW,
	HIGH,
}

Every_Mark :: enum i64 {
	SEEN,
	KEPT,
}

Every :: struct {
	grade: Every_Grade,
	marks: bit_set[Every_Mark; u64],
	later: godot.Object `class:"Later"`,
	names: godot.Array `array:"String"`,
	table: godot.Dictionary `dict:"String,int"`,
	level: i64 `range:"0,9"`,
}

Every_Effect :: struct {
	n: i64,
}

// A script's enum, which registers nothing of its own.
Script_Mood :: enum i64 {
	CALM,
	ANGRY,
}

// What registration keeps comes from the library's allocator, whatever the caller's is: one that
// panics when it is asked for memory is never asked.
every_kind :: proc() {
	context.allocator = runtime.panic_allocator()
	godot.uses_classes("Node", "RefCounted")
	godot.mirror(Script_Mood, "Refused.Mood")
	godot.register_singleton("RefusedOwn", godot.Object(godot.os_singleton()))
	godot.class(Later, "Later", "Node")
	c := godot.class(Every, "Refused", "Node")
	godot.enumerate(c, "Grade", Every_Grade)
	godot.enumerate_flags(c, "Mark", Every_Mark)
	godot.constant(c, "LIMIT", 9)
	template := Every{level = 5}
	godot.fields(c, &template)
	godot.property(c, "twice", proc(self: ^Every) -> i64 { return self.level * 2 }, proc(self: ^Every, n: i64) { self.level = n / 2 })
	godot.method(c, "add", proc(self: ^Every, n: i64) -> i64 { return self.level + n }, {"n"}, {i64(1)}, {mode = .ANY_PEER})
	godot.signal(c, "rose", proc(by: i64))
	godot.signal(c, "fell", godot.Arg{"by", .INT})
	godot.script_virtual(c, "_judge", proc(self: ^Every, n: i64) -> i64, {"n"})
	godot.override_node_process(c, proc(self: ^Every, delta: f64) {})
	e := godot.class(Every_Effect, "RefusedEffect", "AudioEffectInstance")
	godot.audio_process(e, proc(self: ^Every_Effect, src, dst: []godot.Audio_Frame) { copy(dst, src) })
}
