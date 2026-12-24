// Odin procs as engine Callables, for connecting to engine signals. Hand-written.
package godot

import "base:intrinsics"
import gde "../gdextension"

// What one Callable made by `callable` or `callable_data` carries: the proc, the instance or the
// data, the bound values, and the count and types of every parameter after the instance or data.
@(private)
Hook :: struct {
	f:       rawptr,
	self:    rawptr,
	// `callable_data`'s release proc, nil when the caller keeps the data.
	release: proc(data: rawptr),
	// `self` is `callable_data`'s data, not an instance.
	is_data: bool,
	binds: [MAX_ARGS]Variant,
	n:     i32,
	args:  i32,
	types: [MAX_ARGS]gde.VariantType,
}

// A Callable for an Odin proc, for `connect`, tweens and timers. It calls `f` with the caller's
// arguments followed by `binds`, as Callable.bind does. The binds move in. What `f` returns, one
// value or none, is the call's result, for an engine method that asks a Callable: a performance
// monitor, a sort, a spawn function. It moves to the caller, as a `method`'s result does.
// Destroy the returned Callable with `destroy[.CALLABLE]` once it is connected.
//
// `callable(self, f, binds..)`: `f`'s first parameter is `^T` and gets `self`. The engine drops
// the connection when `self`'s object is freed.
// `callable(f, binds..)`: a plain proc with no instance, which lives as long as the Callable.
callable :: proc{callable_method, callable_proc}

@(private)
callable_method :: proc(self: ^$T, f: $P, binds: ..Variant) -> Callable where intrinsics.type_is_proc(P) {
	#assert(intrinsics.type_proc_parameter_count(P) >= 1 && intrinsics.type_proc_parameter_type(P, 0) == ^T, "godot_odin: a callable's first parameter is the instance")
	id := u64(gde.object_get_instance_id(gde.ConstObjectPtr(object_of(self))))
	return make_hook(f, true, self, id, binds)
}

@(private)
callable_proc :: proc(f: $P, binds: ..Variant) -> Callable where intrinsics.type_is_proc(P) {
	return make_hook(f, false, nil, 0, binds)
}

// A Callable for `f` that carries `data`, state of the caller's that is not a class instance:
// `f`'s first parameter is `^D` and gets `data`, and the caller's arguments and `binds` follow,
// as for `callable`. The binds move in. Destroy the returned Callable with `destroy[.CALLABLE]`
// once it is connected. No object is behind it, so the engine never drops it on its own.
//
// Who owns `data`:
// - With `release` set, the Callable owns it. The engine shares one Callable among all its copies
//   (connections, binds, Variants) and frees it when the last copy goes; `release` runs then,
//   once, with `data`, on the thread that drops that copy, which may be any thread. Free `data` there, and do not touch it after the Callable could be gone. Give each owned `data` to one `callable_data` only: a second
//   one would release it again.
// - With `release` nil, the caller owns `data` and keeps it alive as long as any copy of the
//   Callable can be called: global or static data, or data freed only after every connection
//   using it is gone.
callable_data :: proc(data: ^$D, f: $P, release: proc(data: ^D), binds: ..Variant) -> Callable where intrinsics.type_is_proc(P) {
	#assert(intrinsics.type_proc_parameter_count(P) >= 1 && intrinsics.type_proc_parameter_type(P, 0) == ^D, "godot_odin: a data callable's first parameter is the data")
	assert(data != nil, "godot_odin: a data callable needs data")
	out := make_hook(f, true, data, 0, binds)
	h := (^Hook)(gde.callable_custom_get_userdata(&out, library))
	assert(h != nil, "godot_odin: the engine lost a data callable's hook")
	h.release = transmute(proc(data: rawptr))release
	h.is_data = true
	return out
}

// Whether `c` is a Callable this library's `callable` or `callable_data` made, and the instance
// `callable`'s first form bound; nil for a plain proc and for `callable_data`. False for any other
// Callable, a GDScript lambda or another library's.
callable_odin_self :: proc "contextless" (c: ^Callable) -> (self: rawptr, ok: bool) {
	h := (^Hook)(gde.callable_custom_get_userdata(c, library))
	if h == nil { return nil, false }
	if h.is_data { return nil, true }
	return h.self, true
}

// Calls `f` once on the main thread at the end of this frame, as GDScript's `call_deferred` does,
// with `binds` as its arguments, which move in. The forms are `callable`'s: `call_deferred(self,
// f, binds..)` for an instance method, which the engine skips if `self`'s object is freed first,
// and `call_deferred(f, binds..)` for a plain proc.
call_deferred :: proc{call_deferred_method, call_deferred_proc}

@(private)
call_deferred_method :: proc(self: ^$T, f: $P, binds: ..Variant) where intrinsics.type_is_proc(P) {
	assert(len(binds) == intrinsics.type_proc_parameter_count(P) - 1, "godot_odin: call_deferred takes one bind per parameter after self")
	c := callable_method(self, f, ..binds)
	callable_call_deferred(&c)
	destroy[.CALLABLE](&c)
}

@(private)
call_deferred_proc :: proc(f: $P, binds: ..Variant) where intrinsics.type_is_proc(P) {
	assert(len(binds) == intrinsics.type_proc_parameter_count(P), "godot_odin: call_deferred takes one bind per parameter")
	c := callable_proc(f, ..binds)
	callable_call_deferred(&c)
	destroy[.CALLABLE](&c)
}

// The custom Callable both forms of `callable` make. `SELF` says `f`'s first parameter is the
// instance `self`, whose object has instance id `id`; else `self` is nil and `id` 0.
@(private)
make_hook :: proc(f: $P, $SELF: bool, self: rawptr, id: u64, binds: []Variant) -> (out: Callable) {
	FIRST :: 1 when SELF else 0
	N :: intrinsics.type_proc_parameter_count(P) - FIRST
	RET :: intrinsics.type_proc_return_count(P)
	#assert(RET <= 1, "godot_odin: a callable returns one value at most")
	#assert(N <= MAX_ARGS, "godot_odin: too many parameters")
	assert(len(binds) <= N, "godot_odin: more binds than parameters")

	call :: proc "c" (userdata: rawptr, args: [^]gde.ConstVariantPtr, count: gde.Int, ret: gde.VariantPtr, err: ^gde.CallError) {
		mark := enter()
		context = call_context(mark)
		h := (^Hook)(userdata)
		want := i32(N) - h.n
		if i32(count) != want {
			err.error = .ERROR_TOO_MANY_ARGUMENTS if i32(count) > want else .ERROR_TOO_FEW_ARGUMENTS
			err.expected = want
			return
		}
		filled: [MAX_ARGS]gde.ConstVariantPtr
		for i in 0 ..< h.args {
			filled[i] = args[i] if i < want else &h.binds[i - want]
			if !converts(variant_tag(filled[i]), h.types[i]) {
				err.error = .ERROR_INVALID_ARGUMENT
				err.argument = i
				err.expected = i32(h.types[i])
				return
			}
		}
		made: [MAX_ARGS]Variant = ---
		built: u32
		defer made_drop(&made[0], built)
		if !args_fit(P, FIRST, N, &filled[0], &made[0], &built, err) { return }
		c := Call{self = h.self, variants = &filled[0]}
		when RET == 1 {
			out := invoke_ret(P(h.f), intrinsics.type_proc_return_type(P, 0), SELF, false, &c)
			// Any code that holds the Callable may call it with a Variant that has an older result.
			if variant_tag((^Variant)(ret)) != .NIL { gde.variant_destroy(ret) }
			put_return(ret, out)
		} else {
			invoke_void(P(h.f), SELF, false, &c)
		}
		err.error = .OK
	}

	h := new(Hook, kept_allocator())
	h.f = rawptr(f)
	h.self = self
	h.n = i32(len(binds))
	h.args = i32(N)
	for b, i in binds { h.binds[i] = b }
	describe_params(P, FIRST, &h.types)
	// A proc with no parameters past `self` has nothing to check, and Odin rejects the empty range.
	when N > 0 {
		for i in 0 ..< N { assert(h.types[i] != .VARIANT_MAX, "godot_odin: a callable cannot take []Variant") }
	}
	info := gde.CallableCustomInfo2 {
		callable_userdata       = h,
		token                   = library,
		object_id               = gde.ObjectInstanceID(id),
		call_func               = call,
		free_func               = hook_free,
		hash_func               = hook_hash,
		equal_func              = hook_equal,
		get_argument_count_func = hook_argument_count,
	}
	gde.callable_custom_create2(&out, &info)
	return
}

// Callable and Signal reads answered from the value itself, with no call, once
// `check_callable_layout` proved it at load: the generated Callable `is_null`, `is_custom`,
// `is_standard`, `get_object_id`, `get_method`, `hash`, `get_bound_arguments_count` and
// `get_unbound_arguments_count`, the static `create`, and Signal `is_null`, `get_object_id` and
// `get_name` try these first
// (tools/odin_bindgen.py IN_PLACE). Each answers as Godot 4.7-stable does
// (core/variant/callable.h, callable.cpp). A Callable is two words: its method name, nil for none,
// then the instance id of its object or, with no method name, the pointer to its custom callable.
// A Signal is its name, then the instance id of its object.

// True when a Callable and a Signal are the two words the reads below take them for.
// `check_callable_layout` decides it at load; without it every read calls the engine.
@(private)
callable_layout_known: bool

// Whether `c` has neither a method nor an object. Only when `callable_layout_known`.
@(private)
callable_stored_is_null :: #force_inline proc "contextless" (c: ^Callable) -> bool {
	w := (^[2]uintptr)(c)
	return w[0] == 0 && w[1] == 0
}

// Whether `c` is a custom callable: no method name, and a pointer. Only when
// `callable_layout_known`.
@(private)
callable_stored_is_custom :: #force_inline proc "contextless" (c: ^Callable) -> bool {
	w := (^[2]uintptr)(c)
	return w[0] == 0 && w[1] != 0
}

// Whether `c` names a method of an object. Only when `callable_layout_known`.
@(private)
callable_stored_is_standard :: #force_inline proc "contextless" (c: ^Callable) -> bool {
	return (^[2]uintptr)(c)[0] != 0
}

// The instance id of `c`'s object, 0 for a null Callable. False for a custom one, which the engine
// asks for its object. Only when `callable_layout_known`.
@(private)
callable_stored_object_id :: #force_inline proc "contextless" (c: ^Callable) -> (id: i64, ok: bool) {
	w := (^[2]uintptr)(c)
	if w[0] == 0 && w[1] != 0 { return 0, false }
	return i64(w[1]), true
}

// Whether `s` has neither a name nor an object. Only when `callable_layout_known`.
@(private)
signal_stored_is_null :: #force_inline proc "contextless" (s: ^Signal) -> bool {
	w := (^[2]uintptr)(s)
	return w[0] == 0 && w[1] == 0
}

// The method name of `c`, one more reference on it, empty for a null Callable. False for a custom
// one, which the engine asks for its method. Only when `callable_layout_known` and
// `name_layout_known`.
@(private)
callable_stored_method :: #force_inline proc "contextless" (c: ^Callable) -> (name: StringName, ok: bool) {
	if callable_stored_is_custom(c) { return {}, false }
	return name_ref((^StringName)(c)), true
}

// Callable::hash of a Callable that is not custom: murmur3 of its object's instance id, low word
// then high, from its method name's hash, then fmix32. False for a custom one, which hashes
// itself. Only when `callable_hash_known`.
@(private)
callable_stored_hash :: #force_inline proc "contextless" (c: ^Callable) -> (hash: i64, ok: bool) {
	if callable_stored_is_custom(c) { return 0, false }
	id := u64((^[2]uintptr)(c)[1])
	h := name_stored_hash((^StringName)(c))
	h = murmur3_one_32(u32(id), h)
	h = murmur3_one_32(u32(id >> 32), h)
	return i64(fmix32(h)), true
}

// The bound or unbound argument count of `c`: 0 unless it is custom, which the engine asks. Only
// when `callable_layout_known`.
@(private)
callable_stored_no_arguments :: #force_inline proc "contextless" (c: ^Callable) -> (count: i64, ok: bool) {
	return 0, !callable_stored_is_custom(c)
}

// The name of `s`, one more reference on it, empty for none. Only when `callable_layout_known` and
// `name_layout_known`.
@(private)
signal_stored_name :: #force_inline proc "contextless" (s: ^Signal) -> StringName {
	return name_ref((^StringName)(s))
}

// True when `callable_stored_hash` gives the engine's Callable.hash: `dict_layout_known`, for the
// method name's hash, and the same answer as the engine on a null Callable and on one naming a
// member of an object. `check_callable_layout` decides it at load.
@(private)
callable_hash_known: bool

// The instance id of `s`'s object, 0 for none. Only when `callable_layout_known`.
@(private)
signal_stored_object_id :: #force_inline proc "contextless" (s: ^Signal) -> i64 {
	return i64((^[2]uintptr)(s)[1])
}

// Callable.create of null or an Object: a standard Callable of `method`, one more reference on it,
// and the object's instance id, 0 for null, which a Variant holding an Object keeps in its word at
// byte 8. False for an empty `method`, where the engine prints, and for any other type, which the
// engine wraps in a custom callable. Only when `callable_create_known`.
@(private)
callable_stored_create :: #force_inline proc "contextless" (variant: Variant, method: StringName) -> (c: Callable, ok: bool) {
	variant, method := variant, method
	if (^rawptr)(&method)^ == nil { return {}, false }
	id: uintptr
	#partial switch variant_tag(&variant) {
	case .NIL:
	case .OBJECT: id = uintptr((^[3]u64)(&variant)[1])
	case: return {}, false
	}
	n := name_ref(&method)
	(^[2]uintptr)(&c)^ = {(^uintptr)(&n)^, id}
	return c, true
}

// True when `callable_stored_create` gives the engine's Callable.create: `callable_layout_known`
// and `name_layout_known`, and the same two words as the engine for null and for an Object.
// `check_callable_layout` decides it at load.
@(private)
callable_create_known: bool

// Sets `callable_layout_known` from Callables and Signals of known contents: a null one of each,
// one of each naming a member of a new Object, and a custom Callable.
check_callable_layout :: proc "contextless" () {
	callable_layout_known = false
	callable_hash_known = false
	callable_create_known = false
	class := name_of("Object")
	obj := gde.classdb_construct_object3(&class)
	destroy[.STRING_NAME](&class)
	if obj == nil { return }
	defer gde.object_destroy(obj)
	object_notification(Object(obj), 0, false)
	id := uintptr(gde.object_get_instance_id(gde.ConstObjectPtr(obj)))
	name := name_of("check_callable_layout")
	defer destroy[.STRING_NAME](&name)
	text := uintptr((^rawptr)(&name)^)

	none := callable_new()
	defer destroy[.CALLABLE](&none)
	standard := callable_new_from_object_string_name(Object(obj), name)
	defer destroy[.CALLABLE](&standard)
	// A custom callable that is never called and owns nothing.
	never :: proc "c" (userdata: rawptr, args: [^]gde.ConstVariantPtr, count: gde.Int, ret: gde.VariantPtr, err: ^gde.CallError) {}
	custom: Callable
	info := gde.CallableCustomInfo2{token = library, call_func = never}
	gde.callable_custom_create2(&custom, &info)
	defer destroy[.CALLABLE](&custom)
	no_signal := signal_new()
	defer destroy[.SIGNAL](&no_signal)
	signal := signal_new_from_object_string_name(Object(obj), name)
	defer destroy[.SIGNAL](&signal)

	// The engine's answers, which the generated methods give while the layout is not known.
	callable_layout_known = id != 0 && text != 0 &&
		(^[2]uintptr)(&none)^ == {0, 0} && callable_is_null(&none) &&
		(^[2]uintptr)(&standard)^ == {text, id} && callable_is_standard(&standard) && uintptr(callable_get_object_id(&standard)) == id &&
		callable_stored_is_custom(&custom) && callable_is_custom(&custom) && !callable_is_null(&custom) && !callable_is_standard(&custom) &&
		(^[2]uintptr)(&no_signal)^ == {0, 0} && signal_is_null(&no_signal) &&
		(^[2]uintptr)(&signal)^ == {text, id} && !signal_is_null(&signal) && uintptr(signal_get_object_id(&signal)) == id
	if !callable_layout_known { return }
	if name_layout_known {
		nil_variant, obj_variant: Variant
		o := obj
		from_type[.OBJECT](&obj_variant, &o)
		defer gde.variant_destroy(&obj_variant)
		want_nil := callable_create(nil_variant, name)
		defer destroy[.CALLABLE](&want_nil)
		want_obj := callable_create(obj_variant, name)
		defer destroy[.CALLABLE](&want_obj)
		callable_create_known = variant_tag(&obj_variant) == .OBJECT && uintptr((^[3]u64)(&obj_variant)[1]) == id &&
			(^[2]uintptr)(&want_nil)^ == {text, 0} && (^[2]uintptr)(&want_obj)^ == {text, id}
		if callable_create_known {
			got_nil, _ := callable_stored_create(nil_variant, name)
			defer destroy[.CALLABLE](&got_nil)
			got_obj, _ := callable_stored_create(obj_variant, name)
			defer destroy[.CALLABLE](&got_obj)
			callable_create_known = (^[2]uintptr)(&got_nil)^ == {text, 0} && (^[2]uintptr)(&got_obj)^ == {text, id}
		}
	}
	if !dict_layout_known { return }
	// The null Callable stands for the empty name's hash. `far` borrows `standard`'s name, with no
	// reference of its own and never destroyed, and an id with both halves set proves their order;
	// Callable::hash reads the two words and nothing behind the id.
	far: Callable
	(^[2]uintptr)(&far)^ = {text, id | 0x1234_5678_0000_0000}
	want_none, want_standard, want_far := callable_hash(&none), callable_hash(&standard), callable_hash(&far)
	got_none, _ := callable_stored_hash(&none)
	got_standard, _ := callable_stored_hash(&standard)
	got_far, _ := callable_stored_hash(&far)
	callable_hash_known = got_none == want_none && got_standard == want_standard && got_far == want_far
}

@(private)
hook_free :: proc "c" (userdata: rawptr) {
	mark := enter()
	context = call_context(mark)
	h := (^Hook)(userdata)
	for i in 0 ..< h.n { gde.variant_destroy(&h.binds[i]) }
	if h.release != nil { h.release(h.self) }
	free(h, ctx.allocator)
}

@(private)
hook_hash :: proc "c" (userdata: rawptr) -> u32 {
	h := (^Hook)(userdata)
	x := u64(uintptr(h.f)) * 31 + u64(uintptr(h.self))
	for i in 0 ..< h.n { x = x * 31 + u64(gde.variant_hash(&h.binds[i])) }
	return u32(x ~ (x >> 32))
}

@(private)
hook_equal :: proc "c" (a, b: rawptr) -> gde.Bool {
	ha, hb := (^Hook)(a), (^Hook)(b)
	if ha.f != hb.f || ha.self != hb.self || ha.n != hb.n { return 0 }
	for i in 0 ..< ha.n {
		if gde.variant_hash_compare(&ha.binds[i], &hb.binds[i]) == 0 { return 0 }
	}
	return 1
}

@(private)
hook_argument_count :: proc "c" (userdata: rawptr, valid: ^gde.Bool) -> gde.Int {
	h := (^Hook)(userdata)
	valid^ = 1
	return gde.Int(h.args - h.n)
}
