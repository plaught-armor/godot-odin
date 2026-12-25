// Lookups the generated wrappers make on first call. Hand-written; the generator calls into it.
package godot

import "base:intrinsics"
import "base:runtime"
import "core:fmt"
import gde "../gdextension"

// A StringName the engine keeps for the life of the process. `name` must be a literal.
static_name :: proc "contextless" (name: cstring) -> (sn: StringName) {
	gde.string_name_new_with_latin1_chars(&sn, name, 1)
	return
}

// Stops the process with `message` in the engine log. For a binding the engine does not have.
fail :: proc "contextless" (message: cstring, what: cstring) -> ! {
	gde.print_error(message, what, #file, #line, 1)
	intrinsics.trap()
}

// The engine method `class.method` with the API hash `hash`; stops if the engine lacks it.
// This and the other lookups run once per wrapper and stay out of line, so that a generated wrapper
// stays small enough for its callers to inline it.
method_bind :: #force_no_inline proc "contextless" (class, method: cstring, hash: i64) -> gde.MethodBindPtr {
	class_sn := static_name(class)
	method_sn := static_name(method)
	mb := gde.classdb_get_method_bind(&class_sn, &method_sn, hash)
	if mb == nil { fail("odin: no method bind", method) }
	return mb
}

// The builtin method `method` of Variant type `type` with the API hash `hash`; stops if missing.
builtin_method :: #force_no_inline proc "contextless" (type: gde.VariantType, method: cstring, hash: i64) -> gde.PtrBuiltInMethod {
	method_sn := static_name(method)
	fn := gde.variant_get_ptr_builtin_method(type, &method_sn, hash)
	if fn == nil { fail("odin: no builtin method", method) }
	return fn
}

// The global utility function `name` with the API hash `hash`; stops if the engine lacks it.
utility_function :: #force_no_inline proc "contextless" (name: cstring, hash: i64) -> gde.PtrUtilityFunction {
	name_sn := static_name(name)
	fn := gde.variant_get_ptr_utility_function(&name_sn, hash)
	if fn == nil { fail("odin: no utility function", name) }
	return fn
}

// The engine singleton `name`; stops if the engine lacks it.
singleton :: proc "contextless" (name: cstring) -> gde.ObjectPtr {
	name_sn := static_name(name)
	obj := gde.global_get_singleton(&name_sn)
	if obj == nil { fail("odin: no singleton", name) }
	return obj
}

// The `_once` lookups below keep what they find in `cache`, a wrapper's static, so each wrapper
// looks its word up once. Any thread may make the first call. The cache is read and written with
// relaxed atomics: every thread finds the same word, the word owns nothing, and the engine published
// what it points to before it handed the word over, so a race only repeats the lookup.

@(private)
method_bind_once :: #force_inline proc "contextless" (cache: ^gde.MethodBindPtr, class, method: cstring, hash: i64) -> gde.MethodBindPtr {
	mb := intrinsics.atomic_load_explicit(cache, .Relaxed)
	if mb == nil {
		mb = method_bind(class, method, hash)
		intrinsics.atomic_store_explicit(cache, mb, .Relaxed)
	}
	return mb
}

@(private)
builtin_method_once :: #force_inline proc "contextless" (cache: ^gde.PtrBuiltInMethod, type: gde.VariantType, method: cstring, hash: i64) -> gde.PtrBuiltInMethod {
	fn := intrinsics.atomic_load_explicit(cache, .Relaxed)
	if fn == nil {
		fn = builtin_method(type, method, hash)
		intrinsics.atomic_store_explicit(cache, fn, .Relaxed)
	}
	return fn
}

@(private)
utility_function_once :: #force_inline proc "contextless" (cache: ^gde.PtrUtilityFunction, name: cstring, hash: i64) -> gde.PtrUtilityFunction {
	fn := intrinsics.atomic_load_explicit(cache, .Relaxed)
	if fn == nil {
		fn = utility_function(name, hash)
		intrinsics.atomic_store_explicit(cache, fn, .Relaxed)
	}
	return fn
}

@(private)
singleton_once :: #force_inline proc "contextless" (cache: ^gde.ObjectPtr, name: cstring) -> gde.ObjectPtr {
	obj := intrinsics.atomic_load_explicit(cache, .Relaxed)
	if obj == nil {
		obj = singleton(name)
		intrinsics.atomic_store_explicit(cache, obj, .Relaxed)
	}
	return obj
}

// The pointer constructor `index` of Variant type `type`, kept in `cache`.
@(private)
ptr_constructor_once :: #force_inline proc "contextless" (cache: ^gde.PtrConstructor, type: gde.VariantType, index: i32) -> gde.PtrConstructor {
	fn := intrinsics.atomic_load_explicit(cache, .Relaxed)
	if fn == nil {
		fn = gde.variant_get_ptr_constructor(type, index)
		intrinsics.atomic_store_explicit(cache, fn, .Relaxed)
	}
	return fn
}

// The pointer destructor of Variant type `type`, kept in `cache`.
@(private)
ptr_destructor_once :: #force_inline proc "contextless" (cache: ^gde.PtrDestructor, type: gde.VariantType) -> gde.PtrDestructor {
	fn := intrinsics.atomic_load_explicit(cache, .Relaxed)
	if fn == nil {
		fn = gde.variant_get_ptr_destructor(type)
		intrinsics.atomic_store_explicit(cache, fn, .Relaxed)
	}
	return fn
}

// The absolute path of this library's file, such as `/game/bin/libgame.so`, to find data files
// shipped beside it. You destroy it, or return it.
library_path :: proc "contextless" () -> (out: String) {
	assert_contextless(library != nil, "godot_odin: library_path before the library is loaded")
	gde.get_library_path(library, &out)
	return
}

// A String for `s`, which the caller destroys.
string_of :: proc "contextless" (s: string) -> (out: String) {
	// ASCII is the same in Latin-1, and the engine copies Latin-1 without decoding it.
	if is_ascii(s) {
		gde.string_new_with_latin1_chars_and_len(&out, cstring(raw_data(s)), gde.Int(len(s)))
	} else {
		gde.string_new_with_utf8_chars_and_len(&out, cstring(raw_data(s)), gde.Int(len(s)))
	}
	return
}

// A StringName for `s`, any text, which the caller destroys. For a name used again and again,
// `intern` costs about 1 ns a call after the first.
name_of :: proc "contextless" (s: string) -> (out: StringName) {
	// The engine hashes short ASCII text straight from a C string, where UTF-8 text first becomes
	// a String: about half the time. The C string needs a terminator, so it is copied.
	SHORT :: 128
	if len(s) < SHORT && is_ascii(s) {
		buf: [SHORT]u8 = ---
		copy(buf[:], s)
		buf[len(s)] = 0
		gde.string_name_new_with_latin1_chars(&out, cstring(&buf[0]), 0)
	} else {
		gde.string_name_new_with_utf8_chars_and_len(&out, cstring(raw_data(s)), gde.Int(len(s)))
	}
	return
}

// True when `s` is all ASCII, with no NUL byte to cut a C string short.
@(private)
is_ascii :: proc "contextless" (s: string) -> bool {
	for c in transmute([]u8)s {
		if c == 0 || c >= 0x80 { return false }
	}
	return true
}

// The StringName for the constant `text`, made on the first call and kept for the life of the
// process; each later call is one load, about 1 ns against 40 ns for `name_of`. Do not destroy it.
// Safe from any thread: racing first calls keep one name and drop the others.
intern :: #force_inline proc "contextless" ($text: string) -> StringName {
	@(static) cache: u64
	bits := intrinsics.atomic_load_explicit(&cache, .Acquire)
	if bits == 0 {
		made := name_of(text)
		stored: bool
		bits, stored = intern_store(&cache, transmute(u64)made)
		if !stored { destroy[.STRING_NAME](&made) }
	}
	return transmute(StringName)bits
}

// The name of signal `signal` of engine class `class`, made into `cache` on the first call and kept
// for the life of the process, for the generated `<class>_signal_<name>` procs. Logs an engine
// error when the running engine has no such signal, as an engine older than the bindings can lack
// one; the name is kept all the same, and the connect or emit that uses it then fails in the
// engine. Safe from any thread: racing first calls keep one name.
engine_signal :: #force_no_inline proc "contextless" (cache: ^u64, class, signal: cstring) -> ^StringName {
	if intrinsics.atomic_load_explicit(cache, .Acquire) == 0 {
		made := static_name(signal)
		if !class_db_class_has_signal(class_db_singleton(), static_name(class), made) {
			raw_error("odin: the engine has no such signal", signal, #file, #line, 1)
		}
		intern_store(cache, transmute(u64)made)
	}
	return (^StringName)(rawptr(cache))
}

// The NodePath for the constant `text`, such as "Body/Sprite", made on the first call and kept
// like `intern`'s names: about 1 ns a call after that, against 130 ns for `path_of`. Do not
// destroy it. Safe from any thread.
intern_path :: #force_inline proc "contextless" ($text: string) -> NodePath {
	@(static) cache: u64
	bits := intrinsics.atomic_load_explicit(&cache, .Acquire)
	if bits == 0 {
		made := path_of(text)
		stored: bool
		bits, stored = intern_store(&cache, transmute(u64)made)
		if !stored { destroy[.NODE_PATH](&made) }
	}
	return transmute(NodePath)bits
}

// The String for the constant `text`, such as "Score", made on the first call and kept like
// `intern`'s names: pass it to any engine call that takes a String, at about the cost of a load
// after the first call. Do not destroy it. Safe from any thread.
intern_text :: #force_inline proc "contextless" ($text: string) -> String {
	@(static) cache: u64
	bits := intrinsics.atomic_load_explicit(&cache, .Acquire)
	if bits == 0 {
		made := string_of(text)
		stored: bool
		bits, stored = intern_store(&cache, transmute(u64)made)
		if !stored { destroy[.STRING](&made) }
	}
	return transmute(String)bits
}

// A String for Odin `text` that lives until the call from the engine it was made in returns, for
// text built at run time: pass it to engine calls that take a String, and never destroy it. Only
// inside a call from the engine (a method, virtual, notification or callable), on any thread: each
// thread keeps its own list.
temp_text :: proc "contextless" (text: string) -> String {
	t := this_thread()
	context = t.ctx^
	depth := t.arena.temp_count
	assert(depth > 0, "godot_odin: temp_text outside a call from the engine")
	// Kept off the temp arena, so a temp guard of the caller's own cannot free a record still
	// listed: the String outlives such a guard, to the end of the engine call.
	append(&t.texts, Temp_Text{text = string_of(text), depth = depth})
	return t.texts[len(t.texts) - 1].text
}

// How many `temp_text` Strings this thread has alive now: 0 once every call from the engine on it
// has returned. For debug lanes that prove a call drops its own.
temp_texts_live :: proc "contextless" () -> int {
	return len(this_thread().texts)
}

// One `temp_text` String and the temp arena depth it was made at.
@(private)
Temp_Text :: struct {
	text:  String,
	depth: uint,
}

// Destroys this thread's `temp_text` Strings made at temp arena depth `depth` or deeper: those of
// the call now returning and of any it made.
@(private)
drop_temp_texts :: proc "contextless" (t: ^Call_Thread, depth: uint) {
	// Each pass drops one, so the list's length bounds the loop.
	for _ in 0 ..< len(t.texts) {
		last := len(t.texts) - 1
		if t.texts[last].depth < depth { return }
		destroy[.STRING](&t.texts[last].text)
		(^runtime.Raw_Dynamic_Array)(&t.texts).len = last
	}
}

// Stores `made`, a new StringName or NodePath as its one pointer word, in the empty `cache`.
// False when another thread stored one first: the caller drops `made` and uses the stored word.
// An empty name or path is the null word, made again on each call, and holds nothing to drop.
@(private)
intern_store :: proc "contextless" (cache: ^u64, made: u64) -> (bits: u64, stored: bool) {
	#assert(size_of(StringName) == size_of(u64) && size_of(NodePath) == size_of(u64))
	old, ok := intrinsics.atomic_compare_exchange_strong_explicit(cache, 0, made, .Acq_Rel, .Acquire)
	if ok { return made, true }
	return old, false
}

// A NodePath for `s`, such as "Body/Sprite" or "Body:position", which the caller destroys.
path_of :: proc "contextless" (s: string) -> NodePath {
	str := string_of(s)
	defer destroy[.STRING](&str)
	return node_path_new_from_string(str)
}

// A String, StringName or NodePath as UTF-8 in a new Odin string from `allocator`, which the
// caller deletes.
utf8 :: proc{utf8_string, utf8_name, utf8_path}

utf8_name :: proc(s: StringName, allocator := context.allocator) -> string {
	t := string_new_from_string_name(s)
	defer destroy[.STRING](&t)
	return utf8_string(t, allocator)
}

utf8_path :: proc(s: NodePath, allocator := context.allocator) -> string {
	t := string_new_from_node_path(s)
	defer destroy[.STRING](&t)
	return utf8_string(t, allocator)
}

utf8_string :: proc(s: String, allocator := context.allocator) -> string {
	// Encoded here from the characters read in place: the engine's own encoder takes two calls,
	// one to measure and one to write, about 47 ns for a short name.
	chars := string_chars(s)
	n := 0
	for r in chars {
		switch {
		case r < 0x80: n += 1
		case r < 0x800: n += 2
		case r >= 0xd800 && r < 0xe000, r > 0x10ffff: return utf8_engine(s, allocator)
		case r < 0x10000: n += 3
		case: n += 4
		}
	}
	// Every byte is written below, so the buffer need not be zeroed first.
	buf, err := runtime.mem_alloc_non_zeroed(n, 1, allocator)
	if err != nil || len(buf) < n { return "" }
	i := 0
	for r in chars {
		c := u32(r)
		switch {
		case c < 0x80:
			buf[i] = u8(c)
			i += 1
		case c < 0x800:
			buf[i] = u8(0xc0 | c >> 6)
			buf[i + 1] = u8(0x80 | c & 0x3f)
			i += 2
		case c < 0x10000:
			buf[i] = u8(0xe0 | c >> 12)
			buf[i + 1] = u8(0x80 | (c >> 6) & 0x3f)
			buf[i + 2] = u8(0x80 | c & 0x3f)
			i += 3
		case:
			buf[i] = u8(0xf0 | c >> 18)
			buf[i + 1] = u8(0x80 | (c >> 12) & 0x3f)
			buf[i + 2] = u8(0x80 | (c >> 6) & 0x3f)
			buf[i + 3] = u8(0x80 | c & 0x3f)
			i += 4
		}
	}
	return string(buf)
}

// `utf8` by the engine's encoder, for a String holding a surrogate or a value past U+10FFFF,
// which the engine encodes its own way.
@(private)
utf8_engine :: proc(s: String, allocator := context.allocator) -> string {
	t := s
	n := int(gde.string_to_utf8_chars(&t, nil, 0))
	buf := make([]u8, n, allocator)
	if n > 0 { gde.string_to_utf8_chars(&t, cstring(raw_data(buf)), gde.Int(n)) }
	return string(buf)
}

// A String from UTF-16 code units, which the caller destroys. A byte order mark at the start picks
// the byte order and is dropped; without one the units are read in `big_endian` order, by
// default little-endian, as on x86. False, with what decoded kept and the engine's error logged,
// for an unpaired surrogate.
string_of_utf16 :: proc "contextless" (units: []u16, big_endian := false) -> (out: String, ok: bool) {
	err := gde.string_new_with_utf16_chars_and_len2(&out, raw_data(units), gde.Int(len(units)), gde.Bool(!big_endian))
	return out, err == 0
}

// A String from Unicode code points, which the caller destroys. It ends at the first 0, as the
// engine reads it.
string_of_utf32 :: proc "contextless" (chars: []rune) -> (out: String) {
	gde.string_new_with_utf32_chars_and_len(&out, raw_data(chars), gde.Int(len(chars)))
	return
}

// A String from Latin-1 bytes, each byte the code point of the same value, which the caller
// destroys. It ends at the first 0, as the engine reads it.
string_of_latin1 :: proc "contextless" (bytes: []u8) -> (out: String) {
	gde.string_new_with_latin1_chars_and_len(&out, cstring(raw_data(bytes)), gde.Int(len(bytes)))
	return
}

// `s` as UTF-16 code units, little-endian with no byte order mark, as the engine encodes it. You
// delete it.
utf16 :: proc(s: String, allocator := context.allocator) -> []u16 {
	t := s
	n := int(gde.string_to_utf16_chars(&t, nil, 0))
	buf := make([]u16, n, allocator)
	if n > 0 { gde.string_to_utf16_chars(&t, raw_data(buf), gde.Int(n)) }
	return buf
}

// `s`'s code points, copied from its characters read in place. You delete it.
utf32 :: proc(s: String, allocator := context.allocator) -> []rune {
	chars := string_chars(s)
	buf := make([]rune, len(chars), allocator)
	copy(buf, chars)
	return buf
}

// `s` as Latin-1 bytes, as the engine encodes it: a code point past 255 becomes a space, with an
// error logged. You delete it.
latin1 :: proc(s: String, allocator := context.allocator) -> []u8 {
	t := s
	n := int(gde.string_to_latin1_chars(&t, nil, 0))
	buf := make([]u8, n, allocator)
	if n > 0 { gde.string_to_latin1_chars(&t, cstring(raw_data(buf)), gde.Int(n)) }
	return buf
}

// Drops one reference to the counted object `obj` and frees it when that was the last.
release :: proc "contextless" (obj: $T) where intrinsics.type_base_type(T) == rawptr {
	if obj == nil { return }
	if ref_counted_unreference(RefCounted(obj)) { gde.object_destroy(gde.ObjectPtr(obj)) }
}

// `obj` as engine class `T` when it is one (or inherits it), else nil. `T` must be an engine
// class, not an extension class: those have no class tag of their own here.
cast_to :: proc(obj: $O, $T: typeid) -> T where intrinsics.type_base_type(O) == rawptr, intrinsics.type_base_type(T) == rawptr {
	// The engine's tag for `T`, the same word whichever thread looks it up first, and owning
	// nothing: relaxed loads and stores are enough.
	@(static) cache: rawptr
	if obj == nil { return nil }
	tag := intrinsics.atomic_load_explicit(&cache, .Relaxed)
	if tag == nil {
		sn: StringName
		name_of_type(&sn, type_info_of(T))
		tag = gde.classdb_get_class_tag(&sn)
		destroy[.STRING_NAME](&sn)
		intrinsics.atomic_store_explicit(&cache, tag, .Relaxed)
	}
	return T(gde.object_cast_to(gde.ConstObjectPtr(obj), tag))
}

// The node at `path` from `node`, as `get_node_or_null` finds it. Pass an engine class `T` to get
// it as that class, or a registered class `c` to get its struct; either is nil when there is no
// node there or it is not of that class. `node` is any engine Node, or `object_of(self)`. The path
// is Odin text, parsed on each call (about 130 ns), or a NodePath such as `intern_path("Body")`.
// Given a Scene_Path constant instead, it needs no class: see `get_node_scene`.
get_node :: proc{get_node_as, get_node_instance, get_node_path_as, get_node_path_instance, get_node_scene}

// A node path checked when the build runs: tools/odin_scenegen.py writes one constant of this
// type per node of a scene, such as
//
//	player_body_sprite :: godot.Scene_Path(godot.Sprite2D, "res://player.tscn", "Body/Sprite"){}
//
// so a path that is not in the scene is a name the build cannot find. `T` is the node's engine
// class, or ^S for a registered class whose struct is S; `scene` is the scene's file and `text`
// the path from the scene's root. The value holds nothing: the type is the whole constant.
Scene_Path :: struct($T: typeid, $scene: string, $text: string) {}

// The node `path` names, from `root`, the root of an instance of `path`'s scene (a %Name path
// resolves only from a node of the same owner), as `T`. Its NodePath is made on the first call
// and kept, as `intern_path` keeps it, so a call costs what `get_node` with `intern_path` does.
// When the scene changed since the build and the node is gone or of another class, it logs an
// engine error naming the scene, the path and the base's own scene, and returns nil.
@(private)
get_node_scene :: #force_inline proc(root: $N, path: Scene_Path($T, $S, $P), loc := #caller_location) -> T where intrinsics.type_base_type(N) == rawptr {
	node := node_at_path(rawptr(root), intern_path(P))
	// An engine class is a distinct rawptr, which type_is_pointer also accepts: test it first.
	when intrinsics.type_base_type(T) == rawptr {
		out := cast_to(node, T)
	} else {
		#assert(intrinsics.type_is_pointer(T))
		out := T(instance_raw(rawptr(node), class_slot(intrinsics.type_elem_type(T))^))
	}
	if out == nil { scene_path_failed(rawptr(root), node, S, P, typeid_of(T), loc) }
	return out
}

// Logs why a Scene_Path lookup came back empty: no node there, or one of another class.
@(private, cold)
scene_path_failed :: proc(root: rawptr, node: Node, scene, path: string, want: typeid, loc: runtime.Source_Code_Location) {
	if realtime_refused() { return }
	base := "no base node"
	if root != nil {
		file := node_get_scene_file_path(Node(root))
		defer destroy[.STRING](&file)
		base = utf8_string(file, context.temp_allocator)
		base = base == "" ? "base is no scene's root" : fmt.tprintf("base is %s", base)
	}
	found := "no node"
	if node != nil {
		class := object_get_class(Object(node))
		defer destroy[.STRING](&class)
		found = fmt.tprintf("found %s", utf8_string(class, context.temp_allocator))
	}
	error("odin: %s has no %v at %s (%s; %s)", scene, want, path, found, base, loc = loc)
}

@(private)
get_node_as :: proc(node: $N, path: string, $T: typeid) -> T where intrinsics.type_base_type(N) == rawptr, intrinsics.type_base_type(T) == rawptr {
	return cast_to(node_at(rawptr(node), path), T)
}

@(private)
get_node_instance :: proc "contextless" (node: $N, path: string, c: ^Class($T)) -> ^T where intrinsics.type_base_type(N) == rawptr {
	return instance_of(node_at(rawptr(node), path), c)
}

@(private)
get_node_path_as :: proc(node: $N, path: NodePath, $T: typeid) -> T where intrinsics.type_base_type(N) == rawptr, intrinsics.type_base_type(T) == rawptr {
	return cast_to(node_at_path(rawptr(node), path), T)
}

@(private)
get_node_path_instance :: proc "contextless" (node: $N, path: NodePath, c: ^Class($T)) -> ^T where intrinsics.type_base_type(N) == rawptr {
	return instance_of(node_at_path(rawptr(node), path), c)
}

@(private)
node_at :: proc "contextless" (node: rawptr, path: string) -> Node {
	if node == nil { return nil }
	p := path_of(path)
	defer destroy[.NODE_PATH](&p)
	return node_get_node_or_null(Node(node), p)
}

@(private)
node_at_path :: proc "contextless" (node: rawptr, path: NodePath) -> Node {
	if node == nil { return nil }
	return node_get_node_or_null(Node(node), path)
}

// The resource at `path`, such as "res://icon.png", loaded as GDScript's `load` does: from the
// engine's cache when it is there. Pass an engine class `T` to get it as that class, or a
// registered class `c` to get its struct; either is nil when the load fails or the resource is not
// of that class. You own one reference: `release` it, or `release(object_of(r))` for a struct.
load :: proc{load_as, load_instance}

@(private)
load_as :: proc(path: string, $T: typeid) -> T where intrinsics.type_base_type(T) == rawptr {
	res := load_resource(path)
	out := cast_to(res, T)
	if out == nil { release(res) }
	return out
}

@(private)
load_instance :: proc "contextless" (path: string, c: ^Class($T)) -> ^T {
	res := load_resource(path)
	out := instance_of(res, c)
	if out == nil { release(res) }
	return out
}

@(private)
load_resource :: proc "contextless" (path: string) -> Resource {
	p := string_of(path)
	defer destroy[.STRING](&p)
	hint: String
	return resource_loader_load(resource_loader_singleton(), p, hint, .CACHE_MODE_REUSE)
}

// True while the object with instance id `id` exists.
is_live :: proc "contextless" (id: u64) -> bool {
	return id != 0 && gde.object_get_instance_from_id(gde.ObjectInstanceID(id)) != nil
}

// An object of class `T` that is not kept alive, and that reads as nil once it is freed, even when a
// new object stands at its address. All zeros is nil. As a field it is a property of class `T`, as a
// plain `T` field is.
Weak :: struct($T: typeid) where intrinsics.type_base_type(T) == rawptr {
	id: Weak_Id,
	// No bytes: tells `fields` the class.
	of: [0]T,
}

// The instance id of the object a `Weak` names, 0 for none.
Weak_Id :: distinct u64

// `obj`, which is alive or nil, as a `Weak`.
weak :: proc "contextless" (obj: $T) -> Weak(T) where intrinsics.type_base_type(T) == rawptr {
	return {id = weak_id(rawptr(obj))}
}

// The object `w` names, nil when it is freed.
weak_get :: proc "contextless" (w: Weak($T)) -> T {
	return T(weak_object(w.id))
}

@(private)
weak_id :: #force_inline proc "contextless" (obj: rawptr) -> Weak_Id {
	return Weak_Id(gde.object_get_instance_id(gde.ConstObjectPtr(obj))) if obj != nil else 0
}

@(private)
weak_object :: #force_inline proc "contextless" (id: Weak_Id) -> rawptr {
	return rawptr(gde.object_get_instance_from_id(gde.ObjectInstanceID(id))) if id != 0 else nil
}

// Whether `a` and `b` are the same name, as StringName's `==` is: the engine interns names, so
// equal text is one handle. Two empty names are the same.
same_name :: proc "contextless" (a, b: StringName) -> bool {
	return a._opaque == b._opaque
}

// Element `index` of `array` as a new StringName, which the caller destroys; the empty name when
// the element is not a StringName, so a search for the empty name in an untyped Array also
// matches other element types. `index` must be in range.
array_name_at :: proc "contextless" (array: ^Array, index: i64) -> (out: StringName) {
	v := array_get(array, index)
	defer gde.variant_destroy(&v)
	if variant_tag(&v) != .STRING_NAME { return }
	to_type[.STRING_NAME](&out, &v)
	return
}

// One thread's state for the calls the engine makes into Odin on it: the temp arena `enter` marks
// and `leave` rolls back, which backs the thread's `context.temp_allocator`, the context the calls
// run in, and the `temp_text` Strings still live (oldest first: a call's own are at the end; while
// any is live, `leave` goes to `roll_back`, which drops them). `entry` sets up the main thread's
// around `ctx`; any other thread's is set up on its first call, by `join_thread`.
@(private)
Call_Thread :: struct {
	// First, so a mark's arena pointer is its record (see `Call_Mark`).
	using temp: runtime.Default_Temp_Allocator,
	// Nil until the thread's first call from the engine.
	ctx:        ^runtime.Context,
	texts:      [dynamic]Temp_Text,
	// True only for the thread `entry` ran on, the engine's main thread.
	main:       bool,
	// The context `ctx` points at on any other thread: `ctx` with the record's temp arena.
	own:        runtime.Context,
	// True while the thread runs a real-time call (see `audio_mix`). Every log path checks it
	// before it formats anything: it counts the line in `realtime_errors` and returns.
	realtime:   bool,
	// The thread's iconv descriptors, nil until its first conversion (see `iconv_descriptor`).
	iconv:      ^Iconv_Cache,
	// The mapping of the alternate signal stack this library made for the thread, or nil.
	signal_stack: rawptr,
	// How many waits of a `parallel_for` on a worker thread this thread is in (see `MAX_NESTED`).
	nested:     int,
}

// Log lines refused inside a real-time call, which `audio_realtime_report` reports from main.
@(private)
realtime_errors: u64

// True, and the line counted, when this thread is inside a real-time call, where formatting would
// allocate and the engine's log takes a lock. Every log path in the bindings asks this first.
@(private)
realtime_refused :: #force_inline proc "contextless" () -> bool {
	t := this_call
	if t == nil || !t.realtime { return false }
	intrinsics.atomic_add_explicit(&realtime_errors, 1, .Relaxed)
	return true
}

// `gde.print_error` and its kin behind the real-time check: every direct engine log call in the
// bindings goes through these. Each calls its checked proc through a pointer read with a volatile
// load, the shape a call through a `gde` pointer has, which the optimizer cannot turn into a
// direct call. A math proc that guards with one (`math_error`, `v_normalized`) then keeps the
// codegen it had with `gde.print_error`. A direct call changed the inliner's choices in its
// callers, inlined or not, cold or not, "c" or not: projection_create_frustum went from 2.7 to
// 6.1 ns, and transform2d_interpolate_with from 36 to 42 ns once transform2d_get_skew stopped
// inlining.
@(private)
raw_error :: #force_inline proc "contextless" (description, function, file: cstring, line: i32, notify: gde.Bool) {
	intrinsics.volatile_load(&raw_error_ptr)(description, function, file, line, notify)
}

@(private)
raw_warning :: #force_inline proc "contextless" (description, function, file: cstring, line: i32, notify: gde.Bool) {
	intrinsics.volatile_load(&raw_warning_ptr)(description, function, file, line, notify)
}

@(private)
raw_error_with_message :: #force_inline proc "contextless" (description, message, function, file: cstring, line: i32, notify: gde.Bool) {
	intrinsics.volatile_load(&raw_error_with_message_ptr)(description, message, function, file, line, notify)
}

@(private)
raw_error_ptr := raw_error_checked

@(private)
raw_warning_ptr := raw_warning_checked

@(private)
raw_error_with_message_ptr := raw_error_with_message_checked

@(private)
raw_error_checked :: proc "contextless" (description, function, file: cstring, line: i32, notify: gde.Bool) {
	if realtime_refused() { return }
	if gde.print_error == nil {
		log_plain("ERROR: ", description, nil, function, file, line)
		return
	}
	gde.print_error(description, function, file, line, notify)
}

@(private)
raw_warning_checked :: proc "contextless" (description, function, file: cstring, line: i32, notify: gde.Bool) {
	if realtime_refused() { return }
	if gde.print_warning == nil {
		log_plain("WARNING: ", description, nil, function, file, line)
		return
	}
	gde.print_warning(description, function, file, line, notify)
}

@(private)
raw_error_with_message_checked :: proc "contextless" (description, message, function, file: cstring, line: i32, notify: gde.Bool) {
	if realtime_refused() { return }
	if gde.print_error_with_message == nil {
		log_plain("ERROR: ", message, description, function, file, line)
		return
	}
	gde.print_error_with_message(description, message, function, file, line, notify)
}

// A line of the engine's log where no engine loaded this package, as in a server that is a plain
// program: on stderr, in the engine's own layout. `cause` is nil for none.
@(private)
log_plain :: #force_no_inline proc "contextless" (kind: string, text, cause, function, file: cstring, line: i32) {
	runtime.print_strings(kind, string(text))
	if cause != nil { runtime.print_strings(" (", string(cause), ")") }
	runtime.print_strings("\n   at: ", string(function), " (", string(file), ":")
	runtime.print_i64(i64(line))
	runtime.print_string(")\n")
}

// Logs why the engine refused a call made with Variants: the text GDScript stops with. `label` is
// the wrapper, as "Object.call", and `called` the method's name or the Callable, or nil. Out of
// line, as only a failed call comes here.
@(private)
call_failed :: #force_no_inline proc "contextless" (label: cstring, called: ^Variant, err: ^gde.CallError) {
	if realtime_refused() { return }
	context = runtime.default_context()
	name_buf, type_buf: [128]u8 = ---, ---
	name: string
	if called != nil {
		s: String
		gde.variant_stringify(called, &s)
		name = text_into(name_buf[:], &s)
	}
	text: [512]u8 = ---
	why: string
	#partial switch err.error {
	case .ERROR_INVALID_METHOD:
		why = fmt.bprintf(text[:], "Can't call '%s': there is no such method.%c", name, 0)
	case .ERROR_INVALID_ARGUMENT:
		s: String
		gde.variant_get_type_name(gde.VariantType(err.expected), &s)
		type := text_into(type_buf[:], &s)
		why = fmt.bprintf(text[:], "Can't call '%s': argument %d can't be converted to %s.%c", name, err.argument + 1, type, 0)
	case .ERROR_TOO_MANY_ARGUMENTS:
		why = fmt.bprintf(text[:], "Can't call '%s': too many arguments, it takes %d.%c", name, err.expected, 0)
	case .ERROR_TOO_FEW_ARGUMENTS:
		why = fmt.bprintf(text[:], "Can't call '%s': too few arguments, it takes %d.%c", name, err.expected, 0)
	case .ERROR_INSTANCE_IS_NULL:
		why = fmt.bprintf(text[:], "Can't call '%s': its object is null or freed.%c", name, 0)
	case .ERROR_METHOD_NOT_CONST:
		why = fmt.bprintf(text[:], "Can't call '%s': it is not const, and the object is read-only.%c", name, 0)
	case:
		why = fmt.bprintf(text[:], "Can't call '%s': error %d.%c", name, i32(err.error), 0)
	}
	raw_error(cstring(raw_data(why)), label, #file, #line, 1)
}

// `s` as UTF-8 in `buf`, cut to what fits. Destroys `s`.
@(private)
text_into :: proc "contextless" (buf: []u8, s: ^String) -> string {
	n := int(gde.string_to_utf8_chars(s, cstring(raw_data(buf)), gde.Int(len(buf))))
	destroy[.STRING](s)
	return string(buf[:clamp(n, 0, len(buf))])
}

// The main thread's record.
@(private)
main_call: Call_Thread

// This thread's record, nil until its first call from the engine. The default model, general
// dynamic, never initial-exec: one initial-exec access puts the library's whole thread-local block,
// the Odin runtime's included, in the static TLS surplus glibc keeps for libraries loaded after
// start. That surplus holds about one such block, so a second Odin library failed to load. Each
// read is a `__tls_get_addr` call, about 1 ns, so a call from the engine reads it once, in
// `enter`. The record holds the rest of the thread's state, so this pointer is the bindings' one
// thread-local.
@(private, thread_local)
this_call: ^Call_Thread

// The main thread's thread pointer, `%fs:0`, saved by `initialize`, which the engine calls on the
// main thread, again on each hot reload. 0 until then, and no thread's pointer is 0.
@(private)
main_tp: uintptr

// This thread's thread pointer: on Linux amd64 `%fs:0`, the thread control block's pointer to
// itself, one `mov` with no `__tls_get_addr` call. 0 elsewhere, which never matches `main_tp`.
@(private)
thread_pointer :: #force_inline proc "contextless" () -> uintptr {
	when ODIN_OS == .Linux && ODIN_ARCH == .amd64 {
		return read_fs0()
	} else {
		return 0
	}
}

when ODIN_OS == .Linux && ODIN_ARCH == .amd64 {
	@(private)
	read_fs0 :: asm() -> (p: uintptr) [
		p = %rax,
	] {
		mov p, [%fs:0]
	}
}

// This thread's record, made on its first call. The main thread skips the thread-local read: a
// match with `main_tp` means the main thread, since live threads have distinct control blocks and
// the main thread outlives the library, so no other thread can reuse its block while it is loaded.
@(private)
this_thread :: #force_inline proc "contextless" () -> ^Call_Thread {
	when ODIN_OS == .Linux && ODIN_ARCH == .amd64 {
		if thread_pointer() == main_tp { return &main_call }
	}
	t := this_call
	if t == nil { t = join_thread() }
	return t
}

// The context a call from the engine runs in on this thread: `ctx`, with the thread's own temp
// allocator. A trampoline that calls `enter` takes it from the mark instead, which saves a second
// thread-local load.
here :: #force_inline proc "contextless" () -> runtime.Context {
	return this_thread().ctx^
}

// The allocator for what outlives the call that makes it and is freed in a later one: the library's
// own, whatever the caller's `context.allocator` is, a temp arena perhaps. In a real-time scope the
// allocation counts in `audio_counts`, as one through the scope's context does, but it is made.
@(private)
kept_allocator :: proc "contextless" () -> runtime.Allocator {
	if this_thread().realtime { intrinsics.atomic_add_explicit(&audio_counts.allocations, 1, .Relaxed) }
	return ctx.allocator
}

// True on the engine's main thread, the one `entry` ran on.
on_main_thread :: #force_inline proc "contextless" () -> bool {
	return this_thread().main
}

// Stops the process, as `fail` does, unless this is the main thread: for what only the main
// thread may do, in every build.
main_only :: #force_inline proc "contextless" (what: cstring) {
	if !on_main_thread() { fail("odin: main-thread-only call off the main thread", what) }
}

// Makes the record of a thread other than the main one, on its first call from the engine: the
// engine's worker pool, a resource loader's thread, a `Thread` a script started. Its context is
// `ctx` with the record's temp arena. The thread's end frees it, with its arena, its iconv
// descriptors and its signal stack (thread_end.odin).
// Preserve-most: the call saves the registers it uses itself, so a trampoline that inlines
// `this_thread` keeps its arguments in registers on the path that does not call it.
@(private)
join_thread :: #force_no_inline proc "preserve/most" () -> ^Call_Thread {
	context = ctx
	t := new(Call_Thread)
	if t == nil { fail("odin: out of memory", "join_thread") }
	t.own = ctx
	t.own.temp_allocator = {procedure = runtime.default_temp_allocator_proc, data = &t.temp}
	t.texts.allocator = ctx.allocator
	t.ctx = &t.own
	t.signal_stack = crash_stack_make()
	this_call = t
	thread_end_watch(t)
	return t
}

// Sets up the main thread's record, from `entry`: its context is `ctx`, whose temp allocator
// becomes the record's arena.
@(private)
join_main_thread :: proc "contextless" () {
	t := &main_call
	ctx.temp_allocator = {procedure = runtime.default_temp_allocator_proc, data = &t.temp}
	t.texts.allocator = ctx.allocator
	t.main = true
	t.ctx = &ctx
	this_call = t
}

// Frees the main thread's temp arena when the library is unloaded, as the runtime frees its own
// default one: a hot reload loads the library again.
@(fini, private)
main_arena_fini :: proc "contextless" () {
	runtime.default_temp_allocator_destroy(&main_call.temp)
}

// The mark `enter` takes and the deferred `leave` rolls back to: the temp arena's state at the
// call's start. Its arena is the first field of the thread's record, so the mark is also the
// record's address, and `leave` reads no thread-local.
Call_Mark :: struct {
	using temp: runtime.Arena_Temp,
}

#assert(offset_of(Call_Thread, temp) == 0)

// The record of the thread whose call `mark` opened.
@(private)
thread_of :: #force_inline proc "contextless" (mark: Call_Mark) -> ^Call_Thread {
	return (^Call_Thread)(mark.arena)
}

// The context of the call `mark` opened: `context = call_context(mark)`.
call_context :: #force_inline proc "contextless" (mark: Call_Mark) -> runtime.Context {
	return thread_of(mark).ctx^
}

// Opens a call from the engine: reads this thread's record pointer once and marks its temp arena. Every
// trampoline starts with `mark := enter()` then `context = call_context(mark)`, one thread-local
// read for both. The deferred `leave` rolls the arena back at scope exit, so the call frees the
// temp it took and nothing older. Any thread may call in.
@(deferred_out = leave)
enter :: #force_inline proc "contextless" () -> Call_Mark {
	// `runtime.arena_temp_begin`, inline: it is a call, on every call from the engine.
	a := &this_thread().arena
	mark := Call_Mark{temp = {arena = a, block = a.curr_block}}
	if a.curr_block != nil { mark.used = a.curr_block.used }
	a.temp_count += 1
	return mark
}

// Rolls the temp arena back to `mark`, the one `enter` took. Most calls take no temp, and then
// only the mark's count changes: the runtime's rollback, which is a call, runs when there is
// something to roll back or a `temp_text` String to drop.
leave :: #force_inline proc "contextless" (mark: Call_Mark) {
	a := mark.arena
	if a.curr_block == mark.block && (mark.block == nil || mark.block.used == mark.used) && len(thread_of(mark).texts) == 0 {
		when ODIN_DEBUG {
			if a.temp_count == 0 { fail("godot_odin: leave without enter", "leave") }
		}
		a.temp_count -= 1
		return
	}
	roll_back(mark)
}

// The runtime's rollback, in a call of its own that sets the context: inline in `leave`, it would
// make every engine call keep its copy of the context alive for it, even one whose proc never reads
// it. Off the main thread, the outermost call's rollback also empties the arena, as `worker_done`
// does.
@(private)
roll_back :: #force_no_inline proc "contextless" (mark: Call_Mark) {
	t := thread_of(mark)
	context = t.ctx^
	// A call that took temp, or made a `temp_text`, gets here.
	if len(t.texts) > 0 { drop_temp_texts(t, mark.arena.temp_count) }
	runtime.arena_temp_end(mark.temp)
	if !t.main && mark.arena.temp_count == 0 { empty_arena(mark.arena) }
}

// Bytes this thread's temp arena, the one its calls from the engine run with, holds now. For debug
// lanes that prove a call frees its temp use.
temp_used :: proc "contextless" () -> i64 {
	// The sum over the arena's live blocks. The arena's own `total_used` keeps counting a block it
	// frees on rollback, so it only grows after a take that needed a new block.
	MAX_BLOCKS :: 1 << 16
	n: uint
	block := this_thread().arena.curr_block
	for _ in 0 ..< MAX_BLOCKS {
		if block == nil { break }
		n += block.used
		block = block.prev
	}
	return i64(n)
}

// Prints a formatted line to the engine's output, as GDScript's `print` does: stdout and the
// editor's Output panel. `fmt.println` reaches stdout only. So does this where no engine loaded the
// package, as in a server that is a plain program.
print :: proc(format: string, args: ..any) {
	if realtime_refused() { return }
	if library == nil {
		fmt.printfln(format, ..args)
		return
	}
	s := string_of(fmt.tprintf(format, ..args))
	defer destroy[.STRING](&s)
	v := variant(s)
	defer gde.variant_destroy(&v)
	utility_print(v)
}

// Logs a formatted warning in the engine's log and editor, as `push_warning` does. The text is
// what the log shows. A `cause`, such as the check that failed, goes beside it, where a Logger
// and the editor's Errors panel see it. Where no engine loaded the package, as in a server that is
// a plain program, this and `error` write to stderr.
warn :: proc(format: string, args: ..any, cause := "", loc := #caller_location) {
	if realtime_refused() { return }
	text, function, file := fmt.ctprintf(format, ..args), fmt.ctprintf("%s", loc.procedure), fmt.ctprintf("%s", loc.file_path)
	if cause == "" {
		raw_warning(text, function, file, loc.line, 1)
	} else if gde.print_warning_with_message == nil {
		log_plain("WARNING: ", text, fmt.ctprintf("%s", cause), function, file, loc.line)
	} else {
		gde.print_warning_with_message(fmt.ctprintf("%s", cause), text, function, file, loc.line, 1)
	}
}

// Logs a formatted error in the engine's log and editor, as `push_error` does. `cause` as for
// `warn`, the way `ERR_FAIL_COND_MSG` keeps the condition beside its message.
error :: proc(format: string, args: ..any, cause := "", loc := #caller_location) {
	if realtime_refused() { return }
	text, function, file := fmt.ctprintf(format, ..args), fmt.ctprintf("%s", loc.procedure), fmt.ctprintf("%s", loc.file_path)
	if cause == "" {
		raw_error(text, function, file, loc.line, 1)
	} else {
		raw_error_with_message(fmt.ctprintf("%s", cause), text, function, file, loc.line, 1)
	}
}

// The library context's `logger`: `core:log` lines go to the engine's log and the editor's Output.
// Debug and info lines print as `print` does, warnings as `warn`, errors and fatal lines as `error`,
// with the Odin file and line. The default context's logger drops every line.
engine_logger :: proc(data: rawptr, level: runtime.Logger_Level, text: string, options: runtime.Logger_Options, loc := #caller_location) {
	switch level {
	case .Debug, .Info: print("%s", text)
	case .Warning: warn("%s", text, loc = loc)
	case .Error, .Fatal: error("%s", text, loc = loc)
	}
}

// The library context's `assertion_failure_proc`: an Odin `panic`, failed `assert`, failed type
// assertion or failed bounds or slice check logs through `error`, then stops the process. The
// default proc writes to stderr only, and a game the editor runs shows its errors in the editor's
// Output, not that stream. A bounds or slice check in a "contextless" proc reaches no context and
// still writes to stderr only.
assertion_failure :: proc(prefix, message: string, loc: runtime.Source_Code_Location) -> ! {
	if gde.print_error == nil || gde.print_error_with_message == nil {
		runtime.default_assertion_failure_proc(prefix, message, loc)
	}
	// A real-time scope refuses log lines, but the process stops here, so the rule no longer
	// matters: leave the scope and say why first.
	if t := this_call; t != nil { t.realtime = false }
	if message == "" {
		error("%s", prefix, loc = loc)
	} else {
		error("%s: %s", prefix, message, loc = loc)
	}
	intrinsics.trap()
}

// Logs a formatted script error placed in a script rather than in Odin: `file` is its path, such
// as "res://player.gd", and `line` and `function` the place in it. The log prints it as
// "SCRIPT ERROR", and the editor lists it as a script's error. `cause` as for `warn`. For an Odin
// language or tool that reports errors in the scripts it runs.
script_error :: proc(file: string, line: int, function: string, format: string, args: ..any, cause := "") {
	if realtime_refused() { return }
	text, fn, path := fmt.ctprintf(format, ..args), fmt.ctprintf("%s", function), fmt.ctprintf("%s", file)
	if cause == "" {
		gde.print_script_error(text, fn, path, i32(line), 1)
	} else {
		gde.print_script_error_with_message(fmt.ctprintf("%s", cause), text, fn, path, i32(line), 1)
	}
}

// A new instance of engine class `T`, which the caller owns: a RefCounted one starts with one
// reference, dropped with `release`; any other is freed with `gde.object_destroy`.
construct :: proc($T: typeid) -> T where intrinsics.type_base_type(T) == rawptr {
	// The class name is fixed per `T`: made on the first call and stored once by `intern_store`,
	// since threads may race to it.
	@(static) cache: u64
	bits := intrinsics.atomic_load_explicit(&cache, .Acquire)
	if bits == 0 {
		made: StringName
		name_of_type(&made, type_info_of(T))
		stored: bool
		bits, stored = intern_store(&cache, transmute(u64)made)
		if !stored { destroy[.STRING_NAME](&made) }
	}
	sn := transmute(StringName)bits
	// A RefCounted object returns holding the one reference the caller takes over.
	obj := gde.classdb_construct_object3(&sn)
	object_notification(Object(obj), 0, false)
	return T(obj)
}
