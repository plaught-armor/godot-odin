#+build linux amd64
// Waits for coroutines, as GDScript's `await`: `start` runs an instance's proc as a coroutine,
// `await` stops it until a signal comes and hands over the signal's values, and `wait_seconds`
// stops it for a time. Built on coroutine.odin.
//
// Each wait connects a one-shot Callable of its own to the signal and suspends; the engine calls
// it on the emission, and the call resumes the coroutine there, inside the emit, as GDScript
// resumes an `await`. A wait that cannot come any more answers false instead of keeping the
// coroutine forever:
// - the signal's object is freed: the engine drops the connection, the Callable's release runs,
//   and it resumes the coroutine with false;
// - the coroutine's owner, the object `start` ran it for, is freed: the engine drops every
//   connection whose Callable names that object, with the same release;
// - the coroutine is cancelled, by `coroutine_cancel` or at unload: the wait disconnects its
//   Callable and answers false.
// On false the coroutine returns at once, without touching its owner or the signal's object,
// either of which can be half freed: the release runs inside the engine's free of it.
package godot

import "base:intrinsics"
import gde "../gdextension"

// One wait on a signal: the Callable's data. The engine owns it through the Callable and frees it
// in `await_release`.
@(private)
Waiter :: struct {
	// The waiting coroutine; nil once the wait is over, by the signal, a drop or a cancel, so a
	// late call or release does not resume it again.
	co:    ^Coroutine,
	// Where the signal's values go: `n` Variants on the waiting coroutine's stack, which stays as
	// it is while it is suspended. Each must convert to its `types` entry, as a typed handler's
	// arguments do.
	out:   [^]Variant,
	types: [MAX_ARGS]gde.VariantType,
	// What a value must pass besides, or nil: see args.odin.
	fits:  [MAX_ARGS]Arg_Check,
	n:     i32,
	// The signal came. Read by the waiting coroutine as it resumes, before the engine frees this.
	fired: bool,
}

// `start(self, f)` runs `f(self)` as a coroutine owned by `self`'s object, until it returns or
// first waits; it answers the coroutine while it waits, or nil once `f` has returned. Every wait
// in it answers false when that object is freed, so `f` can return before it uses `self` again.
// Cancel it with `coroutine_cancel`. Main thread only.
start :: proc "contextless" (self: ^$T, f: proc(self: ^T)) -> ^Coroutine {
	id := u64(gde.object_get_instance_id(gde.ConstObjectPtr(object_of(self))))
	return coroutine_begin(transmute(proc(data: rawptr))f, self, id)
}

// Stops the running coroutine until `from`'s object emits `s`, and answers the signal's values and
// true. `from` is an Odin instance or an engine object, as for `connect`. Answers false, and zero
// values, when the wait cannot come: the object is freed first, the coroutine's owner is freed, or
// the coroutine is cancelled (see the file comment). The values are the caller's: a String, an
// Array or any other counted value comes with a reference to destroy; an object comes without
// one, valid while something else keeps it; an Odin `string` is a copy in temp memory, valid until
// the next wait. Only in a coroutine, at the depth it was resumed at.
//
// `await :: proc{await_0, ..., await_13}`, one per signal arity, is generated in gen_await.odin.

// Stops the running coroutine for `seconds` of the scene tree's time, through a SceneTreeTimer that
// runs while the tree is paused, and answers true; false when the coroutine is cancelled or its
// owner freed first. `self` is a node in the tree, an Odin instance or an engine object.
wait_seconds :: proc "contextless" (self: $S, seconds: f64) -> bool {
	node := object_from(self)
	tree := node_get_tree(Node(node)) if node != nil else nil
	if tree == nil {
		raw_error("odin: wait_seconds needs a node in the scene tree", "wait_seconds", #file, #line, 1)
		return false
	}
	timer := scene_tree_create_timer(tree, seconds, true, false, false)
	defer release(timer)
	return await_signal(Object(timer), scene_tree_timer_signal_timeout().name, nil, nil, nil)
}

// A value's Variant type, as `await_signal` takes them. Named here so gen_await.odin needs no import
// of its own, which a package that never calls `await` would find unused.
@(private)
Await_Type :: gde.VariantType

// The wait under every `await`: connects a one-shot Callable to `name` of `from`, suspends the
// running coroutine, and answers true once the signal has written its values to `out`, false when
// the wait cannot come. `types` holds the Variant type of each value.
@(private)
await_signal :: proc "contextless" (from: Object, name: ^StringName, out: []Variant, types: []gde.VariantType, fits: []Arg_Check) -> bool {
	c := coroutine_running
	if c == nil { fail("odin: a wait outside a coroutine; start one with `start`", "await") }
	if c.cancelled { return false }
	if from == nil {
		raw_error("odin: await on a null object", "await", #file, #line, 1)
		return false
	}
	// An owner already gone would never drop the connection: the engine ties it to a live object only.
	if c.owner != 0 && !is_live(c.owner) { return false }
	context = here()
	w := new(Waiter)
	w.co, w.out, w.n = c, raw_data(out), i32(len(out))
	for t, i in types { w.types[i], w.fits[i] = t, fits[i] }
	cb := waiter_callable(w, c.owner, true)
	err := object_connect(from, name^, cb, i64(Object_ConnectFlags_CONNECT_ONE_SHOT))
	if err != .OK {
		// The engine logged why. Its copy is gone; ours releases the waiter, which must not resume.
		w.co = nil
		destroy[.CALLABLE](&cb)
		return false
	}
	destroy[.CALLABLE](&cb)
	from_id := u64(gde.object_get_instance_id(gde.ConstObjectPtr(from)))
	resumed := coroutine_suspend()
	// The signal and a drop clear `co` before they resume; a cancel does not.
	if w.co == nil { return w.fired }
	if resumed { fail("odin: a coroutine waiting on a signal was resumed by hand; only the wait resumes it", "await") }
	w.co = nil
	waiter_disconnect(from_id, name, w, c.owner)
	return false
}

// A Callable for waiter `w`, tied to the object with instance id `owner`. `owning` gives it the
// release that frees `w`; without it, it is only a key equal to the owning one, for a disconnect.
@(private)
waiter_callable :: proc "contextless" (w: ^Waiter, owner: u64, owning: bool) -> (cb: Callable) {
	info := gde.CallableCustomInfo2 {
		callable_userdata = w,
		token             = library,
		object_id         = gde.ObjectInstanceID(owner),
		call_func         = await_call,
		free_func         = await_release if owning else nil,
	}
	gde.callable_custom_create2(&cb, &info)
	return
}

// Takes waiter `w`'s connection off `name` of the object with instance id `from_id`, if both are
// still there, after a cancel. The engine compares a custom Callable by its call proc and data, so
// a key made from `w` finds it; dropping it releases `w`. Not there when an emission running now
// has already taken the one-shot connection off: the waiter is released when that emission ends.
@(private)
waiter_disconnect :: proc "contextless" (from_id: u64, name: ^StringName, w: ^Waiter, owner: u64) {
	from := Object(gde.object_get_instance_from_id(gde.ObjectInstanceID(from_id)))
	if from == nil { return }
	// The key names the owner too: the engine takes the connection off the owner's list through the
	// key's object, and a key without one would leave it there, for the owner's free to trip on.
	key := waiter_callable(w, owner, false)
	defer destroy[.CALLABLE](&key)
	if object_is_connected(from, name^, key) { object_disconnect(from, name^, key) }
}

// The emission: copies the signal's values to the waiting coroutine and resumes it, inside the
// emit. Values of the wrong count or type do not resume it, and the engine logs the error it logs
// for a handler that refuses its arguments; the one-shot connection is gone all the same, so the
// release after the emission answers the wait false.
@(private)
await_call :: proc "c" (userdata: rawptr, args: [^]gde.ConstVariantPtr, count: gde.Int, ret: gde.VariantPtr, err: ^gde.CallError) {
	mark := enter()
	context = call_context(mark)
	w := (^Waiter)(userdata)
	if i32(count) != w.n {
		err.error = .ERROR_TOO_MANY_ARGUMENTS if i32(count) > w.n else .ERROR_TOO_FEW_ARGUMENTS
		err.expected = w.n
		return
	}
	made: [MAX_ARGS]Variant = ---
	built: u32
	defer made_drop(&made[0], built)
	for i in 0 ..< w.n {
		took := Arg_Take.SAME if converts(variant_tag(args[i]), w.types[i]) else .REFUSED
		if took == .SAME && w.fits[i] != nil { took = w.fits[i](args[i], &made[i]) }
		if took == .MADE { built |= 1 << u32(i) }
		if took == .REFUSED {
			err.error = .ERROR_INVALID_ARGUMENT
			err.argument = i
			err.expected = i32(w.types[i])
			return
		}
	}
	err.error = .OK
	co := w.co
	if co == nil { return }
	// A converted container is the coroutine's: the value it waits for, not a copy.
	for i in 0 ..< w.n {
		if built & (1 << u32(i)) != 0 { w.out[i] = made[i] } else { gde.variant_new_copy(&w.out[i], args[i]) }
	}
	built = 0
	w.co = nil
	w.fired = true
	coroutine_resume(co)
}

// The engine frees the wait's Callable: after the emission, after a cancel's disconnect, or when
// the connection is dropped because the signal's object or the coroutine's owner is freed. In the
// last case the coroutine still waits, and resumes here to answer false.
@(private)
await_release :: proc "c" (userdata: rawptr) {
	mark := enter()
	context = call_context(mark)
	w := (^Waiter)(userdata)
	if co := w.co; co != nil {
		w.co = nil
		coroutine_resume(co)
	}
	free(w)
}

// Signal value `v`, which `await_call` checked against `A`'s Variant type, as `A`, and the end of
// `v`: nothing is left to destroy in it. A `Variant` passes whole. A type that is one counted
// pointer or an id beside one, and lies in the Variant itself, passes with the Variant's reference.
// Every other value is copied out and the Variant destroyed, since the reference is not the
// value's: the Variant holds a packed array in a counted box that other Variants share, and a
// transform, an AABB, a basis or a projection in pool memory.
@(private)
await_take :: #force_inline proc "contextless" ($A: typeid, v: ^Variant) -> (a: A) {
	when A == Variant || A == String || A == StringName || A == NodePath || A == Callable || A == Signal ||
	     A == Dictionary || A == Array || intrinsics.type_is_specialization_of(A, TypedDictionary) ||
	     intrinsics.type_is_specialization_of(A, TypedArray) {
		return from_variant(A, v)
	} else {
		type := variant_type(A)
		if type >= .PACKED_BYTE_ARRAY {
			from := gde.ConstTypePtr(internal[type](v))
			copy_from[type](&a, &from)
		} else {
			a = from_variant(A, v)
		}
		gde.variant_destroy(v)
		return a
	}
}
