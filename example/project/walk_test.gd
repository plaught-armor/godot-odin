extends SceneTree

# `variant_next` (Looper, src/walk.odin) beside GDScript's own `for` when the loop's body changes
# what is walked: the same values, in the same order as the body's own steps, and nothing logged.

const MOST_STEPS: int = 20


class ErrorCounter:
	extends Logger
	var _lock: Mutex = Mutex.new()
	var _texts: PackedStringArray = []

	func _log_error(
		_function: String,
		_file: String,
		_line: int,
		code: String,
		_rationale: String,
		_editor_notify: bool,
		_error_type: int,
		_script_backtraces: Array[ScriptBacktrace],
	) -> void:
		_lock.lock()
		_texts.append(code)
		_lock.unlock()

	func take() -> PackedStringArray:
		_lock.lock()
		var texts: PackedStringArray = _texts
		_texts = []
		_lock.unlock()
		return texts


# An object `for` walks, which logs each call it gets.
class Steps:
	var calls: Array[String] = []
	var _at: int = 0

	func _iter_init(_state: Array) -> bool:
		_at = 0
		calls.append("init")
		return true

	func _iter_next(_state: Array) -> bool:
		_at += 1
		calls.append("next")
		return _at < 3

	func _iter_get(_state: Variant) -> int:
		calls.append("get")
		return _at


# One with no `_iter_next`: the step after its first value cannot run.
class Stuck:
	func _iter_init(_state: Array) -> bool:
		return true

	func _iter_get(_state: Variant) -> int:
		return 7


# One with no `_iter_get`: it has a first value that cannot be read.
class Unread:
	func _iter_init(_state: Array) -> bool:
		return true

	func _iter_next(_state: Array) -> bool:
		return true


var _counter: ErrorCounter = ErrorCounter.new()
var _looper: Looper = Looper.new()
var _failures: int = 0
var _checks: int = 0


func _initialize() -> void:
	OS.add_logger(_counter)
	_same("an Array left alone", func() -> Array: return [1, 2, 3], func(_v: Variant, _x: Variant) -> void: pass, [1, 2, 3])
	_same("an Array emptied", func() -> Array: return [1, 2, 3], func(v: Variant, _x: Variant) -> void: v.clear(), [1])
	_same("an Array popped", func() -> Array: return [1, 2, 3], func(v: Variant, _x: Variant) -> void: v.pop_back(), [1, 2])
	_same("an Array appended to", func() -> Array: return [1, 2, 3], func(v: Variant, x: Variant) -> void: if x == 3: v.append(4), [1, 2, 3, 4])
	_same("a key added", func() -> Dictionary: return {1: 1, 2: 1}, func(v: Variant, x: Variant) -> void: if x == 2: v[3] = 1, [1, 2, 3])
	_same("the next key erased", func() -> Dictionary: return {1: 1, 2: 1, 3: 1}, func(v: Variant, x: Variant) -> void: v.erase(x + 1), [1, 3])
	_same("its own key erased", func() -> Dictionary: return {1: 1, 2: 1, 3: 1}, func(v: Variant, x: Variant) -> void: v.erase(x), [1])
	_same("a Dictionary emptied", func() -> Dictionary: return {1: 1, 2: 1}, func(v: Variant, _x: Variant) -> void: v.clear(), [1])
	_same("an object", func() -> Steps: return Steps.new(), func(v: Variant, _x: Variant) -> void: v.calls.append("body"), [0, 1, 2])
	_same("nothing", func() -> Array: return [], func(_v: Variant, _x: Variant) -> void: pass, [])
	# GDScript stops the function that runs such a loop, so these have no twin.
	_stops("an object with no _iter_next", Stuck.new(), [7], "odin: a value being walked cannot be stepped")
	_stops("an object with no _iter_get", Unread.new(), [], "odin: a value being walked cannot be read")
	_check_freed()
	_check_kept()
	_check_odin_class()
	OS.remove_logger(_counter)
	if _failures == 0:
		print("walk: PASS %d checks" % _checks)
	else:
		print("walk: FAIL %d of %d checks" % [_failures, _checks])
	quit()


# Walks what `make` gives with GDScript's `for` and with `variant_next`: both see `want`, and leave
# the walked value the same.
func _same(what: String, make: Callable, body: Callable, want: Array) -> void:
	var script_over: Variant = make.call()
	var script_seen: Array = []
	for x: Variant in script_over:
		script_seen.append(x)
		if script_seen.size() > MOST_STEPS:
			break
		body.call(script_over, x)
	_expect(what + ", in GDScript", [script_seen, _counter.take()], [want, PackedStringArray()])
	var over: Variant = make.call()
	var seen: Array = []
	var steps: int = _looper.walk(over, _note.bind(seen, over, body))
	_expect(what, [seen, steps, _counter.take()], [want, want.size(), PackedStringArray()])
	_expect(what + ", after", _left(over), _left(script_over))


func _note(x: Variant, seen: Array, over: Variant, body: Callable) -> void:
	seen.append(x)
	body.call(over, x)


func _left(over: Variant) -> Variant:
	return over.calls if over is Steps else over


func _stops(what: String, over: Variant, want: Array, error: String) -> void:
	var seen: Array = []
	var steps: int = _looper.walk(over, func(x: Variant) -> void: seen.append(x))
	_expect(what, [seen, steps, _counter.take()], [want, want.size(), PackedStringArray([error])])


func _expect(what: String, got: Variant, want: Variant) -> void:
	_checks += 1
	if got != want:
		_failures += 1
		print("walk: %s gave %s, not %s" % [what, got, want])


# What a container holds after a call that frees an object in it whose destructor changes the
# container: the call ends on the container as the destructor left it, and the destructor finds the
# new value in place. The engine's own `fill` and `set` crash here.
func _check_freed() -> void:
	var many: Callable = func(a: Array) -> void: for i: int in 100: a.append(i)
	var empty: Callable = func(a: Array) -> void: a.clear()
	var resize: Callable = func(a: Array) -> void: _looper.resize(a, 3)
	_freed("resize, appended to", [0, 1, 2], many, resize, [0, 1, 2], [0, 1, 2, null])
	_freed("resize, emptied", [0, 1, 2], empty, resize, [null, null, null], [0, 1, 2, null])
	var fives: Array = []
	fives.resize(104)
	fives.fill(5)
	var fill: Callable = func(a: Array) -> void: _looper.fill(a, 5)
	_freed("fill, appended to", [0, 1, 2], many, fill, fives, [5, 5, 5, 5])
	_freed("fill, emptied", [0, 1, 2], empty, fill, [], [5, 5, 5, 5])
	var lists: Array = []
	lists.resize(104)
	lists.fill([5])
	var fill_list: Callable = func(a: Array) -> void: _looper.fill(a, [5])
	_freed("fill of an Array, appended to", [0, 1, 2], many, fill_list, lists, [[5], [5], [5], [5]])
	var put: Callable = func(a: Array) -> void: _looper.put(a, 3, 5)
	_freed("set, appended to", [0, 1, 2], many, put, [0, 1, 2, 5] + range(100), [0, 1, 2, 5])
	_freed("set, emptied", [0, 1, 2], empty, put, [], [0, 1, 2, 5])
	var grow: Callable = func(d: Dictionary) -> void: for i: int in 100: d[i] = i
	var grown: Dictionary = {"k": 5}
	grow.call(grown)
	var drop: Callable = func(d: Dictionary) -> void: d.clear()
	var put_key: Callable = func(d: Dictionary) -> void: _looper.put_key(d, "k", 5)
	_freed("Dictionary set, added to", {}, grow, put_key, grown, {"k": 5})
	_freed("Dictionary set, emptied", {}, drop, put_key, {}, {"k": 5})
	var merge: Callable = func(d: Dictionary) -> void: _looper.merge(d, {"k": 5, "j": 6})
	_freed("Dictionary merge, emptied", {}, drop, merge, {"j": 6}, {"k": 5})
	_freed_in_order()


# Puts a Last in `over`, last of an Array and at "k" of a Dictionary, that does `change` to it when
# freed, then calls `act`: `over` is then `want`, and was `seen` when the destructor started.
func _freed(what: String, over: Variant, change: Callable, act: Callable, want: Variant, seen: Variant) -> void:
	var saw: Array = []
	_hold(over, change, saw)
	act.call(over)
	_checks += 1
	if saw != [seen] or not is_same(typeof(over), typeof(want)) or over != want:
		_failures += 1
		print("FAIL: %s: the destructor saw %s, not %s, and left %s, not %s" % [what, saw, [seen], over, want])


# The elements a resize cuts off go in order.
func _freed_in_order() -> void:
	var order: Array = []
	var a: Array = []
	for i: int in 4:
		_append_last(a, func() -> void: order.append(i))
	_looper.resize(a, 1)
	_checks += 1
	if order != [1, 2, 3] or a.size() != 1:
		_failures += 1
		print("FAIL: resize freed %s of %d, not [1, 2, 3] of 1" % [order, a.size()])


# Procs of their own, as a script proc holds what a call in it returned until it ends.
func _hold(over: Variant, change: Callable, saw: Array) -> void:
	var look: Callable = func() -> void:
		saw.append(over.duplicate())
		change.call(over)
	if over is Array: _append_last(over, look)
	else: over["k"] = Last.new(look)


func _append_last(a: Array, look: Callable) -> void:
	a.append(Last.new(look))


# Calls `look` when it is freed.
class Last:
	extends RefCounted
	var _look: Callable

	func _init(look: Callable) -> void:
		_look = look

	func _notification(what: int) -> void:
		if what == NOTIFICATION_PREDELETE:
			_look.call()


# A Callable an Odin proc made while its own allocator was the temp one, whose memory goes when the
# proc returns.
func _check_kept() -> void:
	var hook: Callable = _looper.hook_on_temp()
	_looper.scribble()
	var into: Array = []
	hook.call(into)
	hook.call(into)
	_expect("a Callable made on the temp allocator", into, [7, 7])


# An Odin class with the `_iter_` methods, walked by GDScript and by `variant_next`.
func _check_odin_class() -> void:
	var down: Countdown = Countdown.new()
	down.start = 3
	var pairs: Array = []
	for a: int in down:
		for b: int in down:
			pairs.append(a * 10 + b)
	_expect("two loops over one Odin object", pairs, [33, 32, 31, 23, 22, 21, 13, 12, 11])
	var seen: Array = []
	_expect("steps of variant_next over it", _looper.walk(down, seen.append), 3)
	_expect("variant_next over it", seen, [3, 2, 1])
	down.start = 0
	for a: int in down:
		seen.append(a)
	_expect("a loop over an empty one", seen, [3, 2, 1])
