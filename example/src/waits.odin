// Waits in coroutines, as GDScript's `await`: a node that waits for a Walker's signals, a button's
// toggle and a time, and one wait left pending at unload.
package example

import gde "../../gdextension"
import "../../godot"
import "../../godot/Object"

// A node that runs one wait at a time as a coroutine of its own.
Sleeper :: struct {
	// The object the running wait listens to; null when there is none.
	source:  godot.Object,
	// The running wait; nil once it has returned, or when it is cancelled. After a wait whose
	// source was freed it is stale, until the next wait or `cancel` sets it.
	co:      ^godot.Coroutine,
	// How long `wait_time` waits (s).
	seconds: f64,
	// The value `wait_kept`'s last wait brought, until `kept` hands it over.
	seen:    godot.Variant,
}

// What the waits saw, for `Sleeper.state`: a wait answers into these, not into its Sleeper, which
// can be freed under it.
waits_woke, waits_dropped, waits_steps, waits_moved_steps, waits_toggled: i64
waits_moved_to: f64
// The Timer the wait left pending at unload listens to.
waits_timer: godot.Timer

register_waits :: proc() {
	s := godot.class(Sleeper, "Sleeper", "Node")
	godot.method(s, "wait_walker", sleeper_wait_walker, {"walker"})
	godot.method(s, "wait_toggled", sleeper_wait_toggled, {"button"})
	godot.method(s, "wait_time", sleeper_wait_time, {"seconds"})
	godot.method(s, "wait_kept", sleeper_wait_kept, {"source", "type"})
	godot.method(s, "kept", sleeper_kept)
	godot.method(s, "cancel", sleeper_cancel)
	godot.method(s, "waiting", sleeper_waiting)
	godot.method(s, "state", waits_state, {"which"})
	godot.method(s, "wait_unload", waits_unload)
}

// Waits for `walker`'s `arrived`, then for its `moved`, which the same `walk` emits next.
sleeper_wait_walker :: proc(self: ^Sleeper, walker: godot.Object) {
	run :: proc(self: ^Sleeper) {
		steps, ok := godot.await(self.source, arrived)
		if !ok {
			waits_dropped += 1
			return
		}
		waits_steps = steps
		moved_steps, to, ok2 := godot.await(self.source, moved)
		if !ok2 {
			waits_dropped += 1
			return
		}
		waits_moved_steps, waits_moved_to = moved_steps, f64(to.x)
		waits_woke += 1
		self.co, self.source = nil, nil
	}
	self.source = walker
	self.co = godot.start(self, run)
}

// Waits for `button`'s `toggled`.
sleeper_wait_toggled :: proc(self: ^Sleeper, button: godot.Object) {
	run :: proc(self: ^Sleeper) {
		on, ok := godot.await(self.source, godot.base_button_signal_toggled())
		if !ok {
			waits_dropped += 1
			return
		}
		waits_toggled = 1 if on else 0
		waits_woke += 1
		self.co, self.source = nil, nil
	}
	self.source = button
	self.co = godot.start(self, run)
}

// Waits `seconds` of the tree's time; the Sleeper must be in the tree.
sleeper_wait_time :: proc(self: ^Sleeper, seconds: f64) {
	run :: proc(self: ^Sleeper) {
		if !godot.wait_seconds(self, self.seconds) {
			waits_dropped += 1
			return
		}
		waits_woke += 1
		self.co = nil
	}
	self.seconds = seconds
	self.co = godot.start(self, run)
}

// Waits for `source`'s signal `value`, whose one value has Variant type `type` (0 takes any), keeps
// the value while it waits for `source`'s `done`, then hands a copy to `kept` and destroys its own.
sleeper_wait_kept :: proc(self: ^Sleeper, source: godot.Object, type: i64) {
	kept_wait :: proc($A: typeid) -> proc(self: ^Sleeper) {
		return proc(self: ^Sleeper) {
			value, done := godot.intern("value"), godot.intern("done")
			a, ok := godot.await(self.source, godot.TypedSignal(proc(v: A)){&value})
			if !ok {
				waits_dropped += 1
				return
			}
			came := godot.await(self.source, godot.TypedSignal(proc()){&done})
			if came { self.seen = godot.variant(a) }
			when A == godot.Variant {
				gde.variant_destroy(&a)
			} else {
				type := godot.variant_type(A)
				if godot.counted(type) { godot.destroy[type](auto_cast &a) }
			}
			if !came {
				waits_dropped += 1
				return
			}
			self.co, self.source = nil, nil
		}
	}
	run: proc(self: ^Sleeper)
	#partial switch gde.VariantType(type) {
	case .NIL: run = kept_wait(godot.Variant)
	case .BOOL: run = kept_wait(bool)
	case .INT: run = kept_wait(i64)
	case .FLOAT: run = kept_wait(f64)
	case .STRING: run = kept_wait(godot.String)
	case .VECTOR2: run = kept_wait(godot.Vector2)
	case .VECTOR2I: run = kept_wait(godot.Vector2i)
	case .RECT2: run = kept_wait(godot.Rect2)
	case .RECT2I: run = kept_wait(godot.Rect2i)
	case .VECTOR3: run = kept_wait(godot.Vector3)
	case .VECTOR3I: run = kept_wait(godot.Vector3i)
	case .TRANSFORM2D: run = kept_wait(godot.Transform2D)
	case .VECTOR4: run = kept_wait(godot.Vector4)
	case .VECTOR4I: run = kept_wait(godot.Vector4i)
	case .PLANE: run = kept_wait(godot.Plane)
	case .QUATERNION: run = kept_wait(godot.Quaternion)
	case .AABB: run = kept_wait(godot.AABB)
	case .BASIS: run = kept_wait(godot.Basis)
	case .TRANSFORM3D: run = kept_wait(godot.Transform3D)
	case .PROJECTION: run = kept_wait(godot.Projection)
	case .COLOR: run = kept_wait(godot.Color)
	case .STRING_NAME: run = kept_wait(godot.StringName)
	case .NODE_PATH: run = kept_wait(godot.NodePath)
	case .RID: run = kept_wait(godot.RID)
	case .OBJECT: run = kept_wait(godot.Object)
	case .CALLABLE: run = kept_wait(godot.Callable)
	case .SIGNAL: run = kept_wait(godot.Signal)
	case .DICTIONARY: run = kept_wait(godot.Dictionary)
	case .ARRAY: run = kept_wait(godot.Array)
	case .PACKED_BYTE_ARRAY: run = kept_wait(godot.PackedByteArray)
	case .PACKED_INT32_ARRAY: run = kept_wait(godot.PackedInt32Array)
	case .PACKED_INT64_ARRAY: run = kept_wait(godot.PackedInt64Array)
	case .PACKED_FLOAT32_ARRAY: run = kept_wait(godot.PackedFloat32Array)
	case .PACKED_FLOAT64_ARRAY: run = kept_wait(godot.PackedFloat64Array)
	case .PACKED_STRING_ARRAY: run = kept_wait(godot.PackedStringArray)
	case .PACKED_VECTOR2_ARRAY: run = kept_wait(godot.PackedVector2Array)
	case .PACKED_VECTOR3_ARRAY: run = kept_wait(godot.PackedVector3Array)
	case .PACKED_COLOR_ARRAY: run = kept_wait(godot.PackedColorArray)
	case .PACKED_VECTOR4_ARRAY: run = kept_wait(godot.PackedVector4Array)
	case: return
	}
	self.source = source
	self.co = godot.start(self, run)
}

// The value the last `wait_kept` kept, handed over: null when it is asked again.
sleeper_kept :: proc(self: ^Sleeper) -> (seen: godot.Variant) {
	seen, self.seen = self.seen, {}
	return
}

// Cancels the running wait, which answers false.
sleeper_cancel :: proc(self: ^Sleeper) {
	co := self.co
	self.co, self.source = nil, nil
	if co != nil { godot.coroutine_cancel(co) }
}

// Whether a wait started here has neither returned nor been cancelled. Stale after a wait whose
// source was freed: see `Sleeper.co`.
sleeper_waiting :: proc(self: ^Sleeper) -> bool {
	return self.co != nil
}

// By `which`: 0 waits that came, 1 waits that answered false, 2 `arrived`'s steps, 3 `moved`'s
// steps, 4 `moved`'s x in thousandths, 5 the last toggle (1 on, 0 off).
waits_state :: proc(which: i64) -> i64 {
	state := [6]i64{waits_woke, waits_dropped, waits_steps, waits_moved_steps, i64(waits_moved_to * 1000), waits_toggled}
	return state[which] if which >= 0 && which < len(state) else -1
}

// Starts a coroutine, owned by no object, that waits for the `timeout` of a Timer outside the tree,
// which never comes: it is still waiting at unload, where the cancel answers it false, before
// `unload_waits` frees the Timer. The wait must have taken its connection off by then; an error
// says it has not.
waits_unload :: proc() {
	run :: proc(data: rawptr) {
		if godot.await(waits_timer, godot.timer_signal_timeout()) {
			godot.error("odin: the unload wait came, %d", 0, cause = "a Timer outside the tree timed out")
			return
		}
		if n := waits_connections(); n != 0 {
			godot.error("odin: the unload wait left %d connections", n)
		}
	}
	if waits_timer != nil { return }
	waits_timer = godot.construct(godot.Timer)
	if godot.coroutine_start(run, nil) == nil {
		godot.error("odin: the unload wait did not wait, %d", 0)
	}
}

// Frees the unload wait's Timer, after the cancel answered it.
unload_waits :: proc() {
	if waits_timer != nil { gde.object_destroy(gde.ObjectPtr(waits_timer)) }
	waits_timer = nil
}

// Connections on the unload wait's Timer's `timeout`.
waits_connections :: proc() -> i64 {
	list := Object.get_signal_connection_list(godot.Object(waits_timer), godot.timer_signal_timeout().name^)
	defer godot.destroy[.ARRAY](&list)
	return godot.array_size(&list)
}
