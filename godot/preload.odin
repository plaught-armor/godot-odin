// `preload`: a resource checked when the library builds, loaded once and kept until it unloads.
package godot

import "base:intrinsics"
import "base:runtime"
import "core:fmt"

// The resource at `path`, as GDScript's `preload` gives it: the build fails when the project has no
// such file, and every call returns the same resource. The first call loads it, so call once in
// `_ready` to keep the load out of the game. Pass an engine class `T` to get it as that class, or a
// registered class `c` to get its struct. You own no reference: the library keeps one until it unloads.
// Return `share_object(r)` from a method, or `share(r)` for a struct. A file that does not load, or
// holds another class, logs an error and gives nil, and the next call tries again.
//
// `path` is a constant that starts with "res://". Build with `-collection:res=PROJECT`, the folder of
// `project.godot`, where the compiler looks for the file. Any thread may call.
preload :: proc{preload_as, preload_instance}

// What one `preload` of a path and class keeps.
@(private)
Preload_Slot :: struct {
	// What `preload` returns: the resource, or the struct of its instance. nil until it is loaded.
	value:    rawptr,
	// The resource with the reference the slot owns, and the slot that loaded before this one. Only
	// the thread that set `value` writes them, before the slot goes on the list.
	resource: Resource,
	next:     ^Preload_Slot,
}

// Every slot with a resource, the last loaded first.
@(private = "file")
preloads: ^Preload_Slot

@(private)
preload_as :: proc($path: string, $T: typeid, loc := #caller_location) -> T where intrinsics.type_base_type(T) == rawptr {
	#assert(len(path) > 6 && path[:6] == "res://", "preload: the path must start with res://")
	#assert(#exists("res:" + path[6:]), "preload: the project has no file at this path")
	@(static) slot: Preload_Slot
	if v := intrinsics.atomic_load_explicit(&slot.value, .Acquire); v != nil { return T(v) }
	res := load_resource(path)
	return T(preload_keep(&slot, res, rawptr(cast_to(res, T)), path, T, loc))
}

@(private)
preload_instance :: proc($path: string, c: ^Class($T), loc := #caller_location) -> ^T {
	#assert(len(path) > 6 && path[:6] == "res://", "preload: the path must start with res://")
	#assert(#exists("res:" + path[6:]), "preload: the project has no file at this path")
	@(static) slot: Preload_Slot
	if v := intrinsics.atomic_load_explicit(&slot.value, .Acquire); v != nil { return (^T)(v) }
	res := load_resource(path)
	return (^T)(preload_keep(&slot, res, instance_of(res, c), path, T, loc))
}

// Puts `res`, whose reference it takes, in `slot` as `value`, and returns what the slot holds: the
// first of two threads that load at once wins, and the other's reference goes back. nil, with an
// error, when `value` is nil: nothing loaded, or not the class the caller asked for.
@(private = "file")
preload_keep :: proc(slot: ^Preload_Slot, res: Resource, value: rawptr, path: string, want: typeid, loc: runtime.Source_Code_Location) -> rawptr {
	if value == nil {
		preload_failed(res, path, want, loc)
		release(res)
		return nil
	}
	if first, won := intrinsics.atomic_compare_exchange_strong_explicit(&slot.value, nil, value, .Acq_Rel, .Acquire); !won {
		release(res)
		return first
	}
	slot.resource = res
	slot.next = intrinsics.atomic_exchange_explicit(&preloads, slot, .Acq_Rel)
	return value
}

// Logs why a `preload` came back empty: nothing loaded, or a resource of another class.
@(private = "file", cold)
preload_failed :: proc(res: Resource, path: string, want: typeid, loc: runtime.Source_Code_Location) {
	if realtime_refused() { return }
	found := "it does not load"
	if res != nil {
		class := object_get_class(Object(res))
		defer destroy[.STRING](&class)
		found = fmt.tprintf("found %s", utf8_string(class, context.temp_allocator))
	}
	error("odin: preload of %s is no %v (%s)", path, want, found, loc = loc)
}

// Releases what every slot holds, before the classes unregister. A slot is empty again after it: a
// library the engine reloads in place keeps its statics.
@(private)
preloads_close :: proc "contextless" () {
	slot := intrinsics.atomic_exchange_explicit(&preloads, nil, .Acq_Rel)
	for slot != nil {
		next, res := slot.next, slot.resource
		slot.next, slot.resource = nil, nil
		intrinsics.atomic_store_explicit(&slot.value, nil, .Release)
		release(res)
		slot = next
	}
}
