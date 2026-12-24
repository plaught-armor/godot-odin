package godot

import "base:runtime"
import gde "../gdextension"

// Calls by name with plain Odin values, as GDScript's `obj.call("hit", 5)` makes them, and RPCs
// checked against the proc they call. One form per number of values is generated in gen_calls.odin;
// each makes its Variants on the stack and ends here. A value is copied into its Variant, so the
// caller keeps its own, a `Variant` value included. Pass a null object as `Object(nil)`.

// Sets property `name` of `self`'s object, an Odin instance or an engine object, to `value`, as
// GDScript's `obj.set("name", value)` does. The engine ignores a property the object does not have.
set :: proc "contextless" (self: $S, $name: string, value: $A) {
	v: Variant = ---
	variant_into(&v, value)
	object_set(object_from(self), intern(name), v)
	gde.variant_destroy(&v)
}

// `set` at the end of this frame, as GDScript's `set_deferred` does. The engine skips it if the
// object is freed first.
set_deferred :: proc "contextless" (self: $S, $name: string, value: $A) {
	v: Variant = ---
	variant_into(&v, value)
	object_set_deferred(object_from(self), intern(name), v)
	gde.variant_destroy(&v)
}

// Moves property `path` of `self`'s object, such as "position" or "position:x", to `value` over
// `seconds`, as GDScript's `tween.tween_property` does. The engine logs an error and answers nil
// when the property does not exist or holds another type; an integer and a float convert.
tween_property :: proc "contextless" (tween: Tween, self: $S, $path: string, value: $A, seconds: f64) -> PropertyTweener {
	v: Variant = ---
	variant_into(&v, value)
	defer gde.variant_destroy(&v)
	return tween_tween_property(tween, object_from(self), intern_path(path), v, seconds)
}

// Calls `method` of `object` with `args`, which end here.
@(private)
dynamic_call :: proc "contextless" (object: Object, method: StringName, args: []Variant) -> Variant {
	defer dynamic_drop(args)
	return object_call(object, method, ..args)
}

// `dynamic_call` at the end of this frame.
@(private)
dynamic_deferred :: proc "contextless" (object: Object, method: StringName, args: []Variant) {
	ret := object_call_deferred(object, method, ..args)
	gde.variant_destroy(&ret)
	dynamic_drop(args)
}

// `dynamic_call` for each node of `group`.
@(private)
dynamic_group :: proc "contextless" (tree: SceneTree, group, method: StringName, args: []Variant) {
	scene_tree_call_group(tree, group, method, ..args)
	dynamic_drop(args)
}

// Sends the RPC whose name `slot` holds from `object` to `peer`, 0 for every peer. `slot` is empty
// for a proc no class registered as an RPC.
@(private)
rpc_send :: proc "contextless" (object: Object, peer: i64, slot: ^StringName, args: []Variant, loc: runtime.Source_Code_Location) -> Error {
	defer dynamic_drop(args)
	if same_name(slot^, {}) {
		context = here()
		error("rpc: this proc is not registered as an RPC: give `method` an `rpc` mode", loc = loc)
		return .ERR_UNCONFIGURED
	}
	return node_rpc_id(Node(object), peer, slot^, ..args)
}

@(private)
dynamic_drop :: proc "contextless" (args: []Variant) {
	for &a in args { gde.variant_destroy(&a) }
}

// Where `method` keeps the name it registered RPC proc `f` under, for `rpc` and `rpc_id`. The name
// lasts as long as the process, as `intern`'s do.
@(private)
rpc_slot :: proc "contextless" ($f: $P) -> ^StringName {
	@(static) name: StringName
	return &name
}

// Keeps `name` in `slot` for a proc `method` registers as an RPC. Registering again after a reload
// in place finds the name there already.
@(private)
rpc_name :: proc(slot: ^StringName, name: cstring) {
	made := name_of(string(name))
	if same_name(slot^, {}) {
		slot^ = made
		return
	}
	assert(same_name(slot^, made), "godot_odin: one proc is an RPC under one name only")
	destroy[.STRING_NAME](&made)
}
