package godot

// Wiring a Node class does before its `_ready`, as GDScript's `@onready` does, plus the
// connections and groups `Options` names. It runs in the class's notification on
// NOTIFICATION_POST_ENTER_TREE while the node is not yet ready: after its children are ready,
// before NOTIFICATION_READY, and before any script's `_ready`, which cannot skip it. After
// `request_ready` it runs again: fields are looked up afresh, a connection already made is kept,
// and adding to a group twice does nothing.

import "base:runtime"
import "core:reflect"
import gde "../gdextension"

// A signal of the node at `from` ("." for the node itself) connected to the method `method` the
// class registered, made when the node gets ready. `flags` are `connect`'s own, such as
// `Object_ConnectFlags_CONNECT_DEFERRED | Object_ConnectFlags_CONNECT_ONE_SHOT`.
Connect :: struct {
	from:   string,
	signal: string,
	method: string,
	flags:  Object_ConnectFlags,
}

// The wiring of one class, made at registration from its `onready` fields and `Options`. Lives
// for the process.
@(private)
Ready :: struct {
	title:    string,
	fields:   []Ready_Field,
	connects: []Ready_Connect,
	groups:   []StringName,
}

// A field tagged `onready:"Path"`: the node at the path, as the field's type.
@(private)
Ready_Field :: struct {
	offset: uintptr,
	name:   string,
	text:   string,
	path:   NodePath,
	// The engine class tag of an engine class field; nil for a `^T` field of a registered class.
	tag:    rawptr,
	// `T` of a `^T` field, looked up in `class_by_type` when the node gets ready, since `T` may
	// register after this class.
	class:  typeid,
}

@(private)
Ready_Connect :: struct {
	text:   string,
	from:   NodePath,
	signal: StringName,
	method: StringName,
	flags:  i64,
}

// The class registered for each instance struct, for `^T` fields that `ready` fills.
@(private)
class_by_type: map[typeid]rawptr

// NodePaths that live until unload.
@(private)
owned_paths: [dynamic]^NodePath

@(private)
NOTIFICATION_POST_ENTER_TREE :: 27

// The wiring class `T` needs, nil when it has none. A class with wiring must extend Node.
@(private)
ready_of :: proc($T: typeid, title: string, parent: StringName, options: ^Options(T)) -> ^Ready {
	fields: [dynamic]Ready_Field
	for sf in reflect.struct_fields_zipped(T) {
		text, tagged := reflect.struct_tag_lookup(sf.tag, "onready")
		if !tagged { continue }
		append(&fields, ready_field(sf, text))
	}
	if len(fields) == 0 && len(options.connects) == 0 && len(options.groups) == 0 { return nil }
	assert(class_db_is_parent_class(class_db_singleton(), parent, intern("Node")), "godot_odin: onready fields, connects and groups need a class that extends Node")
	r := new(Ready)
	r.title = title
	r.fields = fields[:]
	r.connects = make([]Ready_Connect, len(options.connects))
	for k, i in options.connects {
		r.connects[i] = {text = k.from, from = owned_path(k.from), signal = owned_name(k.signal), method = owned_name(k.method), flags = i64(k.flags)}
	}
	r.groups = make([]StringName, len(options.groups))
	for g, i in options.groups { r.groups[i] = owned_name(g) }
	return r
}

@(private)
ready_field :: proc(sf: reflect.Struct_Field, text: string) -> Ready_Field {
	f := Ready_Field{offset = sf.offset, name = sf.name, text = text, path = owned_path(text)}
	ptr, is_ptr := runtime.type_info_base(sf.type).variant.(^runtime.Type_Info_Pointer)
	assert(is_ptr, "godot_odin: an onready field must be an engine class or a ^T of a registered class")
	if ptr.elem != nil {
		f.class = ptr.elem.id
		return f
	}
	named, ok := sf.type.variant.(^runtime.Type_Info_Named)
	assert(ok, "godot_odin: an onready field must be an engine class or a ^T of a registered class")
	sn := name_of(named.name)
	f.tag = gde.classdb_get_class_tag(&sn)
	destroy[.STRING_NAME](&sn)
	assert(f.tag != nil, "godot_odin: an onready field's type is not an engine class")
	return f
}

@(private)
owned_name :: proc(s: string) -> StringName {
	n := new(StringName)
	n^ = name_of(s)
	append(&owned, n)
	return n^
}

@(private)
owned_path :: proc(s: string) -> NodePath {
	p := new(NodePath)
	p^ = path_of(s)
	append(&owned_paths, p)
	return p^
}

// Fills the onready fields of `self`, the instance of `object`, then makes the connections and
// joins the groups. A missing or mistyped node leaves its field nil and logs an error.
@(private)
ready :: proc(r: ^Ready, object: Object, self: rawptr) {
	// The engine enters nodes into the tree on the main thread only.
	main_only("onready, connect and group wiring")
	node := Node(object)
	for &f in r.fields {
		at := (^rawptr)(uintptr(self) + f.offset)
		at^ = nil
		found := node_get_node_or_null(node, f.path)
		if found == nil {
			error("godot_odin: %s.%s: no node at \"%s\"", r.title, f.name, f.text)
			continue
		}
		if f.tag != nil {
			at^ = rawptr(gde.object_cast_to(gde.ConstObjectPtr(found), f.tag))
		} else {
			at^ = instance_raw(rawptr(found), class_by_type[f.class])
		}
		if at^ == nil { error("godot_odin: %s.%s: the node at \"%s\" is not of the field's class", r.title, f.name, f.text) }
	}
	for &k in r.connects {
		from := node_get_node_or_null(node, k.from)
		if from == nil {
			error("godot_odin: %s: no node at \"%s\" to connect", r.title, k.text)
			continue
		}
		call := callable_new_from_object_string_name(object, k.method)
		defer destroy[.CALLABLE](&call)
		if object_is_connected(Object(from), k.signal, call) { continue }
		if e := object_connect(Object(from), k.signal, call, k.flags); e != .OK {
			error("godot_odin: %s: connecting \"%s\" failed: %v", r.title, k.text, e)
		}
	}
	for g in r.groups { node_add_to_group(node, g, false) }
}
