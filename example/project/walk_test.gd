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
class Blank:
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
	_stops("an object with no _iter_get", Blank.new(), [], "odin: a value being walked cannot be read")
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
