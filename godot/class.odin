// Extension classes from plain Odin: an entry point, classes with an instance struct, methods taken
// from typed procs, properties, signals. Hand-written; the per-arity call dispatch is generated into
// gen_calls.odin.
//
//	@(export, link_name = "my_init")
//	my_init :: proc "c" (gpa: gde.InterfaceGetProcAddress, lib: gde.ClassLibraryPtr, init: ^gde.Initialization) -> gde.Bool {
//		return godot.entry(gpa, lib, init, register)
//	}
//	Walker :: struct { speed: f64 }
//	register :: proc() {
//		c := godot.class(Walker, "Walker", "Node3D")
//		godot.method(c, "walk", walk, {"time"}, {1.0})        // walk :: proc(self: ^Walker, time: f64) -> bool
//		godot.property(c, "speed", get_speed, set_speed)        // registers get_speed and set_speed
//	}
package godot

import "base:intrinsics"
import "base:runtime"
import "core:fmt"
import "core:reflect"
import gde "../gdextension"

// `fmt` is used only inside polymorphic procs, so a check of this package alone, which builds no
// instance of them, would flag the import as unused under -vet.
_ :: fmt

// The library handle the engine gave `entry`.
library: gde.ClassLibraryPtr

// The context every call from the engine runs in on the main thread: methods, notifications and
// callables may allocate. Any other thread's calls run in a copy with that thread's own temp
// allocator; `here` gives the calling thread's.
ctx: runtime.Context

// Calls that entered a registered method or struct field through the Variant path since load,
// counted in debug builds only and 0 in release builds. A typed GDScript call site arrives by
// ptrcall and leaves it unchanged, so a rise in a test shows an untyped call.
variant_calls: i64

// Most parameters a registered method takes, not counting `self`.
MAX_ARGS :: 13

// Marks a class with no instances: its methods are all static, and the engine cannot create one.
Static :: struct {}

// A registered class whose instances carry a `T`. Lives for the process.
Class :: struct($T: typeid) {
	// The engine's record of this class, which every instance's Object points to beside the
	// instance (`instance_slot`). Set by each instance made; first, so `instance_raw` reads it
	// without knowing `T`.
	extension:    rawptr,
	// The engine's type record for this class, read from its first instance; nil until then, or
	// when `gdtype_slot` is 0. With it set, `attach` writes the three words `object_set_instance`
	// would, without its class lookup and lock.
	gdtype:       rawptr,
	name:         StringName,
	title:        string,
	parent:       StringName,
	notification: proc(self: ^T, what: i64),
	options:      Options(T),
	// What the class wires before its `_ready` (see ready.odin); nil when nothing.
	ready:        ^Ready,
	layout:       Layout,
	// Engine virtuals this class overrides, which `override` adds.
	virtuals:     [dynamic]^Virtual,
	// The RPC config of each method registered with one, set on every instance as it is made.
	rpcs:         [dynamic]^Rpc_Config,
	// An abstract class's error for a bare instance (`check_abstract`); nil for any other class.
	abstract_text: cstring,
}

// How a method is called over the network, as GDScript's `@rpc` annotation sets it; `method`
// takes one. The zero value is no RPC. With `mode` set, the other fields default as `@rpc` does:
// reliable, not called on the caller too, on channel 0.
RPC :: struct {
	mode:       RPC_Mode,
	transfer:   RPC_Transfer,
	// The caller runs the method too, as `@rpc("call_local")` does.
	call_local: bool,
	channel:    i32,
}

// Who may call an RPC: only the node's multiplayer authority, or any peer.
RPC_Mode :: enum u8 {
	NONE,
	AUTHORITY,
	ANY_PEER,
}

// How an RPC's packets travel, as `MultiplayerPeer.TransferMode` names them. RELIABLE is first so
// that it is the default, as it is for `@rpc`.
RPC_Transfer :: enum u8 {
	RELIABLE,
	UNRELIABLE,
	UNRELIABLE_ORDERED,
}

// One method's RPC config as `Node.rpc_config` takes it, made once when the method registers and
// destroyed at unload.
@(private)
Rpc_Config :: struct {
	method: StringName,
	config: Variant,
}

// What a class does beyond its fields and methods, given to `class`. Every hook is optional, and the
// engine calls into Odin only for the ones set.
Options :: struct($T: typeid) {
	// The class runs only in a running game: in the editor its instances are placeholders, and its
	// overrides and `notification` stay off, as for a script without `@tool`.
	runtime:       bool,
	// The class is abstract, as GDScript's `@abstract` makes one: scripts extend it, and the editor
	// never offers it in its Create dialog or resource pickers. An instance that ends its first
	// frame with no script attached logs an engine error naming the class. The engine cannot refuse
	// the `.new()` itself, since a script that extends the class is made through that same call, so
	// the error comes one frame later, at the end of the frame the instance was made in. An
	// instance freed within that frame logs nothing. One a threaded resource load makes is checked
	// on the loader's thread once the resource is loaded, and one a worker task makes, on the main
	// thread at the end of the frame. Not with `T` = `Static`, which is abstract already.
	abstract:      bool,
	// Runs on each new instance once its `T` is set and bound to its object, as `_init` does,
	// before NOTIFICATION_POSTINITIALIZE. A hot reload gives a live object a fresh `T`, and `init`
	// runs on that too; the engine sets the saved properties back afterwards.
	init:          proc(self: ^T),
	// Runs once on each instance, just before its `T` is released and its memory freed: when the
	// object is deleted, after NOTIFICATION_PREDELETE, and when a hot reload frees the old `T`. The
	// object is still whole, and the `T` still holds its fields. Both hooks run on the thread that
	// makes or frees the object, which may be any thread.
	destroy:       proc(self: ^T),
	// Reads property `name`, one `property_list` names, as `Object._get` does. False for a name it
	// does not own, and the engine goes on to the class's registered properties.
	get:           proc(self: ^T, name: StringName) -> (Variant, bool),
	// Writes property `name`, as `Object._set` does; `value` is borrowed. False for a name it does
	// not own.
	set:           proc(self: ^T, name: StringName, value: ^Variant) -> bool,
	// Appends the properties `get` and `set` serve, as `Object._get_property_list` does. Asked
	// whenever the inspector or a save walks the object's properties.
	property_list: proc(self: ^T, list: ^[dynamic]Property),
	// Whether property `name` has a value to revert to, and that value, for the inspector's revert
	// arrow, as `Object._property_can_revert` and `_property_get_revert` do.
	can_revert:    proc(self: ^T, name: StringName) -> bool,
	get_revert:    proc(self: ^T, name: StringName) -> (Variant, bool),
	// Edits how any property of the object shows, its registered fields included, as
	// `Object._validate_property` does: change `info.usage` or `info.hint`, or the hint text
	// through `set_hint_string`.
	validate:      proc(self: ^T, info: ^gde.PropertyInfo),
	// The object's text for `print` and `str`, as `Object._to_string` does. Temp memory will do.
	to_string:     proc(self: ^T) -> string,
	// Groups each instance joins, and signals connected to its methods, when it gets ready, before
	// its `_ready`. For a class that extends Node only.
	groups:        []string,
	connects:      []Connect,
}

// One property `Options.property_list` reports. Text may be temp memory: the core copies it.
// `usage` 0 stands for PROPERTY_USAGE_DEFAULT, since a property with no usage would not show.
Property :: struct {
	name:        string,
	type:        gde.VariantType,
	hint:        PropertyHint,
	hint_string: string,
	usage:       PropertyUsageFlags,
	// The class an OBJECT property holds, or the "Class.Enum" an enum property names.
	class_name:  string,
}

// One override of an engine virtual: the name and API hash the engine asks for it by, and the
// trampoline that calls the Odin proc from ptrcall slots. Lives for the process.
@(private)
Virtual :: struct {
	name: StringName,
	hash: u32,
	call: gde.ClassCallVirtual,
}

// One registered method: the Odin proc and what the Variant path needs to check and fill its
// arguments. Lives for the process.
@(private)
Method :: struct {
	types:    [MAX_ARGS]gde.VariantType,
	count:    i32,
	required: i32,
	defaults: [MAX_ARGS]Variant,
}

// The allocation behind every instance: this header, then the `T` at HEADER bytes.
@(private)
Header :: struct {
	object: Object,
	class:  rawptr,
}
@(private)
HEADER :: 16

@(private)
registered: [dynamic]^StringName
// The parent of each of `registered`, at the same index.
@(private)
parents: [dynamic]^StringName
// Engine classes `uses_classes` named, for the editor's build profile.
@(private)
classes_used: [dynamic]cstring
// The procs `main_loop` registered.
@(private)
on_startup, on_shutdown, on_frame: proc()
// How many of `registered` came from `register`; the rest came from `editor`, at the editor level.
@(private)
scene_classes: int
// Classes `editor_plugin` added to the editor, removed at the editor level's deinit.
@(private)
plugins: [dynamic]^StringName
// Names `register_singleton` gave the engine, unregistered at unload before `unload` runs.
@(private)
singletons: [dynamic]^StringName
@(private)
on_editor: proc()
@(private)
registering_editor: bool
// Names that live until unload: class, parent, signal and argument class names.
@(private)
owned: [dynamic]^StringName
// Every class's RPC configs, destroyed at unload.
@(private)
owned_rpcs: [dynamic]^Rpc_Config
@(private)
on_register: proc()
@(private)
on_unload: proc()
@(private)
class_docs: string
@(private)
empty_name: StringName
@(private)
empty_string: String
@(private)
emit_bind: gde.MethodBindPtr
// Binding callbacks for an instance: the header is freed with the instance, not the binding.
@(private)
no_binding: gde.InstanceBindingCallbacks
// Bytes into an engine Object where it keeps the instance `object_set_instance` gave it, with its
// class record in the word before; 0 when `find_instance_slot` could not prove that layout, and
// every instance then carries an instance binding instead. An instance binding costs the engine an
// allocation per object and a mutex on every reference change, so the slot is read when it can be.
@(private)
instance_slot: uintptr
@(private)
slot_checked: bool
// Bytes into an engine Object where it keeps its type record, which `object_set_instance` also
// sets; 0 when `find_instance_slot` could not prove it, or in an editor build, whose
// `object_set_instance` also tracks each instance for hot reload, and every instance then takes
// the engine's call.
@(private)
gdtype_slot: uintptr

// The extension's entry point: loads the interface and calls `register` at the scene level, where
// every game class registers. `editor` runs at the editor level, only in the editor, for classes the
// editor alone uses: an EditorPlugin (see `editor_plugin`), an inspector plugin. At unload the editor
// classes unregister first; then `register_singleton`'s names go, `unload` runs, to release what the
// library holds, and the scene classes unregister in reverse. `docs` is class reference XML
// (tools/odin_docgen.py), handed to the editor's help at the editor level; empty loads none.
entry :: proc "contextless" (
	get_proc_address: gde.InterfaceGetProcAddress,
	lib: gde.ClassLibraryPtr,
	init: ^gde.Initialization,
	register: proc(),
	unload: proc() = nil,
	docs: string = "",
	editor: proc() = nil,
) -> gde.Bool {
	// The one context built from scratch: no thread has a record yet, and this one becomes main's.
	context = runtime.default_context()
	context.assertion_failure_proc = assertion_failure
	context.logger = {engine_logger, nil, .Debug, {}}
	ctx = context
	join_main_thread()
	gde.load_interface(get_proc_address)
	if crash_stayed {
		// The first load's state is still here, what it destroyed at its unload included.
		error("odin: this library cannot load again: its first load stayed in the process, for another library's signal handler. Restart Godot to load it")
		return 0
	}
	library = lib
	on_register = register
	on_unload = unload
	on_editor = editor
	class_docs = docs
	init.minimum_initialization_level = .INITIALIZATION_SCENE
	init.initialize = initialize
	init.deinitialize = deinitialize
	return 1
}

@(private)
initialize :: proc "c" (userdata: rawptr, level: gde.InitializationLevel) {
	main_tp = thread_pointer()
	if level == .INITIALIZATION_EDITOR {
		if class_docs != "" && gde.editor_help_load_xml_from_utf8_chars_and_len != nil {
			gde.editor_help_load_xml_from_utf8_chars_and_len(cstring(raw_data(class_docs)), gde.Int(len(class_docs)))
		}
		if on_editor == nil { return }
		// A call mark, as for any call from the engine: registering takes temp (formatted names),
		// and without one it stays held for the life of the process.
		mark := enter()
		context = call_context(mark)
		registering_editor = true
		on_editor()
		registering_editor = false
		return
	}
	if level != .INITIALIZATION_SCENE { return }
	// A call mark, as for any call from the engine: registering takes temp (formatted names),
	// and without one it stays held for the life of the process.
	mark := enter()
	context = call_context(mark)
	crash_report_install()
	thread_end_open()
	load_variants()
	crash_file_install()
	if crash_watching { main_loop_register() }
	check_quaternion_version()
	check_caps_version()
	check_replaced_version()
	empty_name = static_name("")
	load_member_names()
	gde.string_new_with_latin1_chars(&empty_string, "")
	emit_bind = method_bind("Object", "emit_signal", 4047867050)
	on_register()
	scene_classes = len(registered)
	gde.editor_register_get_classes_used_callback(library, report_classes_used)
}

// Names engine classes this library uses, beyond the parents of its classes, which count already,
// for the editor's build profile: "Detect from Project" keeps each one in the engine build it
// makes. Name the engine classes your code constructs, loads or calls into; a profile without one
// compiles it out. Call it from `register`.
uses_classes :: proc(names: ..cstring) {
	context.allocator = ctx.allocator
	append(&classes_used, ..names)
}

// Appends to `out` the engine classes this library needs, as the editor's build profile asks:
// the parent of each class it registers that is not its own, and the names `uses_classes` gave.
// Each parent comes once; the editor drops a name that is not a class.
classes_used_into :: proc(out: ^PackedStringArray) {
	outer: for p, i in parents {
		for r in registered { if same_name(p^, r^) { continue outer } }
		for q in parents[:i] { if same_name(p^, q^) { continue outer } }
		s := string_new_from_string_name(p^)
		packed_string_array_push_back(out, s)
		destroy[.STRING](&s)
	}
	for name in classes_used {
		s := string_of(string(name))
		packed_string_array_push_back(out, s)
		destroy[.STRING](&s)
	}
}

@(private)
report_classes_used :: proc "c" (out: gde.TypePtr) {
	mark := enter()
	context = call_context(mark)
	classes_used_into((^PackedStringArray)(out))
}

// Runs `startup` once, at the end of the engine's start, after the main scene and autoloads are
// set up (at once for a library loaded after that, as on a hot reload); `frame` once per main loop
// iteration, after the frame is processed and drawn; `shutdown` once, as the engine shuts down,
// before it frees its servers, or when the library unloads first. Each may be nil. Call it from `register`; a second call replaces
// the procs of the first.
main_loop :: proc(startup: proc() = nil, shutdown: proc() = nil, frame: proc() = nil) {
	on_startup, on_shutdown, on_frame = startup, shutdown, frame
	main_loop_register()
}

// Hands the engine the main loop callbacks `main_loop` set, and the frame callback when the editor
// watches for a game's crash report (crash.odin).
@(private)
main_loop_register :: proc "contextless" () {
	calls: gde.MainLoopCallbacks
	if on_startup != nil { calls.startup_func = startup_call }
	if on_shutdown != nil { calls.shutdown_func = shutdown_call }
	if on_frame != nil || crash_watching { calls.frame_func = frame_call }
	gde.register_main_loop_callbacks(library, &calls)
}

@(private)
startup_call :: proc "c" () {
	mark := enter()
	context = call_context(mark)
	on_startup()
}

@(private)
shutdown_call :: proc "c" () {
	mark := enter()
	context = call_context(mark)
	on_shutdown()
}

@(private)
frame_call :: proc "c" () {
	mark := enter()
	context = call_context(mark)
	if crash_watching { crash_watch() }
	if on_frame != nil { on_frame() }
}

// The newest engine minor version whose behaviour changes the replaced builtin methods follow
// (see docs/replaced.md). Raise it, with that page's "Checked against" column, once
// `example/build.sh` passes on a newer engine.
@(private) REPLACED_CHECKED_MAJOR :: 4
@(private) REPLACED_CHECKED_MINOR :: 9

// Warns once at load when the engine is newer than the replaced methods were checked against.
// The replacements still run: a newer engine may have changed a method they mirror.
@(private)
check_replaced_version :: proc() {
	v: gde.GodotVersion2
	gde.get_godot_version2(&v)
	if v.major < REPLACED_CHECKED_MAJOR || (v.major == REPLACED_CHECKED_MAJOR && v.minor <= REPLACED_CHECKED_MINOR) { return }
	warn("godot-odin: the replaced builtin methods were checked up to Godot %d.%d, not on %d.%d. " +
		"Run example/build.sh against this engine before relying on them (see docs/replaced.md).",
		REPLACED_CHECKED_MAJOR, REPLACED_CHECKED_MINOR, v.major, v.minor)
}

@(private)
deinitialize :: proc "c" (userdata: rawptr, level: gde.InitializationLevel) {
	mark := enter()
	context = call_context(mark)
	if level == .INITIALIZATION_EDITOR {
		for i := len(plugins) - 1; i >= 0; i -= 1 { gde.editor_remove_plugin(plugins[i]) }
		clear(&plugins)
		for i := len(registered) - 1; i >= scene_classes; i -= 1 {
			gde.classdb_unregister_extension_class(library, registered[i])
		}
		resize(&registered, scene_classes)
		return
	}
	if level != .INITIALIZATION_SCENE { return }
	audio_unload_lock()
	engine := engine_singleton()
	for i := len(singletons) - 1; i >= 0; i -= 1 { engine_unregister_singleton(engine, singletons[i]^) }
	coroutine_close()
	if on_unload != nil { on_unload() }
	preloads_close()
	gpu_close()
	for i := len(registered) - 1; i >= 0; i -= 1 {
		gde.classdb_unregister_extension_class(library, registered[i])
	}
	for name in owned { destroy[.STRING_NAME](name) }
	for path in owned_paths { destroy[.NODE_PATH](path) }
	clear(&owned_paths)
	for r in owned_rpcs {
		destroy[.STRING_NAME](&r.method)
		gde.variant_destroy(&r.config)
	}
	clear(&owned_rpcs)
	name_cache_close()
	containers_close()
	thread_end_close()
	crash_report_uninstall()
}

// Registers class `name` extending the engine class `parent`. Each instance carries a `T`, zeroed
// or as `fields` sets it, freed with the object; `notification` receives the object's notifications.
// `options`, when given, sets the class's other hooks (`Options`). `T` = `Static` registers an
// abstract class for static methods only. `parent` is an engine class: an extension class, this
// library's or another's, is refused with an engine error, and the class is not registered (see
// `class_options`). So is a second class of the same `T`, `Static` apart.
class :: proc {
	class_plain,
	class_options,
}

@(private)
class_plain :: proc($T: typeid, name, parent: cstring, notification: proc(self: ^T, what: i64) = nil, loc := #caller_location) -> ^Class(T) {
	return class_options(T, name, parent, notification, Options(T){}, loc)
}

@(private)
class_options :: proc($T: typeid, name, parent: cstring, notification: proc(self: ^T, what: i64), options: Options(T), loc := #caller_location) -> ^Class(T) {
	context.allocator = ctx.allocator
	#assert(align_of(T) <= HEADER)
	c := new(Class(T))
	gde.string_name_new_with_utf8_chars(&c.name, name)
	gde.string_name_new_with_utf8_chars(&c.parent, parent)
	// An extension parent would construct its own instance under the child's, which the child's
	// then replaces: one leaked instance per object, and the parent's notifications lost. Refused,
	// and never registered with the engine; a registration made on `c` after this fails in the
	// engine. This library's classes are named as such; any other extension class, from another
	// library in Odin or C++, the engine reports by its API type.
	ours := false
	for r in registered {
		if same_name(r^, c.parent) { ours = true; break }
	}
	// The API type is asked of a class that exists only: the engine logs an error for any other.
	db := class_db_singleton()
	api := class_db_class_get_api_type(db, c.parent) if class_db_class_exists(db, c.parent) else .API_NONE
	if ours || api == .API_EXTENSION || api == .API_EDITOR_EXTENSION {
		error(
			"godot_odin: class %s refused: its parent %s is %s, and an Odin class cannot extend another extension class. Use composition: extend %s's engine parent, embed %s's struct in %s's, and call %s's procs from %s's notification and ready",
			name, parent, "an Odin class of this library" if ours else "an extension class of another library", parent, parent, name, parent, name, loc = loc,
		)
		append(&owned, &c.name, &c.parent)
		return c
	}
	// A struct leads back to one class: a second would take the first's place wherever a `^T` is
	// checked, and the first's objects would read as nil there. Refused as above. `Static` has no
	// instances to check, so any number of classes share it.
	when T != Static {
		if first := (^Class(T))(class_slot(T)^); first != nil {
			error(
				"godot_odin: class %s refused: its struct %v is already the class %s, and a struct makes one class. Give %s a struct of its own: a distinct %v, or one that embeds it",
				name, typeid_of(T), first.title, name, typeid_of(T), loc = loc,
			)
			append(&owned, &c.name, &c.parent)
			return c
		}
	}
	c.title = string(name)
	c.notification = notification
	c.options = options
	class_slot(T)^ = c
	class_by_type[T] = c
	when T != Static { c.ready = ready_of(T, c.title, c.parent, &c.options) }
	if options.abstract {
		c.abstract_text = fmt.caprintf("%s is abstract: make an instance of a script that extends it", c.title)
	}

	create :: proc "c" (userdata: rawptr, notify_postinitialize: gde.Bool) -> gde.ObjectPtr {
		c := (^Class(T))(userdata)
		// A RefCounted object returns holding the one reference its caller takes over.
		object := gde.classdb_construct_object3(&c.parent)
		h := attach(c, object)
		apply_rpcs(c.rpcs[:], object)
		if c.options.init != nil {
			mark := enter()
			context = call_context(mark)
			c.options.init(self_of(T, h))
		}
		if c.options.abstract { abstract_queue(c.abstract_text, object) }
		if notify_postinitialize != 0 { object_notification(Object(object), 0, false) }
		return object
	}
	// A hot reload freed the instance of `object` and re-registered the class: give the live object
	// a fresh `T`. The engine sets the saved properties back afterwards.
	recreate :: proc "c" (userdata: rawptr, object: gde.ObjectPtr) -> gde.ClassInstancePtr {
		main_only("hot reload")
		c := (^Class(T))(userdata)
		instance := attach(c, object)
		// The node kept its configs; set them again, since the reloaded class may change them.
		apply_rpcs(c.rpcs[:], object)
		if c.options.init != nil {
			mark := enter()
			context = call_context(mark)
			c.options.init(self_of(T, instance))
		}
		// A node already ready gets no second POST_ENTER_TREE: wire the fresh `T` now.
		if c.ready != nil && node_is_node_ready(Node(object)) {
			mark := enter()
			context = call_context(mark)
			ready(c.ready, Object(object), self_of(T, instance))
		}
		return instance
	}
	// Makes the instance behind `object`: the header and a `T` as `fields` sets it.
	attach :: proc "contextless" (c: ^Class(T), object: gde.ObjectPtr) -> gde.ClassInstancePtr {
		l := &c.layout
		h := (^Header)(static_alloc(uint(HEADER + size_of(T) + l.extra)))
		h^ = {object = Object(object), class = c}
		self := rawptr(uintptr(h) + HEADER)
		if l.template != nil {
			intrinsics.mem_copy(self, l.template, size_of(T))
		} else {
			intrinsics.mem_zero(self, size_of(T))
		}
		if l.counted {
			mark := enter()
			context = call_context(mark)
			fields_init(l, self)
		}
		// Acquire, paired with the release store below: a set `gdtype` comes with `extension` and
		// the slots stored before it.
		if gdtype := intrinsics.atomic_load_explicit(&c.gdtype, .Acquire); gdtype != nil {
			put_instance(object, intrinsics.atomic_load_explicit(&c.extension, .Relaxed), h, gdtype)
			return h
		}
		mark := enter()
		context = call_context(mark)
		checked := intrinsics.atomic_load_explicit(&slot_checked, .Acquire)
		if !checked && !on_main_thread() {
			// Only the main thread probes. Until it has, an instance made elsewhere carries both
			// records, so it reads back whichever way the probe decides.
			gde.object_set_instance(object, &c.name, h)
			gde.object_set_instance_binding(object, library, h, &no_binding)
			return h
		}
		before: [SCAN_WORDS]rawptr
		if !checked { before = ([^][SCAN_WORDS]rawptr)(object)[0] }
		gde.object_set_instance(object, &c.name, h)
		if !checked { find_instance_slot(object, h, &before) }
		slot := intrinsics.atomic_load_explicit(&instance_slot, .Relaxed)
		if slot == 0 {
			gde.object_set_instance_binding(object, library, h, &no_binding)
			return h
		}
		// `extension` first, then `gdtype` with release: a thread that sees `gdtype` set sees
		// `extension` too. Every instance of the class stores the same two words.
		intrinsics.atomic_store_explicit(&c.extension, (^rawptr)(uintptr(object) + slot - size_of(rawptr))^, .Relaxed)
		if gs := intrinsics.atomic_load_explicit(&gdtype_slot, .Relaxed); gs != 0 {
			intrinsics.atomic_store_explicit(&c.gdtype, (^rawptr)(uintptr(object) + gs)^, .Release)
		}
		return h
	}
	// The engine frees each instance once, from the object's deletion or a hot reload, and forgets
	// it after; `destroy` runs only here, so it runs once.
	free :: proc "c" (userdata: rawptr, instance: gde.ClassInstancePtr) {
		c := (^Class(T))(userdata)
		if c.options.destroy != nil {
			mark := enter()
			context = call_context(mark)
			c.options.destroy(self_of(T, instance))
		}
		l := &c.layout
		if l.counted {
			mark := enter()
			context = call_context(mark)
			fields_release(l, rawptr(uintptr(instance) + HEADER))
		}
		static_free(instance)
	}
	notify :: proc "c" (instance: gde.ClassInstancePtr, what: i32, reversed: gde.Bool) {
		mark := enter()
		context = call_context(mark)
		h := (^Header)(instance)
		c := (^Class(T))(h.class)
		if c.ready != nil && what == NOTIFICATION_POST_ENTER_TREE && !node_is_node_ready(Node(h.object)) {
			ready(c.ready, h.object, self_of(T, instance))
		}
		if c.notification != nil { c.notification(self_of(T, instance), i64(what)) }
	}

	// The engine asks once per object and virtual, then calls the trampoline it got directly: the
	// search is off the per-call path.
	virtual_func :: proc "c" (userdata: rawptr, name: gde.ConstStringNamePtr, hash: u32) -> gde.ClassCallVirtual {
		want := (^StringName)(name)^
		for v in (^Class(T))(userdata).virtuals {
			if same_name(v.name, want) && v.hash == hash { return v.call }
		}
		return nil
	}

	info := gde.ClassCreationInfo6 {
		is_exposed     = 1,
		is_runtime     = gde.Bool(options.runtime),
		// Hidden from the editor's Create dialog and pickers; `.new()` still makes one.
		is_virtual     = gde.Bool(options.abstract),
		class_userdata = c,
	}
	when T == Static {
		assert(!options.abstract, "godot_odin: a Static class is abstract already")
		info.is_abstract = 1
	} else {
		info.create_instance_func = create
		info.free_instance_func = free
		info.recreate_instance_func = recreate
		info.get_virtual_func = virtual_func
		// Every notification the object gets would cross into `notify`: only a class with a handler
		// or wiring pays.
		if notification != nil || c.ready != nil { info.notification_func = notify }
		hook_properties(&info, options)
		hook_inspector(&info, options)
	}
	gde.classdb_register_extension_class6(library, &c.name, &c.parent, &info)
	// The engine refuses a parent it does not know, an Odin class registered later included, with
	// its own error. The class then is not kept: unload would unregister a class the engine lacks.
	if !class_db_class_exists(class_db_singleton(), c.name) {
		class_slot(T)^ = nil
		delete_key(&class_by_type, T)
		append(&owned, &c.name, &c.parent)
		return c
	}
	append(&registered, &c.name)
	append(&parents, &c.parent)
	append(&owned, &c.name, &c.parent)
	return c
}

// The `Options` of the class `instance` belongs to.
@(private)
options_of :: #force_inline proc "contextless" ($T: typeid, instance: gde.ClassInstancePtr) -> ^Options(T) {
	return &(^Class(T))((^Header)(instance).class).options
}

// Points `info` at the trampolines of the property hooks `options` sets (`get`, `set`,
// `property_list`); the engine skips the ones left nil.
@(private)
hook_properties :: proc(info: ^gde.ClassCreationInfo6, options: Options($T)) {
	// A field answers here, before the engine's own lookup: the class table search and the method
	// wrapper behind a property's getter and setter cost more than the field read itself.
	get :: proc "c" (instance: gde.ClassInstancePtr, name: gde.ConstStringNamePtr, ret: gde.VariantPtr) -> gde.Bool {
		want := (^StringName)(name)^
		if f := field_named(&(^Class(T))((^Header)(instance).class).layout, want); f != nil {
			err: gde.CallError
			field_get_call(f, instance, nil, 0, ret, &err)
			return 1
		}
		o := options_of(T, instance)
		if o.get == nil { return 0 }
		mark := enter()
		context = call_context(mark)
		v, ok := o.get(self_of(T, instance), want)
		if !ok { return 0 }
		// The engine's `ret` holds null, which needs no destroy.
		(^Variant)(ret)^ = v
		return 1
	}
	set :: proc "c" (instance: gde.ClassInstancePtr, name: gde.ConstStringNamePtr, value: gde.ConstVariantPtr) -> gde.Bool {
		want := (^StringName)(name)^
		if f := field_named(&(^Class(T))((^Header)(instance).class).layout, want); f != nil {
			// Left to the engine: it finds the hooked setter and calls it, or none and leaves the value.
			if f.setter != .STORE { return 0 }
			// A value the field cannot take falls through to the engine's setter, which fails the
			// same way and reports it.
			args := [1]gde.ConstVariantPtr{value}
			err: gde.CallError
			field_set_call(f, instance, &args[0], 1, nil, &err)
			return gde.Bool(err.error == .OK)
		}
		o := options_of(T, instance)
		if o.set == nil { return 0 }
		mark := enter()
		context = call_context(mark)
		return gde.Bool(o.set(self_of(T, instance), want, (^Variant)(value)))
	}
	list :: proc "c" (instance: gde.ClassInstancePtr, count: [^]u32) -> ^gde.PropertyInfo {
		mark := enter()
		context = call_context(mark)
		props := make([dynamic]Property, context.temp_allocator)
		options_of(T, instance).property_list(self_of(T, instance), &props)
		count[0] = u32(len(props))
		return property_infos(props[:])
	}
	free_list :: proc "c" (instance: gde.ClassInstancePtr, list: ^gde.PropertyInfo, count: u32) {
		context = here()
		free_property_infos(list, int(count))
	}
	// The fields are not known yet (`fields` comes after `class`), so every class takes the hooks;
	// one with no fields pays a length check on each engine property.
	info.get_func = get
	info.set_func = set
	if options.property_list != nil {
		info.get_property_list_func = list
		info.free_property_list_func = free_list
	}
}

// Points `info` at the trampolines of the inspector and text hooks `options` sets (`can_revert`,
// `get_revert`, `validate`, `to_string`); the engine skips the ones left nil.
@(private)
hook_inspector :: proc(info: ^gde.ClassCreationInfo6, options: Options($T)) {
	can_revert :: proc "c" (instance: gde.ClassInstancePtr, name: gde.ConstStringNamePtr) -> gde.Bool {
		mark := enter()
		context = call_context(mark)
		return gde.Bool(options_of(T, instance).can_revert(self_of(T, instance), (^StringName)(name)^))
	}
	get_revert :: proc "c" (instance: gde.ClassInstancePtr, name: gde.ConstStringNamePtr, ret: gde.VariantPtr) -> gde.Bool {
		mark := enter()
		context = call_context(mark)
		v, ok := options_of(T, instance).get_revert(self_of(T, instance), (^StringName)(name)^)
		if !ok { return 0 }
		(^Variant)(ret)^ = v
		return 1
	}
	validate :: proc "c" (instance: gde.ClassInstancePtr, info: ^gde.PropertyInfo) -> gde.Bool {
		mark := enter()
		context = call_context(mark)
		options_of(T, instance).validate(self_of(T, instance), info)
		return 1
	}
	to_string :: proc "c" (instance: gde.ClassInstancePtr, valid: ^gde.Bool, out: gde.StringPtr) {
		mark := enter()
		context = call_context(mark)
		text := options_of(T, instance).to_string(self_of(T, instance))
		// The engine's `out` is an empty String, which needs no destroy.
		gde.string_new_with_utf8_chars_and_len(out, cstring(raw_data(text)), gde.Int(len(text)))
		valid^ = 1
	}
	if options.can_revert != nil { info.property_can_revert_func = can_revert }
	if options.get_revert != nil { info.property_get_revert_func = get_revert }
	if options.validate != nil { info.validate_property_func = validate }
	if options.to_string != nil { info.to_string_func = to_string }
}

// The engine's copy of `props`: one allocation holding the PropertyInfos and, after them, the names
// and hint texts they point to, which `free_property_infos` destroys. Nil for none.
@(private)
property_infos :: proc(props: []Property) -> ^gde.PropertyInfo {
	n := len(props)
	if n == 0 { return nil }
	Text :: struct {
		name, class: StringName,
		hint:        String,
	}
	block := ([^]u8)(static_alloc(uint(n * (size_of(gde.PropertyInfo) + size_of(Text)))))
	infos := ([^]gde.PropertyInfo)(block)
	texts := ([^]Text)(&block[n * size_of(gde.PropertyInfo)])
	for p, i in props {
		texts[i] = {name = name_of(p.name), class = name_of(p.class_name), hint = string_of(p.hint_string)}
		usage := p.usage if p.usage != {} else PropertyUsageFlags_PROPERTY_USAGE_DEFAULT
		infos[i] = {
			type_       = p.type,
			name        = &texts[i].name,
			class_name  = &texts[i].class,
			hint        = u32(p.hint),
			hint_string = &texts[i].hint,
			usage       = u32(usage),
		}
	}
	return &infos[0]
}

@(private)
free_property_infos :: proc "contextless" (list: ^gde.PropertyInfo, count: int) {
	if list == nil { return }
	infos := ([^]gde.PropertyInfo)(list)
	for i in 0 ..< count {
		destroy[.STRING_NAME](infos[i].name)
		destroy[.STRING_NAME](infos[i].class_name)
		destroy[.STRING](infos[i].hint_string)
	}
	static_free(list)
}

// Replaces the hint text of `info`, a property `Options.validate` is editing, with `text`.
set_hint_string :: proc "contextless" (info: ^gde.PropertyInfo, text: string) {
	destroy[.STRING](info.hint_string)
	(^String)(info.hint_string)^ = string_of(text)
}

// Makes `f` class `c`'s override of the virtual `name` of the engine class `engine_class`, with API
// hash `hash`. The class must extend that one, and override a virtual once. The generated
// `override_<class><virtual>` procs call this with the hash and a signature checked against the
// virtual's; arguments and the return cross as they do for a method's ptrcall. `f` is a constant, so
// each override gets its own trampoline that calls `f` directly, and the engine calls that.
override :: proc(c: ^Class($T), engine_class, name: cstring, hash: u32, $f: $P) where intrinsics.type_is_proc(P) {
	context.allocator = ctx.allocator
	#assert(intrinsics.type_proc_parameter_count(P) >= 1 && intrinsics.type_proc_parameter_type(P, 0) == ^T)
	RET :: intrinsics.type_proc_return_count(P)
	call :: proc "c" (instance: gde.ClassInstancePtr, args: [^]gde.ConstTypePtr, ret: gde.TypePtr) {
		mark := enter()
		context = call_context(mark)
		c := Call{self = self_of(T, instance), slots = args}
		when RET == 1 {
			R :: intrinsics.type_proc_return_type(P, 0)
			to_slot(ret, invoke_ret(f, R, true, true, &c))
		} else {
			invoke_void(f, true, true, &c)
		}
	}
	v := new(Virtual)
	gde.string_name_new_with_utf8_chars(&v.name, name)
	check_override(c.title, c.parent, c.virtuals[:], engine_class, name, v.name)
	v.hash = hash
	v.call = call
	append(&c.virtuals, v)
	append(&owned, &v.name)
}

// Stops at an override the engine would never call: of a class the overriding one does not extend, or
// a second one of a virtual, where the first would win.
@(private)
check_override :: proc(title: string, parent: StringName, virtuals: []^Virtual, engine_class, name: cstring, name_sn: StringName) {
	owner := name_of(string(engine_class))
	defer destroy[.STRING_NAME](&owner)
	if !class_db_is_parent_class(class_db_singleton(), parent, owner) {
		fmt.panicf("godot_odin: class %s cannot override %s.%s: it does not extend %s", title, engine_class, name, engine_class)
	}
	for v in virtuals {
		if same_name(v.name, name_sn) { fmt.panicf("godot_odin: class %s overrides %s.%s twice", title, engine_class, name) }
	}
}

// The engine object behind an instance's `self`.
object_of :: #force_inline proc "contextless" (self: ^$T) -> Object {
	return (^Header)(uintptr(self) - HEADER).object
}

// The engine object behind `self` on its way to the engine. Only an instance the engine or
// `make_instance` made has one: a pointer to anything else stops here, by name, where the engine
// would take whatever lies in front of it for an object.
@(private)
instance_object :: #force_inline proc "contextless" (self: ^$T) -> rawptr {
	h := (^Header)(uintptr(self) - HEADER)
	c := class_slot(T)^
	if c == nil || h.class != c { not_an_instance(T) }
	return rawptr(h.object)
}

@(private, cold)
not_an_instance :: #force_no_inline proc "contextless" ($T: typeid) -> ! {
	context = here()
	fmt.panicf("godot_odin: this ^%v is no instance the engine knows; make one with make_instance", typeid_of(T))
}

// A new instance of the registered class `T`. A RefCounted one starts with one reference, which
// the caller owns: returning it from a method hands it over, else drop it with `release`.
make_instance :: proc "contextless" ($T: typeid) -> ^T {
	c := (^Class(T))(class_slot(T)^)
	if c == nil { return nil }
	return (^T)(instance_raw(rawptr(gde.classdb_construct_object3(&c.name)), c))
}

// `self` with one more reference when it is RefCounted, for returning an instance that is kept.
share :: proc "contextless" (self: ^$T) -> ^T {
	if self == nil { return nil }
	context = here()
	if rc := counted_object(rawptr(object_of(self))); rc != nil { ref_counted_reference(rc) }
	return self
}

// The engine object behind `from`: an Odin instance's `self`, or an engine object such as a Button
// as it is. What `emit` and `connect` take as a signal's source.
@(private)
object_from :: #force_inline proc "contextless" (from: $S) -> Object {
	when intrinsics.type_is_pointer(S) && intrinsics.type_base_type(S) != rawptr {
		return object_of(from)
	} else {
		#assert(intrinsics.type_base_type(S) == rawptr, "godot_odin: a signal's source is an Odin instance or an engine object")
		return Object(rawptr(from))
	}
}

// The `T` behind `obj` when it is an instance of class `c`, else nil.
instance_of :: proc "contextless" (obj: $O, c: ^Class($T)) -> ^T where intrinsics.type_base_type(O) == rawptr {
	return (^T)(instance_raw(rawptr(obj), c))
}

@(private)
self_of :: #force_inline proc "contextless" ($T: typeid, instance: gde.ClassInstancePtr) -> ^T {
	return (^T)(uintptr(instance) + HEADER)
}

// Sets each RPC config on the node `object`, as a script's `@rpc` methods are set on its node.
// The engine reads a node's configs when it first sends or takes an RPC for it, so they are set
// as the instance is made, before anything can call one.
@(private)
apply_rpcs :: proc "contextless" (rpcs: []^Rpc_Config, object: gde.ObjectPtr) {
	for r in rpcs { node_rpc_config(Node(object), r.method, r.config) }
}

// Builds the config `rpc` stands for, keyed as `Node.rpc_config` reads it, and keeps it for
// every instance of `c`, which must extend Node.
@(private)
add_rpc :: proc(c: ^Class($T), name: cstring, rpc: RPC) {
	assert(class_db_is_parent_class(class_db_singleton(), c.parent, intern("Node")), "godot_odin: an RPC method needs a class that extends Node")
	assert(rpc.channel >= 0, "godot_odin: an RPC channel is 0 or more")
	modes := [RPC_Mode]MultiplayerAPI_RPCMode {
		.NONE      = .RPC_MODE_DISABLED,
		.AUTHORITY = .RPC_MODE_AUTHORITY,
		.ANY_PEER  = .RPC_MODE_ANY_PEER,
	}
	transfers := [RPC_Transfer]MultiplayerPeer_TransferMode {
		.RELIABLE           = .TRANSFER_MODE_RELIABLE,
		.UNRELIABLE         = .TRANSFER_MODE_UNRELIABLE,
		.UNRELIABLE_ORDERED = .TRANSFER_MODE_UNRELIABLE_ORDERED,
	}
	d := dictionary_new_default()
	entries := [4]struct {
		key:   string,
		value: Variant,
	} {
		{"rpc_mode", variant(i64(modes[rpc.mode]))},
		{"transfer_mode", variant(i64(transfers[rpc.transfer]))},
		{"call_local", variant(rpc.call_local)},
		{"channel", variant(i64(rpc.channel))},
	}
	for &e in entries {
		key := variant(e.key)
		set := dictionary_set(&d, key, e.value)
		assert(set, "godot_odin: the engine refused an RPC config entry")
		gde.variant_destroy(&key)
		gde.variant_destroy(&e.value)
	}
	r := new(Rpc_Config)
	gde.string_name_new_with_utf8_chars(&r.method, name)
	r.config = variant(d)
	destroy[.DICTIONARY](&d)
	append(&c.rpcs, r)
	append(&owned_rpcs, r)
}

// Registers `f` as method `name`. A proc whose first parameter is `^T` is an instance method and
// gets the instance's `self`; any other proc is static. Parameters and the return cross as
// `variant_type` maps them; counted ones (strings, arrays) are borrowed for the call. `args` names
// the parameters after `self`; `defaults` fills the last ones (bool, integer, float, string or a
// Variant) when a Variant call leaves them out. A last parameter of type `[]Variant` makes the
// method vararg: it takes the arguments past the others, borrowed for the call (`variant_copy` one
// to keep it), and `args` and `defaults` cover only the others. A vararg method has no ptrcall.
// `rpc` with a mode makes an instance method of a Node class callable over the network, as
// GDScript's `@rpc` does: every instance gets the config as it is made.
method :: proc(c: ^Class($T), name: cstring, $f: $P, args: []cstring = nil, defaults: []any = nil, rpc: RPC = {}) where intrinsics.type_is_proc(P) {
	context.allocator = ctx.allocator
	N :: intrinsics.type_proc_parameter_count(P)
	PT :: ^T
	when N > 0 { SELF :: intrinsics.type_proc_parameter_type(P, 0) == PT } else { SELF :: false }
	when SELF { FIRST :: 1 } else { FIRST :: 0 }
	when N > FIRST { VARARG :: intrinsics.type_proc_parameter_type(P, N - 1) == []Variant } else { VARARG :: false }
	when VARARG { ARGS :: N - FIRST - 1 } else { ARGS :: N - FIRST }
	RET :: intrinsics.type_proc_return_count(P)
	#assert(ARGS <= MAX_ARGS, "godot_odin: too many parameters")
	#assert(RET <= 1, "godot_odin: a method returns one value at most")
	assert(args == nil || len(args) == ARGS, "godot_odin: one name per parameter")
	assert(len(defaults) <= ARGS, "godot_odin: more defaults than parameters")
	assert(rpc.mode == .NONE || SELF, "godot_odin: an RPC is an instance method, whose first parameter is ^T")

	ptrcall :: proc "c" (userdata: rawptr, instance: gde.ClassInstancePtr, args: [^]gde.ConstTypePtr, ret: gde.TypePtr) {
		mark := enter()
		context = call_context(mark)
		// Typed containers only: any other parameter leaves `slots` as it came, and none of this code.
		slots := args
		own: [MAX_ARGS]gde.ConstTypePtr = ---
		made: [MAX_ARGS]Variant = ---
		built: u32
		slots_take(P, FIRST, ARGS, &slots, &own, &made[0], &built)
		defer made_drop(&made[0], built)
		c := Call{self = self_of(T, instance) if SELF else nil, slots = slots}
		when RET == 1 {
			R :: intrinsics.type_proc_return_type(P, 0)
			to_slot(ret, invoke_ret(f, R, SELF, true, &c))
		} else {
			invoke_void(f, SELF, true, &c)
		}
	}
	call :: proc "c" (userdata: rawptr, instance: gde.ClassInstancePtr, args: [^]gde.ConstVariantPtr, count: gde.Int, ret: gde.VariantPtr, err: ^gde.CallError) {
		mark := enter()
		context = call_context(mark)
		when ODIN_DEBUG { intrinsics.atomic_add_explicit(&variant_calls, 1, .Relaxed) }
		m := (^Method)(userdata)
		// fill_args writes `filled` for every parameter and `made[i]` only where it marks bit `i` of
		// `built`, and args_fit after it.
		filled: [MAX_ARGS + 1]gde.ConstVariantPtr = ---
		made: [MAX_ARGS + 1]Variant = ---
		built: u32
		defer made_drop(&made[0], built)
		if !fill_args(m, args, count, &filled[0], &made[0], &built, err, false) { return }
		if !args_fit(P, FIRST, ARGS, &filled[0], &made[0], &built, err) { return }
		finish(m, instance, &filled[0], nil, ret)
		err.error = .OK
	}
	// `call` for a method no argument of which can need a new value built: none is an Array, a packed
	// array or a typed Dictionary, so each argument is passed as it came or not at all.
	call_plain :: proc "c" (userdata: rawptr, instance: gde.ClassInstancePtr, args: [^]gde.ConstVariantPtr, count: gde.Int, ret: gde.VariantPtr, err: ^gde.CallError) {
		mark := enter()
		context = call_context(mark)
		when ODIN_DEBUG { intrinsics.atomic_add_explicit(&variant_calls, 1, .Relaxed) }
		m := (^Method)(userdata)
		filled: [MAX_ARGS + 1]gde.ConstVariantPtr = ---
		if !fill_args(m, args, count, &filled[0], nil, nil, err, true) { return }
		built: u32
		if !args_fit(P, FIRST, ARGS, &filled[0], nil, &built, err) { return }
		finish(m, instance, &filled[0], nil, ret)
		err.error = .OK
	}
	// `call` for a vararg method: the arguments past `m.count` go to the `[]Variant` parameter as
	// shallow copies in the temp arena, which the engine's own Variants keep alive for the call.
	call_vararg :: proc "c" (userdata: rawptr, instance: gde.ClassInstancePtr, args: [^]gde.ConstVariantPtr, count: gde.Int, ret: gde.VariantPtr, err: ^gde.CallError) {
		mark := enter()
		context = call_context(mark)
		when ODIN_DEBUG { intrinsics.atomic_add_explicit(&variant_calls, 1, .Relaxed) }
		m := (^Method)(userdata)
		filled: [MAX_ARGS + 1]gde.ConstVariantPtr = ---
		made: [MAX_ARGS + 1]Variant = ---
		built: u32
		defer made_drop(&made[0], built)
		fixed := min(count, gde.Int(m.count))
		if !fill_args(m, args, fixed, &filled[0], &made[0], &built, err, false) { return }
		if !args_fit(P, FIRST, ARGS, &filled[0], &made[0], &built, err) { return }
		rest: []Variant
		if count > fixed {
			rest = make([]Variant, int(count - fixed), context.temp_allocator)
			for &r, i in rest { r = (^Variant)(args[int(fixed) + i])^ }
		}
		finish(m, instance, &filled[0], rest, ret)
		err.error = .OK
	}
	finish :: #force_inline proc(m: ^Method, instance: gde.ClassInstancePtr, filled: [^]gde.ConstVariantPtr, rest: []Variant, ret: gde.VariantPtr) {
		c := Call{self = self_of(T, instance) if SELF else nil, variants = filled, rest = rest}
		when RET == 1 {
			R :: intrinsics.type_proc_return_type(P, 0)
			put_return(ret, invoke_ret(f, R, SELF, false, &c))
		} else {
			invoke_void(f, SELF, false, &c)
		}
	}

	m := new(Method)
	m.count = ARGS
	m.required = i32(ARGS - len(defaults))
	d: Params
	defaults_at: [MAX_ARGS]gde.VariantPtr
	for i in 0 ..< int(m.count) {
		arg_name := args[i] if args != nil else fmt.ctprintf("arg%d", i)
		gde.string_name_new_with_utf8_chars(&d.names[i], arg_name)
	}
	describe_params(P, FIRST, &d)
	for i in 0 ..< int(m.count) { assert(d.types[i] != .VARIANT_MAX, "godot_odin: only the last parameter can be []Variant") }
	m.types = d.types
	plain := true
	for i in 0 ..< int(m.count) {
		if m.types[i] == .ARRAY || reshapes(.ARRAY, m.types[i]) || d.infos[i].hint == u32(PropertyHint.PROPERTY_HINT_DICTIONARY_TYPE) { plain = false }
	}
	for d, k in defaults {
		at := int(m.required) + k
		m.defaults[at] = default_variant(d, m.types[at])
		defaults_at[k] = &m.defaults[at]
	}
	ret_info: gde.PropertyInfo
	ret_meta: gde.ClassMethodArgumentMetadata
	when RET == 1 {
		R :: intrinsics.type_proc_return_type(P, 0)
		ret_info = info_of(R, &empty_name)
		ret_meta = variant_meta(R)
	}
	method_name: StringName
	gde.string_name_new_with_utf8_chars(&method_name, name)
	flags := gde.FLAG_NORMAL if SELF else gde.FLAG_NORMAL | gde.FLAG_STATIC
	call_func: gde.ClassMethodCall = call_plain if plain else call
	ptrcall_func: gde.ClassMethodPtrCall = ptrcall
	when VARARG {
		flags |= gde.FLAG_VARARG
		call_func = call_vararg
		ptrcall_func = nil
	}
	info := gde.ClassMethodInfo {
		name                   = &method_name,
		method_userdata        = m,
		call_func              = call_func,
		ptrcall_func           = ptrcall_func,
		method_flags           = u32(flags),
		has_return_value       = gde.Bool(RET),
		return_value_info      = &ret_info,
		return_value_metadata  = ret_meta,
		argument_count         = u32(ARGS),
		arguments_info         = &d.infos[0],
		arguments_metadata     = &d.metas[0],
		default_argument_count = u32(len(defaults)),
		default_arguments      = &defaults_at[0],
	}
	gde.classdb_register_extension_class_method(library, &c.name, &info)
	destroy[.STRING_NAME](&method_name)
	for i in 0 ..< int(m.count) { destroy[.STRING_NAME](&d.names[i]) }
	if rpc.mode != .NONE {
		add_rpc(c, name, rpc)
		when SELF { rpc_name(rpc_slot(f), name) }
	}
}

// What registering a method tells the engine about its parameters, filled by `describe_params`.
@(private)
Params :: struct {
	types: [MAX_ARGS]gde.VariantType,
	metas: [MAX_ARGS]gde.ClassMethodArgumentMetadata,
	infos: [MAX_ARGS]gde.PropertyInfo,
	names: [MAX_ARGS]StringName,
}

@(private)
describe_param :: proc {
	describe_param_type,
	describe_param_whole,
}

@(private)
describe_param_type :: proc($A: typeid, k: int, types: ^[MAX_ARGS]gde.VariantType) {
	// A vararg rest takes no slot; `method` checks it was the last parameter.
	when A == []Variant { types[k] = .VARIANT_MAX } else { types[k] = variant_type(A) }
}

// For registration alone: `info_of` keeps names in `owned`, which only the main thread may add to.
@(private)
describe_param_whole :: proc($A: typeid, k: int, d: ^Params) {
	describe_param_type(A, k, &d.types)
	when A != []Variant {
		d.metas[k] = variant_meta(A)
		d.infos[k] = info_of(A, &d.names[k])
	}
}

// Registers property `name` read by `get` and written by `set`, both registered as the methods
// `get_<name>` and `set_<name>`. Its type is `get`'s return type.
property :: proc(
	c: ^Class($T),
	name: cstring,
	$get: $G,
	$set: $S,
	hint := PropertyHint.PROPERTY_HINT_NONE,
	hint_string: cstring = "",
	usage := PropertyUsageFlags_PROPERTY_USAGE_DEFAULT,
) {
	getter := fmt.ctprintf("get_%s", name)
	setter := fmt.ctprintf("set_%s", name)
	method(c, getter, get)
	method(c, setter, set, {"value"})
	info := info_of(intrinsics.type_proc_return_type(G, 0), nil)
	add_property(&c.name, name, getter, setter, &info, hint, hint_string, usage, -1)
}

// Registers one property per entry of `names`, all read by `get(self, index)` and written by
// `set(self, index, value)`, where `index` is the name's position in `names`. The two procs are
// registered as the methods `get_<base>` and `set_<base>`. The type is `get`'s return type.
property_indexed :: proc(
	c: ^Class($T),
	base: cstring,
	names: []cstring,
	$get: $G,
	$set: $S,
	hint := PropertyHint.PROPERTY_HINT_NONE,
	hint_string: cstring = "",
	usage := PropertyUsageFlags_PROPERTY_USAGE_DEFAULT,
) where intrinsics.type_proc_parameter_count(G) == 2, intrinsics.type_proc_parameter_count(S) == 3 {
	#assert(intrinsics.type_proc_parameter_type(G, 1) == i64, "property_indexed: get takes (self, index: i64)")
	#assert(intrinsics.type_proc_parameter_type(S, 1) == i64, "property_indexed: set takes (self, index: i64, value)")
	#assert(intrinsics.type_proc_parameter_type(S, 2) == intrinsics.type_proc_return_type(G, 0), "property_indexed: set's value type differs from get's")
	assert(len(names) > 0, "property_indexed: no names")
	getter := fmt.ctprintf("get_%s", base)
	setter := fmt.ctprintf("set_%s", base)
	method(c, getter, get, {"index"})
	method(c, setter, set, {"index", "value"})
	info := info_of(intrinsics.type_proc_return_type(G, 0), nil)
	for name, i in names {
		add_property(&c.name, name, getter, setter, &info, hint, hint_string, usage, i)
	}
}

// Registers a property of `class` from its type `info`, through accessor methods already
// registered. `index` >= 0 makes it indexed: the engine passes it as the accessors' first argument.
add_property :: proc(
	class: ^StringName,
	name, getter, setter: cstring,
	info: ^gde.PropertyInfo,
	hint: PropertyHint,
	hint_string: cstring,
	usage: PropertyUsageFlags,
	index: int,
) {
	prop_name, get_name, set_name: StringName
	hint_text: String
	gde.string_name_new_with_utf8_chars(&prop_name, name)
	gde.string_name_new_with_utf8_chars(&get_name, getter)
	gde.string_name_new_with_utf8_chars(&set_name, setter)
	gde.string_new_with_utf8_chars(&hint_text, hint_string)
	info.name = &prop_name
	info.hint = u32(hint)
	info.hint_string = &hint_text
	info.usage = u32(usage)
	if index < 0 {
		gde.classdb_register_extension_class_property(library, class, info, &set_name, &get_name)
	} else {
		gde.classdb_register_extension_class_property_indexed(library, class, info, &set_name, &get_name, gde.Int(index))
	}
	destroy[.STRING_NAME](&prop_name)
	destroy[.STRING_NAME](&get_name)
	destroy[.STRING_NAME](&set_name)
	destroy[.STRING](&hint_text)
}

// A signal `signal` registers from proc type `P`, which returns nothing. `P`'s parameters, names
// included, are the signal's, so `emit` and `connect` check their values and handler against them
// when they compile. `signal_typed`, which makes one, checks that `P` is a proc type; the struct
// has no `where` of its own, since `emit` and `connect` are groups whose typed members are tried
// against a plain StringName too, and a failed `where` there stops the build instead of passing
// over the member.
TypedSignal :: struct($P: typeid) {
	name: ^StringName,
}

// The signal `name` that no Odin class registers, one a script declares, typed by `P`:
// `script_signal("hit", proc(amount: i64))`, for `connect`, `emit` and `await`. The compiler cannot
// see the script, so `P` is a promise: a value it cannot hold is refused at the call, with an
// engine error. The name is made on the first call and kept for the life of the process. Safe
// from any thread: racing first calls keep one name.
script_signal :: #force_inline proc "contextless" ($name: string, $P: typeid) -> TypedSignal(P) where intrinsics.type_is_proc(P) {
	@(static) cache: u64
	if intrinsics.atomic_load_explicit(&cache, .Acquire) == 0 {
		made := name_of(name)
		if _, stored := intern_store(&cache, transmute(u64)made); !stored { destroy[.STRING_NAME](&made) }
	}
	return {(^StringName)(&cache)}
}

// One signal argument: its name and Variant type, for a signal `signal_args` registers.
Arg :: struct {
	name: cstring,
	type: gde.VariantType,
}

// `signal(c, name, P)` registers a typed signal: `signal(c, "hit", proc(amount: i64, from:
// Vector3))`. Every parameter of `P` needs a name, which the editor shows.
// `signal(c, name, ..Arg)` registers one whose argument types are only known at run time; the
// name it returns is what the Variant form of `emit` takes.
signal :: proc{signal_typed, signal_args}

@(private)
signal_typed :: proc(c: ^Class($T), name: cstring, $P: typeid) -> TypedSignal(P) where intrinsics.type_is_proc(P) {
	context.allocator = ctx.allocator
	N :: intrinsics.type_proc_parameter_count(P)
	#assert(N <= MAX_ARGS, "godot_odin: too many signal parameters")
	#assert(intrinsics.type_proc_return_count(P) == 0, "godot_odin: a signal returns nothing")
	d: Params
	when N > 0 {
		params := runtime.type_info_base(type_info_of(P)).variant.(^runtime.Type_Info_Procedure).params
		names := params.variant.(^runtime.Type_Info_Parameters).names
		for i in 0 ..< N {
			assert(names[i] != "" && names[i] != "_", "godot_odin: every signal parameter needs a name")
			gde.string_name_new_with_utf8_chars_and_len(&d.names[i], cstring(raw_data(names[i])), gde.Int(len(names[i])))
		}
	}
	describe_params(P, 0, &d)
	for t in d.types { assert(t != .VARIANT_MAX, "godot_odin: a signal takes no vararg rest") }
	signal_name := new(StringName)
	gde.string_name_new_with_utf8_chars(signal_name, name)
	gde.classdb_register_extension_class_signal(library, &c.name, signal_name, &d.infos[0], gde.Int(N))
	// `0 ..< 0` on constants does not compile.
	when N > 0 { for i in 0 ..< N { destroy[.STRING_NAME](&d.names[i]) } }
	append(&owned, signal_name)
	return {signal_name}
}

@(private)
signal_args :: proc(c: ^Class($T), name: cstring, args: ..Arg) -> ^StringName {
	context.allocator = ctx.allocator
	signal_name := new(StringName)
	gde.string_name_new_with_utf8_chars(signal_name, name)
	infos: [MAX_ARGS]gde.PropertyInfo
	names: [MAX_ARGS]StringName
	assert(len(args) <= MAX_ARGS, "godot_odin: too many signal arguments")
	for a, i in args {
		gde.string_name_new_with_utf8_chars(&names[i], a.name)
		infos[i] = {type_ = a.type, name = &names[i], class_name = &empty_name, hint_string = &empty_string, usage = u32(PropertyUsageFlags_PROPERTY_USAGE_DEFAULT)}
	}
	gde.classdb_register_extension_class_signal(library, &c.name, signal_name, &infos[0], gde.Int(len(args)))
	for i in 0 ..< len(args) { destroy[.STRING_NAME](&names[i]) }
	append(&owned, signal_name)
	return signal_name
}

// Emits `signal` from `self`'s object with `args`, which it destroys. `self` is an Odin instance or
// an engine object, such as a Button. A Variant call: per emission, not per tick. The typed forms
// of `emit` end here.
@(private)
emit_variants :: proc "contextless" (self: $S, signal: ^StringName, args: ..Variant) {
	MOST :: 31
	if len(args) > MOST { fail("odin: too many arguments", "emit") }
	n := len(args)
	at: [MOST + 1]gde.ConstVariantPtr = ---
	name := variant(signal^)
	at[0] = &name
	for i in 0 ..< n { at[i + 1] = &args[i] }
	ret: Variant
	err: gde.CallError
	gde.object_method_bind_call(emit_bind, rawptr(object_from(self)), &at[0], gde.Int(n + 1), &ret, &err)
	gde.variant_destroy(&ret)
	gde.variant_destroy(&name)
	for i in 0 ..< len(args) { gde.variant_destroy(&args[i]) }
}

// Connects typed signal `s` of `from`'s object to `f(self, args...)`, whose parameters after `self`
// are `s`'s. The engine drops the connection when `self`'s object is freed. `flags` are
// `Object_ConnectFlags_CONNECT_*` values or'ed together.
@(private)
connect_hook :: proc(from: Object, s: ^StringName, self: ^$T, f: $P, flags: Object_ConnectFlags) -> Error {
	c := callable_method(self, f)
	err := object_connect(from, s^, c, i64(flags))
	destroy[.CALLABLE](&c)
	return err
}

// Ends the connection `connect_hook` made with the same arguments: a Callable made anew for `self`
// and `f` equals the connected one (`hook_equal`).
@(private)
disconnect_hook :: proc(from: Object, s: ^StringName, self: ^$T, f: $P) {
	c := callable_method(self, f)
	defer destroy[.CALLABLE](&c)
	object_disconnect(from, s^, c)
}

// Whether the connection `connect_hook` made with the same arguments still stands.
@(private)
is_connected_hook :: proc(from: Object, s: ^StringName, self: ^$T, f: $P) -> bool {
	c := callable_method(self, f)
	defer destroy[.CALLABLE](&c)
	return object_is_connected(from, s^, c)
}

// Registers `name` as a virtual a script extending class `c` can override, as `GDVIRTUAL` does in
// godot-cpp. `P` is the virtual's shape, a proc type whose first parameter is `^T`; `args` names
// the rest. The editor lists it among the overridable methods, and `required` makes the engine warn
// about a script that leaves it out. Odin calls it with `call_script` and the name returned.
script_virtual :: proc(c: ^Class($T), name: cstring, $P: typeid, args: []cstring = nil, required := false) -> ^StringName
	where intrinsics.type_is_proc(P) {
	context.allocator = ctx.allocator
	#assert(intrinsics.type_proc_parameter_count(P) >= 1 && intrinsics.type_proc_parameter_type(P, 0) == ^T)
	ARGS :: intrinsics.type_proc_parameter_count(P) - 1
	RET :: intrinsics.type_proc_return_count(P)
	#assert(ARGS <= MAX_ARGS && RET <= 1)
	assert(args == nil || len(args) == ARGS, "godot_odin: one name per parameter")
	d: Params
	// Odin refuses a constant empty range, so a virtual with no parameters skips the loop.
	when ARGS > 0 {
		for i in 0 ..< ARGS {
			arg_name := args[i] if args != nil else fmt.ctprintf("arg%d", i)
			gde.string_name_new_with_utf8_chars(&d.names[i], arg_name)
		}
	}
	describe_params(P, 1, &d)
	virtual_name := new(StringName)
	gde.string_name_new_with_utf8_chars(virtual_name, name)
	flags := gde.FLAG_NORMAL | gde.FLAG_VIRTUAL
	if required { flags |= gde.FLAG_VIRTUAL_REQUIRED }
	info := gde.ClassVirtualMethodInfo {
		name               = virtual_name,
		method_flags       = u32(flags),
		return_value       = {name = &empty_name, class_name = &empty_name, hint_string = &empty_string},
		argument_count     = u32(ARGS),
		arguments          = &d.infos[0],
		arguments_metadata = &d.metas[0],
	}
	when RET == 1 {
		R :: intrinsics.type_proc_return_type(P, 0)
		info.return_value = info_of(R, &empty_name)
		info.return_value_metadata = variant_meta(R)
	}
	gde.classdb_register_extension_class_virtual_method(library, &c.name, &info)
	when ARGS > 0 { for i in 0 ..< ARGS { destroy[.STRING_NAME](&d.names[i]) } }
	append(&owned, virtual_name)
	return virtual_name
}

// Calls `self`'s script's override of the virtual `name` (from `script_virtual`) with `args`, which
// it destroys. `found` is false, and `ret` null, when the object's script does not define it. The
// caller owns `ret`. A Variant call, as GDScript's own calls to a script method are.
call_script :: proc "contextless" (self: ^$T, name: ^StringName, args: ..Variant, loc := #caller_location) -> (ret: Variant, found: bool) {
	MOST :: 31
	if len(args) > MOST { fail("odin: too many arguments", "call_script") }
	defer for i in 0 ..< len(args) { gde.variant_destroy(&args[i]) }
	object := rawptr(object_of(self))
	if gde.object_has_script_method(object, name) == 0 { return }
	at: [MOST]gde.ConstVariantPtr = ---
	for i in 0 ..< len(args) { at[i] = &args[i] }
	err: gde.CallError
	gde.object_call_script_method(object, name, &at[0], gde.Int(len(args)), &ret, &err)
	if err.error != .OK {
		context = here()
		error("call_script: the script's override failed (call error %v)", err.error, loc = loc)
	}
	return ret, true
}

// Gives class `c` to the editor as a plugin; `c` must extend EditorPlugin. Call it from `entry`'s
// `editor` proc, after `class`. It leaves the editor before the class unregisters.
editor_plugin :: proc(c: ^Class($T)) {
	context.allocator = ctx.allocator
	main_only("editor_plugin")
	assert(registering_editor, "godot_odin: editor_plugin runs in entry's editor proc")
	gde.editor_add_plugin(&c.name)
	append(&plugins, &c.name)
}

// Makes `object` the engine singleton `name`, which GDScript reaches as a global and Odin through
// `singleton`. Call it from `register`. The name is taken back at unload, before `unload` runs;
// the object stays the caller's to free, in `unload` or after. A name that is taken or no identifier
// logs the engine's error, and whoever has it keeps it.
register_singleton :: proc(name: cstring, object: Object) {
	context.allocator = ctx.allocator
	assert(object != nil, "godot_odin: a singleton needs an object")
	singleton_name := new(StringName)
	gde.string_name_new_with_utf8_chars(singleton_name, name)
	append(&owned, singleton_name)
	// The engine refuses a name that is taken or no identifier. Such a name is not ours to take back:
	// at unload it would take another owner's singleton away.
	engine := engine_singleton()
	taken := engine_has_singleton(engine, singleton_name^)
	engine_register_singleton(engine, singleton_name^, object)
	if !taken && engine_has_singleton(engine, singleton_name^) { append(&singletons, singleton_name) }
}

// A PropertyInfo for Odin type `A` named `name`; an engine class argument names its class.
@(private)
info_of :: proc($A: typeid, name: ^StringName) -> gde.PropertyInfo {
	info := gde.PropertyInfo {
		type_       = variant_type(A),
		name        = name,
		class_name  = &empty_name,
		hint_string = &empty_string,
		usage       = u32(PropertyUsageFlags_PROPERTY_USAGE_DEFAULT),
	}
	when A == Variant {
		info.usage |= u32(PropertyUsageFlags_PROPERTY_USAGE_NIL_IS_VARIANT)
	} else when intrinsics.type_is_enum(A) {
		if qualified, ok := enum_names[A]; ok {
			info.class_name = qualified
			info.usage |= u32(PropertyUsageFlags_PROPERTY_USAGE_CLASS_IS_ENUM)
		}
	} else when intrinsics.type_is_bit_set(A) {
		if qualified, ok := flag_names[intrinsics.type_bit_set_elem_type(A)]; ok {
			info.class_name = qualified
			info.usage |= u32(PropertyUsageFlags_PROPERTY_USAGE_CLASS_IS_BITFIELD)
		}
	} else when intrinsics.type_is_specialization_of(A, TypedArray) {
		// The element type, so a typed GDScript call site sees Array[T].
		info.hint = u32(PropertyHint.PROPERTY_HINT_ARRAY_TYPE)
		info.hint_string = typed_hint(A, type_name_of(intrinsics.type_polymorphic_record_parameter_value(A, 0)))
	} else when intrinsics.type_is_specialization_of(A, TypedDictionary) {
		info.hint = u32(PropertyHint.PROPERTY_HINT_DICTIONARY_TYPE)
		key := type_name_of(intrinsics.type_polymorphic_record_parameter_value(A, 0))
		value := type_name_of(intrinsics.type_polymorphic_record_parameter_value(A, 1))
		info.hint_string = typed_hint(A, fmt.tprintf("%s;%s", key, value))
	} else when intrinsics.type_is_pointer(A) && intrinsics.type_base_type(A) != rawptr {
		c := (^Class(intrinsics.type_elem_type(A)))(class_slot(intrinsics.type_elem_type(A))^)
		assert(c != nil, "godot_odin: a parameter's class must register before the method")
		info.class_name = &c.name
	} else when intrinsics.type_base_type(A) == rawptr && A != Object && A != rawptr {
		// The engine keeps class names it is given; one per class, made once.
		@(static) class_sn: StringName
		@(static) made: bool
		if !made {
			named := type_info_of(A).variant.(^runtime.Type_Info_Named)
			gde.string_name_new_with_utf8_chars(&class_sn, fmt.ctprintf("%s", named.name))
			append(&owned, &class_sn)
			made = true
		}
		info.class_name = &class_sn
	}
	return info
}

// The hint text of the typed container `A`, `text` made into a String once per `A` and kept for the
// life of the process.
@(private)
typed_hint :: proc($A: typeid, text: string) -> ^String {
	@(static) s: String
	@(static) made: bool
	if !made {
		s = string_of(text)
		made = true
	}
	return &s
}

// The name GDScript gives the element type `T` of a typed container: a builtin's ("int",
// "String"), an engine class's, a registered class's for `^S`, or "Variant".
@(private)
type_name_of :: proc($T: typeid) -> string {
	when T == Variant {
		return "Variant"
	} else when intrinsics.type_is_pointer(T) && intrinsics.type_base_type(T) != rawptr {
		c := (^Class(intrinsics.type_elem_type(T)))(class_slot(intrinsics.type_elem_type(T))^)
		assert(c != nil, "godot_odin: a typed container's class must register before the method")
		return c.title
	} else when intrinsics.type_base_type(T) == rawptr {
		return type_info_of(T).variant.(^runtime.Type_Info_Named).name
	} else {
		s: String
		gde.variant_get_type_name(variant_type(T), &s)
		defer destroy[.STRING](&s)
		return utf8(s, context.temp_allocator)
	}
}

// The Variant for a default value `d` given to `method`, converted to the parameter's type `type`.
@(private)
default_variant :: proc(d: any, type: gde.VariantType) -> Variant {
	switch v in d {
	case Variant:
		return variant(v)
	case bool:
		return variant(v)
	case string:
		s: String
		gde.string_new_with_utf8_chars_and_len(&s, cstring(raw_data(v)), gde.Int(len(v)))
		out := variant(s)
		destroy[.STRING](&s)
		return out
	}
	x: f64
	ti := runtime.type_info_base(type_info_of(d.id))
	#partial switch info in ti.variant {
	case ^runtime.Type_Info_Integer:
		x = f64(reflect.as_i64(d) or_else 0)
	case ^runtime.Type_Info_Enum:
		x = f64(reflect.as_i64(any{d.data, info.base.id}) or_else 0)
	case ^runtime.Type_Info_Float:
		x = reflect.as_f64(d) or_else 0
	case:
		panic("godot_odin: a default must be bool, integer, enum, float, string or Variant")
	}
	if type == .INT { return variant(i64(x)) }
	if type == .BOOL { return variant(x != 0) }
	return variant(x)
}

// The arguments of one call: the instance and either the ptrcall slots or the Variants.
@(private)
Call :: struct {
	self:     rawptr,
	slots:    [^]gde.ConstTypePtr,
	variants: [^]gde.ConstVariantPtr,
	rest:     []Variant,
}

// Checks a Variant call's `args` against `m` and fills `filled` with them and the defaults past
// `count`. An argument that `reshapes` to its parameter is built into `made`, its bit of `built` set;
// the caller destroys those after the call, on either result. False, with `err` naming the first
// misfit, when they do not fit. `PLAIN` leaves that step out, for a method `call_plain` serves.
@(private)
fill_args :: #force_inline proc "contextless" (m: ^Method, args: [^]gde.ConstVariantPtr, count: gde.Int, filled: [^]gde.ConstVariantPtr, made: [^]Variant, built: ^u32, err: ^gde.CallError, $PLAIN: bool) -> bool {
	n := i32(count)
	if n > m.count || n < m.required {
		err.error = .ERROR_TOO_MANY_ARGUMENTS if n > m.count else .ERROR_TOO_FEW_ARGUMENTS
		err.expected = m.count if n > m.count else m.required
		return false
	}
	// `m.count` is at most MAX_ARGS, which `method` asserts at compile time.
	#no_bounds_check for i in 0 ..< m.count {
		if i >= n {
			filled[i] = &m.defaults[i]
			continue
		}
		have := variant_tag(args[i])
		if converts(have, m.types[i]) {
			filled[i] = args[i]
			continue
		}
		when !PLAIN {
			if reshapes(have, m.types[i]) {
				if reshape(args[i], m.types[i], &made[i]) {
					filled[i] = &made[i]
					built^ |= 1 << u32(i)
					continue
				}
			}
		}
		err.error = .ERROR_INVALID_ARGUMENT
		err.argument = i
		err.expected = i32(m.types[i])
		return false
	}
	return true
}

// Moves a returned value into a Variant call's return, which the engine constructed as null.
@(private)
put_return :: #force_inline proc "contextless" (ret: gde.VariantPtr, value: $A) {
	when A == Variant {
		(^Variant)(ret)^ = value
	} else {
		variant_into((^Variant)(ret), value)
		when intrinsics.type_is_pointer(A) && intrinsics.type_base_type(A) != rawptr {
			if value != nil {
				context = here()
				release(counted_object(rawptr(object_of(value))))
			}
		} else when intrinsics.type_base_type(A) == rawptr {
			if rc := counted_engine_object(rawptr(value)); rc != nil { release(rc) }
		} else when A == string {
			// variant_into built and dropped its own String: nothing of the caller's to release.
		} else {
			if counted(variant_type(A)) {
				v := value
				destroy[variant_type(A)](&v)
			}
		}
	}
}

@(private)
counted_engine_object :: proc "contextless" (obj: rawptr) -> RefCounted {
	context = here()
	return counted_object(obj)
}

// Parameter `I`, of type `A`, for one call: `self`, a ptrcall slot or a Variant.
@(private)
arg :: #force_inline proc($A: typeid, $I: int, $SELF, $PTR: bool, c: ^Call) -> A {
	when SELF && I == 0 {
		return A(c.self)
	} else when A == []Variant {
		return c.rest
	} else {
		when SELF { K :: I - 1 } else { K :: I }
		when PTR {
			return from_slot(A, c.slots[K])
		} else {
			return from_variant(A, c.variants[K])
		}
	}
}

// Words of an Object that `find_instance_slot` compares before and after `object_set_instance`:
// 216 bytes, the size of a 4.8 release Object, the smallest of the builds measured (a 4.7 release
// one is 256 bytes, and an editor build's is larger), so the scan never reads past it. The type
// record sits at byte 144 in 4.8 and at byte 184 in 4.7, both within.
@(private)
SCAN_WORDS :: 27

// Finds `instance_slot` from the first instance made: `instance` must sit in exactly one of the
// object's first words, after a set class record. The engine keeps the pair at the head of Object.
// Then `gdtype_slot`: `object_set_instance` must have changed exactly one word of `before` (the
// object's words before the call) besides that pair, the type record, or `gdtype_slot` stays 0.
// An editor build skips the type record by design. Any other layout it cannot prove is an engine
// whose Object no longer matches the one measured, so it logs an error and every instance takes
// the slower path: an instance binding, or the engine's `object_set_instance`.
find_instance_slot :: proc(object: gde.ObjectPtr, instance: rawptr, before: ^[SCAN_WORDS]rawptr) {
	slot_checked = true
	words := ([^]rawptr)(object)
	found := 0
	for i in 1 ..< 16 {
		if words[i] != instance { continue }
		if found != 0 || words[i - 1] == nil {
			error("godot_odin: Object holds the instance in more than one word, or without a class record before it; using instance bindings", cause = "instance slot not proven")
			return
		}
		found = i
	}
	if found == 0 {
		error("godot_odin: instance not found in the first 16 words of an Object; using instance bindings", cause = "instance slot not proven")
		return
	}
	intrinsics.atomic_store_explicit(&instance_slot, uintptr(found * size_of(rawptr)), .Relaxed)
	editor := string_of("editor")
	defer destroy[.STRING](&editor)
	if os_has_feature(os_singleton(), editor) { return }
	other := 0
	for i in 0 ..< SCAN_WORDS {
		if i == found || i == found - 1 || words[i] == before[i] { continue }
		if other != 0 {
			error("godot_odin: object_set_instance changed words %d and %d of an Object besides the instance; using the engine's call", other * size_of(rawptr), i * size_of(rawptr), cause = "type record slot not proven")
			return
		}
		other = i
	}
	if other == 0 || words[other] == nil {
		error("godot_odin: object_set_instance set no type record in the first %d bytes of an Object; using the engine's call", SCAN_WORDS * size_of(rawptr), cause = "type record slot not proven")
		return
	}
	intrinsics.atomic_store_explicit(&gdtype_slot, uintptr(other * size_of(rawptr)), .Relaxed)
}

// Does what `object_set_instance` does to `object` once its class is known: points it at the class
// record `extension`, the instance and the type record `gdtype`.
@(private)
put_instance :: #force_inline proc "contextless" (object: gde.ObjectPtr, extension, instance, gdtype: rawptr) {
	// The class's `gdtype`, loaded with acquire, is set only after the slots were.
	slot := intrinsics.atomic_load_explicit(&instance_slot, .Relaxed)
	(^rawptr)(uintptr(object) + slot - size_of(rawptr))^ = extension
	(^rawptr)(uintptr(object) + slot)^ = instance
	(^rawptr)(uintptr(object) + intrinsics.atomic_load_explicit(&gdtype_slot, .Relaxed))^ = gdtype
}

// What one abstract instance's check carries: the instance's id and its class's error text.
@(private)
Abstract_Check :: struct {
	id:   u64,
	text: cstring,
}

// Queues `check_abstract` for abstract class instance `object`, just made, as `call_deferred` does.
// It runs on whatever thread made the instance, with no `enter` and no Odin context: a threaded
// resource load makes it on a loader thread, whose own call queue the loader flushes there once
// the resource is loaded; any other thread's instance is checked on the main thread at the end of
// the frame. The engine drops the call when the object is freed first. Calls only the engine's
// thread-safe allocator, `callable_custom_create2` and Callable `call_deferred`, whose name is
// interned as any thread may come first.
@(private)
abstract_queue :: proc "contextless" (text: cstring, object: gde.ObjectPtr) {
	check := (^Abstract_Check)(static_alloc(size_of(Abstract_Check)))
	if check == nil { fail("odin: out of memory", "abstract_queue") }
	check^ = {u64(gde.object_get_instance_id(gde.ConstObjectPtr(object))), text}
	info := gde.CallableCustomInfo2 {
		callable_userdata = check,
		token             = library,
		object_id         = gde.ObjectInstanceID(check.id),
		call_func         = check_abstract,
		free_func         = check_abstract_free,
	}
	cb: Callable
	gde.callable_custom_create2(&cb, &info)
	self := borrowed(.CALLABLE, &cb)
	ret: Variant
	err: gde.CallError
	name := intern("call_deferred")
	gde.variant_call(&self, &name, nil, 0, &ret, &err)
	gde.variant_destroy(&ret)
	destroy[.CALLABLE](&cb)
}

// An abstract class's instance after its first frame, or after its threaded load: a script that
// extends the class is attached in the same call that made the instance, so none by now means a
// bare one. Logs through the engine directly, with no Odin context or temp arena, as it may run
// on a loader thread.
@(private)
check_abstract :: proc "c" (userdata: rawptr, args: [^]gde.ConstVariantPtr, count: gde.Int, ret: gde.VariantPtr, err: ^gde.CallError) {
	// The engine leaves `err` unset and reads it back: a check makes no call that could fail.
	err^ = {}
	check := (^Abstract_Check)(userdata)
	object := gde.object_get_instance_from_id(gde.ObjectInstanceID(check.id))
	if object == nil { return }
	script := object_get_script(Object(object))
	defer gde.variant_destroy(&script)
	if gde.variant_get_type(&script) != .NIL { return }
	raw_error(check.text, #procedure, #file, #line, 1)
}

@(private)
check_abstract_free :: proc "c" (userdata: rawptr) {
	static_free(userdata)
}
