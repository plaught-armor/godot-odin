extends SceneTree

# Runs the example's classes from GDScript and quits 0 on success, 1 on any failure.
#   godot --headless --path example/project -s test.gd

# Declared here for `Bag.hear`, which connects to it from Odin.
signal spoken(n: int)

var _arrived: int = -1
var _ticker: Ticker
var _failures: int = 0
var _frames: int = 0
var _gate: ScriptErrorGate = ScriptErrorGate.new()
# Checks that reached their end. A GDScript runtime error returns from the function it hits and
# lets its caller go on, so a check cut short by one would otherwise pass on what it never checked.
var _checks_ended: int = 0
const CHECKS: int = 12
# Frames before the run gives up: a runtime error in `_process` aborts it before `quit`, every
# frame, so without a cap a broken check would hang the run instead of failing it.
const MAX_FRAMES: int = 60
const SQUARE_SHAPE: GDScript = preload("res://square_shape.gd")
# A saved instance of a script that extends the abstract AbstractSheet.
const LINED_SHEET: String = "res://lined_sheet.tres"
const ABSTRACT_TEXT: String = "%s is abstract: make an instance of a script that extends it"
# The abstract class checks: a script's instance of each abstract class, one loaded, a bare
# instance of each kept past the first frame, and the errors logged naming the classes, with the
# step the checks reached.
var _abstract_log: AbstractLogger
var _square: AbstractShape
var _bare_shape: AbstractShape
var _lined_sheet: AbstractSheet
var _bare_sheet: AbstractSheet
# A bare AbstractSheet made in a WorkerThreadPool task, kept past the first frame.
var _task_sheet: AbstractSheet
var _abstract_step: int = 0
# The worker-thread checks: runs of rounds each, and the sum of each GDScript run, by run.
const THREAD_ROUNDS: int = 200
const THREAD_PARTS: int = 16
var _thread_lock: Mutex = Mutex.new()
var _thread_sums: Array[int] = []
# The rounds whose Bag.on_main_thread disagreed with the thread they ran on.
var _thread_records_wrong: int = 0
# A Bag whose `defer` calls run at the end of the first frame, and `proc_total` before them.
var _deferred: Bag
var _deferred_from: int = 0
# Physics ticks since the start, for the area checks, which need the space to step: the areas are
# made on the first tick, their entries read on AREA_MOVE_TICK, their exits on AREA_DONE_TICK. The
# navigation maps of the path checks, made on the first tick too, sync by AREA_DONE_TICK, and the
# avoidance agents, made then as well, have stepped by then.
var _ticks: int = 0
const AREA_MOVE_TICK: int = 4
const AREA_DONE_TICK: int = 7


func _initialize() -> void:
	OS.add_logger(_gate)
	var failures: int = 0
	var w: Walker = Walker.new()
	w.arrived.connect(func(steps: int) -> void: _arrived = steps)
	if not is_equal_approx(w.speed, 1.5):
		print("FAIL: default speed %s, not 1.5" % w.speed)
		failures += 1
	w.speed = 2.0
	var moved: float = w.walk(Vector3(1, 0, 0), 3.0)
	if not is_equal_approx(moved, 6.0) or not w.position.is_equal_approx(Vector3(6, 0, 0)):
		print("FAIL: walk moved %s to %s, not 6 to (6, 0, 0)" % [moved, w.position])
		failures += 1
	w.walk(Vector3(0, 0, 1))
	if w.steps != 2 or _arrived != 2:
		print("FAIL: steps %d, arrived %d, not 2 and 2" % [w.steps, _arrived])
		failures += 1
	# Odin connects to the typed signals from Odin; the handlers keep what they carry in slots 1 to 3.
	var follower: Bag = Bag.new()
	var followed: Walker = Walker.new()
	var connected: bool = follower.follow(followed)
	followed.walk(Vector3(2, 0, 3), 1.0)
	if not connected or follower.get(&"slot_1") != 1 or follower.get(&"slot_2") != 103 or follower.get(&"slot_3") != 4:
		print("FAIL: Bag.follow connected %s, slots %s %s %s, not 1 103 4" % [connected, follower.get(&"slot_1"), follower.get(&"slot_2"), follower.get(&"slot_3")])
		failures += 1
	# Odin ends one of the two connections: `arrived` no longer reaches slot 1, `moved` still does.
	var following: int = follower.following(followed)
	follower.unfollow(followed)
	follower.set(&"slot_1", 0)
	followed.walk(Vector3(2, 0, 3), 1.0)
	if following != 2 or follower.following(followed) != 1 or follower.get(&"slot_1") != 0:
		print("FAIL: Bag.unfollow left %d of %d, slot 1 %s, not 1 of 2, 0" % [follower.following(followed), following, follower.get(&"slot_1")])
		failures += 1
	# Odin connects to a signal this script declares, and emits it.
	var hearer: Bag = Bag.new()
	var heard: bool = hearer.hear(self)
	spoken.emit(7)
	if not heard or hearer.get(&"slot_0") != 12:
		print("FAIL: Bag.hear connected %s, slot 0 %s, not 12" % [heard, hearer.get(&"slot_0")])
		failures += 1
	# Odin connects to a Button's engine signals: pressed, with nothing; toggled, with a bool; and
	# child_entered_tree, with a Node. Odin emits the first two; then the engine fires toggled, and
	# GDScript emits child_entered_tree, which the engine fires only inside the tree, and the root is
	# not in it yet during _initialize.
	var watcher: Bag = Bag.new()
	var button := Button.new()
	var watching: bool = watcher.watch_button(button)
	watcher.press_button(button, true)
	if not watching or watcher.get(&"slot_0") != 1 or watcher.get(&"slot_1") != 1:
		print("FAIL: Bag.press_button connected %s, slots %s %s, not 1 1" % [watching, watcher.get(&"slot_0"), watcher.get(&"slot_1")])
		failures += 1
	button.toggle_mode = true
	button.button_pressed = true
	button.button_pressed = false
	var child := Node.new()
	button.add_child(child)
	button.child_entered_tree.emit(child)
	if watcher.get(&"slot_1") != -1 or watcher.get(&"slot_2") != child.get_instance_id():
		print("FAIL: toggled from the engine and child_entered_tree from GDScript left slots %s %s, not -1 %d" % [watcher.get(&"slot_1"), watcher.get(&"slot_2"), child.get_instance_id()])
		failures += 1
	button.free()
	if not is_equal_approx(WalkMath.distance(0.5, 4.0), 2.0):
		print("FAIL: WalkMath.distance(0.5, 4.0) is not 2")
		failures += 1
	if not is_equal_approx(WalkMath.apply(func(x: float) -> float: return x + 1.0, 2.0), 3.0):
		print("FAIL: WalkMath.apply through Callable.call is not 3")
		failures += 1
	if not is_equal_approx(WalkMath.call_float(self, &"twice", 2.0), 4.0):
		print("FAIL: WalkMath.call_float through Object.call is not 4")
		failures += 1
	failures += _check_instances(w)
	failures += _check_temp()
	failures += _check_coroutines()
	failures += _check_untyped()
	failures += _check_bag()
	failures += _check_gauge()
	failures += _check_extras()
	failures += _check_waits()
	failures += _check_glyphs()
	failures += _check_native()
	failures += _check_unset()
	_failures = failures


# A script on top of the extension class: its objects are still Walkers to Odin.
class ScriptedWalker extends Walker:
	pass


# Odin finds a Walker's struct behind the object, for its own and scripted Walkers only.
func _check_instances(w: Walker) -> int:
	var failures: int = 0
	var scripted: ScriptedWalker = ScriptedWalker.new()
	scripted.speed = 4.0
	var ticker: Ticker = Ticker.new()
	var cases: Array = [[w, true], [scripted, true], [Resource.new(), false], [ticker, false], [null, false]]
	for c: Array in cases:
		if WalkMath.is_walker(c[0]) != c[1]:
			print("FAIL: WalkMath.is_walker(%s) is not %s" % c)
			failures += 1
	ticker.free()
	if not is_equal_approx(WalkMath.speed_of(w), 2.0) or not is_equal_approx(WalkMath.speed_of(scripted), 4.0):
		print("FAIL: WalkMath.speed_of read %s and %s, not 2 and 4" % [WalkMath.speed_of(w), WalkMath.speed_of(scripted)])
		failures += 1
	if not is_equal_approx(WalkMath.speed_of(null), -1.0):
		print("FAIL: WalkMath.speed_of(null) is not -1")
		failures += 1
	_checks_ended += 1
	return failures


class ScriptedBag extends Bag:
	func _score(x: int) -> int:
		return x * 3


# Fields with an `on_set` hook: each write from GDScript stores the value and then runs the hook once
# with the value before, whatever its type, however it is written.
func _check_gauge() -> int:
	var g: Gauge = Gauge.new()
	var saw: Array = [[g.runs, g.level, g.was]]
	g.level = 150
	saw.append([g.runs, g.level, g.was])
	var untyped: Variant = g
	untyped.level = -5
	saw.append([g.runs, g.level, g.was])
	g.set(&"level", 7)
	saw.append([g.runs, g.level, g.was])
	g.set(&"level", "text")
	saw.append([g.runs, g.level, g.was])
	g.label = "a"
	g.label = "b"
	saw.append([g.runs, g.label, g.was])
	g.marks = [1, 2]
	g.marks = [3]
	saw.append([g.runs, g.marks, g.was])
	g.turn = Transform3D.IDENTITY.translated(Vector3.UP)
	saw.append([g.runs, g.turn.origin, g.was == str(Transform3D.IDENTITY)])
	var node: Node = Node.new()
	g.target = node
	g.any = node
	saw.append([g.runs, g.target == node and g.any == node, g.was])
	g.any = null
	g.target = null
	saw.append([g.runs, g.target == null and g.any == null, g.was])
	node.free()
	var want: Array = [
		[0, 10, ""], [1, 100, "10"], [2, 0, "100"], [3, 7, "0"], [3, 7, "0"], [5, "b", "a"], [7, [3], "[1, 2]"],
		[8, Vector3.UP, true], [10, true, "false"], [12, true, "true"],
	]
	var failures: int = 0
	if saw != want:
		print("FAIL: Gauge saw %s, not %s" % [saw, want])
		failures += 1
	failures += _check_gauge_curve()
	var copy: Gauge = g.duplicate()
	if copy.level != 7 or copy.label != "b" or copy.marks != [3] or copy.runs == 0:
		print("FAIL: a duplicated Gauge holds %s %s %s after %d hooks" % [copy.level, copy.label, copy.marks, copy.runs])
		failures += 1
	return failures


# A hook that moves its connection from the resource before to the new one, which it can only do while
# the one before still lives: the field held the last reference to it.
func _check_gauge_curve() -> int:
	var g: Gauge = Gauge.new()
	var saw: Array = []
	var first: Curve = Curve.new()
	g.curve = first
	saw.append([g.runs, g.was, first.get_reference_count()])
	first.add_point(Vector2.ZERO)
	saw.append([g.runs, g.was])
	g.curve = first
	saw.append([g.runs, first.get_reference_count()])
	var second: Curve = Curve.new()
	g.curve = second
	first.add_point(Vector2.ONE)
	saw.append([g.runs, g.was, first.get_reference_count()])
	var gone: WeakRef = weakref(second)
	second.add_point(Vector2.ZERO)
	second = null
	g.curve = null
	saw.append([g.runs, g.was, gone.get_ref() == null])
	var want: Array = [[1, "-1", 2], [2, "1"], [2, 2], [3, "1", 1], [5, "1", true]]
	if saw == want:
		return 0
	print("FAIL: Gauge.curve saw %s, not %s" % [saw, want])
	return 1


# A preloaded resource: one Walker on every call, kept by the library with one reference for each class
# it was asked for as. A call's result lives until the function that made the call returns, so each
# count is taken in a function of its own.
func _check_preload(b: Bag) -> int:
	var failures: int = 0
	if not _preload_same(b):
		print("FAIL: Bag.preloaded is not the project's brisk_walker.tres")
		failures += 1
	if not b.preload_wrong():
		print("FAIL: Bag.preload_wrong took a resource of another class")
		failures += 1
	var held: int = _preload_references(b)
	if held != 3:
		print("FAIL: a preloaded Walker has %d references, not the library's two and the caller's" % held)
		failures += 1
	return failures


func _preload_same(b: Bag) -> bool:
	var kept: Walker = b.preloaded()
	return kept != null and kept.speed == 6.5 and kept == b.preloaded() and kept == load("res://brisk_walker.tres")


func _preload_references(b: Bag) -> int:
	return b.preloaded().get_reference_count()


# Bag's dynamic slots, revert values, validation and _to_string.
func _check_bag() -> int:
	var failures: int = 0
	var b: Bag = Bag.new()
	b.set(&"slot_2", 7)
	if b.get(&"slot_2") != 7 or b.get(&"slot_0") != 0:
		print("FAIL: Bag slots read %s and %s, not 7 and 0" % [b.get(&"slot_2"), b.get(&"slot_0")])
		failures += 1
	if b.get(&"slot_9") != null:
		print("FAIL: Bag.slot_9 is %s, not null" % b.get(&"slot_9"))
		failures += 1
	if str(b) != "Bag(0, 0, 7, 0)":
		print("FAIL: str(Bag) is %s" % str(b))
		failures += 1
	if not b.property_can_revert(&"slot_2") or b.property_can_revert(&"slot_1") or b.property_get_revert(&"slot_2") != 0:
		print("FAIL: Bag slot revert is wrong")
		failures += 1
	var slots: int = 0
	var note_usage: int = -1
	var note_hint: String = ""
	for p: Dictionary in b.get_property_list():
		if String(p.name).begins_with("slot_"):
			slots += 1
		if p.name == "note":
			note_usage = p.usage
			note_hint = p.hint_string
	if slots != 4:
		print("FAIL: Bag lists %d slots, not 4" % slots)
		failures += 1
	if note_usage & PROPERTY_USAGE_EDITOR or note_hint != "a note":
		print("FAIL: Bag.note usage %d, hint %s; validate did not run" % [note_usage, note_hint])
		failures += 1
	b.show_note = true
	for p: Dictionary in b.get_property_list():
		if p.name == "note" and not (p.usage & PROPERTY_USAGE_EDITOR):
			print("FAIL: Bag.note hidden with show_note set")
			failures += 1
	if b.score(2) != -1 or ScriptedBag.new().score(2) != 6:
		print("FAIL: Bag.score answered %d and %d, not -1 and 6" % [b.score(2), ScriptedBag.new().score(2)])
		failures += 1
	_checks_ended += 1
	return failures


# Flags, a typed Dictionary, an unsigned byte, the singleton and the runtime class.
# Typed Array and Dictionary parameters and returns carry their element types to the engine.
func _check_typed_hints() -> int:
	var failures: int = 0
	var want: Dictionary = {
		"typed_ghosts": [PROPERTY_HINT_ARRAY_TYPE, "Ghost"],
		"zeros": [PROPERTY_HINT_ARRAY_TYPE, "int"],
	}
	var arg_want: Array = [PROPERTY_HINT_DICTIONARY_TYPE, "StringName;int"]
	var arg_seen: Variant = null
	for m: Dictionary in ClassDB.class_get_method_list(&"Bag", true):
		if want.has(m.name):
			var r: Dictionary = m.return
			if r.hint != want[m.name][0] or r.hint_string != want[m.name][1]:
				print("FAIL: Bag.%s returns hint %d \"%s\", not %s" % [m.name, r.hint, r.hint_string, want[m.name]])
				failures += 1
			want.erase(m.name)
		elif m.name == "key_count":
			arg_seen = [m.args[0].hint, m.args[0].hint_string]
	if not want.is_empty():
		print("FAIL: Bag has no methods %s" % [want.keys()])
		failures += 1
	if arg_seen != arg_want:
		print("FAIL: Bag.key_count takes hint %s, not %s" % [arg_seen, arg_want])
		failures += 1
	var b: Bag = Bag.new()
	var zs: Array[int] = b.zeros(3)
	var d: Dictionary[StringName, int] = {&"a": 1, &"b": 2}
	if zs != [0, 0, 0] or b.key_count(d) != 2:
		print("FAIL: Bag.zeros gave %s, Bag.key_count %d" % [zs, b.key_count(d)])
		failures += 1
	return failures


# Wired's onready fields, connection and group, made before its _ready, and kept single after
# request_ready runs them again.
func _check_wired() -> int:
	var failures: int = 0
	var made: int = Wired.made()
	var gone: int = Wired.gone()
	var w: Wired = Wired.new()
	if Wired.made() != made + 1 or Wired.gone() != gone:
		print("FAIL: making a Wired ran init %d and destroy %d times, not 1 and 0"
				% [Wired.made() - made, Wired.gone() - gone])
		failures += 1
	var body: Node3D = Node3D.new()
	body.name = &"Body"
	w.add_child(body)
	var inner: Ticker = Ticker.new()
	inner.name = &"Inner"
	w.add_child(inner)
	root.add_child(w)
	if w.seen != 3:
		print("FAIL: Wired saw %d at ready, not 3 (Body and Inner)" % w.seen)
		failures += 1
	if not w.is_in_group(&"wired"):
		print("FAIL: Wired is not in group wired")
		failures += 1
	w.request_ready()
	root.remove_child(w)
	root.add_child(w)
	body.name = &"Renamed"
	if w.renames != 1:
		print("FAIL: renaming Body reached Wired %d times, not once" % w.renames)
		failures += 1
	w.free()
	if Wired.made() != made + 1 or Wired.gone() != gone + 1:
		print("FAIL: freeing a Wired ran init %d and destroy %d times in all, not 1 and 1"
				% [Wired.made() - made, Wired.gone() - gone])
		failures += 1
	return failures


# The Callables of `Bag.answers`: their results, and engine procs that ask them for one.
func _use_answers(b2: Bag) -> int:
	var failures: int = 0
	var falling: Array = [3, 9, 1, 7]
	falling.sort_custom(b2.answers(0))
	if falling != [9, 7, 3, 1]:
		print("FAIL: sorting by a Bag Callable gave %s" % [falling])
		failures += 1
	var names: Array = [4, 5].map(b2.answers(1))
	if names != ["no. 4", "no. 5"]:
		print("FAIL: mapping by a Bag Callable gave %s" % [names])
		failures += 1
	b2.set(&"slot_1", 31)
	if b2.answers(2).call(1) != 31 or b2.answers(2).call(-1) != -1 or b2.answers(4).call() != null:
		print("FAIL: Bag.answers read slot 1 as %s" % [b2.answers(2).call(1)])
		failures += 1
	var made: Resource = b2.answers(3).call()
	if made == null or made.get_reference_count() > 2:
		print("FAIL: Bag.answers made %s" % [made])
		failures += 1
	# A monitor asks its Callable each time it is read.
	Performance.add_custom_monitor(&"bag/slot 1", b2.answers(2), [1])
	b2.set(&"slot_1", 32)
	if Performance.get_custom_monitor(&"bag/slot 1") != 32:
		print("FAIL: a monitor of Bag.answers read %s" % [Performance.get_custom_monitor(&"bag/slot 1")])
		failures += 1
	Performance.remove_custom_monitor(&"bag/slot 1")
	return failures


# Makes a `Bag.counter` Callable and a copy, calls both, and checks nothing is released while they
# live. The caller checks the release once this returns and its stack slots are gone.
func _use_counter(b2: Bag, released: int) -> int:
	var count: Callable = b2.counter(100)
	var copy: Callable = count
	count.call(5)
	copy.call(7)
	if Bag.counter_last() != 112 or Bag.counters_released() != released or count.get_argument_count() != 1:
		print("FAIL: Bag.counter reached %d, released %d, not 112 and 0" % [Bag.counter_last(), Bag.counters_released() - released])
		return 1
	return 0

func _check_extras() -> int:
	var failures: int = 0
	var b: Bag = Bag.new()
	if Bag.RED != 1 or Bag.GREEN != 2 or Bag.BLUE != 4:
		print("FAIL: Bag.Mark is %d %d %d, not 1 2 4" % [Bag.RED, Bag.GREEN, Bag.BLUE])
		failures += 1
	b.marks = Bag.RED | Bag.BLUE
	if b.marks != 5 or not b.has_marks(Bag.BLUE) or b.has_marks(Bag.GREEN):
		print("FAIL: Bag.marks is %d, has_marks wrong" % b.marks)
		failures += 1
	b.counts["a"] = 1
	if not b.counts.is_typed() or b.counts.get_typed_key_builtin() != TYPE_STRING or b.counts.get_typed_value_builtin() != TYPE_INT:
		print("FAIL: Bag.counts is not Dictionary[String, int]")
		failures += 1
	b.level = 200
	if b.level != 200:
		print("FAIL: Bag.level reads %d, not 200" % b.level)
		failures += 1
	var box: RefCounted = b.box
	if box == null or box.get_reference_count() != 2:
		print("FAIL: Bag.box is %s, not a RefCounted the bag and this test hold" % box)
		failures += 1
	b = null
	if box != null and box.get_reference_count() != 1:
		print("FAIL: Bag.box holds %d references after its bag went, not 1" % box.get_reference_count())
		failures += 1
	# A field made new with each instance is neither stored nor shown, so the engine takes no default from it.
	for p: Dictionary in ClassDB.class_get_property_list(&"Bag"):
		if p.name == "box" and p.usage & (PROPERTY_USAGE_STORAGE | PROPERTY_USAGE_EDITOR) != 0:
			print("FAIL: Bag.box has usage %d, stored or shown in the inspector" % p.usage)
			failures += 1
	# Each `hint` tag kind gives the hint and text GDScript's matching `@export_*` gives.
	var hint_want: Dictionary = {
		"notes": [PROPERTY_HINT_MULTILINE_TEXT, ""],
		"nick": [PROPERTY_HINT_PLACEHOLDER_TEXT, "Your name"],
		"secret": [PROPERTY_HINT_PASSWORD, ""],
		"image": [PROPERTY_HINT_FILE, "*.png,*.jpg"],
		"folder": [PROPERTY_HINT_DIR, ""],
		"mood": [PROPERTY_HINT_ENUM, "Calm,Angry"],
		"pick": [PROPERTY_HINT_ENUM, "Red,Blue"],
		"layers": [PROPERTY_HINT_LAYERS_3D_PHYSICS, ""],
		"easing": [PROPERTY_HINT_EXP_EASING, "attenuation"],
		"target": [PROPERTY_HINT_NODE_PATH_VALID_TYPES, "Button"],
		"press": [PROPERTY_HINT_TOOL_BUTTON, "Press,Play"],
		"stance": [PROPERTY_HINT_ENUM, "Swing 1:0,Item 2:1,A 2b:2,Hole Up:3"],
	}
	# An enum field's names read as the engine's own String.capitalize reads them, digits included.
	var stance_text: PackedStringArray = []
	for i: int in 4:
		stance_text.append("%s:%d" % [["SWING_1", "ITEM2", "A2B", "HOLE__UP"][i].capitalize(), i])
	if ",".join(stance_text) != hint_want["stance"][1]:
		print("FAIL: String.capitalize reads Stance as \"%s\", not \"%s\"" % [",".join(stance_text), hint_want["stance"][1]])
		failures += 1
	var hint_seen: Dictionary = {}
	var category_at: int = -1
	var hint_list: Array[Dictionary] = ClassDB.class_get_property_list(&"Hints", true)
	for i: int in hint_list.size():
		var p: Dictionary = hint_list[i]
		hint_seen[p.name] = p
		if p.name == "Text" and p.usage == PROPERTY_USAGE_CATEGORY:
			category_at = i
	for n: String in hint_want:
		var want: Array = hint_want[n]
		if not hint_seen.has(n) or hint_seen[n].hint != want[0] or hint_seen[n].hint_string != want[1]:
			print("FAIL: Hints.%s is %s, not hint %d \"%s\"" % [n, hint_seen.get(n), want[0], want[1]])
			failures += 1
	if category_at < 0 or hint_list.size() <= category_at + 1 or hint_list[category_at + 1].name != "notes":
		print("FAIL: Hints has no category Text just before notes")
		failures += 1
	if not hint_seen.has("press") or hint_seen["press"].usage != PROPERTY_USAGE_EDITOR:
		print("FAIL: Hints.press is not shown only, as a tool button is")
		failures += 1
	if not hint_seen.has("kept") or hint_seen["kept"].usage != PROPERTY_USAGE_STORAGE:
		print("FAIL: Hints.kept is not saved only, as godot:\"storage\" states")
		failures += 1
	failures += _check_typed_hints()
	var u: Variant = Bag.new()
	if u.total([1, 2, 3]) != 6 or u.total(PackedInt64Array([4, 5])) != 9:
		print("FAIL: untyped Bag.total answered %s and %s, not 6 and 9" % [u.total([1, 2, 3]), u.total(PackedInt64Array([4, 5]))])
		failures += 1
	var xs := PackedInt64Array([1, 2, 3])
	var b2: Bag = Bag.new()
	var twice: PackedInt64Array = b2.doubled(xs)
	if twice != PackedInt64Array([2, 4, 6]) or xs != PackedInt64Array([1, 2, 3]):
		print("FAIL: Bag.doubled gave %s and left %s, not [2, 4, 6] and [1, 2, 3]" % [twice, xs])
		failures += 1
	if u.total(PackedInt64Array()) != 0:
		print("FAIL: Bag.total of an empty array is %s, not 0" % u.total(PackedInt64Array()))
		failures += 1
	if b2.squares(4) != PackedInt64Array([0, 1, 4, 9]) or b2.squares(0) != PackedInt64Array():
		print("FAIL: Bag.squares gave %s and %s, not [0, 1, 4, 9] and []" % [b2.squares(4), b2.squares(0)])
		failures += 1
	if b2.colors() != PackedStringArray(["red", "green", "blue"]):
		print("FAIL: Bag.colors gave %s" % b2.colors())
		failures += 1
	if b2.vowels("héllo wörld") != 2 or b2.vowels("") != 0:
		print("FAIL: Bag.vowels counted %d and %d, not 2 and 0" % [b2.vowels("héllo wörld"), b2.vowels("")])
		failures += 1
	if b2.second([1, "two", 3]) != "two" or b2.second([1]) != null:
		print("FAIL: Bag.second gave %s and %s, not two and null" % [b2.second([1, "two", 3]), b2.second([1])])
		failures += 1
	var img: Image = Image.create_empty(2, 2, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 1, 1))
	b2.redden(img)
	if img.get_pixel(1, 1) != Color(1, 0, 1, 1):
		print("FAIL: Bag.redden gave %s, not (1, 0, 1, 1)" % img.get_pixel(1, 1))
		failures += 1
	var bytes := PackedByteArray()
	for i in 200:
		bytes.append(i)
	var fw: FileAccess = FileAccess.open("user://bag_sum.bin", FileAccess.WRITE)
	fw.store_buffer(bytes)
	fw.close()
	if b2.file_sum("user://bag_sum.bin") != 19900 or b2.file_sum("user://missing.bin") != -1:
		print("FAIL: Bag.file_sum gave %d and %d, not 19900 and -1" % [b2.file_sum("user://bag_sum.bin"), b2.file_sum("user://missing.bin")])
		failures += 1
	if b2.shout("hé") != "hé!¡?hé" or b2.shout("") != "!¡?":
		print("FAIL: Bag.shout gave %s and %s" % [b2.shout("hé"), b2.shout("")])
		failures += 1
	for case: Array in [[0, 64], [1, 64], [63, 64], [64, 64], [65, 64], [100003, 1000], [5, 1], [5, 9223372036854775807]]:
		if not b2.parallel_visits(case[0], case[1]):
			print("FAIL: Bag.parallel_visits(%d, %d) missed or repeated an index" % [case[0], case[1]])
			failures += 1
	for outer: int in [2, 64, 200]:
		if not b2.nested_visits(outer, false) or not b2.nested_visits(outer, true):
			print("FAIL: parallel_for on worker threads missed or repeated an index under %d calls" % outer)
			failures += 1
	# As many low-priority tasks as the engine runs at once.
	var pool: int = OS.get_processor_count()
	var ratio: float = ProjectSettings.get_setting("threading/worker_pool/low_priority_thread_ratio")
	if not b2.nested_buried(pool, clampi(int(pool * ratio), 1, pool - 1)):
		print("FAIL: the tasks of nested_buried did not run in the order it needs")
		failures += 1
	# Each wait may start the next queued task, but only 8 deep: then a task runs its ranges itself.
	var deepest: int = b2.nested_depth(1000)
	if deepest < 1 or deepest > 9:
		print("FAIL: 1000 tasks that call parallel_for ran %d deep on one thread, not 1 to 9" % deepest)
		failures += 1
	if b2.wait_older():
		print("FAIL: wait_task told a task that an older one it cannot wait for had finished")
		failures += 1
	var physics_bad: int = b2.physics_mismatches(get_root().world_3d.space, get_root().world_2d.space)
	if physics_bad != 0:
		print("FAIL: the bulk physics procs got %d values wrong" % physics_bad)
		failures += 1
	var ray_bad: int = b2.ray_mismatches(get_root().world_3d.space, get_root().world_2d.space)
	if ray_bad != 0:
		print("FAIL: the batch ray casts got %d answers wrong" % ray_bad)
		failures += 1
	var shape_bad: int = b2.shape_mismatches(get_root().world_3d.space, get_root().world_2d.space)
	if shape_bad != 0:
		print("FAIL: the batch shape queries got %d answers wrong" % shape_bad)
		failures += 1
	var instance_box: BoxMesh = BoxMesh.new()
	var instance_bad: int = b2.instance_mismatches(instance_box.get_rid(), get_root().world_3d.scenario)
	if instance_bad != 0:
		print("FAIL: the bulk instance procs left %d instances where the server does not find them" % instance_bad)
		failures += 1
	var skeleton: Skeleton3D = Skeleton3D.new()
	for bone: int in 4:
		skeleton.add_bone("bone_%d" % bone)
	skeleton.set_bone_parent(1, 0)
	skeleton.set_bone_parent(2, 1)
	get_root().add_child(skeleton)
	var skeleton_bad: int = b2.skeleton_mismatches(skeleton)
	skeleton.free()
	if skeleton_bad != 0:
		print("FAIL: the bulk bone procs got %d values wrong" % skeleton_bad)
		failures += 1
	failures += _start_abstract()
	var handle_bad: int = Bag.handle_mismatches()
	if handle_bad != 0:
		print("FAIL: the handle pool and sets got %d results wrong" % handle_bad)
		failures += 1
	if b2.parallel_sum(100000) != 4999950000 or b2.parallel_sum(0) != 0:
		print("FAIL: Bag.parallel_sum gave %d, not 4999950000" % b2.parallel_sum(100000))
		failures += 1
	if not b2.worker_temp_freed():
		print("FAIL: a worker thread kept the temp memory of an earlier task")
		failures += 1
	failures += _check_threads()
	if b2.task_text(1234) != 9:
		print("FAIL: Bag.task_text gave %d, not 9" % b2.task_text(1234))
		failures += 1
	var loose: Array = [1, 2, "x"]
	var typed: Array[int] = [1, 2]
	if not b2.bump_all(loose) or loose != [2, 3, "x"] or b2.bump_all(typed) or typed != [1, 2] or not b2.bump_all([]):
		print("FAIL: Bag.bump_all gave %s and %s" % [loose, typed])
		failures += 1
	if b2.range_of(4) != [0, 1, 2, 3] or b2.range_of(0) != []:
		print("FAIL: Bag.range_of(4) gave %s" % b2.range_of(4))
		failures += 1
	var ints: Array[int] = b2.typed_range(3)
	if ints != [0, 1, 2] or not ints.is_typed() or ints.get_typed_builtin() != TYPE_INT or b2.typed_range(0).get_typed_builtin() != TYPE_INT:
		print("FAIL: Bag.typed_range(3) gave %s" % ints)
		failures += 1
	var words: Array[String] = b2.typed_words()
	if words != ["a", "bc"] or words.get_typed_builtin() != TYPE_STRING:
		print("FAIL: Bag.typed_words gave %s" % words)
		failures += 1
	var nodes: Array[Node] = b2.typed_nodes(2)
	if nodes != [null, null] or nodes.get_typed_class_name() != &"Node":
		print("FAIL: Bag.typed_nodes(2) gave %s typed %s" % [nodes, nodes.get_typed_class_name()])
		failures += 1
	var floats: Array[float] = [1.5]
	var plain: Array = [1, 2]
	var frozen: Array[int] = [4]
	frozen.make_read_only()
	if not b2.typed_bump(ints) or ints != [1, 2, 3] or b2.typed_bump(floats) or b2.typed_bump(plain) or plain != [1, 2] or b2.typed_bump(frozen) or frozen != [4]:
		print("FAIL: Bag.typed_bump gave %s, %s and %s" % [ints, floats, plain])
		failures += 1
	if not b2.typed_shout(words) or words != ["a!", "bc!"] or b2.typed_shout(nodes):
		print("FAIL: Bag.typed_shout gave %s" % words)
		failures += 1
	if b2.weighted({2: 3, 5: 7, "s": 9}) != 41 or b2.weighted({}) != 0:
		print("FAIL: Bag.weighted gave %d, not 41" % b2.weighted({2: 3, 5: 7, "s": 9}))
		failures += 1
	var tally: Object = Engine.get_singleton(&"ExampleTally")
	if tally == null or tally.bump() != 1 or tally.bump() != 2:
		print("FAIL: the ExampleTally singleton is missing or miscounts")
		failures += 1
	var g: Node = Ghost.new()
	g.seen = 3
	if g.seen != 3:
		print("FAIL: Ghost.seen reads %s, not 3" % g.seen)
		failures += 1
	var root: Node = Node.new()
	var sprite: Node2D = Node2D.new()
	sprite.name = &"Sprite"
	root.add_child(sprite)
	g.name = &"Ghost"
	sprite.add_child(g)
	if b2.named("héllo") != &"héllo" or b2.pathed("a/b:c") != NodePath("a/b:c"):
		print("FAIL: Bag.named or Bag.pathed gave %s and %s" % [b2.named("héllo"), b2.pathed("a/b:c")])
		failures += 1
	if not b2.find_2d(root, "Sprite") or b2.find_2d(root, "Sprite/Ghost") or b2.find_2d(root, "Missing") or b2.find_2d(null, "Sprite"):
		print("FAIL: Bag.find_2d found the wrong nodes")
		failures += 1
	var bare: Node = Node.new()
	if b2.ghost_seen(root) != 3 or b2.ghost_seen(bare) != -2 or b2.ghost_seen(null) != -2:
		print("FAIL: Bag.ghost_seen gave %d, not 3" % b2.ghost_seen(root))
		failures += 1
	bare.free()
	if b2.texts(&"héllo😀", NodePath("a/b:c")) != "héllo😀|a/b:c" or b2.texts(&"", NodePath()) != "|":
		print("FAIL: Bag.texts gave %s" % b2.texts(&"héllo😀", NodePath("a/b:c")))
		failures += 1
	var ghosts: Array[Ghost] = b2.typed_ghosts(g, 2)
	var mine: Array[Ghost] = [g]
	if ghosts.size() != 2 or ghosts[1] != g or ghosts.get_typed_class_name() != &"Ghost" or b2.typed_ghosts(g, 0).get_typed_class_name() != &"Ghost":
		print("FAIL: Bag.typed_ghosts gave %s typed %s" % [ghosts, ghosts.get_typed_class_name()])
		failures += 1
	if b2.ghost_total(ghosts) != 6 or b2.ghost_total(mine) != 3 or b2.ghost_total([g]) != -1 or b2.ghost_total(b2.typed_nodes(1)) != -1:
		print("FAIL: Bag.ghost_total gave %s" % [[b2.ghost_total(ghosts), b2.ghost_total(mine), b2.ghost_total([g]), b2.ghost_total(b2.typed_nodes(1))]])
		failures += 1
	var described := Node.new()
	if b2.describe(described, 0) != 0 or described.editor_description != "fixed" or b2.describe(described, 0) != 0:
		print("FAIL: Bag.describe(0) set %s" % described.editor_description)
		failures += 1
	if b2.describe(described, 7) != 21 or described.editor_description != "item 7" or Bag.temp_live() != 0:
		print("FAIL: Bag.describe(7) set %s, %d texts live after" % [described.editor_description, Bag.temp_live()])
		failures += 1
	described.free()
	b2.tint_g = 0.5
	b2.set_tint(2, 0.25)
	if b2.tint_r != 0.0 or b2.tint_g != 0.5 or b2.tint_b != 0.25 or b2.get_tint(1) != 0.5:
		print("FAIL: Bag tint is %s %s %s" % [b2.tint_r, b2.tint_g, b2.tint_b])
		failures += 1
	var tint_props := 0
	for p in b2.get_property_list():
		if String(p.name).begins_with("tint_") and p.type == TYPE_FLOAT and p.hint == PROPERTY_HINT_RANGE:
			tint_props += 1
	if tint_props != 3:
		print("FAIL: Bag lists %d tint properties, not 3" % tint_props)
		failures += 1
	if b2.brightness != 0.25:
		print("FAIL: Bag.brightness is %s, not 0.25" % b2.brightness)
		failures += 1
	b2.brightness = 1.0
	if b2.tint_r != 1.0 or b2.tint_b != 1.0 or b2.get_brightness() != 1.0:
		print("FAIL: Bag.brightness did not set the tint")
		failures += 1
	var tally_words := {"a": 2, 3: "three", "n": null}
	if not is_same(b2.lookup(tally_words, "a"), 2) or not is_same(b2.lookup(tally_words, 3), "three") or not is_same(b2.lookup(tally_words, "zz"), "missing") or b2.lookup(tally_words, "n") != null:
		print("FAIL: Bag.lookup read %s %s %s" % [b2.lookup(tally_words, "a"), b2.lookup(tally_words, 3), b2.lookup(tally_words, "zz")])
		failures += 1
	if not b2.tally(tally_words, "a") or not b2.tally(tally_words, "new") or not is_same(tally_words["a"], 3) or not is_same(tally_words.get("new"), 1):
		print("FAIL: Bag.tally left %s" % tally_words)
		failures += 1
	var typed_counts: Dictionary[String, int] = {"x": 1}
	if b2.put(typed_counts, "y", "not an int") or typed_counts.has("y") or not b2.put(typed_counts, "y", 5) or typed_counts["y"] != 5:
		print("FAIL: Bag.put on a typed Dictionary left %s" % typed_counts)
		failures += 1
	if not is_same(b2.member(Vector2(1.5, 2), "y"), 2.0) or not is_same(b2.member(Vector2(), "w"), "missing") or not is_same(b2.member({"k": 1}, "k"), 1):
		print("FAIL: Bag.member read %s %s" % [b2.member(Vector2(1.5, 2), "y"), b2.member(Vector2(), "w")])
		failures += 1
	var lib: String = Bag.lib_path()
	if not lib.ends_with(".so") or not FileAccess.file_exists(lib):
		print("FAIL: Bag.lib_path is %s" % lib)
		failures += 1
	var long_text := "x".repeat(1000)
	if b2.text_size("") != -1 or b2.text_size("abc") != 3 or b2.text_size("日本語") != 3 or b2.text_size(long_text) != 1000:
		print("FAIL: Bag.text_size %d %d %d %d" % [b2.text_size(""), b2.text_size("abc"), b2.text_size("日本語"), b2.text_size(long_text)])
		failures += 1
	# Equal pairs give 3 (both checks agree), unequal ones 0; "a2" against "ab" fails at the last
	# character, "abc" against "ab" on length, and a copy of `long_text` shares its storage.
	var same_cases: Array = [["", "", 3], ["ab", "ab", 3], ["日本語", "日本語", 3], ["é", "e", 0],
		["a2", "ab", 0], ["abc", "ab", 0], ["", "a", 0], [long_text, long_text, 3], ["日本", "日本語", 0]]
	# The engine's begins_with and ends_with are the reference.
	var end_cases: Array = [["", ""], ["abc", ""], ["", "a"], ["abc", "a"], ["abc", "c"], ["abc", "abc"],
		["abc", "abcd"], ["日本語", "日"], ["日本語", "語"], ["日本語", "本"], ["aé", "é"], ["éa", "é"],
		["x日本語x", "x日"], [long_text, "xx"], ["ab", "b"], ["Hello World", "hELLO"], ["Hello World", "WORLD"],
		["\u0130stanbul", "is"], ["xxK\u212A", "kk"], ["\u00C9t\u00E9", "\u00E9T\u00C9"], ["abc", "ABCD"],
		["@[`{", "`{"], ["\u0131x", "Ix"], ["xi", "\u0130"], ["kx", "\u212A"]]
	for c: Array in end_cases:
		var s: String = c[0]
		var p: String = c[1]
		var want: int = int(s.begins_with(p)) | int(s.ends_with(p)) << 1
		want |= int(s.to_lower().begins_with(p.to_lower())) << 2 | int(s.to_lower().ends_with(p.to_lower())) << 3
		if b2.text_ends(s, c[1]) != want:
			print("FAIL: Bag.text_ends(%s, %s) gave %d, not %d" % [s, c[1], b2.text_ends(s, c[1]), want])
			failures += 1
	var which_cases: Dictionary = {"jump": 0, "run": 1, "walk": 2, "日本": 3, "": 4, "runs": 5,
		"jo-p": 6, "rin": -1, "jamp": -1, "Jump": -1, "日": -1, "日本語": -1, "jumps": -1, "jo本p": -1}
	for w: String in which_cases:
		if b2.which(w) != which_cases[w]:
			print("FAIL: Bag.which(%s) gave %d, not %d" % [w, b2.which(w), which_cases[w]])
			failures += 1
	# The engine's find and contains are the reference, from several starts.
	var which_name_cases: Dictionary = {&"jump": 0, &"run": 1, &"日本": 2, &"": 3, &"runs": -1, &"Jump": -1}
	for w: StringName in which_name_cases:
		if b2.which_name(w) != which_name_cases[w]:
			print("FAIL: Bag.which_name(%s) gave %d, not %d" % [w, b2.which_name(w), which_name_cases[w]])
			failures += 1
	# Case pairs, with the characters the engine's tables fold into ASCII: U+0130 and the Kelvin
	# sign lower to i and k, U+0131 and long s raise to I and S.
	var nocase_cases: Array = [["Hello", "hello"], ["HELLO world", "WORLD"], ["abc", "ABD"], ["", ""],
		["x", ""], ["", "x"], ["İstanbul", "istanbul"], ["Kelvin", "kelvin"], ["ı", "I"],
		["ſun", "SUN"], ["ÉtÉ", "été"], ["Straße", "STRASSE"], ["Σσ", "σΣ"],
		["xxİAb-", "iab"], ["--a-b-ab", "AB"], ["@[`{", "`{"], ["İ", "i̇"], ["kKk", "KK"]]
	for pad: int in 6:
		nocase_cases.append(["é".repeat(pad) + "zZ" + "-".repeat(pad), "Zz"])
	for c: Array in nocase_cases:
		var s: String = c[0]
		for from: int in [-3, -1, 0, 1, 2, 5]:
			var want: int = ((s.findn(c[1], from) + 1) & 0xFFFF) | (((s.rfindn(c[1], from) + 1) & 0xFFFF) << 16)
			want |= int(s.containsn(c[1])) << 32 | int(s.nocasecmp_to(c[1]) == 0) << 33
			if b2.nocase(s, c[1], from) != want:
				print("FAIL: Bag.nocase(%s, %s, %d) gave %x, not %x" % [s, c[1], from, b2.nocase(s, c[1], from), want])
				failures += 1
	var count_cases: Array = [["", ""], ["abc", ""], ["aaaa", "aa"], ["aAaA", "aa"], ["abcABCabc", "abc"],
		["\u0130x\u0130", "ix"], ["\u65E5\u672C\u65E5\u672C", "\u672C"], ["ab", "abc"], ["--ab--ab-ab", "ab"]]
	for c: Array in count_cases:
		var s: String = c[0]
		for range_: Array in [[0, 0], [1, 0], [0, 3], [2, 5], [3, 3], [4, 2], [-1, 0], [0, -1], [0, 40], [20, 0]]:
			var got: int = b2.count_text(s, c[1], range_[0], range_[1])
			var want: int = s.count(c[1], range_[0], range_[1]) | s.countn(c[1], range_[0], range_[1]) << 32
			if got != want:
				print("FAIL: Bag.count_text(%s, %s, %d, %d) gave %x, not %x" % [s, c[1], range_[0], range_[1], got, want])
				failures += 1
	var replace_cases: Array = [["", "", "x"], ["abc", "", "x"], ["", "a", "x"], ["aaaa", "aa", "b"],
		["aaa", "a", ""], ["aAaA", "aa", "\u65E5"], ["abcABCabc", "abc", "xyzw"], ["\u0130x\u0130", "ix", "-"],
		["\u65E5\u672C\u65E5\u672C", "\u672C", "ab"], ["ab", "abc", "q"], ["--ab--ab-ab", "ab", "\u212A"],
		["abab", "abab", ""], [long_text + "y", "xy", "Z"], ["ab", "b", "bb"]]
	for pad: int in 10:
		replace_cases.append(["-".repeat(pad) + "ab--ab", "ab", "\u00E9!"])
	for c: Array in replace_cases:
		var s: String = c[0]
		if b2.replace_text(s, c[1], c[2], false) != s.replace(c[1], c[2]):
			print("FAIL: Bag.replace_text(%s, %s, %s) gave %s, not %s" % [s, c[1], c[2], b2.replace_text(s, c[1], c[2], false), s.replace(c[1], c[2])])
			failures += 1
		if b2.replace_text(s, c[1], c[2], true) != s.replacen(c[1], c[2]):
			print("FAIL: Bag.replace_text(%s, %s, %s, nocase) gave %s, not %s" % [s, c[1], c[2], b2.replace_text(s, c[1], c[2], true), s.replacen(c[1], c[2])])
			failures += 1
	var split_cases: Array = [["", ","], ["", ""], ["abc", ""], ["a,b,,c", ","], [",a,", ","], [",", ","],
		["a, b, c", ", "], ["\u65E5\u672C,\u65E5", ","], ["x\u672Cy\u672C", "\u672C"], ["abc", "abcd"], ["abc", "abc"],
		["a--b----c", "--"], ["aaa", "aa"]]
	for pad: int in 6:
		split_cases.append(["-".repeat(pad) + "ab--ab", "ab"])
	for c: Array in split_cases:
		var s: String = c[0]
		for allow: bool in [true, false]:
			for maxsplit: int in [-1, 0, 1, 2, 5]:
				var got: PackedStringArray = b2.split_text(s, c[1], allow, maxsplit)
				if got != s.split(c[1], allow, maxsplit):
					print("FAIL: Bag.split_text(%s, %s, %s, %d) gave %s, not %s" % [s, c[1], allow, maxsplit, got, s.split(c[1], allow, maxsplit)])
					failures += 1
	for c: Array in split_cases:
		var s: String = c[0]
		var lengths: PackedInt64Array = []
		for part: String in s.split(c[1]):
			lengths.append(part.length())
		if b2.split_lengths(s, c[1]) != lengths:
			print("FAIL: Bag.split_lengths(%s, %s) gave %s, not %s" % [s, c[1], b2.split_lengths(s, c[1]), lengths])
			failures += 1
	var strip_cases: Array = [["", ","], ["   ", ","], [" a , b ,c ", ","], ["\t x\n,\u0001y\u0020,\u00A0z\u00A0", ","],
		[" \u65E5 ; \u672C\t;;  ", ";"], ["a b", ""], ["\u0021 \u001F!", "|"]]
	for c: Array in strip_cases:
		var s: String = c[0]
		for sides: int in 4:
			var left: bool = sides & 1 != 0
			var right: bool = sides & 2 != 0
			var want: PackedStringArray = []
			for part: String in s.split(c[1]):
				want.append(part.strip_edges(left, right))
			if b2.split_strip(s, c[1], left, right) != want:
				print("FAIL: Bag.split_strip(%s, %s, %s, %s) gave %s, not %s" % [s, c[1], left, right, b2.split_strip(s, c[1], left, right), want])
				failures += 1
	var number_text: String = ",12,-3,--4,5-6,a7b,1.5,.5,-,  42 ,-0-7,\u0663,9223372036854775807,-9223372036854775808"
	number_text += ",9223372036854775808,-9223372036854775809,99999999999999999999,0000000000000000000000012"
	number_text += ",-" + "0".repeat(256) + "9999999999999999999," + "0".repeat(250) + "92233720368547758079"
	var want_ints: PackedInt64Array = []
	for part: String in number_text.split(","):
		want_ints.append(part.to_int())
	if b2.part_ints(number_text, ",") != want_ints:
		print("FAIL: Bag.part_ints gave %s, not %s" % [b2.part_ints(number_text, ","), want_ints])
		failures += 1
	var float_text: String = ";0;-;+;-0;1.5;  -1.5;\t\n+2.25;\r3;.5;5.;1e3;1E-3;1.5e;1.5e+;2.5e-x;1e600;1e-600;-1e-400"
	float_text += ";123456789012345678901234;0.000000000000000000001234567890123456789;1..2;12abc;abc;0e600"
	float_text += ";1.7976931348623157e308;4.9e-324;3.14159265358979323846;1_000;\u0661;inf;nan;0x10;99999999999999999999e-20"
	float_text += ";123456789.987654321;.;.5.5;-.e5;5e0005;1e2147483647"
	var want_floats: PackedFloat64Array = []
	for part: String in float_text.split(";"):
		want_floats.append(part.to_float())
	var got_floats: PackedFloat64Array = b2.part_floats(float_text, ";")
	if got_floats.to_byte_array() != want_floats.to_byte_array():
		print("FAIL: Bag.part_floats gave %s, not %s" % [got_floats, want_floats])
		failures += 1
	var number_texts: PackedStringArray = number_text.split(",")
	number_texts.append_array(float_text.split(";"))
	number_texts.append_array(["", "+", "-", "+1", "-1", "1-", "--1", "+-1", "1e5", "1e", "e5", ".e5", "1.e5",
		"1e+5", "1e+-5", "1e5.0", "1.2.3", " 1", "1 ", "\u0661", "1E5", "-.5", "+.", "5e-", "0x1F", "1,5", "1e5-", "1e5+5", "1e-5+"])
	failures += _check_replaced_numbers(b2, number_texts)
	var scalar_texts: PackedStringArray = number_texts.duplicate()
	scalar_texts.append_array(["/", "\\", "a", ":", ":/", "a:/", "a:\\b", "C:\\dir", "res://x", "user://a/b", "a/b", "/a", "\\\\host",
		"_", "_a1", "1a", "a b", "a-b", "\u00e9t\u00e9", "Abc_9", "9", "__", "a\u0661",
		"0x", "0X1f", "0xg", "+0x1F", "-0x1f", "+", "-0x", "0xx1", "ff", "FF", "+ff", "x1", "1x", "0x 1", "-", "+-1", "\u0661",
		"file.txt", " file", "file ", "\tfile", "file\n", "a:b", "a/b", "a\\b", "a?b", "a*b", "a\"b", "a|b", "a%b", "a<b", "a>b", "\u00e9", ".", " ",
		"7fffffffffffffff", "8000000000000000", "-8000000000000000", "-8000000000000001", "-80000000000000000", "ffffffffffffffff",
		"0x7FFFFFFFFFFFFFFF", "-0x8000000000000000", "10000000000000000", "-7fffffffffffffff", "0x-1", "--1", "-0X", "0xZ", "12g",
		"0b101", "0B101", "-0b101", "101", "102", "-", "0b", "-0b", "b1", "1b", "0b2", "1 0",
		"111111111111111111111111111111111111111111111111111111111111111",
		"1000000000000000000000000000000000000000000000000000000000000000",
		"-1000000000000000000000000000000000000000000000000000000000000000",
		"-1000000000000000000000000000000000000000000000000000000000000001",
		"-10000000000000000000000000000000000000000000000000000000000000000",
		"1111111111111111111111111111111111111111111111111111111111111111"])
	failures += _check_replaced_scalars(b2, scalar_texts)
	failures += _check_replaced_utilities(b2)
	failures += _check_variant_utilities(b2)
	failures += _check_replaced_decodes(b2)
	failures += _check_replaced_encodes(b2)
	failures += _check_replaced_var_decodes(b2)
	failures += _check_replaced_decompress(b2)
	failures += _check_replaced_var_encodes(b2)
	failures += _check_replaced_recasts(b2)
	failures += _check_replaced_byte_arrays(b2)
	failures += _check_replaced_moves(b2)
	failures += _check_replaced_bswaps(b2)
	failures += _check_replaced_container_flags(b2)
	failures += _check_replaced_validity(b2)
	failures += _check_replaced_validates(b2)
	failures += _check_replaced_num_texts(b2)
	failures += _check_replaced_escapes(b2)
	failures += _check_replaced_uri_decodes(b2)
	failures += _check_replaced_buffers(b2)
	failures += _check_replaced_digests(b2)
	failures += _check_replaced_sizes(b2)
	failures += _check_replaced_path_slices(b2)
	failures += _check_replaced_path_texts(b2)
	failures += _check_parsed_paths(b2)
	if not b2.path_copies_counted(PackedStringArray(["", "/", "a", "/root/a/b:x:y", "a/a:a", "../b/b"])):
		print("FAIL: Bag.path_copies_counted")
		failures += 1
	failures += _check_multimesh_batch(b2)
	failures += _check_replaced_byte_texts(b2)
	failures += _check_replaced_packed_copies(b2)
	for packed: Variant in [PackedByteArray(), PackedByteArray([1, 2, 3]), PackedInt32Array([7]),
			PackedInt64Array([1, -2]), PackedFloat32Array([0.5]), PackedFloat64Array([1.5, 2.5]),
			PackedStringArray(), PackedStringArray(["", "a", "check_packed_layout", "\u00f1\u00fc"]),
			PackedVector2Array([Vector2(1, 2)]), PackedVector3Array([Vector3.ONE]),
			PackedColorArray([Color.RED]), PackedVector4Array([Vector4(1, 2, 3, 4)])]:
		if not b2.packed_copies_counted(packed):
			print("FAIL: Bag.packed_copies_counted %s" % [packed])
			failures += 1
	failures += _check_replaced_packed_from_array(b2)
	failures += _check_replaced_array_from_packed(b2)
	failures += _check_array_copies_counted(b2)
	failures += _check_replaced_array_new(b2)
	failures += _check_dict_copies_counted(b2)
	failures += _check_replaced_dict_new(b2)
	failures += _check_replaced_array_typed(b2)
	failures += _check_replaced_dict_typed(b2)
	failures += _check_replaced_packed_edits(b2)
	failures += _check_replaced_packed_sorts(b2)
	failures += _check_replaced_string_sorts(b2)
	failures += _check_replaced_packed_duplicate(b2)
	failures += _check_replaced_same_typed(b2)
	failures += _check_replaced_callables(b2)
	failures += _check_replaced_paths(b2, PackedStringArray(["", "/", ".", "..", "a", "/root",
		"/root/a/b:c:d", ":x", ":x:y", "../b", "a/b/c/d/e/f:g", "Body:position:x", "\u00f1/\u00fc:\u00f6",
		"/root/check_node_path/layout:position:x", "a//b", "a/./b/../c"]))
	if not b2.name_copies_counted(PackedStringArray(["", "a", "check_name_layout", "\u00f1\u00fc", "position"])):
		print("FAIL: name copies did not each hold one reference")
		failures += 1
	if not b2.string_copies_counted(PackedStringArray(["", "a", "check_string_layout", "\u00f1\u00fc", "a longer String, past any small-size storage"])):
		print("FAIL: String copies did not each hold one reference")
		failures += 1
	if not b2.variants_counted(PackedStringArray(["", "a", "check_string_layout", "\u00f1\u00fc", "a longer String, past any small-size storage"])):
		print("FAIL: String and StringName Variants did not match the engine's")
		failures += 1
	var int_values: PackedInt64Array = [0, 1, -1, 9, 10, -10, 35, 36, 255, -256, 123456789, -987654321, 9223372036854775807, -9223372036854775807 - 1]
	for base: int in [10, 2, 7, 16, 36]:
		for caps: bool in [false, true]:
			var want_digits: PackedStringArray = []
			for v: int in int_values:
				want_digits.append(String.num_int64(v, base, caps))
			var got_digits: PackedStringArray = b2.int_texts(int_values, base, caps)
			if got_digits != want_digits:
				print("FAIL: Bag.int_texts base %d gave %s, not %s" % [base, got_digits, want_digits])
				failures += 1
	var float_values: PackedFloat64Array = [0.0, -0.0, 1.0, -1.0, 1.5, -1.5, 0.1, 0.5, 2.5, 2.675, 1.005, 123.456, -123.456e-2, 10.0, 10.000000000000002, 9.999999999999998, 99.99999999999999, 999.9999999999999, 1000.0, 12345678.9, 1e15 + 0.3, 1e20, 1e300, 1.7976931348623157e308, 5e-324, 1e-5, 0.000123456, 3.14159265358979, 0.1 + 0.2, 9223372036854775807.0, -9223372036854775808.0, 1e19, 4294967296.5, 0.125, 0.375, -0.625, -1e-30, 1e22, 123456789012345678.0, 18446744073709551616.0, NAN, INF, -INF]
	# GDScript pools equal constants, so the literal -0.0 above is +0.0; append a run-time one.
	float_values.append(-float(Time.get_ticks_msec() * 0))
	for decimals: int in [-1, 0, 1, 2, 5, 14, 22, 23, 32, 40]:
		var want_nums: PackedStringArray = []
		for v: float in float_values:
			want_nums.append(String.num(v, decimals))
		var got_nums: PackedStringArray = b2.float_texts(float_values, decimals)
		if got_nums != want_nums:
			print("FAIL: Bag.float_texts %d places gave %s, not %s" % [decimals, got_nums, want_nums])
			failures += 1
	var want_reals: PackedStringArray = []
	for v: float in float_values:
		want_reals.append(str(v))
	var got_reals: PackedStringArray = b2.real_texts(float_values, true)
	if got_reals != want_reals:
		print("FAIL: Bag.real_texts gave %s, not %s" % [got_reals, want_reals])
		failures += 1
	for word: String in ["jump", "JUMP", "\u0130x", "ix", "", "jum", "jumps", "\u65E5"]:
		var keywords: String = "jump;Jump;;JUMP;jum;jumps;ix;IX;\u0130x;\u65E5;\u65E5\u672C"
		var want_is: PackedInt64Array = []
		for part: String in keywords.split(";"):
			want_is.append(int(part == word) | int(part.nocasecmp_to(word) == 0) << 1)
		if b2.part_is(keywords, ";", word) != want_is:
			print("FAIL: Bag.part_is(%s) gave %s, not %s" % [word, b2.part_is(keywords, ";", word), want_is])
			failures += 1
	var find_cases: Array = [["", ""], ["abc", ""], ["", "a"], ["abcabc", "bc"], ["abcabc", "abcd"],
		["aaab", "aab"], ["日本語日本", "本"], ["日本語日本", "語日"], ["xéyé", "é"], ["abc", "c"],
		["abc", "abc"], [long_text + "y", "xy"], ["ab", "ba"], ["ab", "AB"], ["ab", "abc"], ["b", "a"],
		["éa", "Éa"], ["-a--b-", "-"], ["日-日", "日"], ["a", "_"], ["_", "A"], ["-".repeat(63), "-"], ["x-".repeat(64) + "x", "-"], ["x".repeat(70), ""]]
	# The match after 0 to 9 characters that hold no first character, so the four-wide skip lands
	# on it from every offset.
	for pad: int in 10:
		find_cases.append(["-".repeat(pad) + "ab--", "ab"])
		find_cases.append(["-".repeat(pad) + "日x", "日x"])
		find_cases.append(["--ab" + "-".repeat(pad), "ab"])
		# Two Strings alike for 0 to 9 characters and then not, or one ending there, so casecmp_to's
		# four-wide skip stops at every offset.
		find_cases.append(["x".repeat(pad) + "a", "x".repeat(pad) + "b"])
		find_cases.append(["x".repeat(pad) + "日y", "x".repeat(pad) + "ay"])
		find_cases.append(["x".repeat(pad) + "a", "x".repeat(pad)])
		find_cases.append(["x".repeat(pad), "x".repeat(pad) + "a"])
	for c: Array in find_cases:
		var s: String = c[0]
		for from: int in [-20, -3, -2, -1, 0, 1, 2, 4, 9, 20, 1 << 32, (1 << 32) + 1, -(1 << 32) - 1]:
			for to: int in [0, 4, -1, (1 << 32) + 2]:
				failures += _check_replaced_ops(b2, s, c[1], from, to)
			if b2.find_text(s, c[1], from) != s.find(c[1], from):
				print("FAIL: Bag.find_text(%s, %s, %d) gave %d, not %d" % [s, c[1], from, b2.find_text(s, c[1], from), s.find(c[1], from)])
				failures += 1
			if b2.rfind_text(s, c[1], from) != s.rfind(c[1], from):
				print("FAIL: Bag.rfind_text(%s, %s, %d) gave %d, not %d" % [s, c[1], from, b2.rfind_text(s, c[1], from), s.rfind(c[1], from)])
				failures += 1
		for with: String in ["", "X", "日é"]:
			for allow_empty: bool in [true, false]:
				for maxsplit: int in [-1, 0, 1, 2, (1 << 32) + 1]:
					failures += _check_replaced_strs(b2, s, c[1], with, allow_empty, maxsplit)
		failures += _check_replaced_matches(b2, s, c[1])
		if b2.has_text(s, c[1]) != s.contains(c[1]):
			print("FAIL: Bag.has_text(%s, %s) gave %s" % [s, c[1], b2.has_text(s, c[1])])
			failures += 1
	failures += _check_formatted(b2)
	failures += _check_multibyte(b2)
	failures += _check_lifetimes(b2)
	failures += _check_replaced_random(b2)
	failures += _check_replaced_wildcards(b2)
	failures += _check_replaced_vectors(b2)
	failures += _check_sine_cosine(b2)
	failures += _check_replaced_vectorsi(b2)
	failures += _check_replaced_colors(b2)
	failures += _check_replaced_color_texts(b2)
	failures += _check_replaced_bases(b2)
	failures += _check_replaced_transforms(b2)
	failures += _check_replaced_quaternions(b2)
	failures += _check_products(b2)
	failures += _check_replaced_planes(b2)
	failures += _check_replaced_aabbs(b2)
	failures += _check_replaced_rect2s(b2)
	failures += _check_replaced_rect2is(b2)
	failures += _check_replaced_projections(b2)
	failures += _check_replaced_packed(b2)
	failures += _check_replaced_array(b2)
	failures += _check_replaced_dict(b2)
	if not b2.layouts_proven():
		print("FAIL: a layout check at load failed, so the in-place String, packed array, Array or Dictionary reads are off")
		failures += 1
	if b2.lone_byte_matches():
		print("FAIL: Bag.lone_byte_matches: \"é\" matched the invalid byte 0xE9")
		failures += 1
	for c: Array in same_cases:
		if b2.same_text(c[0], c[1]) != c[2]:
			print("FAIL: Bag.same_text(%s, %s) gave %d, not %d" % [c[0], c[1], b2.same_text(c[0], c[1]), c[2]])
			failures += 1
	if b2.kinds("x") != "x:" or b2.kinds("x", 1, 2.0, "s", [3], &"n") != "x:2,3,4,28,21" or b2.callv("kinds", ["y", null]) != "y:0":
		print("FAIL: Bag.kinds gave %s" % b2.kinds("x", 1, 2.0, "s", [3], &"n"))
		failures += 1
	if Bag.count() != 0 or Bag.count(1, "two", [3], {}) != 4:
		print("FAIL: Bag.count gave %d, not 4" % Bag.count(1, "two", [3], {}))
		failures += 1
	if not b2.is_jump(&"jump") or b2.is_jump(&"jumps") or b2.is_jump(&""):
		print("FAIL: Bag.is_jump did not match only jump")
		failures += 1
	if b2.named("hello") != &"hello" or b2.named("") != &"" or b2.named("x".repeat(200)) != StringName("x".repeat(200)):
		print("FAIL: Bag.named gave the wrong ASCII names")
		failures += 1
	if b2.find_ghost(root, "Sprite/Ghost") != 3 or b2.find_ghost(root, "Sprite") != -1 or b2.find_ghost(root, "Nope") != -1:
		print("FAIL: Bag.find_ghost gave %d, not 3" % b2.find_ghost(root, "Sprite/Ghost"))
		failures += 1
	var level: Node = load("res://scenepaths/level.tscn").instantiate()
	var plus: Node = load("res://scenepaths/level_plus.tscn").instantiate()
	if b2.scene_paths(level, false) != 31 or b2.scene_paths(plus, true) != 7:
		print("FAIL: Bag.scene_paths gave %d and %d, not 31 and 7" % [b2.scene_paths(level, false), b2.scene_paths(plus, true)])
		failures += 1
	# The scene changed after the build: Sprite is gone and Hud Panel is a plain Node.
	var level_sprite: Node = level.get_node("Sprite")
	level.remove_child(level_sprite)
	level_sprite.free()
	var panel: Node = level.get_node("Hud Panel")
	level.remove_child(panel)
	panel.free()
	var stand_in: Node = Node.new()
	stand_in.name = "Hud Panel"
	level.add_child(stand_in)
	if b2.scene_paths_broken(level, level.get_node("Hero")) != 3:
		print("FAIL: Bag.scene_paths_broken did not miss all 3 changed nodes")
		failures += 1
	level.free()
	plus.free()
	b2.say(42)
	var before: int = Bag.proc_total()
	var add: Callable = b2.adder(10)
	add.call(2)
	var to_slot: Callable = b2.slot_adder(1)
	to_slot.call(5)
	to_slot.call(6)
	if Bag.proc_total() - before != 20 or b2.get(&"slot_1") != 11 or add.get_argument_count() != 1:
		print("FAIL: Bag Callables gave %d and %s, not 20 and 11" % [Bag.proc_total() - before, b2.get(&"slot_1")])
		failures += 1
	var slot_0: int = b2.get(&"slot_0")
	var ticks: int = Bag.proc_total()
	var bump: Callable = b2.bumper()
	var tick: Callable = b2.ticker()
	bump.call()
	tick.call()
	tick.call()
	if b2.get(&"slot_0") != slot_0 + 1 or Bag.proc_total() != ticks + 2 or bump.get_argument_count() != 0 or tick.get_argument_count() != 0:
		print("FAIL: Bag's no-parameter Callables gave %s and %d, not %d and %d" % [b2.get(&"slot_0"), Bag.proc_total(), slot_0 + 1, ticks + 2])
		failures += 1
	failures += _use_answers(b2)
	# A data Callable carries a total of its own, which it releases once, when its last copy goes.
	# The copies live in `_use_counter`, whose return drops them all: GDScript keeps a call's result
	# in a hidden stack slot until the function returns, so a copy outlives `count = Callable()`.
	var released: int = Bag.counters_released()
	failures += _use_counter(b2, released)
	if Bag.counters_released() != released + 1:
		print("FAIL: Bag.counter released its total %d times, not once" % [Bag.counters_released() - released])
		failures += 1
	# A typed call arrives by ptrcall, an untyped one by Variant, which the debug build counts.
	var calls: int = Bag.variant_calls()
	var typed_bump: Callable = b2.bumper()
	var typed_calls: int = Bag.variant_calls()
	var loose_bump: Variant = b2.call(&"bumper")
	if typed_calls != calls or Bag.variant_calls() != calls + 1 or not typed_bump.is_valid() or not (loose_bump as Callable).is_valid():
		print("FAIL: Bag counted %d typed and %d untyped Variant calls, not 0 and 1" % [typed_calls - calls, Bag.variant_calls() - typed_calls])
		failures += 1
	# Each Variant entry point counts once: a method with a packed array parameter, a vararg method,
	# and a struct field's getter and setter.
	var counts: Array[int] = []
	var start: int = Bag.variant_calls()
	b2.call(&"total", PackedInt64Array([1, 2]))
	counts.append(Bag.variant_calls() - start)
	b2.call(&"count", 1, 2)
	counts.append(Bag.variant_calls() - start)
	var note: Variant = b2.call(&"get_note")
	counts.append(Bag.variant_calls() - start)
	b2.call(&"set_note", note)
	counts.append(Bag.variant_calls() - start)
	if counts != [1, 2, 3, 4]:
		print("FAIL: Bag's Variant entry points counted %s, not [1, 2, 3, 4]" % [counts])
		failures += 1
	var squares: Dictionary = b2.dict_squares(4)
	if squares != {0: 0.0, 1: 1.0, 2: 4.0, 3: 9.0} or squares.is_typed() or typeof(squares[3]) != TYPE_FLOAT or not b2.dict_squares(0).is_empty():
		print("FAIL: Bag.dict_squares gave %s" % squares)
		failures += 1
	var words_count: Dictionary = b2.dict_words()
	if words_count != {"a": 3, "bc": 2} or words_count.get_typed_key_builtin() != TYPE_STRING or words_count.get_typed_value_builtin() != TYPE_INT:
		print("FAIL: Bag.dict_words gave %s" % words_count)
		failures += 1
	var loose_dict: Dictionary = b2.dict_loose()
	if loose_dict != {1: "x", 2: null} or not loose_dict.is_typed_key() or loose_dict.is_typed_value():
		print("FAIL: Bag.dict_loose gave %s" % loose_dict)
		failures += 1
	var saved: Walker = Walker.new()
	saved.speed = 6.5
	if ResourceSaver.save(saved, "user://saved_walker.tres") != OK:
		print("FAIL: could not save user://saved_walker.tres")
		failures += 1
	if b2.load_kinds("user://saved_walker.tres") != 5 or b2.load_kinds("user://missing.tres") != 0:
		print("FAIL: Bag.load_kinds gave %d, not 5" % b2.load_kinds("user://saved_walker.tres"))
		failures += 1
	if not is_equal_approx(b2.load_speed("user://saved_walker.tres"), 6.5) or b2.load_speed("user://missing.tres") != -1.0:
		print("FAIL: Bag.load_speed gave %s, not 6.5" % b2.load_speed("user://saved_walker.tres"))
		failures += 1
	failures += _check_preload(b2)
	if b2.greet("wörld€😀") != "hi, wörld€😀 (13 bytes)" or b2.greet("ascii") != "hi, ascii (5 bytes)":
		print("FAIL: Bag.greet gave %s" % b2.greet("wörld€😀"))
		failures += 1
	if b2.greet("wörld") != "hi, wörld (6 bytes)" or b2.call(&"greet", "") != "hi,  (0 bytes)":
		print("FAIL: Bag.greet gave %s" % b2.greet("wörld"))
		failures += 1
	_deferred = Bag.new()
	_deferred_from = Bag.proc_total()
	_deferred.defer(7)
	if Bag.proc_total() != _deferred_from or _deferred.get(&"slot_2") != 0:
		print("FAIL: Bag.defer ran before the frame ended")
		failures += 1
	root.free()
	_checks_ended += 1
	return failures


# Untyped calls and property writes arrive as Variants, and an int, float or bool converts to the
# parameter's or field's type as the engine's own would.
# The String procs that replace engine methods, from Bag.replaced_ops, against the engine's own
# methods called from GDScript, which do not go through the bindings, then the same through the
# StringName methods with its length, is_empty and hash, from Bag.replaced_name_ops. Returns 1 on a
# mismatch.
func _check_replaced_ops(b2: Bag, s: String, part: String, from: int, to: int) -> int:
	var want := PackedInt64Array([s.find(part, from), s.rfind(part, from), s.findn(part, from),
		s.rfindn(part, from), int(s.contains(part)), int(s.containsn(part)), s.count(part, from, to),
		s.countn(part, from, to), int(s.begins_with(part)), int(s.ends_with(part)), s.casecmp_to(part),
		s.nocasecmp_to(part)])
	var got: PackedInt64Array = b2.replaced_ops(s, part, from, to)
	if got != want:
		print("FAIL: Bag.replaced_ops(%s, %s, %d, %d) gave %s, not %s" % [s, part, from, to, got, want])
		return 1
	var n := StringName(s)
	want = PackedInt64Array([n.find(part, from), n.rfind(part, from), n.findn(part, from),
		n.rfindn(part, from), int(n.contains(part)), int(n.containsn(part)), n.count(part, from, to),
		n.countn(part, from, to), int(n.begins_with(part)), int(n.ends_with(part)), n.casecmp_to(part),
		n.nocasecmp_to(part), n.length(), int(n.is_empty()), n.hash()])
	got = b2.replaced_name_ops(n, part, from, to)
	if got != want:
		print("FAIL: Bag.replaced_name_ops(%s, %s, %d, %d) gave %s, not %s" % [n, part, from, to, got, want])
		return 1
	return 0


# get_slice_count, match, matchn, is_subsequence_of and is_subsequence_ofn of `s` with `other` and
# of `other` with `s`, as String and as StringName, from Bag.replaced_matches. Returns 1 on a
# mismatch.
func _check_replaced_matches(b2: Bag, s: String, other: String) -> int:
	for pair: Array in [[s, other], [other, s]]:
		var a: String = pair[0]
		var b: String = pair[1]
		var n := StringName(a)
		var want := PackedInt64Array([a.get_slice_count(b), int(a.match(b)), int(a.matchn(b)),
				int(a.is_subsequence_of(b)), int(a.is_subsequence_ofn(b)),
				n.get_slice_count(b), int(n.match(b)), int(n.matchn(b)),
				int(n.is_subsequence_of(b)), int(n.is_subsequence_ofn(b))])
		var got: PackedInt64Array = b2.replaced_matches(a, n, b)
		if got != want:
			print("FAIL: Bag.replaced_matches(%s, %s) gave %s, not %s" % [a, b, got, want])
			return 1
	return 0


# substr, left and right of `s`, as String and as StringName, from Bag.replaced_slices against the
# engine's: every start and count either side of 0 and of each end of `s`, and ones that wrap to
# those as 32-bit ints, then the largest count from the start. Returns the number of mismatches.
func _check_replaced_slices(b2: Bag, s: String) -> int:
	var failures := 0
	var n := StringName(s)
	var size := s.length()
	var edges: Array[int] = [-(1 << 32) - 1, -(1 << 32), -size - 1, -size, -3, -2, -1, 0, 1, 2, 3,
			size - 1, size, size + 1, 1 << 32, (1 << 32) + 2]
	var cases: Array = [[0, 2147483647]]
	for from: int in edges:
		for count: int in edges:
			cases.append([from, count])
	for c: Array in cases:
		var from: int = c[0]
		var count: int = c[1]
		var want := PackedStringArray([s.substr(from, count), s.left(count), s.right(count),
				n.substr(from, count), n.left(count), n.right(count)])
		var got: PackedStringArray = b2.replaced_slices(s, n, from, count)
		if got != want:
			print("FAIL: Bag.replaced_slices(%s, %d, %d) gave %s, not %s" % [s, from, count, got, want])
			failures += 1
	return failures


# get_slice on `other`, trim_prefix and trim_suffix of `other`, and strip_edges, of `s`, as String
# and as StringName, from Bag.replaced_trims against the engine's: every part either side of the
# first and the last, ones that wrap to those as 32-bit ints, and each pair of edges. Then lstrip
# and rstrip of the characters of `other`, from Bag.replaced_strips. Returns the number of
# mismatches.
func _check_replaced_trim(b2: Bag, s: String, other: String) -> int:
	var failures := 0
	var n := StringName(s)
	var strips := PackedStringArray([s.lstrip(other), s.rstrip(other), n.lstrip(other), n.rstrip(other)])
	var stripped: PackedStringArray = b2.replaced_strips(s, n, other)
	if stripped != strips:
		print("FAIL: Bag.replaced_strips(%s, %s) gave %s, not %s" % [s, other, stripped, strips])
		failures += 1
	var parts := s.get_slice_count(other)
	var k := 0
	for slice: int in [-(1 << 32) - 1, -(1 << 32) + 1, -1, 0, 1, 2, parts - 1, parts, parts + 1, 1 << 32, (1 << 32) + 1]:
		var left := k % 2 == 0
		var right := k % 4 < 2
		k += 1
		var want := PackedStringArray([s.get_slice(other, slice), s.trim_prefix(other), s.trim_suffix(other),
				s.strip_edges(left, right), n.get_slice(other, slice), n.trim_prefix(other),
				n.trim_suffix(other), n.strip_edges(left, right)])
		var got: PackedStringArray = b2.replaced_trims(s, n, other, slice, left, right)
		if got != want:
			print("FAIL: Bag.replaced_trims(%s, %s, %d, %s, %s) gave %s, not %s" % [s, other, slice, left, right, got, want])
			failures += 1
	return failures


# _check_replaced_trim on fixed Strings and then on 2000 seeded random ones over a small alphabet
# with whitespace, so that delimiters, prefixes and suffixes are found often. The seed is fixed so
# a failure repeats.
func _check_replaced_trims(b2: Bag) -> int:
	var failures := 0
	for c: Array in [["", ""], ["", "a"], ["a", ""], ["a", "a"], ["abc", "abc"], ["abc", "abcd"], [" ", " "],
			["  ", " "], [" \t\n ", "\t"], ["  a b  ", " "], ["\ta\n", "a"], ["res://scenes/level_01.tscn", "/"],
			["res://scenes/level_01.tscn", "res://"], ["res://scenes/level_01.tscn", ".tscn"], ["a,b,,c,", ","],
			[",,", ","], ["aXXbXXc", "XX"], ["aaa", "aa"], ["héllo wörld", "ö"], ["abc", "x"],
			["abcba", "ab"], ["abcba", "abc"], ["abcba", "cba"], ["  a b  ", " \t"], ["héllo", "hé"]]:
		failures += _check_replaced_trim(b2, c[0], c[1])
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261119
	var alphabet: Array[String] = [" ", "\t", "a", "b", "/", "é"]
	for round: int in 2000:
		var s := ""
		for i: int in rng.randi_range(0, 14):
			s += alphabet[rng.randi_range(0, alphabet.size() - 1)]
		var other := ""
		for i: int in rng.randi_range(0, 3):
			other += alphabet[rng.randi_range(0, alphabet.size() - 1)]
		failures += _check_replaced_trim(b2, s, other)
	return failures


# naturalcasecmp_to, naturalnocasecmp_to, filecasecmp_to and filenocasecmp_to of `s` to `to`, as
# String and as StringName, from Bag.replaced_naturals against the engine's. Returns the number of
# mismatches.
func _check_replaced_natural(b2: Bag, s: String, to: String) -> int:
	var n := StringName(s)
	var want := PackedInt64Array([s.naturalcasecmp_to(to), s.naturalnocasecmp_to(to), s.filecasecmp_to(to),
			s.filenocasecmp_to(to), n.naturalcasecmp_to(to), n.naturalnocasecmp_to(to), n.filecasecmp_to(to),
			n.filenocasecmp_to(to)])
	var got: PackedInt64Array = b2.replaced_naturals(s, n, to)
	if got != want:
		print("FAIL: Bag.replaced_naturals(%s, %s) gave %s, not %s" % [s.c_escape(), to.c_escape(), got, want])
		return 1
	return 0


# _check_replaced_natural on every pair of fixed Strings, then on 20000 seeded random pairs over
# the characters the compares treat apart, two letters in both cases and one outside ASCII, the
# second of a pair being a changed copy of the first half the time so the walk goes deep. The seed
# is fixed so a failure repeats.
func _check_replaced_naturals(b2: Bag) -> int:
	var failures := 0
	var fixed: Array[String] = ["", "a", "A", "b", ".", "..", ".a", "a.", "_", "__", "_a", "_.", "._", "a_", "0", "00",
			"1", "01", "10", "9", "a1", "a01", "a10", "a9", "a1b", "a01b", "a1B", "A10", "a 1", "1a", "file2.txt",
			"file10.txt", "File2.txt", "file02.txt", "_file", ".file", "é1", "É1", "12345678901234567890",
			"12345678901234567891", "a\uFFFDb", "a\uFFFD1", "scene_boss_fight_010.tscn", "scene_boss_fight_10.tscn",
			"scene_boss_fight_10.tscx", "Scene_Boss_Fight_9.tscn", "scene_boss_fight"]
	for s: String in fixed:
		for to: String in fixed:
			failures += _check_replaced_natural(b2, s, to)
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261122
	var alphabet: Array[String] = [".", "_", "0", "0", "1", "2", "9", "a", "A", "b", "B", "é", "É", " "]
	for round: int in 20000:
		var s := ""
		for i: int in rng.randi_range(0, 8):
			s += alphabet[rng.randi_range(0, alphabet.size() - 1)]
		var to := ""
		if rng.randi_range(0, 1) == 0:
			for i: int in rng.randi_range(0, 8):
				to += alphabet[rng.randi_range(0, alphabet.size() - 1)]
		else:
			var at := rng.randi_range(0, s.length())
			to = s.substr(0, at) + alphabet[rng.randi_range(0, alphabet.size() - 1)] + s.substr(at + rng.randi_range(0, 1))
		failures += _check_replaced_natural(b2, s, to)
	return failures


# get_extension, get_basename, get_file, get_base_dir and simplify_path of `s`, as String and as
# StringName, from Bag.replaced_file_paths against the engine's. Returns the number of mismatches.
func _check_replaced_file_path(b2: Bag, s: String) -> int:
	var n := StringName(s)
	var want := PackedStringArray([s.get_extension(), s.get_basename(), s.get_file(), s.get_base_dir(),
			s.simplify_path(), n.get_extension(), n.get_basename(), n.get_file(), n.get_base_dir(),
			n.simplify_path()])
	var got: PackedStringArray = b2.replaced_file_paths(s, n)
	if got != want:
		print("FAIL: Bag.replaced_file_paths(%s) gave %s, not %s" % [s.c_escape(), got, want])
		return 1
	return 0


# Compares Bag.replaced_edits with the engine's repeat, reverse, insert, erase, replace_char and
# remove_char of `s`, as String and as StringName.
func _check_replaced_edit(b2: Bag, s: String, count: int, position: int, what: String, chars: int, key: int, with: int) -> int:
	var n := StringName(s)
	var want := PackedStringArray([s.repeat(count), s.reverse(), s.insert(position, what), s.erase(position, chars),
			s.replace_char(key, with), s.remove_char(key), n.repeat(count), n.reverse(), n.insert(position, what),
			n.erase(position, chars), n.replace_char(key, with), n.remove_char(key)])
	var got: PackedStringArray = b2.replaced_edits(s, n, count, position, what, chars, key, with)
	if got == want:
		return 0
	print("FAIL: Bag.replaced_edits(%s, %d, %d, %s, %d, %d, %d) gave %s, not %s" % [s.c_escape(), count, position,
			what.c_escape(), chars, key, with, got, want])
	return 1


# _check_replaced_edit on fixed Strings with counts and positions at and past each end, on the
# arguments the engine refuses, on arguments past 32 bits, then on 20000 seeded random rounds.
# The seed is fixed so a failure repeats.
func _check_replaced_edits(b2: Bag) -> int:
	var failures := 0
	var a := "a".unicode_at(0)
	for s: String in ["", "a", "ab", "aaa", "abcabc", "héllo wörld", "a\uFFFDb", "res://scenes/level_01.tscn"]:
		for count: int in [0, 1, 2, 3, 7]:
			for position: int in [0, 1, 2, 5, 6, 7, 100]:
				failures += _check_replaced_edit(b2, s, count, position, "xyz", count, a, 0x1F600)
		failures += _check_replaced_edit(b2, s, 2, 1, "", 1, 0, a)
		failures += _check_replaced_edit(b2, s, 2, -1, "x", 0, "/".unicode_at(0), a)
	# Each of these makes the engine print an error, which the replacements print as well.
	failures += _check_replaced_edit(b2, "abc", -1, -1, "x", 1, a, 0)
	failures += _check_replaced_edit(b2, "abc", 1, 1, "x", -2, a, a)
	# The engine takes the low 32 bits of each number, and adds erase's two as 32-bit integers.
	failures += _check_replaced_edit(b2, "abcabc", (1 << 32) + 2, (1 << 32) + 1, "x", (1 << 32) + 1, (1 << 32) + a, (1 << 32) + a + 1)
	failures += _check_replaced_edit(b2, "abcabc", 1, 2, "x", 0x7FFFFFFF, a, a)
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261123
	var alphabet: Array[String] = ["a", "b", "c", "é"]
	for round: int in 20000:
		var s := ""
		for i: int in rng.randi_range(0, 10):
			s += alphabet[rng.randi_range(0, 3)]
		var what := ""
		for i: int in rng.randi_range(0, 3):
			what += alphabet[rng.randi_range(0, 3)]
		var key := alphabet[rng.randi_range(0, 3)].unicode_at(0)
		var with := alphabet[rng.randi_range(0, 3)].unicode_at(0)
		failures += _check_replaced_edit(b2, s, rng.randi_range(0, 5), rng.randi_range(0, 12), what, rng.randi_range(0, 12), key, with)
	return failures


# Compares Bag.replaced_pads with the engine's lpad, rpad, pad_zeros and pad_decimals of `s`, as
# String and as StringName.
func _check_replaced_pad(b2: Bag, s: String, min_length: int, character: String, digits: int) -> int:
	var n := StringName(s)
	var want := PackedStringArray([s.lpad(min_length, character), s.rpad(min_length, character), s.pad_zeros(digits),
			s.pad_decimals(digits), n.lpad(min_length, character), n.rpad(min_length, character), n.pad_zeros(digits),
			n.pad_decimals(digits)])
	var got: PackedStringArray = b2.replaced_pads(s, n, min_length, character, digits)
	if got == want:
		return 0
	print("FAIL: Bag.replaced_pads(%s, %d, %s, %d) gave %s, not %s" % [s.c_escape(), min_length, character.c_escape(), digits,
			got, want])
	return 1


# _check_replaced_pad on fixed Strings with every fixed length and padding, with lengths past 32
# bits, then on 20000 seeded random rounds over digits, `.`, `-` and a letter. The seed is fixed
# so a failure repeats.
func _check_replaced_pads(b2: Bag) -> int:
	var failures := 0
	for s: String in ["", "a", "abc", "12", "12.5", "-12.345", ".5", "5.", ".", "x12.5", "1.2.3", "abc.def", "héllo", "+007.10",
			"a.1b2"]:
		for length: int in [-1, 0, 1, 2, 3, 4, 5, 8, 12]:
			for character: String in ["", " ", "0", "ab", "héé"]:
				failures += _check_replaced_pad(b2, s, length, character, length)
		# The engine takes the low 32 bits of each number.
		failures += _check_replaced_pad(b2, s, (1 << 32) + 6, "0", (1 << 32) + 6)
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261125
	var alphabet: Array[String] = ["1", "2", "0", ".", "-", "a"]
	for round: int in 20000:
		var s := ""
		for i: int in rng.randi_range(0, 8):
			s += alphabet[rng.randi_range(0, 5)]
		var character := ""
		for i: int in rng.randi_range(0, 2):
			character += alphabet[rng.randi_range(0, 5)]
		failures += _check_replaced_pad(b2, s, rng.randi_range(-1, 12), character, rng.randi_range(-1, 10))
	return failures


# Compares Bag.replaced_texts and Bag.replaced_similarity with the engine's indent, dedent,
# strip_escapes, get_slicec, bigrams and similarity of `s`, as String and as StringName.
func _check_replaced_text(b2: Bag, s: String, prefix: String, delimiter: int, slice: int, text: String) -> int:
	var n := StringName(s)
	var want := PackedStringArray([s.indent(prefix), s.dedent(), s.strip_escapes(), s.get_slicec(delimiter, slice),
			n.indent(prefix), n.dedent(), n.strip_escapes(), n.get_slicec(delimiter, slice)])
	want.append_array(s.bigrams())
	want.append_array(n.bigrams())
	var got: PackedStringArray = b2.replaced_texts(s, n, prefix, delimiter, slice)
	var want_similarity := PackedFloat64Array([s.similarity(text), n.similarity(text)])
	var got_similarity: PackedFloat64Array = b2.replaced_similarity(s, n, text)
	if got == want and got_similarity == want_similarity:
		return 0
	print("FAIL: Bag.replaced_texts(%s, %s, %d, %d) gave %s, not %s; similarity to %s gave %s, not %s" % [s.c_escape(),
			prefix.c_escape(), delimiter, slice, got, want, text.c_escape(), got_similarity, want_similarity])
	return 1


# _check_replaced_text on fixed Strings with every fixed prefix, delimiter and part, with each
# other for similarity and with numbers past 32 bits, then on 20000 seeded random rounds over
# line ends, blanks, `/` and two letters, and for similarity on texts of 255 to 400 characters.
# The seed is fixed so a failure repeats.
func _check_replaced_texts(b2: Bag) -> int:
	var failures := 0
	var fixed: Array[String] = ["", "a", "ab", "abc", "a\nb", "\n", "\n\n", "\ta\n\tb", "\t\ta\n\tb\n", "  a\n   b\n c",
			"a\n\n\tb\n", "\t\n\ta", " \r\n\tx", "héllo\twörld", "a/b/c", "/a//b/", "\u0001a\u001fb ", "x\n"]
	for s: String in fixed:
		for prefix: String in ["", "\t", "  ", "> "]:
			# 47 is `/`, 10 the line end, 97 `a`; no String holds a 0.
			for delimiter: int in [47, 10, 97, 0]:
				for slice: int in [-1, 0, 1, 2, 5]:
					failures += _check_replaced_text(b2, s, prefix, delimiter, slice, s)
		for text: String in fixed:
			failures += _check_replaced_text(b2, s, "\t", 47, 1, text)
		# The engine takes the low 32 bits of each number.
		failures += _check_replaced_text(b2, s, "\t", (1 << 32) + 47, (1 << 32) + 1, "ab")
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261126
	var alphabet: Array[String] = ["\n", "\t", " ", "a", "b", "/"]
	for round: int in 20000:
		var parts: Array[String] = ["", "", ""]
		var most: Array[int] = [12, 2, 6]
		for p: int in 3:
			for i: int in rng.randi_range(0, most[p]):
				parts[p] += alphabet[rng.randi_range(0, 5)]
		var delimiter := alphabet[rng.randi_range(0, 5)].unicode_at(0)
		failures += _check_replaced_text(b2, parts[0], parts[1], delimiter, rng.randi_range(-1, 5), parts[2])
	# Similarity to texts of 255 pairs and fewer looks pairs up in a set, past that it searches.
	for size: int in [255, 256, 257, 400]:
		var text := ""
		for i: int in size:
			text += alphabet[rng.randi_range(0, 5)]
		var s := ""
		for i: int in 40:
			s += alphabet[rng.randi_range(0, 5)]
		failures += _check_replaced_text(b2, s, "\t", 47, 1, text)
		failures += _check_replaced_text(b2, s + "é€", "\t", 47, 1, text + "é€")
	return failures


# Compares Bag.replaced_splits and Bag.replaced_split_floats with the engine's rsplit, join and
# split_floats of `s`, as String and as StringName. The numbers are compared as bytes, so 0 and
# -0 differ.
func _check_replaced_split(b2: Bag, s: String, delimiter: String, allow_empty: bool, maxsplit: int,
		parts: PackedStringArray) -> int:
	var n := StringName(s)
	var want := s.rsplit(delimiter, allow_empty, maxsplit)
	want.append(s.join(parts))
	want.append_array(n.rsplit(delimiter, allow_empty, maxsplit))
	want.append(n.join(parts))
	var got: PackedStringArray = b2.replaced_splits(s, n, delimiter, allow_empty, maxsplit, parts)
	var want_floats := s.split_floats(delimiter, allow_empty)
	want_floats.append_array(n.split_floats(delimiter, allow_empty))
	want_floats.append(s.rsplit(delimiter, allow_empty, maxsplit).size())
	want_floats.append(n.rsplit(delimiter, allow_empty, maxsplit).size())
	var got_floats: PackedFloat64Array = b2.replaced_split_floats(s, n, delimiter, allow_empty, maxsplit)
	if got == want and var_to_bytes(got_floats) == var_to_bytes(want_floats):
		return 0
	print("FAIL: Bag.replaced_splits(%s, %s, %s, %d, %s) gave %s, not %s; floats gave %s, not %s" % [s.c_escape(),
			delimiter.c_escape(), allow_empty, maxsplit, parts, got, want, got_floats, want_floats])
	return 1


# _check_replaced_split on fixed Strings with every fixed delimiter, both settings and each limit,
# on a limit past 32 bits, on more parts than the bounds kept while counting, on an exponent past
# the engine's limit (which prints its warning), then on 20000 seeded random rounds over digits,
# number signs and two delimiters. The seed is fixed so a failure repeats.
func _check_replaced_splits(b2: Bag) -> int:
	var failures := 0
	var fixed: Array[String] = ["", "a", ",", ",,", "a,b", "a,b,c", ",a,,b,", "1,2.5,-3e2", " 1.5 ,x, +.5e-1,", "1, 2, 3",
			"a, b,, c", "héllo, wörld", "-,-0,+", "1e,1.5e,e5", "aaa", "aaaa", "1,2;3,4"]
	for s: String in fixed:
		for delimiter: String in ["", ",", ", ", "a", "aa", ",,", "é"]:
			for allow_empty: bool in [true, false]:
				for maxsplit: int in [-1, 0, 1, 2, 5]:
					failures += _check_replaced_split(b2, s, delimiter, allow_empty, maxsplit, s.split(delimiter))
		for other: String in fixed:
			failures += _check_replaced_split(b2, s, ",", true, 0, other.split(","))
		# The engine takes the low 32 bits of the limit.
		failures += _check_replaced_split(b2, s, ",", true, (1 << 32) + 1, PackedStringArray([s]))
		failures += _check_replaced_split(b2, s, ",", false, 1 << 32, PackedStringArray())
	var many := "1.5,,x,-2e3,".repeat(40)
	for allow_empty: bool in [true, false]:
		for maxsplit: int in [0, 3, 70, 500]:
			failures += _check_replaced_split(b2, many, ",", allow_empty, maxsplit, many.split(","))
	failures += _check_replaced_split(b2, "1e999,2,-3e-999", ",", true, 0, PackedStringArray(["1e999", "2"]))
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261127
	var alphabet: Array[String] = ["1", "2", ".", "e", "-", ",", " ", "a"]
	for round: int in 20000:
		var texts: Array[String] = ["", ""]
		var most: Array[int] = [14, 2]
		for p: int in 2:
			for i: int in rng.randi_range(0, most[p]):
				texts[p] += alphabet[rng.randi_range(0, 7)]
		var parts := texts[0].split(alphabet[rng.randi_range(0, 7)], rng.randi_range(0, 1) == 1)
		failures += _check_replaced_split(b2, texts[0], texts[1], rng.randi_range(0, 1) == 1, rng.randi_range(-1, 4), parts)
	return failures


# Compares Bag.replaced_char_sets with the engine's replace_chars and remove_chars of `s`, as
# String and as StringName.
func _check_replaced_char_set(b2: Bag, s: String, keys: String, with: int) -> int:
	var n := StringName(s)
	var want := PackedStringArray([s.replace_chars(keys, with), s.remove_chars(keys), n.replace_chars(keys, with),
			n.remove_chars(keys)])
	var got: PackedStringArray = b2.replaced_char_sets(s, n, keys, with)
	if got == want:
		return 0
	print("FAIL: Bag.replaced_char_sets(%s, %s, %d) gave %s, not %s" % [s.c_escape(), keys.c_escape(), with, got, want])
	return 1


# _check_replaced_char_set on every pair of fixed Strings and sets, on the NUL replacement the
# engine refuses, on a replacement past 32 bits, then on 20000 seeded random rounds. The seed is
# fixed so a failure repeats.
func _check_replaced_char_sets(b2: Bag) -> int:
	var failures := 0
	var x := "x".unicode_at(0)
	for s: String in ["", "a", "ab", "aaa", "abab", "abcabc", "héllo wörld", "a\uFFFDb", "res://scenes/level_01.tscn"]:
		for keys: String in ["", "a", "ab", "ba", "aa", "abc", "/_", "éö", "\uFFFD", "a\uFFFD", "xyz"]:
			failures += _check_replaced_char_set(b2, s, keys, x)
	# Longer Strings, which lose most or all of their characters.
	for count: int in [85, 86, 200]:
		failures += _check_replaced_char_set(b2, "abc".repeat(count), "ab", x)
		failures += _check_replaced_char_set(b2, "abc".repeat(count), "a", x)
		failures += _check_replaced_char_set(b2, "abc".repeat(count) + "d", "abc", x)
	# Every length up to 12 with the removed character at every phase of four, for the four
	# characters a pass that the replacements remove by, and their tail.
	for n: int in 13:
		for keys: String in ["a", "b", "ab"]:
			failures += _check_replaced_char_set(b2, "aabab".repeat(3).left(n), keys, x)
			failures += _check_replaced_char_set(b2, "babba".repeat(3).left(n), keys, x)
	# Each of these makes the engine print an error, which the replacements print as well.
	failures += _check_replaced_char_set(b2, "abc", "a", 0)
	failures += _check_replaced_char_set(b2, "abc", "ab", 0)
	failures += _check_replaced_char_set(b2, "abc", "ab", 1 << 32)
	# The engine takes the low 32 bits of the replacement.
	failures += _check_replaced_char_set(b2, "abcabc", "a", (1 << 32) + x)
	failures += _check_replaced_char_set(b2, "abcabc", "ab", (1 << 32) + x)
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261124
	var alphabet: Array[String] = ["a", "b", "c", "é"]
	for round: int in 20000:
		var s := ""
		for i: int in rng.randi_range(0, 10):
			s += alphabet[rng.randi_range(0, 3)]
		var keys := ""
		for i: int in rng.randi_range(0, 4):
			keys += alphabet[rng.randi_range(0, 3)]
		failures += _check_replaced_char_set(b2, s, keys, alphabet[rng.randi_range(0, 3)].unicode_at(0))
	return failures


# _check_replaced_file_path on fixed paths of each kind of start the engine keeps whole, path_join
# of every pair of fixed parts against the engine's, then _check_replaced_file_path on 30000
# seeded random Strings over the characters the methods look for and two letters. The seed is
# fixed so a failure repeats.
func _check_replaced_file_paths(b2: Bag) -> int:
	var failures := 0
	for s: String in ["", "a", ".", "/", "\\", ":", "a.b", ".a", "a.", "a.b.c", "a/b.c", "a.b/c", "a.b\\c", "/a", "/a/b",
			"a/", "a/b/", "res://", "res://a", "res://a/b.c", "res://scenes/level_01.tscn", "user://save.dat",
			"a://b://c/d", "C:/", "C:/a", "C:/a/b.txt", "C:\\", "C:\\a\\b.txt", "a:\\b:/c/d", "//", "//server",
			"//server/", "//server/share", "//server/share/", "//server/share/a/b.c", "\\\\server\\share\\a",
			"\\\\server/share", "//a\\b/c", "\\\\", "\\\\a", "/a.b/c.d.e", "héllo/wörld.é", "..", "../..", "../a", "a/..",
			"a/../..", "a/b/../c", "a/./b", "./a", "a/.", "/..", "/../a", "/a/../..", "res://..", "res://../a",
			"res://a/../../b", "user://../a", "C:/..", "C:/a/../..", "C:\\a\\..\\b", "C:\\a/b", "a b://c/../d", "1a://b/./c",
			"://a", "a//b///c", "a\\\\b", "//server/share/../x", "...", "a/.../b", "..a/..", "a../..", ".a/.."]:
		failures += _check_replaced_file_path(b2, s)
	# Paths either side of the 256 characters that are worked out on the stack.
	for count: int in [84, 85, 86, 200]:
		failures += _check_replaced_file_path(b2, "ab/".repeat(count))
		failures += _check_replaced_file_path(b2, "res://" + "ab/".repeat(count) + "../x.y")
	# path_join of every pair of these, as String and as StringName.
	var parts: Array[String] = ["", "a", "/", "a/", "/a", "//", "a//", "\\", "a\\", "res://", "res://scenes", "level_01.tscn",
			"/level_01.tscn", "é", "a\uFFFDb"]
	for s: String in parts:
		for path: String in parts:
			var n := StringName(s)
			var want := PackedStringArray([s.path_join(path), n.path_join(path)])
			var got: PackedStringArray = b2.replaced_path_join(s, n, path)
			if got != want:
				print("FAIL: Bag.replaced_path_join(%s, %s) gave %s, not %s" % [s.c_escape(), path.c_escape(), got, want])
				failures += 1
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261121
	var alphabet: Array[String] = [".", "/", "\\", ":", "a", "b"]
	for round: int in 30000:
		var s := ""
		for i: int in rng.randi_range(0, 12):
			s += alphabet[rng.randi_range(0, alphabet.size() - 1)]
		failures += _check_replaced_file_path(b2, s)
	return failures


# capitalize, to_camel_case, to_pascal_case, to_snake_case and to_kebab_case of `s`, as String and
# as StringName, from Bag.replaced_recase against the engine's. Returns the number of mismatches.
func _check_replaced_recase(b2: Bag, s: String) -> int:
	var n := StringName(s)
	var want := PackedStringArray([s.capitalize(), s.to_camel_case(), s.to_pascal_case(), s.to_snake_case(),
			s.to_kebab_case(), n.capitalize(), n.to_camel_case(), n.to_pascal_case(), n.to_snake_case(),
			n.to_kebab_case()])
	var got: PackedStringArray = b2.replaced_recase(s, n)
	if got != want:
		print("FAIL: Bag.replaced_recase(%s) gave %s, not %s" % [s.c_escape(), got, want])
		return 1
	return 0


# _check_replaced_recase on fixed Strings; then on every character from 1 to 0x1FFFF but the
# surrogates, each after a lower case letter and after a digit with a lower case letter following,
# which tells an upper case letter, a lower case one, a gap and the rest apart; then on 3000
# seeded random Strings over a small alphabet of both cases, digits, gaps and a control character.
# The seed is fixed so a failure repeats.
func _check_replaced_recases(b2: Bag) -> int:
	var failures := 0
	for s: String in ["", "a", "A", "1", "_", " ", "helloWorld", "HelloWorld", "hello_world", "hello world",
			"HTTPServer", "HTTP2Server", "2D", "2d", "2Da", "2dd", "node2D", "Node2D", "vector3", "aBC", "ABCdef",
			"1a2B3cc", "  move_local-x  ", "__private__", "a--b", "a - b", "ÉcoleÉtudiant", "ǅungla ǄUNGLA",
			"x\u00A0y\u2010z\u3000w", "level_01.tscn", "\u0001 a\u0001", "a \u0001 b", "\u0001_\u0001", "ß ẞ ı İ",
			"\t\n", "res://Scenes/Level_01.tscn", "the quick brown fox jumps over the lazy dog"]:
		failures += _check_replaced_recase(b2, s)
	# Either side of the 128 characters up to which the result is written in one pass, with a join
	# before every character but the first.
	for length: int in [127, 128, 129, 300]:
		failures += _check_replaced_recase(b2, "aB".repeat(length).left(length))
		failures += _check_replaced_recase(b2, " " + "aB".repeat(length).left(length) + " ")
	for block: int in 0x20000 / 32:
		var first := block * 32
		if first >= 0xD800 and first < 0xE000:
			continue
		var s := ""
		for c: int in range(maxi(first, 1), first + 32):
			s += "a" + String.chr(c) + "a 1" + String.chr(c) + "a "
		failures += _check_replaced_recase(b2, s)
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261120
	var alphabet: Array[String] = ["a", "b", "A", "B", "1", "2", "_", "-", " ", "É", "é", "\u0001", "."]
	for round: int in 3000:
		var s := ""
		for i: int in rng.randi_range(0, 12):
			s += alphabet[rng.randi_range(0, alphabet.size() - 1)]
		failures += _check_replaced_recase(b2, s)
	return failures


# to_upper and to_lower of `s`, as String and as StringName, from Bag.replaced_case against the
# engine's. Returns 1 on a mismatch.
func _check_replaced_case(b2: Bag, s: String) -> int:
	var n := StringName(s)
	var want := PackedStringArray([s.to_upper(), s.to_lower(), n.to_upper(), n.to_lower()])
	var got: PackedStringArray = b2.replaced_case(s, n)
	if got != want:
		print("FAIL: Bag.replaced_case(%s) gave %s, not %s" % [s, got, want])
		return 1
	return 0


# _check_replaced_case on fixed Strings, then on every character from 1 to 0x1FFFF but the
# surrogates, 512 to a String, which covers both of the engine's case tables.
func _check_replaced_cases(b2: Bag) -> int:
	var failures := 0
	for s: String in ["", "a", "Z", "Hello, World 123", "héllo WÖRLD", "ǅ ǆ Ǆ ß ẞ ı İ", "res://Scenes/Level_01.tscn"]:
		failures += _check_replaced_case(b2, s)
	for block: int in 0x20000 / 512:
		var first := block * 512
		if first >= 0xD800 and first < 0xE000:
			continue
		var s := ""
		for c: int in range(maxi(first, 1), first + 512):
			s += String.chr(c)
		failures += _check_replaced_case(b2, s)
	return failures


# _check_replaced_matches on fixed patterns and then on seeded random Strings over a small alphabet
# with both cases, the two wildcards and the full stop that `?` does not stand for, so patterns
# with several `*` meet texts they fit and texts they nearly fit. The seed is fixed so a failure
# repeats.
func _check_replaced_wildcards(b2: Bag) -> int:
	var failures := 0
	for c: Array in [["*", ""], ["*", "a"], ["**", "a"], ["?", "."], ["?", "a"], ["a?", "a"], ["*.*", "a.b"],
			["*.?", "a.."], ["a*b*c", "aXbXbXc"], ["a*b*c", "aXbXbX"], ["*a", "ba"], ["a*", "ab"], ["*?*", "."],
			["res://*level_??.tscn", "res://scenes/level_01.tscn"], ["RES://*", "res://x"], ["É*", "éa"],
			["*a*a*a*a*a*b", "a".repeat(24)], ["ace", "abcde"], ["aec", "abcde"], ["ÉA", "xéxa"], ["", "abc"]]:
		failures += _check_replaced_matches(b2, c[0], c[1])
	for s: String in ["", "a", "ab", "héllo wörld", "res://scenes/level_01.tscn", "a".repeat(70)]:
		failures += _check_replaced_slices(b2, s)
	failures += _check_replaced_cases(b2)
	failures += _check_replaced_trims(b2)
	failures += _check_replaced_recases(b2)
	failures += _check_replaced_file_paths(b2)
	failures += _check_replaced_naturals(b2)
	failures += _check_replaced_edits(b2)
	failures += _check_replaced_char_sets(b2)
	failures += _check_replaced_pads(b2)
	failures += _check_replaced_texts(b2)
	failures += _check_replaced_splits(b2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261115
	var alphabet: Array[String] = ["a", "A", "b", "*", "*", "?", ".", "é", "É"]
	for round: int in 20000:
		var pattern := ""
		for k: int in rng.randi_range(0, 8):
			pattern += alphabet[rng.randi_range(0, alphabet.size() - 1)]
		var text := ""
		for k: int in rng.randi_range(0, 12):
			text += alphabet[rng.randi_range(0, 2) if round % 2 == 0 else rng.randi_range(0, alphabet.size() - 1)]
		failures += _check_replaced_matches(b2, pattern, text)
	return failures


# The String procs that replace engine methods and make Strings, from Bag.replaced_strs: replace and
# replacen of `part` by `with`, then the parts of split on `part`, then the same through the
# StringName methods from Bag.replaced_name_strs. Returns 1 on a mismatch.
func _check_replaced_strs(b2: Bag, s: String, part: String, with: String, allow_empty: bool, maxsplit: int) -> int:
	var want := PackedStringArray([s.replace(part, with), s.replacen(part, with)])
	want.append_array(s.split(part, allow_empty, maxsplit))
	var got: PackedStringArray = b2.replaced_strs(s, part, with, allow_empty, maxsplit)
	if got != want:
		print("FAIL: Bag.replaced_strs(%s, %s, %s, %s, %d) gave %s, not %s" % [s, part, with, allow_empty, maxsplit, got, want])
		return 1
	var n := StringName(s)
	want = PackedStringArray([n.replace(part, with), n.replacen(part, with)])
	want.append_array(n.split(part, allow_empty, maxsplit))
	got = b2.replaced_name_strs(n, part, with, allow_empty, maxsplit)
	if got != want:
		print("FAIL: Bag.replaced_name_strs(%s, %s, %s, %s, %d) gave %s, not %s" % [n, part, with, allow_empty, maxsplit, got, want])
		return 1
	return 0


# String.format and StringName.format with Array and Dictionary values, from Bag.formatted and
# Bag.formatted_name, against the engine's: indexed and first-match placeholders, empty and
# non-ASCII text, and values of each type turned to text in place or by the engine. Returns the number of mismatches.
func _check_formatted(b2: Bag) -> int:
	var failures := 0
	var texts: Array[String] = ["", "{0} {1} {0}", "{a}{b} {c} {1}", "% and % or %", "$0$1$10 日{é}", "{_}_{0}_", "{}{}{}", "no marks"]
	var values: Array = [
		[], ["x"], ["x", 2, true, false, -7], [&"name", 1.5, null, Vector2(1, 2), "日é"],
		{}, {"a": 1, "b": true, &"c": 2.5, 0: "zero", 1: [1, 2]}, {"é": "日", "{": "}", "": "empty"},
		{Vector2i(1, 2): {"k": "v"}, false: "no", -(1 << 40): 7},
	]
	var placeholders: Array[String] = ["{_}", "_", "", "%", "$_", "{_}_", "__", "日_é"]
	for s: String in texts:
		for v: Variant in values:
			for p: String in placeholders:
				var want := s.format(v, p)
				var got: String = b2.formatted(s, v, p)
				if got != want:
					print("FAIL: Bag.formatted(%s, %s, %s) gave %s, not %s" % [s, v, p, got, want])
					failures += 1
				var got_name: String = b2.formatted_name(StringName(s), v, p)
				if got_name != StringName(s).format(v, p):
					print("FAIL: Bag.formatted_name(%s, %s, %s) gave %s, not %s" % [s, v, p, got_name, want])
					failures += 1
	return failures


# The generated String and StringName constructors and destructors, from Bag.lifetimes, against
# GDScript's values, on the empty text, ASCII, non-ASCII and long texts. Each text is read again
# after the call, so a reference count the call left wrong shows as freed storage. Returns the
# number of mismatches.
func _check_lifetimes(b2: Bag) -> int:
	var failures := 0
	var texts: Array[String] = ["", "a", "lifetime", "日本語 é", "a longer String, past any small-size storage", "n".repeat(100)]
	for i: int in texts.size():
		var s: String = texts[i]
		var n := StringName(s)
		var unique := "lifetimes unique %d %s" % [i, s]
		# Called before `want` interns `unique`, so the call holds its only reference.
		var got: Array = b2.lifetimes(s, n, unique)
		var want: Array = ["", s, String(n), &"", n, unique, true]
		if got != want or s != texts[i] or n != StringName(texts[i]):
			print("FAIL: Bag.lifetimes(%s) gave %s, not %s" % [s, got, want])
			failures += 1
	return failures


# The multibyte conversions, from Bag.multibyte, against the engine's to_multibyte_char_buffer on a
# String and its StringName and get_string_from_multibyte_char on the bytes the engine made, for
# each encoding over the texts it can hold, ISO-2022-JP among them for a shift state each call
# starts over. UTF-16 and UTF-32 skip short texts: their byte order
# mark outgrows the engine's first buffer before iconv takes a byte, and the engine then divides by
# zero. Returns the number of mismatches.
func _check_multibyte(b2: Bag) -> int:
	var failures := 0
	var ascii: Array[String] = ["", "a", "hello world", "The quick brown fox, 0123456789"]
	var latin: Array[String] = ["é", "café crème ÿ À"]
	var cp1252: Array[String] = ["€ — “quoted” ‰"]
	var japanese: Array[String] = ["日本語テキスト", "かな and ASCII 漢字"]
	var all_texts: Array[String] = ascii + latin + cp1252 + japanese
	var sets: Dictionary[String, Array] = {
		"": ascii, "UTF-8": all_texts, "ISO-8859-1": ascii + latin, "CP1252": ascii + latin + cp1252,
		"SHIFT_JIS": ascii + japanese, "EUC-JP": ascii + japanese, "ISO-2022-JP": ascii + japanese,
		"UTF-16LE": all_texts,
		"UTF-16": all_texts, "UTF-32": all_texts, "UTF-32BE": all_texts,
	}
	for enc: String in sets:
		for s: String in sets[enc]:
			if enc.begins_with("UTF-") and enc != "UTF-8" and s.to_utf8_buffer().size() < 7:
				continue
			var buf := s.to_multibyte_char_buffer(enc)
			var want: Array = [buf, StringName(s).to_multibyte_char_buffer(enc), buf.get_string_from_multibyte_char(enc)]
			var got: Array = b2.multibyte(s, StringName(s), buf, enc)
			if got != want:
				print("FAIL: Bag.multibyte(%s, %s) gave %s, not %s" % [s, enc, got, want])
				failures += 1
	var raw := PackedByteArray([0x41, 0xe9, 0xff, 0x80, 0x00, 0x42, 0xa0])
	var raw_want := raw.get_string_from_multibyte_char("ISO-8859-1")
	var raw_got: String = b2.multibyte("", &"", raw, "ISO-8859-1")[2]
	if raw_got != raw_want:
		print("FAIL: Bag.multibyte decoded %s as %s, not %s" % [raw, raw_got, raw_want])
		failures += 1
	return failures


# The String and StringName scalar reads, from Bag.replaced_scalars, against the engine's methods
# called from GDScript, twelve per text and twelve more through its StringName. Returns 1 on a
# mismatch.
func _check_replaced_scalars(b2: Bag, texts: PackedStringArray) -> int:
	var want: PackedInt64Array = []
	for t: String in texts:
		var n := StringName(t)
		for v: Variant in [t, n]:
			want.append(v.unicode_at(0))
			want.append(v.unicode_at(t.length() - 1))
			want.append(v.hash())
			want.append(int(v.is_absolute_path()))
			want.append(int(v.is_relative_path()))
			want.append(int(v.is_valid_ascii_identifier()))
			want.append(int(v.is_valid_identifier()))
			want.append(int(v.is_valid_hex_number(false)))
			want.append(int(v.is_valid_hex_number(true)))
			want.append(int(v.is_valid_filename()))
			want.append(v.hex_to_int())
			want.append(v.bin_to_int())
	var got: PackedInt64Array = b2.replaced_scalars(texts)
	if got.size() != want.size():
		print("FAIL: Bag.replaced_scalars gave %d values, not %d" % [got.size(), want.size()])
		return 1
	for i: int in want.size():
		if got[i] != want[i]:
			print("FAIL: Bag.replaced_scalars on %s, read %d, gave %d, not %d" % [texts[i / 24], i % 24, got[i], want[i]])
			return 1
	return 0


# The scalar @GlobalScope math functions, from Bag.replaced_utilities, against the engine's called
# from GDScript, bit for bit with any NaN as one: edge values (signed zeros, NaN, infinities, the
# domain bounds, huge and subnormal floats, the int64 limits) then seeded random ones. Returns 1 on
# a mismatch.
func _check_replaced_utilities(b2: Bag) -> int:
	var lowest := -9223372036854775807 - 1
	var neg_zero := PackedByteArray([0, 0, 0, 0, 0, 0, 0, 0x80]).decode_double(0)
	var xs := PackedFloat64Array([0.0, neg_zero, NAN, INF, -INF, 1.0, -1.0, 0.5, -0.5, 1.5, 2.0, -2.0, PI, TAU,
		-PI, 1e300, -1e300, 1e-310, 5e-324, 0.1, 1e-5, -1e-5, 1.00001, 0.99999, 1.0000000001, 3.7, -3.7, 1e10,
		2.5, -2.5, 9.2233720368547758e18, -9.2233720368547758e18, 1e19, 2147483648.5, -2147483649.5, 1e-7,
		0.001, 12.3456, 7.0, -0.25, 0.75, 100.0, -100.0, 1e-300])
	var ns := PackedInt64Array([0, 1, -1, 2, -2, 3, 7, 10, -10, 9223372036854775807, lowest, 1 << 62, (1 << 62) + 1,
		1000, -7, 5, 4, 1 << 32, -(1 << 40), 9223372036854775807 - 1, lowest + 1])
	var rng := RandomNumberGenerator.new()
	rng.seed = 0x5eed
	for i: int in 400:
		xs.append(rng.randf_range(-10.0, 10.0) if i % 3 else rng.randfn(0.0, 1000.0))
	for i: int in 101:
		ns.append(rng.randi_range(-100, 100) if i % 2 else rng.randi())
	var want: PackedInt64Array = []
	var f := xs.size()
	var n := ns.size()
	for i: int in f:
		var a := xs[i]
		var b := xs[(i + 1) % f]
		var c := xs[(i + 2) % f]
		var d := xs[(i + 3) % f]
		var e := xs[(i + 4) % f]
		var g := xs[(i + 5) % f]
		var h := xs[(i + 6) % f]
		var k := xs[(i + 7) % f]
		var r := PackedFloat64Array([sin(a), cos(a), tan(a), sinh(a), cosh(a), tanh(a),
			asin(a), acos(a), atan(a), atan2(a, b), asinh(a), acosh(a), atanh(a), sqrt(a),
			fmod(a, b), fposmod(a, b), floorf(a), ceilf(a), roundf(a), absf(a), signf(a), snappedf(a, b),
			pow(a, b), log(a), exp(a), ease(a, b), lerpf(a, b, c),
			cubic_interpolate(a, b, c, d, e), cubic_interpolate_angle(a, b, c, d, e),
			cubic_interpolate_in_time(a, b, c, d, e, g, h, k), cubic_interpolate_angle_in_time(a, b, c, d, e, g, h, k),
			bezier_interpolate(a, b, c, d, e), bezier_derivative(a, b, c, d, e),
			angle_difference(a, b), lerp_angle(a, b, c), inverse_lerp(a, b, c), remap(a, b, c, d, e),
			smoothstep(a, b, c), move_toward(a, b, c), rotate_toward(a, b, c),
			deg_to_rad(a), rad_to_deg(a), linear_to_db(a), db_to_linear(a),
			wrapf(a, b, c), maxf(a, b), minf(a, b), clampf(a, b, c), pingpong(a, b)])
		var bytes := r.to_byte_array()
		for j: int in r.size():
			want.append(0x7ff8000000000000 if is_nan(r[j]) else bytes.decode_s64(8 * j))
		var p := ns[i % n]
		var q := ns[(i + 1) % n]
		var s := ns[(i + 2) % n]
		want.append_array([floori(a), ceili(a), roundi(a), snappedi(a, p), step_decimals(a),
			int(is_nan(a)), int(is_inf(a)), int(is_equal_approx(a, b)), int(is_zero_approx(a)), int(is_finite(a)),
			absi(p), signi(p), maxi(p, q), mini(p, q), clampi(p, q, s), nearest_po2(p)])
		if q != 0 and not (q == -1 and p == lowest):
			want.append(posmod(p, q))
		if not (s - q == -1 and p - q == lowest):
			want.append(wrapi(p, q, s))
	var got: PackedInt64Array = b2.replaced_utilities(xs, ns)
	if got.size() != want.size():
		print("FAIL: Bag.replaced_utilities gave %d values, not %d" % [got.size(), want.size()])
		return 1
	for i: int in want.size():
		if got[i] != want[i]:
			print("FAIL: Bag.replaced_utilities value %d gave %d, not %d" % [i, got[i], want[i]])
			return 1
	return 0


# The Variant-typed utility functions, from Bag.variant_utilities, against the engine's called
# from GDScript, over ints, floats, vectors, the other types lerp takes and types none take. For an
# argument of a type a function refuses, against what the engine's function answers through a
# ptrcall, which drops its call error: the String it words the error with, or null. Returns 1 on a
# mismatch.
func _check_variant_utilities(b2: Bag) -> int:
	var x_error := 'Argument "x" must be "int", "float", "Vector2", "Vector2i", "Vector3", "Vector3i", "Vector4", or "Vector4i".'
	var step_error := 'Argument "step" must be "int" or "float".'
	var from_error := 'Argument "from" must be "int", "float", "Vector2", "Vector3", "Vector4", "Color", "Quaternion", "Basis", "Transform2D", or "Transform3D".'
	var lowest := -9223372036854775807 - 1
	var neg_zero := PackedByteArray([0, 0, 0, 0, 0, 0, 0, 0x80]).decode_double(0)
	var nums: Array = [0, 1, -1, 7, -7, 3, 5000000000, -5000000000, 9223372036854775807, lowest, 2147483647,
		-2147483648, 0.0, neg_zero, 0.5, -0.5, 1.5, -2.5, 2.5, 0.25, 3.7, -3.7, 1e20, -1e-20, INF, -INF, NAN, 1e300]
	var vecs: Array = [Vector2(1.5, -2.5), Vector2(-0.5, NAN), Vector2i(3, -4), Vector2i(-2147483648, 7),
		Vector3(0.5, -1.5, 2.25), Vector3(neg_zero, 1e30, -0.75), Vector3i(-3, 0, 9), Vector4(-0.5, 0.5, 1.5, -2.5),
		Vector4i(1, -1, 0, 2147483647)]
	var q1 := Quaternion(Vector3(1, 2, 3).normalized(), 0.7)
	var q2 := Quaternion(Vector3(-2, 0.5, 1).normalized(), 2.9)
	var interpolated: Array = [Color(0.2, 0.4, 0.6, 0.8), Color(1.5, -0.5, 0.0, 1.0), q1, q2, Basis(q1), Basis(q2),
		Transform2D(0.5, Vector2(2, 3), 0.25, Vector2(-1, 4)), Transform2D(2.0, Vector2(-5, 7)),
		Transform3D(Basis(q1).scaled(Vector3(2, 1, 0.5)), Vector3(1, -2, 3)), Transform3D(Basis(q2), Vector3(0, 4, -1))]
	var others: Array = [null, true, false, "3.5", "abc", &"name", [1, 2], {}, Rect2(1, 2, 3, 4)]
	var x_types := [TYPE_INT, TYPE_FLOAT, TYPE_VECTOR2, TYPE_VECTOR2I, TYPE_VECTOR3, TYPE_VECTOR3I, TYPE_VECTOR4, TYPE_VECTOR4I]
	var from_types := [TYPE_INT, TYPE_FLOAT, TYPE_VECTOR2, TYPE_VECTOR3, TYPE_VECTOR4, TYPE_COLOR, TYPE_QUATERNION,
		TYPE_BASIS, TYPE_TRANSFORM2D, TYPE_TRANSFORM3D]
	var numeric := [TYPE_INT, TYPE_FLOAT]
	var cases: Array = []
	var want: Array = []
	var all: Array = nums + vecs + interpolated + others
	for v: Variant in all:
		var valid: bool = typeof(v) in x_types
		cases.append_array([[0, v], [1, v], [2, v], [3, v], [4, v]])
		want.append(abs(v) if valid else x_error)
		want.append(sign(v) if valid else x_error)
		want.append(floor(v) if valid else x_error)
		want.append(ceil(v) if valid else x_error)
		want.append(round(v) if valid else x_error)
	var steps: Array = [0, 1, -1, 3, 5000000000, 0.0, 0.5, -0.25, 3.7, NAN, INF, Vector2(0.5, 0.0), Vector2i(2, 0),
		Vector3(0.25, -1, 0), Vector3i(0, 3, -2), Vector4(1, 0.5, 0.1, -2), Vector4i(4, 0, -1, 3), "1", null]
	for x: Variant in nums + vecs + [Color(), "2", null]:
		for step: Variant in steps:
			cases.append([5, x, step])
			if not typeof(x) in x_types:
				want.append(x_error)
			elif typeof(x) != typeof(step) and not typeof(x) in numeric:
				want.append(null)
			elif typeof(x) != typeof(step) and not typeof(step) in numeric:
				want.append(step_error)
			else:
				want.append(snapped(x, step))
	var weights: Array = [0.25, 2, true, "0.5", null, -1.5, Vector2(1, 1), 0.0, 1e300, NAN]
	var k := 0
	for from: Variant in all:
		for to: Variant in all:
			var w: Variant = weights[k % weights.size()]
			k += 1
			cases.append([6, from, to, w])
			if not typeof(from) in from_types:
				want.append(from_error)
			elif typeof(to) != typeof(from):
				want.append(null)
			else:
				want.append(lerp(from, to, w))
	var wraps: Array = [0, 7, -7, 3, 5000000000, -5000000000, 2147483647, -2147483648, 10, 0.5, -2.5, 3.7, NAN, INF,
		"1", null, Vector2()]
	for v: Variant in wraps:
		for lo: Variant in wraps:
			for hi: Variant in wraps:
				cases.append([7, v, lo, hi])
				var ok: bool = typeof(v) in numeric and typeof(lo) in numeric and typeof(hi) in numeric
				want.append(wrap(v, lo, hi) if ok else null)
	var extremes: Array = [0, 1, -1, 7, 2.5, -2.5, NAN, neg_zero, 0.0, 5000000000, "1", null, Vector2()]
	for a: Variant in extremes:
		for b: Variant in extremes:
			var ok: bool = typeof(a) in numeric and typeof(b) in numeric
			cases.append_array([[8, a, b], [9, a, b]])
			want.append(max(a, b) if ok else null)
			want.append(min(a, b) if ok else null)
			for c: Variant in extremes:
				var ok3: bool = ok and typeof(c) in numeric
				cases.append_array([[8, a, b, c], [9, a, b, c], [8, c, a, b, a], [9, c, a, b, a]])
				want.append(max(a, b, c) if ok3 else null)
				want.append(min(a, b, c) if ok3 else null)
				want.append(max(c, a, b, a) if ok3 else null)
				want.append(min(c, a, b, a) if ok3 else null)
	# clamp compares any two types the engine's < and > take; of these, the ones of one kind.
	var clamps: Array = [0, 7, -7, 2.5, -0.5, NAN, neg_zero, 5000000000, "a", "b", "c", "", Vector2(1, 2), Vector2(0, 5),
		Vector2(1, -1)]
	var kind := func(v: Variant) -> int: return 0 if typeof(v) in numeric else typeof(v)
	for v: Variant in clamps:
		for lo: Variant in clamps:
			for hi: Variant in clamps:
				cases.append([10, v, lo, hi])
				var ok: bool = kind.call(v) == kind.call(lo) and kind.call(v) == kind.call(hi)
				want.append(clamp(v, lo, hi) if ok else null)
	# typeof, type_string, error_string, rid_from_int64, is_same and the instance lookups, over live,
	# counted and freed objects, shared and copied containers, and values with NaNs.
	var node := Node.new()
	var counted := RefCounted.new()
	var gone := Node.new()
	var gone_id := gone.get_instance_id()
	var freed: Object = gone
	gone.free()
	var shared: Array = [1, 2]
	var dict := {1: 2}
	var bytes := PackedByteArray([1, 2])
	var nan_box := AABB(Vector3(NAN, 0, 1), Vector3(1, 2, 3))
	var nan_basis := Basis(Vector3(NAN, 0, 0), Vector3(0, 1, 0), Vector3(0, 0, 1))
	var identities: Array = all + [node, counted, freed, shared, shared.duplicate(), dict, dict.duplicate(), bytes,
		bytes.duplicate(), PackedFloat32Array([NAN]), nan_box, AABB(nan_box), nan_box.grow(1.0), nan_basis,
		Basis(nan_basis), Projection(Transform3D(nan_basis, Vector3())), Projection(Transform3D(nan_basis, Vector3())),
		Projection.IDENTITY, Transform3D(nan_basis, Vector3(1, 2, 3)), Transform3D(nan_basis, Vector3(1, 2, 3)),
		Transform2D(NAN, Vector2()), Transform2D(NAN, Vector2()), Plane(NAN, 0, 1, 2), Plane(NAN, 0, 1, 2), "name",
		&"name", ^"a/b", ^"a/b", node.get_name, node.get_name, node.ready, rid_from_int64(7), rid_from_int64(7),
		NAN, NAN, Color(NAN, 0, 0), Color(NAN, 0, 0), Vector3i(1, 2, 3), Rect2i(1, 2, 3, 4)]
	for v: Variant in identities:
		cases.append_array([[11, v], [17, v]])
		want.append(typeof(v))
		want.append(is_instance_valid(v))
		for u: Variant in identities:
			cases.append([15, v, u])
			want.append(is_same(v, u))
	for t: int in range(TYPE_MAX) + [1 << 40, (1 << 40) + 9, (1 << 32) + 3]:
		cases.append([12, t])
		want.append(type_string(t))
	for e: int in [-2, -1, 1 << 40, -(1 << 40), (1 << 32) + 7, (1 << 31) + 7] + range(ERR_PRINTER_ON_FIRE + 3):
		cases.append([13, e])
		want.append(error_string(e))
	for n: int in [0, 1, -1, 7, 5000000000, lowest, 9223372036854775807]:
		cases.append([14, n])
		want.append(rid_from_int64(n))
	for id: int in [node.get_instance_id(), counted.get_instance_id(), gone_id, 0, 1, -1, lowest]:
		cases.append_array([[16, id], [18, id]])
		want.append(is_instance_id_valid(id))
		# A missing instance is a null pointer through the ptrcall, which Bag returns as null.
		want.append(instance_from_id(id) if is_instance_id_valid(id) else null)
	# str of every type, one argument and several, over whole and fractional reals of both widths
	# past 10 and below, NaNs and infinities, escapes in Strings, names and paths, empty, nested and
	# self-holding containers, and live, freed and null objects.
	var reals: Array = [0.0, -0.0, 1.0, -2.5, 0.1, 1.0 / 3.0, 12.345678, 123456.789, 1e7, 1.5e8, 3e15,
		1e20, -1e300, 5e-7, 1e-20, NAN, INF, -INF, 9.223372036854775807e18, -9.223372036854775808e18]
	var texts: Array = [null, true, false, 0, -1, lowest, 9223372036854775807, "", "plain",
		"q\"u\\o\tt\ne'\a\b\f\v\r", &"", &"na\"me", ^"", ^"/root/a:b:c", ^"a/b\n", node, counted, freed,
		node.get_name, node.ready, rid_from_int64(-7), Rect2i(1, -2, 3, 4), Vector2i(-1, 2),
		Vector3i(1, 2, 3), Vector4i(1, 2, 3, -4), [], {}, [[]], {1: {}}, [1, "a", &"b", ^"c", null, [2.5]],
		{"k": "v", &"n": ^"p", 1.5: [Vector2(1, 2)], null: {}}, PackedByteArray([0, 255]), PackedInt32Array([-1, 2]),
		PackedInt64Array([lowest]), PackedFloat32Array([0.1, 1.0, NAN, 1e20]), PackedFloat64Array([0.1, 1.0, -INF]),
		PackedStringArray(["a", "b\"c"]), PackedVector2Array([Vector2(0.1, 2)]), PackedVector3Array([Vector3(1, 2, 3.5)]),
		PackedVector4Array([Vector4(1, 2, 3, 0.25)]), PackedColorArray([Color(0.1, 0.123456, 1, 0.5)]), PackedByteArray(),
		Basis(Vector3(1, 2, 3), Vector3(4, 5, 6), Vector3(7, 8, 9.5)), Transform3D(Basis.IDENTITY, Vector3(1.5, 2, 3)),
		Transform2D(0.5, Vector2(3, 4)), Projection.IDENTITY, AABB(Vector3(1, 2, 3), Vector3(0.5, 1e9, 3)),
		Plane(0.6, 0.8, 0, 2.25), Quaternion(0, 0, 0.6, 0.8), Color(0.12345, 1, 0, NAN), Rect2(0.1, 2, 3e10, -4)]
	for x: float in reals:
		texts.append_array([x, Vector2(x, 1.0), Vector3(x, x, x), Vector4(x, 0, 0, x), Plane(x, 0, 0, x),
			Quaternion(x, 0, 0, x), Color(x, x, x, x), PackedFloat32Array([x]), PackedFloat64Array([x])])
	var nested: Array = []
	var inner: Array = nested
	for i: int in 120:
		var next: Array = []
		inner.append(next)
		inner = next
	var held: Array = [1]
	held.append(held)
	var looped := {}
	looped["self"] = looped
	texts.append_array([nested, held, looped])
	for v: Variant in texts:
		cases.append([19, v])
		want.append(str(v))
	cases.append([19, 1, "a", null, [2], 1.5, Vector2(1, 2)])
	want.append(str(1, "a", null, [2], 1.5, Vector2(1, 2)))
	# type_convert of every type to every type and to types out of range, over zeros and values, NaNs,
	# reals past the int range, numeric and color Strings, typed Arrays, every packed array, and live,
	# freed and null objects.
	var turn := Basis(Vector3(0, 1, 0), 0.5)
	var no_object: Object = null
	var converts: Array = all + [0, 1, -7, lowest, 0xff00ff80, 0.0, neg_zero, -2.75, 3e10, -3e10, NAN, INF, true,
		"", "12", "-3.5e2", "0x1f", "red", "#ff000080", "a/b:c", &"", &"7", ^"", ^"a/b", Vector2(-1.5, NAN),
		Vector2i(-3, 4), Vector3(neg_zero, 0, 0), Vector3(1e10, -1e10, 2.5), Vector3i(1, 2, 3),
		Vector4(1.5, -2.5, 3, 4), Vector4i(-1, 0, 2147483647, -2147483648), Vector2i(-2147483648, 0),
		Rect2(1.5, -2, 3, 4), Rect2i(1, -2, 3, 4), Rect2i(), Plane(0, 1, 0, 2), AABB(Vector3(1, 2, 3), Vector3()),
		Quaternion(turn), Quaternion(0, 0, 0, -1), turn, Transform3D(turn, Vector3(1, 2, 3)),
		Transform2D(0.5, Vector2(3, 4)), Transform2D(), Projection.create_perspective(60, 1.5, 0.1, 100),
		Projection(Transform3D(turn, Vector3(1, 2, 3))), Color(0.1, 0.2, 0.3, 0.4), Color(0, 0, 0, 1),
		rid_from_int64(7), node, counted, freed, no_object, node.get_name, node.ready, Callable(), Signal(),
		{1: 2}, {}, [1, 2.5, "3"], [] as Array[int], [1, 2] as Array[int], [], [[1]], PackedByteArray([1, 255]),
		PackedInt32Array([-1, 2]), PackedInt64Array([lowest]), PackedFloat32Array([1.5, NAN, -2.5]),
		PackedFloat64Array([3e10, -0.5]), PackedStringArray(["4", "red", "x"]),
		PackedVector2Array([Vector2(1.5, 2)]), PackedVector3Array([Vector3(1, -2, 3.5)]),
		PackedColorArray([Color(1, 0, 0, 0.5)]), PackedVector4Array([Vector4(1, 2, 3, 4)]), PackedFloat32Array()]
	for v: Variant in converts:
		for t: int in range(TYPE_MAX) + [-1, 100, (1 << 32) + 2, (1 << 32) + TYPE_MAX + 1]:
			# The RID of an Object calls its get_rid, which a freed one cannot answer.
			if t == TYPE_RID and is_same(v, freed):
				continue
			# A Quaternion of a Basis that is not a rotation logs an error.
			if t == TYPE_QUATERNION and typeof(v) in [TYPE_BASIS, TYPE_TRANSFORM3D]:
				var b: Basis = v if typeof(v) == TYPE_BASIS else v.basis
				if not (b.is_conformal() and is_equal_approx(b.determinant(), 1.0)):
					continue
			cases.append([20, v, t])
			want.append(type_convert(v, t))
	# var_to_str of the same values but the ones nested past MAX_RECURSION, and of containers nested
	# to its edge, typed Arrays and Dictionaries, keys of each sortable type and of others, and
	# Strings and names with escapes.
	var edge: Array = []
	inner = edge
	for i: int in 100:
		var next: Array = []
		inner.append(next)
		inner = next
	var typed_ints: Array[int] = [3, -1]
	var typed_nodes: Array[Node] = [null]
	var typed_vectors: Array[Vector2] = [Vector2(0.1, 1)]
	var typed_dict: Dictionary[String, int] = {"b": 2, "a": 1}
	var typed_values: Dictionary[int, Variant] = {2: [], 1: "x"}
	var typed_keys: Dictionary[Variant, Object] = {&"k": null}
	var var_texts: Array = texts.slice(0, texts.size() - 3) + [edge, typed_ints, typed_nodes, typed_vectors,
		typed_dict, typed_values, typed_keys, [] as Array[String], no_object, Callable(), Signal(), rid_from_int64(0),
		{"b": 1, "a": 2, &"c": 3, 2: 0, -3: 0, 1.5: 0, -0.5: 0, null: 0, true: 0, false: 0, "": 0, "ab": 0},
		{Vector2(1, 2): 0, 1: 0}, {NAN: 1}, {0.0: 1, 1: 2}, {"x": {"y": [counted]}},
		"back\\slash \"quote\" new\nline", &"tab\tname", ^"a/b\"c", 0.1, 1.0 / 3.0, 16777217.0, 1e16, 1e15,
		123456789012345.0, -1e-5, 1e-4, 5e-324, 1.7976931348623157e308, -INF, INF, NAN, Vector2(-INF, INF), PackedFloat32Array([-INF]), PackedFloat64Array([0.1, 1.0 / 3.0, 16777217.0]),
		PackedByteArray([0]), PackedByteArray([0, 1]), PackedByteArray([0, 1, 2]), PackedByteArray([251, 255, 191, 62])]
	for v: Variant in var_texts:
		cases.append([21, v])
		want.append(var_to_str(v))
	# str_to_var of what var_to_str wrote for the same values, but Objects, which it would make anew,
	# and of texts for each token, word, constructor and alias, the ones the engine fails to read
	# and those past the depth this side reads included.
	var parse_texts: Array = []
	for v: Variant in var_texts:
		var text: String = var_to_str(v)
		if not text.contains("Object("):
			parse_texts.append(text)
	var many: PackedStringArray = []
	for i: int in 100:
		many.append(str(i - 50))
	parse_texts.append_array(["", "   ", "; only a comment", "1 ; c\n", "  \n\t 42", "-17", "0", "-0",
		"9223372036854775807", "9223372036854775808", "-9223372036854775808", "922337203685477580",
		"1.5", "-0.0", "1e5", "1e+5", "1E-5", "1.5e", "1.5e-3", "2.", ".5", "1.2.3", "12abc", "0x10", "1e+-5",
		"-inf", "inf_neg", "inf", "nan", "true", "false", "null", "nil", "True", "-", "-x", "_a1", "a-b",
		"\"\"", "\"abc\"", "\"a\\tb\\nc\\\\d\\\"e\\q\\b\\f\\r\"", "\"\\u00e9\\U01F600\"",
		"\"\\ud83d\\ude00\"", "\"\\ud83dx\"", "\"\\ude00\"", "\"\\ud83d\\ud83d\"", "\"\\uZZZZ\"", "\"\\u12\"",
		"\"unterminated", "\"a\\", "&\"name\"", "@\"old\"", "&\"\"", "&x", "\"héllo😀\"", "\"multi\nline\"",
		"\"" + "\\t".repeat(300) + "x\"", "\"" + "y".repeat(300) + "\"",
		"#fff", "#fff ", "#ff000080,", "#12345678]", "[#abc]", "#ff00", "#",
		"[]", "[1,]", "[1, [2, [3]]]", "[,1]", "[1 2]", "[1", "{}", "{\"a\": 1, \"a\": 2}", "{\"a\": 1, &\"a\": 2}",
		"{&\"a\": 1, \"a\": 2}", "{1: {2: [3]},}", "{\"a\" 1}", "{\"a\": }", "{1: 2", "[" + ", ".join(many) + "]",
		"[".repeat(250) + "]".repeat(250), "[".repeat(300) + "]".repeat(300), "{\"k\": " + "[".repeat(260) + "]".repeat(260) + "}",
		"Vector2(1, 2)", "Vector2(1,2,)", "Vector2()", "Vector2(1)", "Vector2(1, 2", "Vector2 (1, 2)",
		"Vector2i(3000000000, -1)", "Vector2i(1.9, -1.9)", "Vector2i(3e9, 0)", "Vector3(inf, -inf, nan)",
		"Vector3(inf_neg, 1, 2)", "Vector3(x, 1, 2)", "Vector3i(1, 2, 3)", "Vector4(1, 2, 3, 4)", "Vector4i(1, 2, 3, 4)",
		"Rect2(1, 2, 3, 4)", "Rect2i(1, 2, 3, 4)", "Transform2D(1, 2, 3, 4, 5, 6)", "Matrix32(1, 2, 3, 4, 5, 6)",
		"Plane(1, 2, 3, 4)", "Quat(1, 2, 3, 4)", "Quaternion(0, 0, 0, 1)", "AABB(1, 2, 3, 4, 5, 6)",
		"Rect3(1, 2, 3, 4, 5, 6)", "Basis(1, 2, 3, 4, 5, 6, 7, 8, 9)", "Matrix3(1, 2, 3, 4, 5, 6, 7, 8, 9)",
		"Transform3D(1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12)", "Transform(1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12)",
		"Projection(1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16)", "Color(0.1, 0.2, 0.3, 0.4)",
		"Color(1, 2, 3)", "Color(1, 0.5, 0, 1)", "NodePath(\"a/b:c\")", "NodePath(\"\")", "NodePath(1)",
		"RID()", "RID(7)", "RID(7.5)", "RID(-1)", "Signal()", "Callable()", "Signal(1)", "Callable(",
		"PackedByteArray()", "PackedByteArray(1, 255, 256, -1)", "PackedByteArray(1.5, 2)", "PackedByteArray(inf_neg)",
		"PackedByteArray(\"AAEC\")", "PackedByteArray(\"AAE=\")", "PackedByteArray(\"AA==\")", "PackedByteArray(\"AA\")",
		"PackedByteArray(\" AAEC\")", "PackedByteArray(\"AAEC  \")", "PackedByteArray(\"AA\\r\\nEC\")",
		"PackedByteArray(\"AA\\nEC\")", "PackedByteArray(\"\")", "PackedByteArray(\"A===\")", "PackedByteArray(\"AA=A\")",
		"PackedByteArray(\"+/+/\")", "PackedByteArray(\"AAEC\", 1)", "PackedByteArray(1,)", "PoolByteArray(1)",
		"ByteArray(2, 3)", "PackedByteArray(x)", "PackedInt32Array(1, -2, 3000000000)", "PackedIntArray()",
		"PoolIntArray(1)", "IntArray(2)", "PackedInt32Array(" + ", ".join(many) + ")",
		"PackedInt64Array(9223372036854775807, 1.5e30, -2.5)", "PackedFloat32Array(1.5, inf, 2)",
		"PackedRealArray(1)", "PoolRealArray(2)", "FloatArray(3)", "PackedFloat64Array(0.1, -inf, 7)",
		"PackedStringArray()", "PackedStringArray(\"a\", \"b\",)", "PackedStringArray(\"a\" \"b\")",
		"PackedStringArray(\"a\", 1)", "PoolStringArray(\"x\")", "StringArray(\"\\n\")",
		"PackedVector2Array(1, 2, 3)", "PackedVector3Array(1, 2, 3, 4, 5, 6)", "PackedVector4Array(1, 2, 3, 4)",
		"PackedColorArray(1, 0, 0, 1)", "Vector2Array(1, 2)", "PoolVector2Array()", "Vector3Array(1, 2, 3)",
		"PoolVector3Array(1, 2, 3)", "Vector4Array(1, 2, 3, 4, 5)", "PoolVector4Array()", "ColorArray(1, 1, 1, 1)",
		"PoolColorArray(0, 0, 0, 0)", "Array[int]([1])", "Unknown(1)", "1 2", "[1] junk", "\"a\" \"b\"", ")",
		"1" + "\uFFFD" + "2", "[1" + "\uFFFD" + "]", "[\"a\"" + "\uFFFD" + "]", "\uFFFD" + "1"])
	for text: String in parse_texts:
		cases.append([22, text])
		want.append(str_to_var(text))
	# hash of the same values but the ones nested past MAX_RECURSION, of signed zeros, NaNs and NaN
	# payloads in every real type, of each packed array empty and of byte arrays around the 4-byte
	# block, of Strings with a 0, custom Callables and Signals, of math types inside containers, and
	# of NodePaths made fresh from text on each side, whose hash is not cached yet.
	var nan_payload: float = PackedByteArray([1, 0, 192, 127]).decode_float(0)
	var nan_payload64: float = PackedByteArray([1, 0, 0, 0, 0, 0, 248, 255]).decode_double(0)
	var hashes: Array = converts + var_texts + [neg_zero, -NAN, nan_payload, nan_payload64,
		Vector2(neg_zero, NAN), Vector2(nan_payload, -NAN), Vector3(neg_zero, NAN, 1), Vector4(NAN, neg_zero, 0, 1),
		Rect2(neg_zero, NAN, 1, 2), Plane(neg_zero, NAN, 0, 1), Quaternion(NAN, neg_zero, 0, 1),
		Color(NAN, neg_zero, 0, 1), Color(nan_payload, 0, 0, 0),
		Transform2D(Vector2(NAN, neg_zero), Vector2(1, 2), Vector2(3, 4)),
		Basis(Vector3(neg_zero, NAN, 1), Vector3(2, 3, 4), Vector3(5, 6, 7)),
		Transform3D(Basis(Vector3(1, 2, 3), Vector3(4, 5, 6), Vector3(7, 8, 9)), Vector3(neg_zero, NAN, 10)),
		AABB(Vector3(NAN, neg_zero, 1), Vector3(2, 3, 4)),
		Projection(Vector4(1, 2, 3, 4), Vector4(5, 6, 7, 8), Vector4(9, 10, 11, 12), Vector4(neg_zero, NAN, 15, 16)),
		Vector2i(-1, 1), Vector3i(-2147483648, 2147483647, 0), Rect2i(-1, -2, -3, -4),
		PackedByteArray(), PackedInt32Array(), PackedInt64Array(), PackedFloat32Array(), PackedFloat64Array(),
		PackedStringArray(), PackedVector2Array(), PackedVector3Array(), PackedColorArray(), PackedVector4Array(),
		PackedInt32Array([1, -2, 3]), PackedInt64Array([lowest, -1, 0]),
		PackedFloat32Array([neg_zero, NAN, -NAN, nan_payload]), PackedFloat64Array([neg_zero, NAN, nan_payload64]),
		PackedVector2Array([Vector2(neg_zero, NAN), Vector2(1, 2)]), PackedVector3Array([Vector3(neg_zero, 0, NAN)]),
		PackedColorArray([Color(neg_zero, NAN, 0, 1)]), PackedVector4Array([Vector4(neg_zero, NAN, 1, 2)]),
		"a" + "\uFFFD" + "b", "\uFFFD", "é€😀", &"name", &"",
		PackedStringArray(["", "é", "a" + "\uFFFD" + "b"]),
		func() -> int: return 1, node.get_name.bind(1), Callable(node, &"missing"), Signal(node, &"custom"),
		Signal(counted, &"x"), [Vector2(1, 2), {Color(0.5, 0, 0, 1): PackedByteArray([1])}, ^"a/b:c", node.ready],
		{Vector3i(1, 2, 3): [Transform2D(), PackedVector3Array([Vector3(1, 2, 3)])], &"k": Rect2(1, 2, 3, 4)}]
	for n: int in 10:
		var block := PackedByteArray()
		for i: int in n:
			block.append((i * 37 + 200) & 255)
		hashes.append(block)
	for v: Variant in hashes:
		cases.append([23, v])
		want.append(hash(v))
	for text: String in ["", "a", "a/b", "/root/x", "a/b:c", ":c:d", "../x", ".", "/", "é/ü:ñ", "a/b/c:d:e"]:
		cases.append([23, text, true])
		want.append(hash(NodePath(text)))
	# var_to_bytes and var_to_bytes_with_objects of the hashed values, of ints and floats on each
	# side of the 32-bit limits, of null and live Objects, of NodePaths, and of containers typed with
	# a builtin type, a class and a script.
	var none: Object = null
	var byte_ints: Array[int] = [1, 2]
	var byte_nodes: Array[Node] = [null]
	var typed_scripted := Array([], TYPE_OBJECT, &"RefCounted", load("res://render_verdict.gd"))
	var byte_dict: Dictionary[StringName, Vector2] = {&"a": Vector2(1, 2)}
	var class_dict: Dictionary[int, Node] = {1: null}
	var encoded: Array = hashes + [2147483647, 2147483648, -2147483648, -2147483649, lowest, 0.5, 0.1,
		1e40, -1e-50, INF, -INF, none, node, [none, node], ^"", ^"/root/a:b:c", ^"../x", ^"é/ü:ñ",
		byte_ints, byte_nodes, typed_scripted, byte_dict, class_dict, [byte_ints, {byte_ints: byte_dict}],
		RID(), Signal(), Callable(), PackedStringArray(["abc", "abcd", "é😀"]), PackedByteArray([1, 2, 3, 4, 5])]
	for v: Variant in encoded:
		cases.append([24, v])
		want.append(var_to_bytes(v))
		cases.append([24, v, true])
		want.append(var_to_bytes_with_objects(v))
		# The same values back from bytes, but for live Objects, which decode to new ones: the bytes
		# without objects through both decoders, and the bytes with objects through their own.
		if not _holds_object(v):
			cases.append([25, var_to_bytes(v)])
			want.append(bytes_to_var(var_to_bytes(v)))
			cases.append([25, var_to_bytes(v), true])
			want.append(bytes_to_var_with_objects(var_to_bytes(v)))
			cases.append([25, var_to_bytes_with_objects(v), true])
			want.append(bytes_to_var_with_objects(var_to_bytes_with_objects(v)))
	# Buffers the encoders never write: text after a byte order mark, an int element of an
	# Array[float], which the engine converts, and bytes after the value, which it ignores.
	for raw: PackedByteArray in [PackedByteArray([4, 0, 0, 0, 6, 0, 0, 0, 0xef, 0xbb, 0xbf, 97, 98, 99, 0, 0]),
			PackedByteArray([28, 0, 1, 0, 3, 0, 0, 0, 1, 0, 0, 0, 2, 0, 0, 0, 5, 0, 0, 0]),
			PackedByteArray([2, 0, 0, 0, 7, 0, 0, 0, 9, 9])]:
		cases.append([25, raw])
		want.append(bytes_to_var(raw))
	# Indexed reads and writes, booleanize, can_convert and has_member, each compared in Odin with the
	# engine's own entry point: every indexed type at indices in range, past each end and counted
	# from the end, and writes of a value of the element's type, a number of the other kind, a
	# value of the wrong type and an empty String.
	var indexed: Array = [Vector2(1.5, -2), Vector2i(3, -4), Vector3(1, 2, 3), Vector3i(-1, 0, 7),
		Vector4(1, 2, 3, NAN), Vector4i(5, 6, 7, 8), Quaternion(0.5, 0.5, 0.5, 0.5), Color(0.25, 0.5, 1, 0.75),
		Transform2D(0.5, Vector2(3, 4)), Basis(Vector3(1, 2, 3), Vector3(4, 5, 6), Vector3(7, 8, 9)),
		Projection(Vector4(1, 2, 3, 4), Vector4(5, 6, 7, 8), Vector4(9, 10, 11, 12), Vector4(13, 14, 15, 16)),
		"héllo", "", [1, "two", 3.5, [4]], [], {0: "zero", 2: 2.5, -1: "neg", "k": 1}, {},
		PackedByteArray([1, 255, 7]), PackedInt32Array([-5, 9]), PackedInt64Array([1 << 40, -3]),
		PackedFloat32Array([0.5, -1.25]), PackedFloat64Array([0.1, 1e300]), PackedStringArray(["a", "bé", ""]),
		PackedVector2Array([Vector2(1, 2), Vector2(3, 4)]), PackedVector3Array([Vector3(1, 2, 3)]),
		PackedColorArray([Color(0.1, 0.2, 0.3, 0.4)]), PackedVector4Array([Vector4(1, 2, 3, 4), Vector4()]),
		PackedByteArray(), null, true, 7, 2.5, Rect2(1, 2, 3, 4), Plane(0, 1, 0, 2), AABB(), Transform3D(),
		&"name", ^"a/b", RID()]
	var writes: Array = [3, 2.75, -1e10, "x", "", "longer", Vector2(9, 8), Vector3(9, 8, 7), Vector4(9, 8, 7, 6),
		Color(1, 0, 0, 1), null, [1]]
	for v: Variant in indexed:
		for i: int in [0, 1, 2, 3, 4, 5, -1, -2, -3, -4, -5, -6, 1 << 40]:
			cases.append([26, v, i])
			want.append(true)
		for i: int in [0, 2, -1, -4, 9]:
			for x: Variant in writes:
				cases.append([27, v, i, x])
				want.append(true)
	for v: Variant in indexed + [0, 0.0, -0.0, NAN, false, Vector2(), Color(0, 0, 0, 0), Quaternion(), Basis(),
			Transform2D(), Projection(), Projection.ZERO, &"", ^"", PackedVector2Array(), [null], {null: null}, node,
			none, Callable(), Signal()]:
		cases.append([28, v])
		want.append(true)
	cases.append([29])
	want.append(true)
	# Named reads and writes, against the engine's get_named and set_named: every member of every
	# builtin type with members, Colors whose hue, saturation and bytes take each branch, Dictionaries
	# keyed by String and StringName, and names that are no member and no method. Writes take each
	# number kind, values out of range, NaN and values of each member type.
	var named: Array = [Vector2(1.5, -2), Vector2i(3, -4), Vector3(1, 2, 3), Vector3i(-1, 0, 7), Vector4(1, 2, 3, NAN),
		Vector4i(5, 6, 7, 8), Rect2(1, 2, 3, 4), Rect2i(1, 2, 3, 4), AABB(Vector3(1, 2, 3), Vector3(4, 5, 6)),
		Transform2D(0.5, Vector2(3, 4)), Plane(0, 1, 0, 2), Quaternion(0.5, 0.5, 0.5, 0.5),
		Basis(Vector3(1, 2, 3), Vector3(4, 5, 6), Vector3(7, 8, 9)),
		Transform3D(Basis(Vector3(1, 2, 3), Vector3(4, 5, 6), Vector3(7, 8, 9)), Vector3(10, 11, 12)),
		Projection(Vector4(1, 2, 3, 4), Vector4(5, 6, 7, 8), Vector4(9, 10, 11, 12), Vector4(13, 14, 15, 16)),
		Color(0.25, 0.5, 1, 0.75), Color(0.5, 0.5, 0.5), Color(0, 0, 0), Color(1, 0, 0.5), Color(0.2, 0.9, 0.1),
		Color(2, -1, 0.3, 1.5), Color(NAN, 0.5, 0.25), Color(0.1, 0.2, 0.3, -0.0),
		{"x": 1, &"y": 2.5, 3: "three"}, {}, "text", 7, null]
	var names: Array = [&"x", &"y", &"z", &"w", &"d", &"position", &"size", &"end", &"origin", &"normal", &"basis",
		&"r", &"g", &"b", &"a", &"r8", &"g8", &"b8", &"a8", &"h", &"s", &"v", &"ok_hsl_h", &"ok_hsl_s",
		&"ok_hsl_l", &"", &"X", &"nope"]
	var named_writes: Array = [3, 2.75, -1e10, 300, -5, NAN, 1e40, Vector2(9, 8), Vector2i(9, 8), Vector3(9, 8, 7),
		Vector4(9, 8, 7, 6), Basis(Vector3(1, 0, 0), Vector3(0, 2, 0), Vector3(0, 0, 3)), "x", null]
	for v: Variant in named:
		for n: StringName in names:
			cases.append([30, v, n])
			want.append(true)
			for x: Variant in named_writes:
				cases.append([31, v, n, x])
				want.append(true)
	for n: StringName in [&"name", &"nope", &"x"]:
		cases.append([30, node, n])
		want.append(true)
	# has_key and duplicate, against the engine's: Dictionaries keyed by String, StringName and
	# numbers, typed ones with valid keys only, an Object, and types that are not keyed; then copies
	# of each type, shallow and deep, with nested containers the shallow copy must share.
	var keyed_dict: Dictionary[String, int] = {"a": 1, "b": 2}
	var copied_ints: Array[int] = [1, 2, 3]
	var shared_inner: Array = [1, [2, 3]]
	var keyed: Array = [{"x": 1, &"y": 2.5, 3: "three", 4.0: null}, {}, keyed_dict, node, null, 7, "x", [1, 2],
		Vector2(1, 2), PackedStringArray(["x"])]
	for v: Variant in keyed:
		for key: Variant in ["x", &"x", &"y", "y", 3, 3.0, 4, "a", &"a", "zz", null]:
			if v is Dictionary and (v as Dictionary).is_typed_key() and not (key is String or key is StringName):
				continue
			cases.append([32, v, key])
			want.append(true)
	var copied: Array = [null, true, 7, 2.5, "text", &"name", Vector2(1, 2), Vector3i(1, 2, 3), Color(0.1, 0.2, 0.3),
		Transform3D(), Projection(), NodePath("a/b:c"), RID(), node, Callable(), Signal(),
		{"x": shared_inner, &"y": {"z": shared_inner}, 3: [4]}, {}, keyed_dict, [shared_inner, {"k": shared_inner}, 5, "s"], [], copied_ints,
		[[[1]], [[2]]], PackedByteArray([1, 2]), PackedInt32Array([3]), PackedStringArray(["a", "b"]),
		PackedVector3Array([Vector3(1, 2, 3)]), PackedColorArray([Color(1, 0, 0)])]
	for v: Variant in copied:
		for deep: bool in [false, true]:
			cases.append([33, v, deep])
			want.append(true)
	# Every operator on each pair of scalars, against the engine's Variant::evaluate: ints at the
	# edges of the range, of each sign and zero, floats with NaN, infinities and a negative zero, and
	# a few other types whose pairs the engine answers.
	var operands: Array = [null, true, false, 0, 1, -1, 2, 7, -7, 63, 64, 9223372036854775807, -9223372036854775807 - 1,
		0.0, -0.0, 2.5, -2.5, 0.5, 1e300, INF, -INF, NAN, "ab", Vector2(1, 2), [1, 2]]
	for a: Variant in operands:
		for b: Variant in operands:
			cases.append([34, a, b])
			want.append(true)
	# Vectors of each type, with zero, negative zero, NaN, infinite and wrapping components, against
	# each other and against scalars on either side. The scalars leave out the ints that truncate to
	# an i32 zero, whose division traps in both engines.
	var vectors: Array = [Vector2(1, 2), Vector2(0, -0.0), Vector2(NAN, 1), Vector2(1, INF), Vector2i(3, -7),
		Vector2i(0, 2), Vector2i(2147483647, -2147483648), Vector2i(-1, 1), Vector3(1, 2, 3), Vector3(1, 2, -3),
		Vector3i(4, -5, 6), Vector3i(4, 0, 6), Vector4(1, 2, 3, 4), Vector4(1, NAN, 3, 4), Vector4i(1, 2, 3, 4),
		Vector4i(-1, -1, -1, -1)]
	var scalars: Array = [null, true, 0, 1, -1, 2, 7, -7, 4294967298, 0.0, -0.0, 2.5, -2.5, 0.5, 1e300, INF, NAN, "ab", [1, 2]]
	for a: Variant in vectors:
		for b: Variant in vectors:
			cases.append([34, a, b])
			want.append(true)
		for s: Variant in scalars:
			cases.append([34, a, s])
			want.append(true)
			cases.append([34, s, a])
			want.append(true)
	# Strings and StringNames, empty, sharing prefixes and outside the BMP, against each other and
	# against null, scalars, a vector, the containers `in` looks into and an Object on either side.
	var strings: Array = ["", "ab", "abc", "b", "ba", "é😀b", &"", &"ab", &"b", &"abc"]
	var text_operands: Array = [null, true, 7, 2.5, Vector2(1, 2), [1, "ab", &"b"], [], {"ab": 1, &"b": 2},
		PackedStringArray(["ab", "é😀b"]), node]
	for a: Variant in strings:
		for b: Variant in strings:
			cases.append([34, a, b])
			want.append(true)
		for o: Variant in text_operands:
			cases.append([34, a, o])
			want.append(true)
			cases.append([34, o, a])
			want.append(true)
	var got: Array = b2.variant_utilities(cases)
	held.clear()
	looped.clear()
	node.free()
	if got.size() != want.size():
		print("FAIL: Bag.variant_utilities gave %d values, not %d" % [got.size(), want.size()])
		return 1
	for i: int in want.size():
		var typed: bool = typeof(want[i]) != TYPE_ARRAY or got[i].is_same_typed(want[i])
		if not typed or not _same_variant(got[i], want[i]):
			print("FAIL: Bag.variant_utilities of %s gave %s (%s), not %s (%s)" % [str(cases[i]), str(got[i]),
				type_string(typeof(got[i])), str(want[i]), type_string(typeof(want[i]))])
			return 1
	return 0


# Whether `v` holds an Object other than null, also inside an Array or Dictionary.
func _holds_object(v: Variant) -> bool:
	if typeof(v) == TYPE_OBJECT:
		return v != null
	if typeof(v) == TYPE_ARRAY:
		return v.any(_holds_object)
	if typeof(v) == TYPE_DICTIONARY:
		return v.keys().any(_holds_object) or v.values().any(_holds_object)
	return false


# Whether `a` and `b` are the same type and value, bit for bit, except that any two NaNs, also in a
# vector, Color or Quaternion, are the same.
func _same_variant(a: Variant, b: Variant) -> bool:
	if typeof(a) != typeof(b):
		return false
	if typeof(a) == TYPE_OBJECT:
		return is_same(a, b)
	if typeof(a) in [TYPE_CALLABLE, TYPE_SIGNAL, TYPE_RID]:
		return a == b
	var n: int = {TYPE_VECTOR2: 2, TYPE_VECTOR3: 3, TYPE_VECTOR4: 4, TYPE_COLOR: 4, TYPE_QUATERNION: 4}.get(typeof(a), 0)
	if typeof(a) == TYPE_FLOAT:
		return (is_nan(a) and is_nan(b)) or var_to_bytes(a) == var_to_bytes(b)
	for i: int in n:
		if not _same_variant(float(a[i]), float(b[i])):
			return false
	return n > 0 or var_to_bytes(a) == var_to_bytes(b)


# The PackedByteArray decodes, from Bag.replaced_decodes, against the engine's methods called from
# GDScript at every offset from one before the first byte to one past the last: of an empty array,
# of 23 mixed bytes, and of every 16-bit pattern in turn, which covers every half float. Returns 1
# on a mismatch.
func _check_replaced_decodes(b2: Bag) -> int:
	var mixed: PackedByteArray = []
	for i: int in 23:
		mixed.append((i * 151 + 77) & 0xff)
	var halves: PackedByteArray = []
	halves.resize(2 * 65536)
	for h: int in 65536:
		halves.encode_u16(2 * h, h)
	for bytes: PackedByteArray in [PackedByteArray(), mixed, halves]:
		var want: PackedInt64Array = []
		var bits: PackedByteArray = []
		bits.resize(8)
		for at: int in range(-1, bytes.size() + 1):
			want.append(bytes.decode_u8(at))
			want.append(bytes.decode_s8(at))
			want.append(bytes.decode_u16(at))
			want.append(bytes.decode_s16(at))
			want.append(bytes.decode_u32(at))
			want.append(bytes.decode_s32(at))
			want.append(bytes.decode_u64(at))
			want.append(bytes.decode_s64(at))
			for f: float in [bytes.decode_half(at), bytes.decode_float(at), bytes.decode_double(at)]:
				bits.encode_double(0, f)
				want.append(bits.decode_s64(0))
		var got: PackedInt64Array = b2.replaced_decodes(bytes)
		if got.size() != want.size():
			print("FAIL: Bag.replaced_decodes gave %d values, not %d" % [got.size(), want.size()])
			return 1
		for i: int in want.size():
			if got[i] != want[i]:
				print("FAIL: Bag.replaced_decodes of %d bytes at offset %d, read %d, gave %d, not %d" % [bytes.size(), i / 11 - 1, i % 11, got[i], want[i]])
				return 1
	return 0


# The PackedByteArray encodes, from Bag.replaced_encodes, against the engine's methods called from
# GDScript. Nine bytes take one integer and one float at every pair of offsets with one of the two
# at the start and the other from one before the first byte to one past the last, so each encode
# meets shared and unshared storage in and out of range. Then offsets 0 and 1 take integers of
# every width's limits and the floats: every half float, values a half float cannot hold, and
# NaNs. Returns 1 on a mismatch.
func _check_replaced_encodes(b2: Bag) -> int:
	var bytes: PackedByteArray = []
	for i: int in 9:
		bytes.append((i * 151 + 77) & 0xff)
	for k: int in range(-1, bytes.size() + 1):
		if _check_encodes_case(b2, bytes, [-0x0123456789abcdef], [-1.5], 0, k) != 0:
			return 1
		if _check_encodes_case(b2, bytes, [-0x0123456789abcdef], [-1.5], k, 0) != 0:
			return 1
	var ints: PackedInt64Array = [0, 1, -1, 0x7f, 0x80, 0xff, 0x100, 0x7fff, 0x8000, 0xffff, 0x10000,
			0x7fffffff, 0x80000000, 0xffffffff, 0x100000000, 0x7fffffffffffffff, -0x7fffffffffffffff - 1, 0x0123456789abcdef]
	var halves: PackedByteArray = []
	halves.resize(2 * 65536)
	var floats: PackedFloat64Array = [-0.0, 1e-5, -1e-5, 3.0517578125e-05, 3.05175818e-05, 6.103515625e-05,
			1.0000001, 1.00097, 1.00098, -2.9999, 65504.0, 65519.99, 65535.99, 65536.0, -65536.0, 1e9, 1e39, -1e39,
			1e-39, 1e-46, 1e308, 5e-324, PI, -TAU, INF, -INF, NAN, -NAN]
	for h: int in 65536:
		halves.encode_u16(2 * h, h)
		floats.append(halves.decode_half(2 * h))
	return _check_encodes_case(b2, bytes, ints, floats, 0, 1)


# The 4-byte words after the header of each type the bindings decode and encode themselves, as
# godot/packed.odin's CODEC_WORDS has them; a set 64-bit flag doubles them for an int, a float and
# the real_t math types.
const VAR_WORDS: Dictionary[int, int] = {
	TYPE_NIL: 0, TYPE_BOOL: 1, TYPE_INT: 1, TYPE_FLOAT: 1, TYPE_VECTOR2: 2, TYPE_VECTOR2I: 2,
	TYPE_RECT2: 4, TYPE_RECT2I: 4, TYPE_VECTOR3: 3, TYPE_VECTOR3I: 3, TYPE_TRANSFORM2D: 6,
	TYPE_VECTOR4: 4, TYPE_VECTOR4I: 4, TYPE_PLANE: 4, TYPE_QUATERNION: 4, TYPE_AABB: 6,
	TYPE_BASIS: 9, TYPE_TRANSFORM3D: 12, TYPE_PROJECTION: 16, TYPE_COLOR: 4, TYPE_RID: 2,
}


# The CRC-32 of `bytes`, as zlib's crc32 gives it, for building GZip headers with a header CRC.
func _crc32(bytes: PackedByteArray) -> int:
	var c: int = 0xffffffff
	for x: int in bytes:
		c ^= x
		for k: int in 8:
			c = (c >> 1) ^ (0xedb88320 if (c & 1) != 0 else 0)
	return c ^ 0xffffffff


# GZip stream `gz` with an extra field, a name, a comment and, when `crc`, a header CRC (wrong
# when `bad`) put into its header.
func _gzip_with_header(gz: PackedByteArray, crc: bool, bad: bool) -> PackedByteArray:
	var out: PackedByteArray = gz.slice(0, 10)
	out[3] = 4 | 8 | 16 | (2 if crc else 0)
	out.append_array(PackedByteArray([3, 0, 7, 8, 9]))
	out.append_array("name.txt".to_utf8_buffer())
	out.append(0)
	out.append_array("a comment".to_utf8_buffer())
	out.append(0)
	if crc:
		var c: int = _crc32(out) ^ (1 if bad else 0)
		out.append_array(PackedByteArray([c & 0xff, (c >> 8) & 0xff]))
	out.append_array(gz.slice(10))
	return out


# PackedByteArray.decompress and decompress_dynamic, from Bag.replaced_decompress, against the
# engine's: FastLZ, Deflate and GZip data of several sizes and kinds, buffers too small, exact
# and too large, and the same data truncated, with bytes changed and with bytes after it. FastLZ
# buffers under 16 bytes only where the engine writes every byte it returns.
func _check_replaced_decompress(b2: Bag) -> int:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 20261127
	var payloads: Array[PackedByteArray] = []
	for n: int in [1, 5, 15, 16, 17, 100, 5000]:
		var random: PackedByteArray = []
		for i: int in n:
			random.append(rng.randi() & 0xff)
		payloads.append(random)
	var words: PackedStringArray = ["alpha", "beta", "gamma", "delta", "epsilon", "\n", " "]
	for n: int in [300, 20000, 200000]:
		var text: String = ""
		while text.length() < n:
			text += words[rng.randi() % words.size()]
		payloads.append(text.to_utf8_buffer())
	var runs: PackedByteArray = []
	for i: int in 70000:
		runs.append((i / 97) & 0xff if i % 3 != 0 else 0)
	payloads.append(runs)
	# Only a library built with -debug counts them.
	var counted: bool = OS.is_debug_build()
	var checked: int = 0
	for payload: PackedByteArray in payloads:
		var n: int = payload.size()
		for mode: int in [FileAccess.COMPRESSION_FASTLZ, FileAccess.COMPRESSION_DEFLATE, FileAccess.COMPRESSION_GZIP]:
			var packed: PackedByteArray = payload.compress(mode)
			var inputs: Array[PackedByteArray] = [packed, packed.slice(0, packed.size() - 1), packed.slice(0, packed.size() / 2), packed + PackedByteArray([1, 2, 3])]
			for k: int in 4:
				var changed: PackedByteArray = packed.duplicate()
				changed[rng.randi() % changed.size()] ^= 1 << (rng.randi() % 8)
				inputs.append(changed)
			if mode == FileAccess.COMPRESSION_GZIP:
				inputs.append_array([_gzip_with_header(packed, false, false), _gzip_with_header(packed, true, false), _gzip_with_header(packed, true, true)])
			for i: int in inputs.size():
				var bytes: PackedByteArray = inputs[i]
				var sizes: Array[int] = [n, n + 1, n * 2 + 20, 16, maxi(n - 1, 16), 1, maxi(n - 1, 1)]
				for size: int in sizes:
					if (mode == FileAccess.COMPRESSION_FASTLZ and size < 16
							and not (i == 0 and n <= 16 and size <= n)):
						continue
					var want: PackedByteArray = bytes.decompress(size, mode)
					var before: int = Bag.decompressed_in_house()
					var got: PackedByteArray = b2.replaced_decompress(bytes, size, mode, false)
					checked += int(not want.is_empty())
					if counted and i == 0 and size >= n and Bag.decompressed_in_house() != before + 1:
						print("FAIL: Bag.replaced_decompress of %d bytes in mode %d into %d fell back to the engine" % [n, mode, size])
						return 1
					if got != want:
						print("FAIL: Bag.replaced_decompress of input %d of %d bytes in mode %d into %d gave %d bytes, not %d" % [i, n, mode, size, got.size(), want.size()])
						return 1
				if mode == FileAccess.COMPRESSION_FASTLZ:
					continue
				for limit: int in [-1, n, n - 1, 0]:
					# The engine's decompress_dynamic never returns for bytes after the stream;
					# the in-house one gives the stream's data.
					if i == 3 and limit != -1 and limit != n:
						continue
					var want: PackedByteArray = payload if i == 3 else bytes.decompress_dynamic(limit, mode)
					var before: int = Bag.decompressed_in_house()
					var got: PackedByteArray = b2.replaced_decompress(bytes, limit, mode, true)
					checked += int(not want.is_empty())
					if counted and (i == 0 or i == 3) and (limit == -1 or limit == n) and Bag.decompressed_in_house() != before + 1:
						print("FAIL: Bag.replaced_decompress dynamic of %d bytes in mode %d up to %d fell back to the engine" % [n, mode, limit])
						return 1
					if got != want:
						print("FAIL: Bag.replaced_decompress dynamic of input %d of %d bytes in mode %d up to %d gave %d bytes, not %d" % [i, n, mode, limit, got.size(), want.size()])
						return 1
	if checked < 300:
		print("FAIL: Bag.replaced_decompress decoded only %d inputs" % checked)
		return 1
	return 0


# The variant decodes, from Bag.replaced_var_decodes, against the engine's decode_var,
# decode_var_size and has_encoded_var called from GDScript. Each type of VAR_WORDS, and the String
# and an invalid type, takes a header with the 64-bit flag clear, set, and set among other high
# bits, then seeded random bytes, cut to lengths short of, at and past both payload sizes, read
# from one byte in. Then the engine's own encodings of _var_values, and offsets out of range.
# Returns 1 on a mismatch.
func _check_replaced_var_decodes(b2: Bag) -> int:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 20261126
	var cases: Array[PackedByteArray] = []
	var types: Array[int] = VAR_WORDS.keys()
	types.append_array([TYPE_STRING, TYPE_MAX])
	for t: int in types:
		var words: int = VAR_WORDS.get(t, 4)
		for flags: int in [0, 1 << 16, 0x7f7f0000]:
			var full: PackedByteArray = [rng.randi() & 0xff, 0, 0, 0, 0]
			full.encode_u32(1, t | flags)
			for i: int in 72:
				full.append(rng.randi() & 0xff)
			for n: int in [3, 4, 4 + words * 4 - 1, 4 + words * 4, 4 + words * 8 - 1, 4 + words * 8, 72]:
				cases.append(full.slice(0, 1 + maxi(n, 0)))
	for v: Variant in _var_values():
		var one: PackedByteArray = [7]
		one.append_array(var_to_bytes(v))
		cases.append(one)
	var none: PackedByteArray = []
	for bytes: PackedByteArray in cases + [none]:
		var offsets: PackedInt64Array = [1, -1, bytes.size() - 3, bytes.size()]
		var want: PackedByteArray = []
		for at: int in offsets:
			want.append_array(var_to_bytes(bytes.decode_var(at)))
			want.append_array(var_to_bytes(bytes.decode_var_size(at)))
			want.append_array(var_to_bytes(bytes.has_encoded_var(at)))
		var got: PackedByteArray = b2.replaced_var_decodes(bytes, offsets)
		if got != want:
			print("FAIL: Bag.replaced_var_decodes of %s gave %s, not %s" % [bytes.hex_encode(), got.hex_encode(), want.hex_encode()])
			return 1
	return 0


# The variant encodes, from Bag.replaced_var_encodes, against the engine's encode_var called from
# GDScript: each of _var_values into 40 bytes, at the start and then at every offset from one
# before the first byte to one past the last, and the other way round, so each meets shared and
# unshared storage in and out of range, then into an empty array. Returns 1 on a mismatch.
func _check_replaced_var_encodes(b2: Bag) -> int:
	var values: Array = _var_values()
	var bytes: PackedByteArray = []
	for i: int in 40:
		bytes.append((i * 151 + 77) & 0xff)
	var pairs: Array[Vector2i] = [Vector2i(0, 0)]
	for k: int in range(-1, bytes.size() + 1):
		pairs.append_array([Vector2i(0, k), Vector2i(k, 0)])
	var empty: Array[Vector2i] = [Vector2i(0, 1)]
	if _check_var_encodes_case(b2, bytes, values, pairs) != 0:
		return 1
	return _check_var_encodes_case(b2, PackedByteArray(), values, empty)


# Bag.replaced_var_encodes against the engine's encode_var of each of `values` at each pair of
# `pairs` in turn, on copies of `bytes`, which must come back unchanged itself.
func _check_var_encodes_case(b2: Bag, bytes: PackedByteArray, values: Array, pairs: Array[Vector2i]) -> int:
	var before: PackedByteArray = bytes.duplicate()
	for p: Vector2i in pairs:
		var want: PackedByteArray = []
		for v: Variant in values:
			var c: PackedByteArray = bytes.duplicate()
			var r1: int = c.encode_var(p.x, v)
			var r2: int = c.encode_var(p.y, v)
			want.append_array(c)
			want.append_array(var_to_bytes(r1))
			want.append_array(var_to_bytes(r2))
		var got: PackedByteArray = b2.replaced_var_encodes(bytes, values, p.x, p.y)
		if got != want or bytes != before:
			print("FAIL: Bag.replaced_var_encodes at %d then %d gave %s, not %s" % [p.x, p.y, got.hex_encode(), want.hex_encode()])
			return 1
	return 0


# The byte reinterprets, from Bag.replaced_recasts, against the engine's to_*_array called from
# GDScript, of random bytes of every size from 0 to 72, so each element size meets sizes it divides
# and sizes it does not. Returns 1 on a mismatch.
func _check_replaced_recasts(b2: Bag) -> int:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 20261127
	for n: int in 73:
		var bytes: PackedByteArray = []
		for i: int in n:
			bytes.append(rng.randi() & 0xff)
		var want: PackedByteArray = []
		for r: Variant in [bytes.to_int32_array(), bytes.to_int64_array(), bytes.to_float32_array(),
				bytes.to_float64_array(), bytes.to_vector2_array(), bytes.to_vector3_array(),
				bytes.to_vector4_array(), bytes.to_color_array()]:
			want.append_array(var_to_bytes(r))
		var got: PackedByteArray = b2.replaced_recasts(bytes)
		if got != want:
			print("FAIL: Bag.replaced_recasts of %s gave %s, not %s" % [bytes.hex_encode(), got.hex_encode(), want.hex_encode()])
			return 1
	return 0


# Each packed array's to_byte_array, from Bag.replaced_byte_arrays, against the engine's called
# from GDScript: empty arrays, then arrays of one to three elements with NaNs and edge values, and
# String arrays with empty Strings, multibyte characters and a lone surrogate. Returns 1 on a
# mismatch.
func _check_replaced_byte_arrays(b2: Bag) -> int:
	var texts: Array[PackedStringArray] = [
		PackedStringArray(), PackedStringArray([""]), PackedStringArray(["", ""]),
		PackedStringArray(["a", "\u00e9", "\u65e5\u672c", "\U01f600"]),
		PackedStringArray([String.chr(0xd800), String.chr(0x10ffff), "x"]),
	]
	for k: int in texts.size():
		var i32s: PackedInt32Array = []
		var i64s: PackedInt64Array = []
		var f32s: PackedFloat32Array = []
		var f64s: PackedFloat64Array = []
		var v2s: PackedVector2Array = []
		var v3s: PackedVector3Array = []
		var colors: PackedColorArray = []
		var v4s: PackedVector4Array = []
		for i: int in k % 4:
			i32s.append(-0x80000000 + i)
			i64s.append(0x7fffffffffffffff - i)
			f32s.append([NAN, -0.0, 1e-40][i])
			f64s.append([INF, 0.1, -NAN][i])
			v2s.append(Vector2(i, NAN))
			v3s.append(Vector3(1.5, -i, INF))
			colors.append(Color(0.1, 0.2, i, NAN))
			v4s.append(Vector4(i, -0.0, 3, 4))
		var want: PackedByteArray = []
		for x: PackedByteArray in [i32s.to_byte_array(), i64s.to_byte_array(), f32s.to_byte_array(),
				f64s.to_byte_array(), v2s.to_byte_array(), v3s.to_byte_array(), colors.to_byte_array(),
				v4s.to_byte_array(), texts[k].to_byte_array()]:
			var at: int = want.size()
			want.resize(at + 4)
			want.encode_u32(at, x.size())
			want.append_array(x)
		var got: PackedByteArray = b2.replaced_byte_arrays(i32s, i64s, f32s, f64s, v2s, v3s, colors, v4s, texts[k])
		if got != want:
			print("FAIL: Bag.replaced_byte_arrays of case %d gave %s, not %s" % [k, got.hex_encode(), want.hex_encode()])
			return 1
	return 0


# insert, remove_at and erase, from Bag.replaced_moves, against the engine's called from GDScript,
# on each numeric and vector packed array: random arrays of up to 12 elements and random ops, some
# cases mostly removals so the size falls under a quarter of the capacity. Values 98 and 99 make
# -0 and NaN floats, which erase must match as the engine does. Returns 1 on a mismatch.
func _check_replaced_moves(b2: Bag) -> int:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 20261128
	for k: int in 60:
		var arrays: Array = [PackedByteArray(), PackedInt32Array(), PackedInt64Array(),
				PackedFloat32Array(), PackedFloat64Array(), PackedVector2Array(), PackedVector3Array(),
				PackedColorArray(), PackedVector4Array()]
		for i: int in rng.randi_range(0, 12):
			var v: int = _move_pick(rng)
			for t: int in arrays.size():
				arrays[t].append(_move_elem(t, v))
		var ops: PackedInt64Array = []
		var removals: int = 70 if k % 3 == 0 else 35
		for i: int in 30:
			var roll: int = rng.randi_range(0, 99)
			var kind: int = 1 if roll < removals else 0 if roll < removals + (100 - removals) * 3 / 5 else 2
			ops.append_array([kind, rng.randi_range(0, 1000), _move_pick(rng)])
		var got: PackedByteArray = b2.replaced_moves(ops, arrays[0], arrays[1], arrays[2], arrays[3],
				arrays[4], arrays[5], arrays[6], arrays[7], arrays[8])
		var want: PackedByteArray = []
		for t: int in arrays.size():
			var a: Variant = arrays[t]
			var results: PackedInt64Array = []
			for i: int in range(0, ops.size(), 3):
				var n: int = a.size()
				var elem: Variant = _move_elem(t, ops[i + 2])
				if ops[i] == 0:
					results.append(a.insert(ops[i + 1] % (n + 1), elem))
				elif ops[i] == 1 and n > 0:
					a.remove_at(ops[i + 1] % n)
					results.append(-1)
				elif ops[i] == 1:
					results.append(-2)
				else:
					results.append(1 if a.erase(elem) else 0)
			want.append_array(var_to_bytes(a))
			want.append_array(var_to_bytes(results))
		if got != want:
			print("FAIL: Bag.replaced_moves of case %d gave %s, not %s" % [k, got.hex_encode(), want.hex_encode()])
			return 1
	return 0


# A value for _check_replaced_moves: mostly 0 to 9, sometimes 98 or 99.
func _move_pick(rng: RandomNumberGenerator) -> int:
	var roll: int = rng.randi_range(0, 11)
	return 98 if roll == 10 else 99 if roll == 11 else roll


# The element of packed array type `t`, in _check_replaced_moves's order, that Bag.move_value
# and its vectors make from `v`. The -0 is made at run time: a -0.0 literal here turns the 0
# literals below into -0 too.
func _move_elem(t: int, v: int) -> Variant:
	var f: float = NAN if v == 99 else -float(v - 98) if v == 98 else float(v)
	match t:
		5: return Vector2(f, 1)
		6: return Vector3(1, f, 2)
		7: return Color(0, 0, 0, f)
		8: return Vector4(f, 0, f, 0)
	return f if t == 3 or t == 4 else v


# A value of every type the bindings encode themselves, at the edges of each one's encoding, and a
# few the engine still encodes.
func _var_values() -> Array:
	var values: Array = [null, true, false, 0, 1, -1, 0x7fffffff, -0x80000000, 0x80000000, -0x80000001,
			0x7fffffffffffffff, -0x7fffffffffffffff - 1, 0.0, -0.0, 1.5, 0.1, 1e39, 1e-46, 3.4028234663852886e38,
			INF, -INF, NAN, -NAN, PI,
			Vector2(1.5, -2.25), Vector2i(-7, 0x7fffffff), Rect2(1, 2, 3, 4), Rect2i(-1, -2, 3, 4),
			Vector3(0.1, -0.0, INF), Vector3i(1, -2, 3), Transform2D(Vector2(1, 2), Vector2(3, 4), Vector2(5, 6)),
			Vector4(1, 2, 3, NAN), Vector4i(1, 2, 3, -4), Plane(1, 2, 3, 4), Quaternion(0.1, 0.2, 0.3, 0.4),
			AABB(Vector3(1, 2, 3), Vector3(4, 5, 6)), Basis(Vector3(1, 2, 3), Vector3(4, 5, 6), Vector3(7, 8, 9)),
			Transform3D(Basis(Vector3(1, 2, 3), Vector3(4, 5, 6), Vector3(7, 8, 9)), Vector3(10, 11, 12)),
			Projection(Vector4(1, 2, 3, 4), Vector4(5, 6, 7, 8), Vector4(9, 10, 11, 12), Vector4(13, 14, 15, 16)),
			Color(0.1, 0.2, 0.3, 0.4), RID(), rid_from_int64(0x0123456789abcdef), "text", &"name", NodePath("a/b"), [1, "x"], {"k": 2},
			Callable(), PackedByteArray([1, 2]), PackedVector3Array([Vector3(1, 2, 3)])]
	return values


# Bag.replaced_encodes against the engine's encodes at `at` and then `other` on a copy of `bytes`
# for each of `ints` and `floats`; `bytes` must come back unchanged itself.
func _check_encodes_case(b2: Bag, bytes: PackedByteArray, ints: PackedInt64Array, floats: PackedFloat64Array, at: int, other: int) -> int:
	var before: PackedByteArray = bytes.duplicate()
	var want: PackedByteArray = []
	for v: int in ints:
		for kind: int in 8:
			var c: PackedByteArray = bytes.duplicate()
			for o: int in [at, other]:
				match kind:
					0: c.encode_u8(o, v)
					1: c.encode_s8(o, v)
					2: c.encode_u16(o, v)
					3: c.encode_s16(o, v)
					4: c.encode_u32(o, v)
					5: c.encode_s32(o, v)
					6: c.encode_u64(o, v)
					7: c.encode_s64(o, v)
			want.append_array(c)
	for f: float in floats:
		for kind: int in 3:
			var c: PackedByteArray = bytes.duplicate()
			for o: int in [at, other]:
				match kind:
					0: c.encode_half(o, f)
					1: c.encode_float(o, f)
					2: c.encode_double(o, f)
			want.append_array(c)
	var got: PackedByteArray = b2.replaced_encodes(bytes, ints, floats, at, other)
	if got == want and bytes == before:
		return 0
	var i: int = 0
	while i < mini(got.size(), want.size()) and got[i] == want[i]:
		i += 1
	print("FAIL: Bag.replaced_encodes at %d then %d differs at byte %d of %d (%d wanted), copy %d" % [at, other, i, got.size(), want.size(), i / bytes.size()])
	return 1


# The PackedByteArray byte swaps, from Bag.replaced_bswaps, against the engine's methods called
# from GDScript. Ten bytes take every offset from one before the first byte to one past the last
# with counts of all, none, some and too many, once as the first swap of a copy, which shares its
# storage, and once as the second after a swap of the whole copy, which leaves it alone. An empty
# array and 100 bytes, long enough for a swap done several values at a time, follow. Returns 1 on a
# mismatch.
func _check_replaced_bswaps(b2: Bag) -> int:
	var ten: PackedByteArray = []
	for i: int in 10:
		ten.append((i * 151 + 77) & 0xff)
	for offset: int in range(-1, ten.size() + 1):
		for count: int in [-1, 0, 1, 2, 6]:
			if _check_bswaps_case(b2, ten, offset, count, 0, -1) != 0:
				return 1
			if _check_bswaps_case(b2, ten, 0, -1, offset, count) != 0:
				return 1
	var long: PackedByteArray = []
	for i: int in 100:
		long.append((i * 89 + 5) & 0xff)
	for places: Array in [[0, -1, 0, 0], [0, 0, 5, 3], [0, -1, 3, -1], [1, 11, 0, 12], [0, 12, 3, 12]]:
		if _check_bswaps_case(b2, PackedByteArray(), places[0], places[1], places[2], places[3]) != 0:
			return 1
		if _check_bswaps_case(b2, long, places[0], places[1], places[2], places[3]) != 0:
			return 1
	return 0


# Bag.replaced_bswaps against the engine's bswap16, bswap32 and bswap64, each on its own copy of
# `bytes` at `offset` for `count` values and then at `other` for `other_count`; `bytes` must come
# back unchanged itself.
func _check_bswaps_case(b2: Bag, bytes: PackedByteArray, offset: int, count: int, other: int, other_count: int) -> int:
	var before: PackedByteArray = bytes.duplicate()
	var want: PackedByteArray = []
	for width: int in 3:
		var c: PackedByteArray = bytes.duplicate()
		for place: Array in [[offset, count], [other, other_count]]:
			match width:
				0: c.bswap16(place[0], place[1])
				1: c.bswap32(place[0], place[1])
				2: c.bswap64(place[0], place[1])
		want.append_array(c)
	var got: PackedByteArray = b2.replaced_bswaps(bytes, offset, count, other, other_count)
	if got == want and bytes == before:
		return 0
	print("FAIL: Bag.replaced_bswaps(%s, %d, %d, %d, %d) gave %s, not %s" % [before, offset, count, other, other_count, got, want])
	return 1


# String.num_int64, num_uint64, chr and num against the engine: the edges of the 64-bit and
# character ranges, every base from 2 to 36 and bases the engine refuses, place counts past both
# ends, and seeded random numbers.
func _check_replaced_num_texts(b2: Bag) -> int:
	var failures: int = 0
	var ints: PackedInt64Array = [0, 1, -1, 9, 10, 35, 36, 255, -256, 1 << 32, 123456789, -987654321,
		9223372036854775807, -9223372036854775807 - 1]
	# The codes the engine refuses with an error are few here: 0, the surrogates and those past
	# U+10FFFF. A code is read as 32 bits.
	var codes: PackedInt64Array = [0, 1, 0x41, 0xE9, 0x7FF, 0xD7FF, 0xD800, 0xDBFF, 0xDFFF, 0xE000, 0xFFFF, 0x10000,
		0x10FFFF, 0x110000, 1 << 32, (1 << 32) + 0x41, -0x41, -1]
	codes.append_array(range(1, 0x3000))
	codes.append_array(range(0x3000, 0x110000, 97))
	var fixed: int = ints.size()
	var floats: PackedFloat64Array = [0.0, 1.0, -1.5, 0.1, 2.675, 123.456, 9.999999999999998, 10.000000000000002,
		1e15, 1e22, 1.7976931348623157e308, 5e-324, 1e-7, INF, -INF, NAN]
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 20261129
	for i: int in 2000:
		ints.append((rng.randi() << 32 | rng.randi()) >> rng.randi_range(0, 63))
		floats.append(rng.randfn() * pow(10.0, rng.randi_range(-20, 20)))
	var bases: Array[int] = [-1, 0, 1, 37, 100, 1 << 32, (1 << 32) + 16]
	bases.append_array(range(2, 37))
	for base: int in bases:
		# A base the engine refuses prints an error a number, so those take the fixed numbers only.
		var numbers: PackedInt64Array = ints if base >= 2 and base <= 36 or base == (1 << 32) + 16 else ints.slice(0, fixed)
		for caps: bool in [false, true]:
			var want: PackedStringArray = []
			for v: int in numbers:
				want.append(String.num_int64(v, base, caps))
				want.append(String.num_uint64(v, base, caps))
			if b2.replaced_int_texts(numbers, base, caps) != want:
				print("FAIL: Bag.replaced_int_texts base %d differs from the engine" % base)
				failures += 1
	var want_chrs: PackedStringArray = []
	for code: int in codes:
		want_chrs.append(String.chr(code))
	if b2.replaced_chrs(codes) != want_chrs:
		print("FAIL: Bag.replaced_chrs differs from the engine")
		failures += 1
	for decimals: int in [-1, -2, 0, 1, 2, 6, 14, 22, 23, 32, 33, 40, (1 << 32) + 3, (1 << 32) - 1]:
		var want_nums: PackedStringArray = []
		for v: float in floats:
			want_nums.append(String.num(v, decimals))
		if b2.replaced_float_texts(floats, decimals) != want_nums:
			print("FAIL: Bag.replaced_float_texts %d places differs from the engine" % decimals)
			failures += 1
	# num_scientific: every power of ten and of two a double holds, the numbers beside them, and
	# doubles of random bits, which cover every exponent.
	floats.append_array([-floats[0], 1e-5, 1e-4, 0.00012345, 1e14, 1e15, 1e16, 123456789012345.0,
		1234567890123456.0, 12345678901234567.0, 0.3, 2.0 / 3.0, 4.9e-324, 2.2250738585072014e-308, 2.225073858507201e-308,
		9007199254740993.0, 5e-324, 1.5e300, -1.5e-300])
	for power: int in range(-323, 309):
		for scale: float in [1.0, 0.9999999999999999, 1.0000000000000002, 3.0]:
			floats.append(pow(10.0, power) * scale)
	for power: int in range(-1074, 1024):
		floats.append(pow(2.0, power))
	var raw: PackedByteArray = []
	raw.resize(8)
	for i: int in 100000:
		raw.encode_u64(0, rng.randi() << 32 | rng.randi())
		floats.append(raw.decode_double(0))
	var want_sci: PackedStringArray = []
	for v: float in floats:
		want_sci.append(String.num_scientific(v))
	var got_sci: PackedStringArray = b2.replaced_scientifics(floats)
	if got_sci != want_sci:
		for i: int in floats.size():
			if got_sci[i] != want_sci[i]:
				print("FAIL: Bag.replaced_scientifics gave %s, not %s" % [got_sci[i], want_sci[i]])
				break
		failures += 1
	return failures


# c_escape, json_escape, xml_escape, c_unescape, xml_unescape and uri_encode of String and
# StringName, from Bag.replaced_escapes, against the engine's methods called from GDScript: fixed
# cases, among them numbered entities at the ends of their ranges and the ones the engine prints
# an error for, every character up to 0x3000 alone and between letters, a sample of the higher
# ones, then 30000 seeded random texts built from pieces of escapes. The seed is fixed so a
# failure repeats. Returns 1 on a mismatch.
func _check_replaced_escapes(b2: Bag) -> int:
	var texts: PackedStringArray = ["", "a", "\\", "\\\\", "\\n", "\\\\n", "\\\\\\n", "\\\\\\\\n", "\\", "a\\", "\\x",
		"\a\b\f\n\r\t\v'\"", "\\a\\b\\f\\n\\r\\t\\v\\'\\\"", "\\\\a\\\\\\b", "it's \"quoted\"", "<a href=\"x\">Tom & Jerry's</a>",
		"&amp;amp;", "&amp;lt;", "&gt;&lt;&amp;&quot;&apos;", "&gt", "&lt", "&amp", "&quot", "&apos", "&", "&&", "&;", "&#", "&#x",
		"&#;", "&#x;", "&#;x", "&#65;", "&#x41;", "&#X41;", "&#x1F600;", "&#x1f600;", "&#128512;", "&#0;", "&#x0;", "&#00;",
		"&#1;", "&#55296;", "&#xD800;", "&#x110000;", "&#4294967295;", "&#4294967296;", "&#xFFFFFFFF;", "&#x100000000;",
		"&#x0000000041;", "&#xfffffffff", "&#65", "&#6a;", "&#x4g;", "&#-5;", "&#+5;", "&#00000000000000000000000065;",
		"&#9223372036854775807;", "&#9223372036854775808;", "&#92233720368547758070;", "&#99999999999999999999999;",
		"&#99999999999999999999999", "a&#65;b&#x42;c&unknown;d", "a b", "a+b", "a-b_c.d~e", "a/b?c=d&e=f#g", "100%", "héllo wörld",
		"日本語", "😀", "a\u0001b", "\u007f", "\u0080", "\u07ff", "\u0800", "\uffff", "\U010000", "\U10ffff"]
	for code: int in range(1, 0x3000):
		texts.append(String.chr(code))
		texts.append("a" + String.chr(code) + "b")
	for code: int in range(0x3000, 0x110000, 97):
		# No String holds half of a surrogate pair.
		if code < 0xd800 or code > 0xdfff:
			texts.append(String.chr(code))
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261130
	var alphabet: Array[String] = ["a", "\\", "\\", "n", "t", "'", "\"", "\n", "\t", "&", "&", "#", "x", ";", ";", "4", "1", "0",
		"F", "gt;", "lt", "amp;", "quot;", "apos;", "<", ">", " ", "é", "日", "%", "&#", "&#x"]
	for round: int in 30000:
		var s := ""
		for i: int in rng.randi_range(0, 12):
			s += alphabet[rng.randi_range(0, alphabet.size() - 1)]
		texts.append(s)
	var want := PackedStringArray()
	var changed := 0
	for s: String in texts:
		for v: Variant in [s, StringName(s)]:
			want.append(v.c_escape())
			want.append(v.json_escape())
			want.append(v.xml_escape(false))
			want.append(v.xml_escape(true))
			want.append(v.c_unescape())
			want.append(v.xml_unescape())
			want.append(v.uri_encode())
			changed += int(v.c_unescape() != s) + int(v.xml_unescape() != s)
	var got: PackedStringArray = b2.replaced_escapes(texts)
	if got.size() != want.size():
		print("FAIL: Bag.replaced_escapes gave %d values, not %d" % [got.size(), want.size()])
		return 1
	for i: int in want.size():
		if got[i] != want[i]:
			print("FAIL: Bag.replaced_escapes on %s, read %d, gave %s, not %s" % [texts[i / 14].c_escape(), i % 14,
					got[i].c_escape(), want[i].c_escape()])
			return 1
	if changed < 5000:
		print("FAIL: Bag.replaced_escapes saw only %d texts unescaped, too few to prove anything" % changed)
		return 1
	return 0


# The bytes, in hexadecimal, of the packed array `r`, of a reversed duplicate of it and of its
# slice from `begin` to `end`, as Bag.replaced_packed_copies gives them.
func _packed_copies(r: Variant, begin: int, end: int) -> PackedStringArray:
	var d: Variant = r.duplicate()
	d.reverse()
	var s: Variant = r.slice(begin, end)
	if r is PackedByteArray:
		return [r.hex_encode(), d.hex_encode(), s.hex_encode()]
	return [r.to_byte_array().hex_encode(), d.to_byte_array().hex_encode(), s.to_byte_array().hex_encode()]


# duplicate, slice and to_byte_array of the packed arrays, and to_int32_array, to_int64_array,
# to_float32_array, to_float64_array, to_vector2_array, to_vector3_array, to_vector4_array and
# to_color_array of PackedByteArray, from Bag.replaced_packed_copies, against the engine's methods
# called from GDScript: 3000 seeded random byte arrays, most of a size that makes whole elements
# of every type and some not, where the engine prints an error and the bindings call it, each with
# a range whose ends lie inside, outside, before the start and the wrong way round. A duplicate
# is reversed, which must leave the original alone. The seed is fixed so a failure repeats.
# Returns 1 on a mismatch.
func _check_replaced_packed_copies(b2: Bag) -> int:
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261134
	var digits := PackedStringArray()
	var ranges := PackedInt64Array()
	var want := PackedStringArray()
	var sizes: Array[int] = [0, 4, 8, 12, 16, 24, 48, 48, 96, 96, 144, 240, -1, -1]
	var ends: Array[int] = [0, 1, -1, 2, -2, 3, 5, -5, 9, -9, 40, -40, 2147483647, -2147483648, 9223372036854775807]
	for round: int in 3000:
		var size: int = sizes[round % sizes.size()]
		if round % 300 == 7 or round % 300 == 8:
			size = 98304 if round % 300 == 7 else 98288
		elif round % 300 == 9 or round % 300 == 10:
			size = 131072 if round % 300 == 9 else 131056
		var bytes := PackedByteArray()
		bytes.resize(rng.randi_range(0, 100) if size < 0 else size)
		for at: int in bytes.size():
			bytes[at] = rng.randi_range(0, 255)
		var begin: int = ends[rng.randi_range(0, ends.size() - 1)]
		var end: int = ends[rng.randi_range(0, ends.size() - 1)]
		digits.append(bytes.hex_encode())
		ranges.append(begin)
		ranges.append(end)
		for r: Variant in [bytes.to_int32_array(), bytes.to_int64_array(), bytes.to_float32_array(), bytes.to_float64_array(),
				bytes.to_vector2_array(), bytes.to_vector3_array(), bytes.to_vector4_array(), bytes.to_color_array(), bytes]:
			want.append_array(_packed_copies(r, begin, end))
	want.append(digits[0])
	want.append(digits[digits.size() - 1])
	var got: PackedStringArray = b2.replaced_packed_copies(digits, ranges)
	if got.size() != want.size():
		print("FAIL: Bag.replaced_packed_copies gave %d values, not %d" % [got.size(), want.size()])
		return 1
	var filled := 0
	for at: int in want.size():
		filled += int(not want[at].is_empty())
		if got[at] != want[at]:
			print("FAIL: Bag.replaced_packed_copies on %s from %d to %d, array %d, copy %d, gave %s, not %s" % [digits[at / 27],
					ranges[2 * (at / 27)], ranges[2 * (at / 27) + 1], at % 27 / 3, at % 3, got[at], want[at]])
			return 1
	if filled < 30000:
		print("FAIL: Bag.replaced_packed_copies saw only %d arrays with elements, too few to prove anything" % filled)
		return 1
	return 0


# What Bag.replaced_packed_sorts gives for the packed array `r`, built from the engine's methods
# called from GDScript, except a float array that holds a NaN, whose order `_nan_sorted_hex` gives:
# the engine cannot order a NaN, and a release build's sort writes past the array on one.
func _packed_sorts(r: Variant) -> PackedStringArray:
	var nan_sorted: String = _nan_sorted_hex(r)
	var out: PackedStringArray = PackedStringArray()
	if nan_sorted.is_empty():
		var d: Variant = r.duplicate()
		d.sort()
		r.sort()
		out.append(_packed_hex(r))
		out.append(_packed_hex(d))
	else:
		out.append(nan_sorted)
		out.append(nan_sorted)
		r = _from_bytes[typeof(r)].call(PackedByteArray(nan_sorted.hex_decode()))
	var c: Variant = r.duplicate()
	c.clear()
	out.append(_packed_hex(r))
	c.resize(2)
	out.append(_packed_hex(c))
	r.clear()
	r.clear()
	r.resize(1)
	out.append(_packed_hex(r))
	return out


# Byte layout of the float packed arrays: [bytes per component, components per element].
const _FLOAT_LAYOUTS: Dictionary[int, Array] = {
	TYPE_PACKED_FLOAT32_ARRAY: [4, 1], TYPE_PACKED_FLOAT64_ARRAY: [8, 1], TYPE_PACKED_VECTOR2_ARRAY: [4, 2],
	TYPE_PACKED_VECTOR3_ARRAY: [4, 3], TYPE_PACKED_VECTOR4_ARRAY: [4, 4], TYPE_PACKED_COLOR_ARRAY: [4, 4],
}

# Rebuilds a float packed array of each type from its bytes.
var _from_bytes: Dictionary[int, Callable] = {
	TYPE_PACKED_FLOAT32_ARRAY: func(b: PackedByteArray) -> Variant: return b.to_float32_array(),
	TYPE_PACKED_FLOAT64_ARRAY: func(b: PackedByteArray) -> Variant: return b.to_float64_array(),
	TYPE_PACKED_VECTOR2_ARRAY: func(b: PackedByteArray) -> Variant: return b.to_vector2_array(),
	TYPE_PACKED_VECTOR3_ARRAY: func(b: PackedByteArray) -> Variant: return b.to_vector3_array(),
	TYPE_PACKED_VECTOR4_ARRAY: func(b: PackedByteArray) -> Variant: return b.to_vector4_array(),
	TYPE_PACKED_COLOR_ARRAY: func(b: PackedByteArray) -> Variant: return b.to_color_array(),
}


# The hex of the float packed array `r` sorted in the bindings' order for an array that holds a
# NaN, or "" when `r` is not a float array or holds no NaN, so the engine's sort decides. The
# first component whose bits differ decides; a NaN sorts after every number, NaNs by their bits
# as unsigned, and numbers by value with -0 before 0. Each element becomes a text of fixed-width
# keys, one per component, so sorting the texts sorts the elements.
func _nan_sorted_hex(r: Variant) -> String:
	if not _FLOAT_LAYOUTS.has(typeof(r)):
		return ""
	var width: int = _FLOAT_LAYOUTS[typeof(r)][0]
	var count: int = _FLOAT_LAYOUTS[typeof(r)][1]
	var bytes: PackedByteArray = r.to_byte_array()
	var keys: PackedStringArray = PackedStringArray()
	var nan: bool = false
	for at: int in range(0, bytes.size(), width * count):
		var key: String = ""
		for c: int in count:
			var lo: int = bytes.decode_u32(at + c * width)
			var hi: int = lo
			if width == 8:
				hi = bytes.decode_u32(at + c * width + 4)
			else:
				lo = 0
			var is_nan: bool = (hi & 0x7ff00000 == 0x7ff00000 and (hi & 0xfffff | lo) != 0) if width == 8 \
					else (hi & 0x7f800000 == 0x7f800000 and hi & 0x7fffff != 0)
			nan = nan or is_nan
			if is_nan:
				key += "1%08x%08x" % [hi, lo]
			elif hi & 0x80000000 != 0:
				key += "0%08x%08x" % [~hi & 0xffffffff, ~lo & 0xffffffff]
			else:
				key += "0%08x%08x" % [hi | 0x80000000, lo]
		keys.append(key + "|" + bytes.slice(at, at + width * count).hex_encode())
	if not nan:
		return ""
	keys.sort()
	var out: String = ""
	for key: String in keys:
		out += key.get_slice("|", 1)
	return out


# sort and clear of the nine packed arrays of plain values, from Bag.replaced_packed_sorts, against
# the engine's methods called from GDScript: 900 seeded random byte arrays, each read as every type
# with any bytes past a whole element dropped, of sizes on both sides of the lengths where the
# bindings switch between insertion, the engine's sort, quicksort, and counting or radix; six rounds
# have 8191 or 8192 8-byte elements, either side of where quicksort gives way to radix, and six
# have 12287 or 12288 Vector4s and Colors. 767 and 768 Vector3s, Vector4s and Colors, and 766 and 768
# Vector2s, sit either side of where their first-component keys go to radix, and 255 and 256 Vector2s and 383 and 384
# Vector3s, Vector4s and Colors either side of where they leave the engine. 159 and 160 4-byte elements sit either side of where they leave
# the engine, and 510 and 512 either side of where floats go from quicksort to radix. A third take any byte, which gives NaNs, sorted in the bindings' own order, a third take bytes
# from a few that give equal elements and floats of both signs with no NaN or -0, and a third add
# 0x80, which gives -0; the long rounds of the second hundreds all take the few, so their radix
# runs rather than the engine. Both
# paths are sorted: storage shared with a duplicate, which the engine copies, and storage of its
# own. The seed is fixed so a failure repeats. Returns 1 on a mismatch.
func _check_replaced_packed_sorts(b2: Bag) -> int:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 20261126
	var digits: PackedStringArray = PackedStringArray()
	var want: PackedStringArray = PackedStringArray()
	var sizes: Array[int] = [0, 16, 64, 128, 636, 640, 1008, 1024, 24560, 24576, 1024, 4096, 8192, 16384, 2040, 2048, 4596, 4608, 6128, 6144, 9204, 9216, 12272, 12288, -1, -1, -1]
	var few: PackedByteArray = [0x00, 0x3f, 0xc0, 0x40, 0x41]
	var signed: PackedByteArray = [0x00, 0x00, 0x80, 0x3f, 0xc0]
	for round: int in 900:
		var size: int = sizes[round % sizes.size()]
		if round % 300 == 7 or round % 300 == 8:
			size = 65536 if round % 300 == 7 else 65528
		elif round % 300 == 9 or round % 300 == 10:
			size = 196608 if round % 300 == 9 else 196592
		var bytes: PackedByteArray = PackedByteArray()
		bytes.resize(rng.randi_range(0, 40) * 16 if size < 0 else size)
		@warning_ignore("integer_division")
		var kind: int = round / sizes.size() % 3
		if size > 60000 and round / 300 == 1:
			kind = 1
		for at: int in bytes.size():
			if kind == 0:
				bytes[at] = rng.randi_range(0, 255)
			elif kind == 1:
				bytes[at] = few[rng.randi_range(0, few.size() - 1)]
			else:
				bytes[at] = signed[rng.randi_range(0, signed.size() - 1)]
		digits.append(bytes.hex_encode())
		for r: Variant in [bytes.to_int32_array(), bytes.to_int64_array(), bytes.to_float32_array(), bytes.to_float64_array(),
				bytes.to_vector2_array(), bytes.to_vector3_array(), bytes.to_vector4_array(), bytes.to_color_array(), bytes]:
			want.append_array(_packed_sorts(r))
	var got: PackedStringArray = b2.replaced_packed_sorts(digits)
	if got.size() != want.size():
		print("FAIL: Bag.replaced_packed_sorts gave %d values, not %d" % [got.size(), want.size()])
		return 1
	for at: int in want.size():
		if got[at] != want[at]:
			print("FAIL: Bag.replaced_packed_sorts on %s, array %d, text %d, gave %s, not %s" % [digits[at / 45], at % 45 / 5,
					at % 5, got[at], want[at]])
			return 1
	return 0


# PackedStringArray.sort from Bag.replaced_string_sorts against the engine's sort called from
# GDScript: 400 seeded arrays of sizes either side of where insertion gives way to quicksort, of
# Strings up to 6 characters long from a few that give equal Strings, prefixes of each other,
# characters past 0xFFFF and, in one round in eight, a character 0, which the engine sorts. Both
# the duplicate that shares the storage and the array that owns it are sorted, and the array
# passed in must stay as it was. Returns 1 on a mismatch.
func _check_replaced_string_sorts(b2: Bag) -> int:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 20261127
	var sizes: Array[int] = [0, 1, 2, 15, 16, 17, 40, 300]
	var codes: PackedInt32Array = [0x61, 0x62, 0x41, 0x7a, 0xe9, 0x4e2d, 0x1f600, 0x30]
	for round: int in 400:
		var texts: PackedStringArray = PackedStringArray()
		for i: int in sizes[round % sizes.size()]:
			var t: String = ""
			for k: int in rng.randi_range(0, 6):
				t += char(codes[rng.randi_range(0, codes.size() - 1)])
			if round % 8 == 3 and rng.randi_range(0, 9) == 0:
				t += "\uFFFD" + "a"
			texts.append(t)
		var before: PackedStringArray = texts.duplicate()
		var want: PackedStringArray = texts.duplicate()
		want.sort()
		var twice: PackedStringArray = want.duplicate()
		twice.append_array(want)
		var got: PackedStringArray = b2.replaced_string_sorts(texts)
		if got != twice or texts != before:
			print("FAIL: Bag.replaced_string_sorts round %d of %s gave %s, not %s" % [round, before, got, twice])
			return 1
	return 0


# The bytes of the packed array `r` in hexadecimal.
func _packed_hex(r: Variant) -> String:
	return r.hex_encode() if r is PackedByteArray else r.to_byte_array().hex_encode()


# What Bag.replaced_packed_edits gives for the packed array `r`, built from the engine's methods
# in the same order: see `packed_edits` in example/src/extras.odin. Changes `r`.
func _packed_edits(b2: Bag, r: Variant, begin: int, end: int) -> PackedStringArray:
	var out := PackedStringArray()
	if r.size() == 0:
		r.resize(1)
	var size: int = r.size()
	var v: Variant = r[size >> 1]
	var codes := PackedByteArray()
	var caps := PackedInt64Array()
	var shared: Variant = r.duplicate()
	codes.append(int(shared.push_back(v)))
	out.append(_packed_hex(shared))
	out.append(_packed_hex(r))
	caps.append(b2.storage_capacity(r))
	caps.append(b2.storage_capacity(shared))
	var cut: Variant = r.duplicate()
	cut.remove_at(size >> 1)
	caps.append(b2.storage_capacity(cut))
	cut = r.duplicate()
	codes.append(cut.resize(size >> 3))
	caps.append(b2.storage_capacity(cut))
	codes.append(r.resize(size + 5))
	codes.append(r.resize(size + 2))
	codes.append(int(r.push_back(v)))
	codes.append(int(r.append(v)))
	out.append(_packed_hex(r))
	caps.append(b2.storage_capacity(r))
	codes.append(r.insert(begin, v))
	codes.append(r.insert(1, v))
	r.remove_at(end)
	r.remove_at(0)
	codes.append(int(r.erase(v)))
	out.append(_packed_hex(r))
	caps.append(b2.storage_capacity(r))
	r.append_array(r)
	var held: Variant = r.duplicate()
	r.append_array(held)
	var tail: Variant = r.duplicate()
	tail.resize(2)
	r.resize(r.size() + 4)
	r.resize(r.size() - 3)
	r.append_array(tail)
	out.append(_packed_hex(r))
	caps.append(b2.storage_capacity(r))
	codes.append(r.resize(begin % 50))
	out.append(_packed_hex(r))
	caps.append(b2.storage_capacity(r))
	out.append(codes.hex_encode())
	for k: int in 40:
		r.push_back(v)
	caps.append(b2.storage_capacity(r))
	# Emptied one element at a time from the middle while small, and from 8 before the end once
	# larger: the capacities depend on the size only, and the middle of a large array is O(n^2).
	for k: int in r.size():
		r.remove_at(maxi(r.size() >> 1, r.size() - 8))
		caps.append(b2.storage_capacity(r))
	if r is PackedStringArray:
		caps.append(1)
	out.append(caps.to_byte_array().hex_encode())
	return out


# push_back, append, append_array, insert, remove_at, erase and resize of the nine packed arrays
# of plain values and of PackedStringArray, from Bag.replaced_packed_edits, against the engine's
# methods called from GDScript: 1500 seeded random byte arrays, each array they convert to and the
# array of each byte's decimal text, written while the storage is shared and while it is not,
# within the capacity and past it, at indices inside, outside and before the start, where the
# engine prints an error and the bindings call it, then grown and emptied one element at a time.
# The storage's capacity is compared after each step, as the bindings must allocate, grow, shrink
# and free it as CowData does, and for the texts the references left to the value used, which no
# write may keep. The seed is fixed so a failure repeats. Returns 1 on a mismatch.
func _check_replaced_packed_edits(b2: Bag) -> int:
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261135
	var digits := PackedStringArray()
	var ranges := PackedInt64Array()
	var want := PackedStringArray()
	var sizes: Array[int] = [0, 4, 8, 12, 16, 24, 48, 48, 96, 96, 144, 240, -1, -1]
	var ends: Array[int] = [0, 1, -1, 2, -2, 3, 5, -5, 9, -9, 40, -40, 2147483647, -2147483648, 9223372036854775807]
	for round: int in 1500:
		var size: int = sizes[round % sizes.size()]
		if round % 300 == 7 or round % 300 == 8:
			size = 98304 if round % 300 == 7 else 98288
		elif round % 300 == 9 or round % 300 == 10:
			size = 131072 if round % 300 == 9 else 131056
		var bytes := PackedByteArray()
		bytes.resize(rng.randi_range(0, 100) if size < 0 else size)
		for at: int in bytes.size():
			bytes[at] = rng.randi_range(0, 255)
		var begin: int = ends[rng.randi_range(0, ends.size() - 1)]
		var end: int = ends[rng.randi_range(0, ends.size() - 1)]
		digits.append(bytes.hex_encode())
		ranges.append(begin)
		ranges.append(end)
		var texts := PackedStringArray()
		for x: int in bytes:
			texts.append(str(x))
		for r: Variant in [bytes.to_int32_array(), bytes.to_int64_array(), bytes.to_float32_array(), bytes.to_float64_array(),
				bytes.to_vector2_array(), bytes.to_vector3_array(), bytes.to_vector4_array(), bytes.to_color_array(), bytes, texts]:
			want.append_array(_packed_edits(b2, r, begin, end))
	var got: PackedStringArray = b2.replaced_packed_edits(digits, ranges)
	if got.size() != want.size():
		print("FAIL: Bag.replaced_packed_edits gave %d values, not %d" % [got.size(), want.size()])
		return 1
	for at: int in want.size():
		if got[at] != want[at]:
			print("FAIL: Bag.replaced_packed_edits on %s with %d and %d, array %d, text %d, gave %s, not %s" % [digits[at / 80],
					ranges[2 * (at / 80)], ranges[2 * (at / 80) + 1], at % 80 / 8, at % 8, got[at], want[at]])
			return 1
	return 0


# Whether the engine's get_string_from_utf16 of `bytes` holds a character it never wrote, whose
# value differs from call to call: it counts the first half of a surrogate pair that an ordinary
# unit follows, and then drops it.
func _utf16_unsettled(bytes: PackedByteArray) -> bool:
	var swapped := bytes.size() >= 2 and bytes[0] == 0xfe and bytes[1] == 0xff
	var lead := false
	for at: int in bytes.size() / 2:
		var unit := bytes[2 * at] << 8 | bytes[2 * at + 1] if swapped else bytes[2 * at + 1] << 8 | bytes[2 * at]
		if unit == 0:
			return false
		if lead and unit & 0xf800 != 0xd800:
			return true
		lead = unit & 0xfc00 == 0xd800
	return false


# get_string_from_ascii, get_string_from_utf8, get_string_from_utf16, get_string_from_utf32,
# get_string_from_wchar and hex_encode of PackedByteArray, from Bag.replaced_byte_texts, against
# the engine's methods called from GDScript. The byte arrays travel as hexadecimal digits: fixed
# cases, among them byte order marks, bytes of 0, surrogate pairs whole and halved and lengths
# that leave bytes over, every byte alone, 17 first bytes before every second byte, then 6000
# seeded random arrays built from pieces of UTF-8, UTF-16 and UTF-32, a quarter each of one
# encoding only and a quarter mixed. The engine prints an error for most of the mixed ones, and
# the bindings call it for those. The UTF-16 text is not compared where `_utf16_unsettled`. The
# seed is fixed so a failure repeats. Returns 1 on a mismatch.
func _check_replaced_byte_texts(b2: Bag) -> int:
	var digits: PackedStringArray = ["", "61", "616263", "610062", "00", "0061", "e9", "61e962", "c3a9", "e697a5", "f09f9880",
		"efbbbf", "efbbbf61", "61efbbbf", "efbb", "c3", "c341", "a9", "e697", "f09f98", "c080", "c1bf", "e08080", "eda080",
		"f4908080", "f48fbfbf", "f8888080", "ff", "6100", "61006200", "610062", "fffe6100", "feff0061", "fffe", "6100fffe",
		"3dd800de", "3dd8", "00de", "00de3dd8", "3dd83dd800de", "3dd86100", "61000000", "0000", "00006100", "e565",
		"61000000", "6100000062000000", "610000006200", "00f60100", "ffff1000", "00001100", "00d80000", "ffdf0000",
		"00000000", "6100000000000000", "fffe0000", "fffe000061000000", "ffffffff", "610000", "61000000ff"]
	for byte: int in 256:
		digits.append("%02x" % byte)
	for first: int in [0x00, 0x41, 0x7f, 0x80, 0xbf, 0xc0, 0xc2, 0xdf, 0xe0, 0xef, 0xf0, 0xf4, 0xf5, 0xff, 0xd8, 0xdc, 0xfe]:
		for second: int in 256:
			digits.append("%02x%02x" % [first, second])
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261133
	var pieces: Array[Array] = [["61", "20", "c3a9", "e697a5", "f09f9880", "7a"], ["6100", "e900", "e565", "3dd800de", "2000"],
		["61000000", "e9000000", "e5650000", "00f60100"],
		["61", "c3a9", "e697a5", "6100", "3dd8", "00de", "61000000", "00", "ff", "80", "d8", "fffe", "efbbbf"]]
	for round: int in 6000:
		var from: Array = pieces[round % 4]
		var s := ""
		for i: int in rng.randi_range(0, 8):
			s += from[rng.randi_range(0, from.size() - 1)]
		digits.append(s)
	var want := PackedStringArray()
	var filled: Array[int] = [0, 0, 0, 0, 0, 0]
	var unsettled: Dictionary[int, bool] = {}
	var i := 0
	for d: String in digits:
		var bytes := d.hex_decode()
		var made: Array[String] = [bytes.get_string_from_ascii(), bytes.get_string_from_utf8(), bytes.get_string_from_utf16(),
			bytes.get_string_from_utf32(), bytes.get_string_from_wchar(), bytes.hex_encode()]
		for k: int in 6:
			filled[k] += int(not made[k].is_empty())
		if _utf16_unsettled(bytes):
			unsettled[i] = true
		want.append_array(made)
		i += 1
	var got: PackedStringArray = b2.replaced_byte_texts(digits)
	if got.size() != want.size():
		print("FAIL: Bag.replaced_byte_texts gave %d values, not %d" % [got.size(), want.size()])
		return 1
	for at: int in want.size():
		if at % 6 == 2 and unsettled.has(at / 6):
			continue
		if got[at] != want[at]:
			print("FAIL: Bag.replaced_byte_texts on %s, read %d, gave %s, not %s" % [digits[at / 6], at % 6,
					got[at].to_utf32_buffer().hex_encode(), want[at].to_utf32_buffer().hex_encode()])
			return 1
	if unsettled.size() > 600:
		print("FAIL: Bag.replaced_byte_texts left %d UTF-16 texts unchecked, too many" % unsettled.size())
		return 1
	if filled.min() < 3000:
		print("FAIL: Bag.replaced_byte_texts saw too few texts with characters to prove anything: %s" % str(filled))
		return 1
	return 0


# hex_decode and to_ascii_buffer, to_utf8_buffer, to_utf16_buffer, to_utf32_buffer and
# to_wchar_buffer of String and StringName, from Bag.replaced_buffers, against the engine's methods
# called from GDScript: fixed cases, every character up to 0x300 alone and after a letter, a sample
# of the higher ones, then 4000 seeded random texts, half of hexadecimal digits and half of mixed
# characters. Bag appends a byte of 0x5A to each buffer before it spells it, so the engine grows
# storage the bindings made. The engine prints an error for a text that is no hexadecimal number
# and for a character that is not ASCII, and the bindings call it for those. The seed is fixed so
# a failure repeats. Returns 1 on a mismatch.
func _check_replaced_buffers(b2: Bag) -> int:
	var texts: PackedStringArray = ["", "a", "ab", "0", "00", "ff", "FF", "fF", "0g", "g0", "0123456789abcdefABCDEF", "abc",
		"é", "日本語", "😀", "a😀b", "hello", "héllo", "\u007f", "\u0080", "\u07ff", "\u0800", "\uffff", "\U010000", "\U10ffff",
		"００", "-1", " 00", "00 ", "0x00", "deadbeef", "DEADBEEF00"]
	# A character next to the digits' ranges in each place of an even text of four or more.
	for bad: String in ["/", ":", "@", "G", "`", "g", " ", "é"]:
		for at: int in 10:
			texts.append("0123456789".substr(0, at) + bad + "abcdef0123".substr(at + 1))
	for code: int in range(1, 0x300):
		texts.append(String.chr(code))
		texts.append("a" + String.chr(code))
	for code: int in range(0x300, 0x110000, 97):
		# No String holds half of a surrogate pair.
		if code < 0xd800 or code > 0xdfff:
			texts.append(String.chr(code))
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261132
	var digits := "0123456789abcdefABCDEF"
	var mixed: Array[String] = ["a", "b", "Z", " ", "0", "é", "日", "😀", "\u07ff", "~", "\n"]
	for round: int in 2000:
		var s := ""
		for i: int in 2 * rng.randi_range(0, 12):
			s += digits[rng.randi_range(0, digits.length() - 1)]
		# One in sixteen gets a character that is no digit.
		if rng.randi_range(0, 15) == 0:
			s += "g"
		texts.append(s)
		s = ""
		for i: int in rng.randi_range(0, 12):
			# Half of them hold ASCII only.
			s += mixed[rng.randi_range(0, 4 if round % 2 == 0 else mixed.size() - 1)]
		texts.append(s)
	var want := PackedStringArray()
	var decoded := 0
	var plain := 0
	for s: String in texts:
		for v: Variant in [s, StringName(s)]:
			var buffers: Array[PackedByteArray] = [v.hex_decode(), v.to_ascii_buffer(), v.to_utf8_buffer(), v.to_utf16_buffer(),
				v.to_utf32_buffer(), v.to_wchar_buffer()]
			decoded += int(buffers[0].size() > 0)
			plain += int(buffers[1].size() > 0 and buffers[1].size() == buffers[2].size())
			for bytes: PackedByteArray in buffers:
				bytes.append(0x5a)
				want.append(bytes.hex_encode())
	var got: PackedStringArray = b2.replaced_buffers(texts)
	if got.size() != want.size():
		print("FAIL: Bag.replaced_buffers gave %d values, not %d" % [got.size(), want.size()])
		return 1
	for i: int in want.size():
		if got[i] != want[i]:
			print("FAIL: Bag.replaced_buffers on %s, read %d, gave %s, not %s" % [texts[i / 12].c_escape(), i % 12, got[i], want[i]])
			return 1
	if decoded < 3000 or plain < 2000:
		print("FAIL: Bag.replaced_buffers saw only %d texts decoded and %d of ASCII, too few to prove anything" % [decoded, plain])
		return 1
	return 0


# md5, sha1 and sha256 of String and StringName, as text and as buffers, from Bag.replaced_digests,
# against the engine's methods called from GDScript: fixed cases, every character up to 0x300, a
# sample of the higher ones, texts long enough to fill the bindings' 512-byte buffer several times
# with one to four bytes a character, then 500 seeded random texts. Bag appends a byte of 0x5A to
# each buffer before it spells it, so the engine grows storage the bindings made. The seed is fixed
# so a failure repeats. Returns 1 on a mismatch.
func _check_replaced_digests(b2: Bag) -> int:
	var texts: PackedStringArray = ["", "a", "abc", "The quick brown fox jumps over the lazy dog", "é", "日本語", "😀",
		"\u007f", "\u0080", "\u07ff", "\u0800", "\uffff", "\U010000", "\U10ffff", "\n", "\uFFFDx"]
	for code: int in range(1, 0x300):
		texts.append(String.chr(code))
	for code: int in range(0x300, 0x110000, 997):
		# No String holds half of a surrogate pair.
		if code < 0xd800 or code > 0xdfff:
			texts.append(String.chr(code))
	for piece: String in ["a", "é", "日", "😀", "ab日😀"]:
		for count: int in [55, 56, 63, 64, 127, 128, 129, 170, 171, 255, 256, 257, 511, 512, 513, 1500]:
			texts.append(piece.repeat(count))
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261126
	var mixed: Array[String] = ["a", "b", "Z", " ", "0", "é", "日", "😀", "\u07ff", "~", "\n"]
	for round: int in 500:
		var s := ""
		for i: int in rng.randi_range(0, 700):
			s += mixed[rng.randi_range(0, mixed.size() - 1)]
		texts.append(s)
	var want := PackedStringArray()
	for s: String in texts:
		for v: Variant in [s, StringName(s)]:
			want.append_array([v.md5_text(), v.sha1_text(), v.sha256_text()])
			for bytes: PackedByteArray in [v.md5_buffer(), v.sha1_buffer(), v.sha256_buffer()]:
				bytes.append(0x5a)
				want.append(bytes.hex_encode())
	var got: PackedStringArray = b2.replaced_digests(texts)
	if got.size() != want.size():
		print("FAIL: Bag.replaced_digests gave %d values, not %d" % [got.size(), want.size()])
		return 1
	for i: int in want.size():
		if got[i] != want[i]:
			print("FAIL: Bag.replaced_digests on %s, read %d, gave %s, not %s" % [texts[i / 12].left(80).c_escape(), i % 12, got[i], want[i]])
			return 1
	return 0


# humanize_size from Bag.replaced_sizes against the engine's method called from GDScript: every size
# up to 3000, each power of 1024 and its neighbours, the sizes where the decimals change, negative
# sizes, which read as unsigned, and 2000 seeded random sizes of every bit length. Then the same
# again with a French translation of the unit names, and on an editor build with an editor
# translation that changes one name and keeps another, which the bindings must pass on to the
# project's. The seed is fixed so a failure repeats. Returns 1 on a mismatch.
func _check_replaced_sizes(b2: Bag) -> int:
	var sizes := PackedInt64Array()
	for size: int in 3000:
		sizes.append(size)
	for shift: int in range(10, 64, 10):
		for unit: int in [1 << shift, (1 << shift) * 100, (1 << shift) * 1023, (1 << shift) * 1024]:
			for step: int in range(-2, 3):
				sizes.append(unit + step)
	sizes.append_array([-1, -2, -1024, 1 << 63, (1 << 63) - 1, -(1 << 60), 1 << 62, 15 << 60])
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261126
	for i: int in 2000:
		var bits: int = rng.randi_range(1, 64)
		var size: int = (rng.randi() << 32) | rng.randi()
		sizes.append(size if bits == 64 else size & ((1 << bits) - 1))
	var fr := Translation.new()
	fr.locale = "fr"
	for unit: String in ["B", "KiB", "MiB", "GiB", "TiB", "PiB", "EiB"]:
		fr.add_message(unit, unit.replace("i", "").replace("B", "o"))
	var editor := Translation.new()
	editor.locale = "fr"
	editor.add_message("MiB", "Mo (éditeur)")
	editor.add_message("KiB", "KiB")
	var locale := TranslationServer.get_locale()
	var failures := 0
	for pass_: int in 3:
		if pass_ == 1:
			TranslationServer.add_translation(fr)
			TranslationServer.set_locale("fr")
		elif pass_ == 2:
			# Fetching the editor domain elsewhere would add it, so only on an editor build.
			if not OS.has_feature("editor"):
				break
			TranslationServer.get_or_add_domain("godot.editor").add_translation(editor)
		var want := PackedStringArray()
		for size: int in sizes:
			want.append(String.humanize_size(size))
		var got: PackedStringArray = b2.replaced_sizes(sizes)
		if got != want:
			for i: int in want.size():
				if i >= got.size() or got[i] != want[i]:
					print("FAIL: Bag.replaced_sizes pass %d on %d gave %s, not %s" % [pass_, sizes[i], got[i] if i < got.size() else "nothing", want[i]])
					break
			failures = 1
			break
		if pass_ == 1 and want[1500] != "1.46 Ko":
			print("FAIL: humanize_size(1500) with French units gave %s" % want[1500])
			failures = 1
			break
		if pass_ == 2 and String.humanize_size(3 << 20) != "3.00 Mo (éditeur)":
			print("FAIL: humanize_size(3 << 20) with editor units gave %s" % String.humanize_size(3 << 20))
			failures = 1
			break
	if OS.has_feature("editor"):
		TranslationServer.get_or_add_domain("godot.editor").remove_translation(editor)
	TranslationServer.remove_translation(fr)
	TranslationServer.set_locale(locale)
	return failures


# uri_decode and uri_file_decode of String and StringName, from Bag.replaced_uri_decodes, against
# the engine's methods called from GDScript: fixed cases, among them escapes cut short, bytes that
# are not UTF-8 and a byte order mark, every character up to 0x3000 alone and after an escape, a
# sample of the higher ones, then 10000 seeded random texts built from pieces of escapes. The
# engine prints an error for many of them, and the bindings call it for those. The seed is fixed
# so a failure repeats. Returns 1 on a mismatch.
func _check_replaced_uri_decodes(b2: Bag) -> int:
	var texts: PackedStringArray = ["", "a", "%", "%%", "%4", "%41", "%41%", "%41%4", "a%41b", "%4g", "%g4", "%G1", "%1G", "%ZZ",
		"%e9", "%E9", "%C3%A9", "%c3%a9", "%C3%a9", "%C3", "%C3x", "%C3%41", "%C3é", "é%A9", "%E6%97%A5", "%E6%97", "%E6%97x",
		"%F0%9F%98%80", "%F0%9F%98", "%EF%BB%BFa", "\ufeffa", "a\ufeff", "a%EF%BB%BF", "%00", "a%00b", "a+b", "+", "a%20b", "a%2Bb",
		"%ED%A0%80", "%C0%80", "%C1%81", "%E0%80%80", "%F0%80%80%80", "%F4%8F%BF%BF", "%F4%90%80%80", "%F8%88%80%80%80", "%FF",
		"%80", "%BF", "%7F", "%01", "a%20file%20name%20%281%29%20%C3%A9.txt", "100%", "100% sure", "%é", "%4é", "日本語"]
	for code: int in range(1, 0x3000):
		texts.append(String.chr(code))
		texts.append("%4" + String.chr(code))
	for code: int in range(0x3000, 0x110000, 97):
		# No String holds half of a surrogate pair.
		if code < 0xd800 or code > 0xdfff:
			texts.append(String.chr(code))
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261131
	var alphabet: Array[String] = ["%", "%", "%", "4", "1", "C3", "A9", "a9", "c3", "E6", "97", "A5", "F0", "9F", "98", "80", "G",
		"g", "+", "a", "é", "日", "0", "f", "E", "%C3%A9", "%20"]
	for round: int in 10000:
		var s := ""
		for i: int in rng.randi_range(0, 10):
			s += alphabet[rng.randi_range(0, alphabet.size() - 1)]
		texts.append(s)
	var want := PackedStringArray()
	var changed := 0
	for s: String in texts:
		for v: Variant in [s, StringName(s)]:
			want.append(v.uri_decode())
			want.append(v.uri_file_decode())
			changed += int(v.uri_decode() != s)
	var got: PackedStringArray = b2.replaced_uri_decodes(texts)
	if got.size() != want.size():
		print("FAIL: Bag.replaced_uri_decodes gave %d values, not %d" % [got.size(), want.size()])
		return 1
	for i: int in want.size():
		if got[i] != want[i]:
			print("FAIL: Bag.replaced_uri_decodes on %s, read %d, gave %s, not %s" % [texts[i / 4].c_escape(), i % 4,
					got[i].c_escape(), want[i].c_escape()])
			return 1
	if changed < 5000:
		print("FAIL: Bag.replaced_uri_decodes saw only %d texts decoded, too few to prove anything" % changed)
		return 1
	return 0


# validate_node_name, validate_filename and is_valid_unicode_identifier of String and StringName,
# from Bag.replaced_validates, against the engine's methods called from GDScript: fixed cases,
# every character up to 0x3000 alone and after a letter, a sample of the higher ones, then 20000
# seeded random texts. The seed is fixed so a failure repeats. Returns 1 on a mismatch.
func _check_replaced_validates(b2: Bag) -> int:
	var texts: PackedStringArray = ["", "a", "_", "1", "a1", "1a", "Player", "Player.Body:1", "@Node@2", "%Unique", "a/b\\c",
		"  name  ", "\tmy file: draft?.txt\n", " ", "   ", "a b", "<a>|\"b\"*", "100%", "héllo_wörld2", "日本語", "приве́т", "a·b",
		"x́", "́x", "𝒜𝒷", "a-b", "..", ":", " : ", "ａｂ１", "ⅷ", "a‍", "℘", "℮", "゛"]
	for code: int in range(1, 0x3000):
		texts.append(String.chr(code))
		texts.append("a" + String.chr(code))
	for code: int in range(0x3000, 0x110000, 97):
		# No String holds half of a surrogate pair.
		if code < 0xd800 or code > 0xdfff:
			texts.append(String.chr(code))
			texts.append("a" + String.chr(code))
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261128
	var alphabet: Array[String] = ["a", "B", "_", "1", " ", ".", ":", "/", "%", "é", "́", "\t", "?", "@"]
	for round: int in 20000:
		var s := ""
		for i: int in rng.randi_range(0, 8):
			s += alphabet[rng.randi_range(0, 13)]
		texts.append(s)
	var want := PackedStringArray()
	var valid := 0
	for s: String in texts:
		for v: Variant in [s, StringName(s)]:
			want.append(v.validate_node_name())
			want.append(v.validate_filename())
			want.append("1" if v.is_valid_unicode_identifier() else "0")
			valid += int(v.is_valid_unicode_identifier())
	var got: PackedStringArray = b2.replaced_validates(texts)
	if got.size() != want.size():
		print("FAIL: Bag.replaced_validates gave %d values, not %d" % [got.size(), want.size()])
		return 1
	for i: int in want.size():
		if got[i] != want[i]:
			print("FAIL: Bag.replaced_validates on %s, read %d, gave %s, not %s" % [texts[i / 6].c_escape(), i % 6,
					got[i].c_escape(), want[i].c_escape()])
			return 1
	if valid < 2000:
		print("FAIL: Bag.replaced_validates saw only %d valid identifiers, too few to prove anything" % valid)
		return 1
	return 0


# is_valid_html_color and is_valid_ip_address of String and StringName, from Bag.replaced_validity,
# against the engine's methods called from GDScript: fixed cases, then 12,000 texts each made from
# one of them by up to three edits (a character replaced, removed or inserted). Returns 1 on a
# mismatch.
func _check_replaced_validity(b2: Bag) -> int:
	var texts: PackedStringArray = ["", "#", "fff", "#fff", "#ffff", "#fffff", "#ffffff", "#fffffff", "#ffffffff", "#fffffffff",
		"FFF", "ff", "f", "#ff", "abcdef", "ABCDEF12", "#12345g", "##fff", "fff#", " fff", "#\u00e9ff", "1234567", "12345",
		"0.0.0.0", "127.0.0.1", "255.255.255.255", "256.0.0.1", "1.2.3", "1.2.3.4.5", "1..2.3", ".1.2.3", "1.2.3.", "1.2.3.4.",
		"01.02.03.04", "001.002.003.004", "0000.0.0.0", "1.2.3.a", "1.2.3.-4", " 1.2.3.4", "1.2.3.4 ", "1", ".", "...", "*",
		"::", "::1", "1::", ":", ":::", "::1::", "1:2:3:4:5:6:7:8", "1:2:3:4:5:6:7", "1:2:3:4:5:6:7:8:9", "1:2:3:4:5:6:7::",
		"::2:3:4:5:6:7:8", "1::3:4:5:6:7:8", "1:2:3:4:5:6:7:8:", ":1:2:3:4:5:6:7:8", "1:2:3:4:5:6:7::8", "1::8", "::8:",
		"2001:db8:85a3::8a2e:370:7334", "2001:0db8:85a3:0000:0000:8a2e:0370:7334", "2001:DB8::FFFF", "12345::", "1234::", "g::",
		"::ffff:127.0.0.1", "::FFFF:1.2.3.4", "0:0:0:0:0:ffff:1.2.3.4", "0:0:0:0:ffff:1.2.3.4", "::fffe:1.2.3.4", "1::ffff:1.2.3.4",
		"::ffff:1.2.3", "::ffff:256.2.3.4", "::1.2.3.4", "ffff:1.2.3.4", "::ffff:1234.2.3.4", "::ffff:1.2.3.4:", "0::ffff:1.2.3.4",
		"1:2:3:4:5:6:7:8:1.2.3.4", "::ffff:ffff:1.2.3.4", "ffff:ffff:ffff:ffff:ffff:ffff:ffff:ffff", "::ffff:", "a:b:c:d:e:f:0:1",
		"1111:2222:3333:4444:5555:6666:7777:8888", "1111:2222:3333:4444:5555:6666:7777:88888", "1.2.3.4:5", "1234567890123456",
		"1111:2222:3333:4444:5555:6666:7777:8888:", "0000:0000:0000:0000:0000:0000:0000:00001", "123.123.123.1234"]
	var alphabet := "0123456789abcfABF:.:.#g "
	var fixed := texts.size()
	var state := 20261115
	for i: int in 12000:
		var t := texts[i % fixed]
		for edit: int in 1 + i % 3:
			state = (state * 1103515245 + 12345) & 0x7fffffff
			var at := (state >> 8) % (t.length() + 1)
			var c := alphabet[(state >> 16) % alphabet.length()]
			match state % 3:
				0: t = t.left(at) + c + t.substr(at + 1)
				1: t = t.left(at) + t.substr(at + 1)
				_: t = t.left(at) + c + t.substr(at)
		texts.append(t)
	var want: PackedInt64Array = []
	for t: String in texts:
		for v: Variant in [t, StringName(t)]:
			want.append(int(v.is_valid_html_color()))
			want.append(int(v.is_valid_ip_address()))
	var got: PackedInt64Array = b2.replaced_validity(texts)
	if got.size() != want.size():
		print("FAIL: Bag.replaced_validity gave %d values, not %d" % [got.size(), want.size()])
		return 1
	var valid := 0
	for i: int in want.size():
		valid += want[i]
		if got[i] != want[i]:
			print("FAIL: Bag.replaced_validity on \"%s\", read %d, gave %d, not %d" % [texts[i / 4], i % 4, got[i], want[i]])
			return 1
	if valid < 2000:
		print("FAIL: Bag.replaced_validity saw only %d valid answers, too few to prove anything" % valid)
		return 1
	return 0


# What Arrays and Dictionaries say of their typing and read-only state, from
# Bag.replaced_container_flags, against the engine's methods called from GDScript. Returns 1 on a
# mismatch.
func _check_replaced_container_flags(b2: Bag) -> int:
	var typed_ints: Array[int] = [1, 2]
	var typed_nodes: Array[Node] = []
	var typed_names: Array[StringName] = [&"a"]
	var locked: Array = [1]
	locked.make_read_only()
	var locked_typed: Array[float] = [0.5]
	locked_typed.make_read_only()
	var by_name: Dictionary[String, int] = {"a": 1}
	var keyed: Dictionary[int, Variant] = {}
	var valued: Dictionary[Variant, Node] = {}
	var locked_dict: Dictionary = {1: 2}
	locked_dict.make_read_only()
	var locked_typed_dict: Dictionary[StringName, Vector2] = {}
	locked_typed_dict.make_read_only()
	var arrays: Array = [[], [1, "a"], typed_ints, typed_nodes, typed_names, locked, locked_typed]
	var dicts: Array = [{}, {1: 2}, by_name, keyed, valued, locked_dict, locked_typed_dict]
	for i: int in arrays.size():
		var a: Array = arrays[i]
		var d: Dictionary = dicts[i]
		var want: PackedInt64Array = [int(a.is_typed()), a.get_typed_builtin(), int(a.is_read_only()),
			int(d.is_typed()), int(d.is_typed_key()), int(d.is_typed_value()),
			d.get_typed_key_builtin(), d.get_typed_value_builtin(), int(d.is_read_only())]
		var got: PackedInt64Array = b2.replaced_container_flags(a, d)
		if got != want:
			print("FAIL: Bag.replaced_container_flags of pair %d gave %s, not %s" % [i, got, want])
			return 1
	return 0


# What Callables and Signals say of themselves, from Bag.replaced_callables, against the engine's
# methods called from GDScript: null ones, ones naming members of live and freed objects, members
# that do not exist, lambdas, and bound and unbound Callables, which are custom. Returns 1 on a
# mismatch, or when the Callables were not of all three kinds.
func _check_replaced_callables(b2: Bag) -> int:
	var node := Node.new()
	var counted := RefCounted.new()
	var freed := Node.new()
	var freed_call := Callable(freed, "queue_free")
	var freed_signal := Signal(freed, "ready")
	freed.free()
	var callables: Array[Callable] = [Callable(), Callable(node, "queue_free"),
		Callable(node, "no_such_method"), Callable(counted, "get_reference_count"), freed_call,
		func() -> void: pass, func(x: int) -> int: return x + counted.get_reference_count(),
		node.queue_free, node.queue_free.bind(1), Callable(node, "add_child").bind(node).unbind(1),
		Callable(counted, "no_such_method").bind(1, 2), b2.replaced_validity,
		Callable.create(node, "queue_free"), Callable().bind(1)]
	var signals: Array[Signal] = [Signal(), Signal(node, "ready"), node.ready, node.tree_exited,
		Signal(node, "no_such_signal"), freed_signal, Signal(counted, "no_such_signal")]
	var kinds: PackedInt64Array = [0, 0, 0]
	for i: int in callables.size() * signals.size():
		var c: Callable = callables[i % callables.size()]
		var s: Signal = signals[i % signals.size()]
		var want: PackedInt64Array = [int(c.is_null()), int(c.is_custom()), int(c.is_standard()),
			c.get_object_id(), c.hash(), c.get_bound_arguments_count(),
			c.get_unbound_arguments_count(), c.get_method().hash(), int(s.is_null()),
			s.get_object_id(), s.get_name().hash()]
		var got: PackedInt64Array = b2.replaced_callables(c, s)
		if got != want:
			print("FAIL: Bag.replaced_callables of pair %d gave %s, not %s" % [i, got, want])
			node.free()
			return 1
		for k: int in 3:
			kinds[k] += want[k]
	var made: Array = [null, node, counted, freed, 5, "text", Vector2(1, 2), [1], Callable(node, "queue_free")]
	var methods: Array[StringName] = [&"queue_free", &"get_reference_count", &"no_such_method", &"size"]
	for i: int in made.size() * methods.size():
		var v: Variant = made[i % made.size()]
		var m: StringName = methods[i / made.size()]
		var want_c: Callable = Callable.create(v, m)
		var got_c: Callable = b2.replaced_callable_create(v, m)
		if (got_c != want_c or got_c.is_standard() != want_c.is_standard()
				or got_c.get_object_id() != want_c.get_object_id() or got_c.get_method() != want_c.get_method()
				or got_c.hash() != want_c.hash()):
			print("FAIL: Bag.replaced_callable_create of %s and %s gave %s, not %s" % [v, m, got_c, want_c])
			node.free()
			return 1
	node.free()
	if kinds[0] == 0 or kinds[1] < 3 * signals.size() or kinds[2] < 3 * signals.size():
		print("FAIL: Bag.replaced_callables saw kinds %s, not enough of each" % kinds)
		return 1
	return 0


# Two scripts of one native class, to type containers with.
class _SameTypedA extends RefCounted:
	pass


class _SameTypedB extends RefCounted:
	pass


# is_same_typed of every pair of Arrays, and is_same_typed, is_same_typed_key and
# is_same_typed_value of every pair of Dictionaries, from Bag.replaced_same_typed, against the
# engine's methods called from GDScript. The containers are untyped, typed to builtin types, to
# classes and to scripts, each type twice so equal types in two containers are met. Returns 1 on a
# mismatch.
func _check_replaced_same_typed(b2: Bag) -> int:
	var arrays: Array = []
	var dicts: Array = []
	for round: int in 2:
		var ints: Array[int] = [round]
		var floats: Array[float] = []
		var names: Array[StringName] = []
		var nodes: Array[Node] = []
		var nodes2d: Array[Node2D] = []
		var refs: Array[RefCounted] = []
		var scripted_a: Array[_SameTypedA] = []
		var scripted_b: Array[_SameTypedB] = []
		arrays.append_array([[], [round, "a"], ints, floats, names, nodes, nodes2d, refs, scripted_a, scripted_b])
		var int_int: Dictionary[int, int] = {round: 1}
		var int_float: Dictionary[int, float] = {}
		var float_int: Dictionary[float, int] = {}
		var int_any: Dictionary[int, Variant] = {}
		var any_int: Dictionary[Variant, int] = {}
		var node_ref: Dictionary[Node, RefCounted] = {}
		var node_node: Dictionary[Node, Node] = {}
		var a_b: Dictionary[_SameTypedA, _SameTypedB] = {}
		var b_a: Dictionary[_SameTypedB, _SameTypedA] = {}
		var a_ref: Dictionary[_SameTypedA, RefCounted] = {}
		dicts.append_array([{}, {round: 2}, int_int, int_float, float_int, int_any, any_int, node_ref, node_node, a_b, b_a, a_ref])
	var same := 0
	for i: int in arrays.size() * dicts.size():
		var a: Array = arrays[i % arrays.size()]
		var d: Dictionary = dicts[i % dicts.size()]
		for j: int in arrays.size() * dicts.size():
			var b: Array = arrays[j % arrays.size()]
			var e: Dictionary = dicts[j % dicts.size()]
			var want: PackedInt64Array = [int(a.is_same_typed(b)), int(d.is_same_typed(e)),
				int(d.is_same_typed_key(e)), int(d.is_same_typed_value(e))]
			var got: PackedInt64Array = b2.replaced_same_typed(a, b, d, e)
			if got != want:
				print("FAIL: Bag.replaced_same_typed of pair %d, %d gave %s, not %s" % [i, j, got, want])
				return 1
			same += want[0] + want[1]
	if same < 100 or same == 2 * (arrays.size() * dicts.size()) ** 2:
		print("FAIL: Bag.replaced_same_typed saw %d equal types, too few or all" % same)
		return 1
	return 0


# The String and StringName number reads, from Bag.replaced_numbers, against the engine's methods
# called from GDScript: to_int, the bits of to_float, is_valid_int and is_valid_float of each text
# and of its StringName. Returns 1 on a mismatch.
func _check_replaced_numbers(b2: Bag, texts: PackedStringArray) -> int:
	var want: PackedInt64Array = []
	for t: String in texts:
		var n := StringName(t)
		for v: Variant in [t, n]:
			want.append(v.to_int())
			want.append(PackedFloat64Array([v.to_float()]).to_byte_array().decode_s64(0))
			want.append(int(v.is_valid_int()))
			want.append(int(v.is_valid_float()))
	var got: PackedInt64Array = b2.replaced_numbers(texts)
	if got != want:
		for i: int in want.size():
			if i >= got.size() or got[i] != want[i]:
				print("FAIL: Bag.replaced_numbers on %s, read %d, gave %s, not %d" % [texts[i / 8], i % 8, got[i] if i < got.size() else "nothing", want[i]])
				return 1
		print("FAIL: Bag.replaced_numbers gave %d values, not %d" % [got.size(), want.size()])
		return 1
	return 0


# The NodePath reads, from Bag.replaced_paths, against the engine's NodePath methods called from
# GDScript in the same order on a separate NodePath of each text, so each side fills its own caches.
# The out-of-range name and subname, and every read of the empty path, print the engine's errors.
func _check_replaced_paths(b2: Bag, texts: PackedStringArray) -> int:
	var want: Array = []
	for t: String in texts:
		var p: NodePath = NodePath(t)
		var names: int = p.get_name_count()
		var subnames: int = p.get_subname_count()
		want.append_array([p.is_empty(), p.is_absolute(), names, subnames])
		for k: int in range(0, names + 1):
			want.append(p.get_name(k))
		for k: int in range(-1, subnames):
			want.append(p.get_subname(k))
		for _k: int in 2:
			want.append(p.get_concatenated_names())
		for _k: int in 2:
			want.append(p.get_concatenated_subnames())
		for _k: int in 2:
			want.append(p.hash())
		want.append(p.get_concatenated_names())
		want.append(p.get_concatenated_subnames())
		want.append(true)
	var got: Array = b2.replaced_paths(texts)
	for i: int in want.size():
		if i >= got.size() or typeof(got[i]) != typeof(want[i]) or got[i] != want[i]:
			print("FAIL: Bag.replaced_paths, value %d, gave %s, not %s" % [i, got[i] if i < got.size() else "nothing", want[i]])
			return 1
	if got.size() != want.size():
		print("FAIL: Bag.replaced_paths gave %d values, not %d" % [got.size(), want.size()])
		return 1
	return 0


# NodePath get_as_property_path and slice from Bag.replaced_path_slices against the engine's methods
# called from GDScript, on paths with and without names, subnames and a leading '/', for every
# begin and end from past the start to past the end of the names and subnames taken together,
# except a begin after the end, where the engine prints an error, and for begins and ends past the
# 32-bit range. Each result is compared by text, by ==, and by every read: its counts, names,
# subnames, concatenations and hash. Returns 1 on a mismatch.
func _check_replaced_path_slices(b2: Bag) -> int:
	var texts: PackedStringArray = ["", "/", ".", "..", "a", "/root", "a/b", "/root/a/b", ":x", "/:x",
		"a:x", "/root/Main/Sprite:position:x", "../Player/Gun:rotation", "a/b/c:d:e:f", "日本/語:位置",
		"./a", "/a/b/c/d/e/f/g"]
	var jobs := PackedInt64Array()
	for i: int in texts.size():
		var p := NodePath(texts[i])
		var total: int = p.get_name_count() + p.get_subname_count()
		var ends: Array[int] = [1 << 32, (1 << 32) + 1, -(1 << 32) - 1]
		for at: int in range(-total - 2, total + 3):
			ends.append(at)
		for begin: int in ends:
			for end: int in ends:
				var b: int = clampi(_wrap32(begin), -total, total)
				var e: int = clampi(_wrap32(end), -total, total)
				if (b + total if b < 0 else b) <= (e + total if e < 0 else e):
					jobs.append_array([i, begin, end])
	var want: Array[NodePath] = []
	for t: String in texts:
		want.append(NodePath(t).get_as_property_path())
	for k: int in range(0, jobs.size(), 3):
		want.append(NodePath(texts[jobs[k]]).slice(jobs[k + 1], jobs[k + 2]))
	var got: Array = b2.replaced_path_slices(texts, jobs)
	if got.size() != want.size():
		print("FAIL: Bag.replaced_path_slices gave %d values, not %d" % [got.size(), want.size()])
		return 1
	for i: int in want.size():
		var what: String = "get_as_property_path of %s" % texts[i] if i < texts.size() else \
			"slice(%d, %d) of %s" % [jobs[(i - texts.size()) * 3 + 1], jobs[(i - texts.size()) * 3 + 2], texts[jobs[(i - texts.size()) * 3]]]
		if typeof(got[i]) != TYPE_NODE_PATH or got[i] != want[i] or _path_reads(got[i]) != _path_reads(want[i]):
			print("FAIL: Bag.replaced_path_slices, %s, gave %s, not %s" % [what, _path_reads(got[i]) if typeof(got[i]) == TYPE_NODE_PATH else got[i], _path_reads(want[i])])
			return 1
	return 0


# NodePath(String) from Bag.parsed_paths, which parses in house, against the engine's constructor
# called from GDScript: names, subnames and the absolute flag, the text and the hash, on absolute,
# relative and subname-only paths, repeated and empty pieces, names past the StringName cache's
# 64 characters, non-ASCII, and a NUL character, which the engine parses. Returns 1 on a mismatch.
func _check_parsed_paths(b2: Bag) -> int:
	var long_name: String = "n".repeat(70)
	var texts: PackedStringArray = ["", "/", "//", ".", "..", "a", "/a", "a/", "/a/", "a//b", "///a///b///",
		"a/b/c", "/root/Main/Sprite:position:x", ":", "::x", ":x", "/:x", "a:", "a:x:", "a:x:y", "a:b/c:d",
		"a/a/a:a:a", "../Player/Gun:rotation", "%Unique/b:c", "日本/語:位置", long_name + "/" + long_name + ":" + long_name,
		"a" + "\uFFFD" + "b", "a:" + "\uFFFD", "\uffff/\u0001:\u00e9"]
	var got: Array = b2.parsed_paths(texts)
	if got.size() != texts.size() * 2:
		print("FAIL: Bag.parsed_paths gave %d paths, not %d" % [got.size(), texts.size() * 2])
		return 1
	for i: int in got.size():
		var want := NodePath(texts[i / 2])
		var p: NodePath = got[i]
		var same: bool = p == want and String(p) == String(want) and p.hash() == want.hash() \
			and p.is_absolute() == want.is_absolute() and p.get_name_count() == want.get_name_count() \
			and p.get_subname_count() == want.get_subname_count()
		for k: int in mini(p.get_name_count(), want.get_name_count()):
			same = same and p.get_name(k) == want.get_name(k)
		for k: int in mini(p.get_subname_count(), want.get_subname_count()):
			same = same and p.get_subname(k) == want.get_subname(k)
		if not same:
			print("FAIL: Bag.parsed_paths [%d] of %s gave %s, not %s" % [i, texts[i / 2].c_escape(), String(p).c_escape(), String(want).c_escape()])
			return 1
	return 0


# String(NodePath) from Bag.replaced_path_texts against the engine's constructor called from
# GDScript, on parsed paths, their property paths and every slice of them, which the in-house
# NodePath builds: absolute and relative, with and without subnames, empty, "/" alone, subnames
# with no names, empty subnames, and non-ASCII. Returns 1 on a mismatch.
func _check_replaced_path_texts(b2: Bag) -> int:
	var texts: PackedStringArray = ["", "/", ".", "..", "a", "/root", "a/b", "/root/a/b", ":x", "/:x",
		"a:x", "/root/Main/Sprite:position:x", "../Player/Gun:rotation", "a/b/c:d:e:f", "日本/語:位置",
		"./a", "/a/b/c/d/e/f/g", "a:", "a::b", "::", "/:", "a//b", "a/b/", "%Unique/b:c", "\u0001/\uffff"]
	var want := PackedStringArray()
	for t: String in texts:
		var p := NodePath(t)
		want.append(String(p))
		want.append(String(p.get_as_property_path()))
		var total: int = p.get_name_count() + p.get_subname_count()
		for begin: int in total + 1:
			for end: int in range(begin, total + 1):
				want.append(String(p.slice(begin, end)))
	var got: PackedStringArray = b2.replaced_path_texts(texts)
	if got.size() != want.size():
		print("FAIL: Bag.replaced_path_texts gave %d Strings, not %d" % [got.size(), want.size()])
		return 1
	for i: int in want.size():
		if got[i] != want[i]:
			print("FAIL: Bag.replaced_path_texts [%d] gave %s, not %s" % [i, got[i].c_escape(), want[i].c_escape()])
			return 1
	return 0


# `x` read as a 32-bit int, as the engine reads an int argument.
func _wrap32(x: int) -> int:
	x &= 0xffffffff
	return x - (1 << 32) if x >= (1 << 31) else x


# Bag.multimesh_fill and multimesh_move against the buffer layout RenderingServer.multimesh_set_buffer
# takes, read back from the server, which headless keeps as sent. The read after the fill must not
# change when the move writes the batch again, since the server shares the buffer it was sent.
func _check_multimesh_batch(b2: Bag) -> int:
	var rs := RenderingServer
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261126
	var failures := 0
	# is_2d, colors, custom, allocate (false: a MultiMesh resource set up to match).
	for config: Array in [[false, false, false, true], [false, true, true, false], [true, true, false, true], [true, false, true, false], [false, false, true, true]]:
		var is_2d: bool = config[0]
		var colors: bool = config[1]
		var custom: bool = config[2]
		var allocate: bool = config[3]
		var n := 37
		var axes := PackedVector3Array()
		var tints := PackedColorArray()
		var moved := PackedVector3Array()
		for i: int in n:
			for k: int in 4:
				axes.append(Vector3(rng.randf_range(-100, 100), rng.randf_range(-100, 100), rng.randf_range(-100, 100)))
			tints.append(Color(rng.randf(), rng.randf(), rng.randf(), rng.randf()))
			tints.append(Color(rng.randf_range(-9, 9), rng.randf_range(-9, 9), rng.randf_range(-9, 9), rng.randf_range(-9, 9)))
			moved.append(Vector3(rng.randf_range(-100, 100), rng.randf_range(-100, 100), rng.randf_range(-100, 100)))
		var mm: MultiMesh = null
		var rid: RID
		if allocate:
			rid = rs.multimesh_create()
		else:
			mm = MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_2D if is_2d else MultiMesh.TRANSFORM_3D
			mm.use_colors = colors
			mm.use_custom_data = custom
			mm.instance_count = n
			rid = mm.get_rid()
		b2.multimesh_fill(rid, is_2d, colors, custom, allocate, false, axes, tints, n - 1)
		var first: PackedFloat32Array = rs.multimesh_get_buffer(rid)
		var want := _multimesh_layout(is_2d, colors, custom, axes, tints, PackedVector3Array())
		b2.multimesh_move(moved, n, -1)
		var second: PackedFloat32Array = rs.multimesh_get_buffer(rid)
		var want_moved := _multimesh_layout(is_2d, colors, custom, axes, tints, moved)
		if first != want or second != want_moved:
			print("FAIL: multimesh batch ", config, " fill ", first == want, " move ", second == want_moved)
			failures += 1
		b2.multimesh_done()
		if allocate:
			rs.free_rid(rid)
	return failures


# The multimesh_set_buffer floats of `axes` and `tints` as Bag.multimesh_fill reads them, with each
# origin replaced by `moved`'s when it is not empty.
func _multimesh_layout(is_2d: bool, colors: bool, custom: bool, axes: PackedVector3Array, tints: PackedColorArray, moved: PackedVector3Array) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for i: int in axes.size() / 4:
		var o: Vector3 = moved[i] if not moved.is_empty() else axes[4 * i + 3]
		if is_2d:
			var t := Transform2D(Vector2(axes[4 * i].x, axes[4 * i].y), Vector2(axes[4 * i + 1].x, axes[4 * i + 1].y), Vector2(o.x, o.y))
			out.append_array([t.x.x, t.y.x, 0.0, t.origin.x, t.x.y, t.y.y, 0.0, t.origin.y])
		else:
			var t := Transform3D(axes[4 * i], axes[4 * i + 1], axes[4 * i + 2], o)
			for r: int in 3:
				out.append_array([t.basis[0][r], t.basis[1][r], t.basis[2][r], t.origin[r]])
		if colors:
			var c: Color = tints[2 * i]
			out.append_array([c.r, c.g, c.b, c.a])
		if custom:
			var d: Color = tints[2 * i + 1]
			out.append_array([d.r, d.g, d.b, d.a])
	return out


# Every read of NodePath `p`, for _check_replaced_path_slices to compare.
func _path_reads(p: NodePath) -> Array:
	var r: Array = [str(p), p.is_empty(), p.is_absolute(), p.get_name_count(), p.get_subname_count()]
	for k: int in p.get_name_count():
		r.append(p.get_name(k))
	for k: int in p.get_subname_count():
		r.append(p.get_subname(k))
	r.append_array([p.get_concatenated_names(), p.get_concatenated_subnames(), p.hash()])
	return r


# _check_replaced_ops on seeded random Strings over a small alphabet with both cases, so most
# needles match somewhere, with and without case. The seed is fixed so a failure repeats.
func _check_replaced_random(b2: Bag) -> int:
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261112
	var alphabet: Array[String] = ["a", "A", "b", "-", "日", "é", "É"]
	var failures := 0
	for round: int in 3000:
		var hay := ""
		for k: int in rng.randi_range(0, 40):
			hay += alphabet[rng.randi_range(0, alphabet.size() - 1)]
		var needle := ""
		for k: int in rng.randi_range(0, 5):
			needle += alphabet[rng.randi_range(0, alphabet.size() - 1)]
		# Half the needles come from the String itself, so begins_with and ends_with also match.
		if round % 2 == 0 and not hay.is_empty():
			var at := rng.randi_range(0, hay.length() - 1)
			needle = hay.substr(at, rng.randi_range(1, 5))
		var from := rng.randi_range(-45, 45)
		var to := rng.randi_range(-5, 45)
		failures += _check_replaced_ops(b2, hay, needle, from, to)
		var with: String = ["", "x", "日é", "AbA"][rng.randi_range(0, 3)]
		failures += _check_replaced_strs(b2, hay, needle, with, rng.randi() % 2 == 0, rng.randi_range(-1, 3))
		failures += _check_replaced_matches(b2, hay, needle)
	return failures


# Slot ranges, as (first, end, ulps) triples, of the results built last that depend on a sine or
# cosine, each with the TRIG_ULPS-style bound it is held to.
var _trig_spans: PackedInt32Array = PackedInt32Array()
# Where _vector_results, and so Bag.replaced_vectors, put Vector2.from_angle(x): set by each
# _vector_results call, so an edit to the list ahead of it moves the slot with it.
var _from_angle_slot: int = -1
# How far a marked result may sit from the engine's, in units in the last place of its largest
# component. The differences measured stay within four.
const TRIG_ULPS: float = 16.0


# Marks a result that depends on a sine or cosine. The Odin procs round those two correctly and the
# engine's C library does not always, so such a result may differ from the engine's in its last
# bits. The encoders note the slots a marked result fills; it must fill them with f32 bits. `ulps`
# widens the bound for a result that magnifies the sine's error.
func _trig(v: Variant, ulps: float = TRIG_ULPS) -> Array:
	return [v, ulps]


# The bound for a spherical cubic interpolation at weight `w`. From 4.8 the engine takes the cubic
# in the space of the ends' slerp, so a last-bit difference in that slerp's sine reaches the result
# scaled by up to the cube of the weight; the differences measured at |w| up to 2 stay within 110.
func _cubic_ulps(w: float) -> float:
	var s := maxf(1.0, absf(w))
	return minf(2.0 * TRIG_ULPS * s * s * s, 1e6) if is_finite(s) else TRIG_ULPS


# The floats of `a` as their bits, every NaN as one value.
func _float_bits(a: PackedFloat32Array) -> PackedInt64Array:
	var bytes := a.to_byte_array()
	var o := PackedInt64Array()
	for k: int in a.size():
		o.append(0x7fc00000 if is_nan(a[k]) else bytes.decode_u32(4 * k))
	return o


# Whether slot `at` lies in a marked result of `spans` and `got` is within its bound of `want`
# there, measured against the largest finite component the engine gave that result.
func _trig_close(spans: PackedInt32Array, got: PackedInt64Array, want: PackedInt64Array, at: int) -> bool:
	for s: int in spans.size() / 3:
		if at < spans[3 * s] or at >= spans[3 * s + 1]:
			continue
		var largest := 0.0
		for k: int in range(spans[3 * s], spans[3 * s + 1]):
			var e := absf(_f32_bits(want[k]))
			if is_finite(e):
				largest = maxf(largest, e)
		return absf(_f32_bits(got[at]) - _f32_bits(want[at])) <= spans[3 * s + 2] * 1.1920929e-07 * largest
	return false


# The first slot where `got` differs from `want`, or -1 when none does. Slots must match bit for
# bit, except those of a marked result, which must be close (see _trig). Forgets the marks.
func _first_mismatch(got: PackedInt64Array, want: PackedInt64Array) -> int:
	var spans := _trig_spans
	_trig_spans = PackedInt32Array()
	if got == want:
		return -1
	if got.size() != want.size():
		return mini(got.size(), want.size())
	for at: int in want.size():
		if got[at] != want[at] and not _trig_close(spans, got, want, at):
			return at
	return -1


# Vector2.from_angle returns the cosine and sine the Odin procs compute. Both must be the f32
# nearest the exact value; the engine's double-precision sin and cos, rounded to f32, give that
# for these angles: every magnitude from 2^-30 to 2^40, and the angles near multiples of PI / 2.
func _check_sine_cosine(b2: Bag) -> int:
	var failures := 0
	_vector_results(Vector4.ZERO, Vector4.ZERO, Vector4.ZERO, Vector4.ZERO, Vector2.RIGHT, Vector3.BACK, 0.0, 0.0, 0.0, 0.0)
	_trig_spans.clear()
	var slot := _from_angle_slot
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261114
	for round: int in 4000:
		var x := rng.randf_range(-1, 1) * pow(2.0, rng.randi_range(-30, 40))
		if round % 8 == 0:
			x = rng.randi_range(-64, 64) * PI / 2 + rng.randf_range(-1e-4, 1e-4)
		x = PackedFloat32Array([x])[0]
		var want := _float_bits(PackedFloat32Array([cos(x), sin(x)]))
		var got: PackedFloat32Array = b2.replaced_vectors(Vector4.ZERO, Vector4.ZERO, Vector4.ZERO, Vector4.ZERO,
			Vector2.RIGHT, Vector3.BACK, 0.0, x, 0.0, 0.0)
		if _float_bits(got.slice(slot, slot + 2)) != want:
			failures += 1
			print("FAIL: cosine and sine of %s are %s, not (%s, %s)" % [x, got.slice(slot, slot + 2), cos(x), sin(x)])
	return failures


# Appends `v` to `out` as floats, as Bag.replaced_vectors does: a vector by component, a Basis row
# by row, a boolean or an index as its number.
func _put_result(out: PackedFloat32Array, v: Variant) -> void:
	match typeof(v):
		TYPE_VECTOR2:
			out.append_array([v.x, v.y])
		TYPE_VECTOR3:
			out.append_array([v.x, v.y, v.z])
		TYPE_VECTOR4:
			out.append_array([v.x, v.y, v.z, v.w])
		TYPE_BASIS:
			for row: int in 3:
				for col: int in 3:
					out.append(v[col][row])
		TYPE_ARRAY:
			var from := out.size()
			_put_result(out, v[0])
			_trig_spans.append_array([from, out.size(), int(v[1])])
		_:
			out.append(float(v))


# The engine's own Vector2, Vector3 and Vector4 methods, in Bag.replaced_vectors' order.
# Vector2.inverse is new in 4.8, and 4.7 cannot parse a call to it, so the call is in a script
# loaded only on 4.8 and later. 4.7 gets the method's definition, 1 / x per component, which rounds
# the same.
var _vector2_inverse_script: GDScript = load("res://vector2_inverse.gd") if Engine.get_version_info().hex >= 0x040800 else null


func _vector2_inverse(v: Vector2) -> Vector2:
	return _vector2_inverse_script.of(v) if _vector2_inverse_script != null else Vector2(1.0 / v.x, 1.0 / v.y)


func _vector_results(a: Vector4, b: Vector4, c: Vector4, d: Vector4, n2: Vector2, n3: Vector3, w: float, x: float, y: float, z: float) -> PackedFloat32Array:
	var o := PackedFloat32Array()
	var a2 := Vector2(a.x, a.y)
	var b2 := Vector2(b.x, b.y)
	var c2 := Vector2(c.x, c.y)
	var d2 := Vector2(d.x, d.y)
	for v: Variant in [a2.angle(), a2.angle_to(b2), a2.angle_to_point(b2), a2.direction_to(b2),
			a2.distance_to(b2), a2.distance_squared_to(b2), a2.length(), a2.length_squared(),
			a2.limit_length(x), a2.normalized(), a2.is_normalized(), a2.is_equal_approx(b2),
			a2.is_zero_approx(), a2.is_finite(), _vector2_inverse(a2), a2.posmod(x), a2.posmodv(b2), a2.project(b2),
			a2.lerp(b2, w), _trig(a2.slerp(b2, w)), a2.cubic_interpolate(b2, c2, d2, w),
			a2.cubic_interpolate_in_time(b2, c2, d2, w, x, y, z), a2.bezier_interpolate(b2, c2, d2, w),
			a2.bezier_derivative(b2, c2, d2, w), a2.max_axis_index(), a2.min_axis_index(),
			a2.move_toward(b2, x), _trig(a2.rotated(x)), a2.orthogonal(), a2.floor(), a2.ceil(), a2.round(),
			a2.aspect(), a2.dot(b2), a2.slide(n2), a2.bounce(n2), a2.reflect(n2), a2.cross(b2), a2.abs(),
			a2.sign(), a2.clamp(b2, c2), a2.clampf(y, z), a2.snapped(b2), a2.snappedf(x), a2.min(b2),
			a2.minf(x), a2.max(b2), a2.maxf(x)]:
		_put_result(o, v)
	_from_angle_slot = o.size()
	for v: Variant in [_trig(Vector2.from_angle(x)), Vector2(x, y), Vector2(Vector2i(int(x), int(y)))]:
		_put_result(o, v)
	var a3 := Vector3(a.x, a.y, a.z)
	var b3 := Vector3(b.x, b.y, b.z)
	var c3 := Vector3(c.x, c.y, c.z)
	var d3 := Vector3(d.x, d.y, d.z)
	for v: Variant in [a3.angle_to(b3), a3.signed_angle_to(b3, n3), a3.direction_to(b3),
			a3.distance_to(b3), a3.distance_squared_to(b3), a3.length(), a3.length_squared(),
			a3.limit_length(x), a3.normalized(), a3.is_normalized(), a3.is_equal_approx(b3),
			a3.is_zero_approx(), a3.is_finite(), a3.inverse(), a3.clamp(b3, c3), a3.clampf(y, z),
			a3.snapped(b3), a3.snappedf(x), _trig(a3.rotated(n3, x)), a3.lerp(b3, w), _trig(a3.slerp(b3, w)),
			a3.cubic_interpolate(b3, c3, d3, w), a3.cubic_interpolate_in_time(b3, c3, d3, w, x, y, z),
			a3.bezier_interpolate(b3, c3, d3, w), a3.bezier_derivative(b3, c3, d3, w),
			a3.move_toward(b3, x), a3.dot(b3), a3.cross(b3), a3.outer(b3), a3.abs(), a3.floor(),
			a3.ceil(), a3.round(), a3.posmod(x), a3.posmodv(b3), a3.project(b3), a3.slide(n3),
			a3.bounce(n3), a3.reflect(n3), a3.sign(), a3.octahedron_encode(), a3.min(b3), a3.minf(x),
			a3.max(b3), a3.maxf(x), Vector3.octahedron_decode(a2), a3.min_axis_index(),
			a3.max_axis_index(), Vector3(x, y, z), Vector3(Vector3i(int(x), int(y), int(z)))]:
		_put_result(o, v)
	for v: Variant in [a.min_axis_index(), a.max_axis_index(), a.length(), a.length_squared(), a.abs(),
			a.sign(), a.floor(), a.ceil(), a.round(), a.lerp(b, w), a.cubic_interpolate(b, c, d, w),
			a.cubic_interpolate_in_time(b, c, d, w, x, y, z), a.posmod(x), a.posmodv(b), a.snapped(b),
			a.snappedf(x), a.clamp(b, c), a.clampf(y, z), a.normalized(), a.is_normalized(),
			a.direction_to(b), a.distance_to(b), a.distance_squared_to(b), a.dot(b), a.inverse(),
			a.is_equal_approx(b), a.is_zero_approx(), a.is_finite(), a.min(b), a.minf(x), a.max(b),
			a.maxf(x), Vector4(w, x, y, z), Vector4(Vector4i(int(w), int(x), int(y), int(z)))]:
		_put_result(o, v)
	return o


# One Bag.replaced_vectors call against _vector_results, compared bit for bit, so signed zeros
# count, except that any NaN matches any NaN: which NaN an operation keeps depends on the order the
# compiler puts its operands in. Returns 1 on a mismatch.
func _check_vector_case(b2: Bag, a: Vector4, b: Vector4, c: Vector4, d: Vector4, n2: Vector2, n3: Vector3, w: float, x: float, y: float, z: float) -> int:
	var want := _vector_results(a, b, c, d, n2, n3, w, x, y, z)
	var got: PackedFloat32Array = b2.replaced_vectors(a, b, c, d, n2, n3, w, x, y, z)
	var got_bits := got.to_byte_array().to_int32_array()
	var want_bits := want.to_byte_array().to_int32_array()
	if got_bits == want_bits:
		_trig_spans.clear()
		return 0
	var at := _first_mismatch(_float_bits(got), _float_bits(want))
	if at < 0:
		return 0
	print("FAIL: Bag.replaced_vectors(%s, %s, %s, %s, %s, %s, %s, %s, %s, %s) differs at %d of %d: %s, not %s" % [a, b, c, d, n2, n3, w, x, y, z, at, want.size(), got.slice(at, at + 4), want.slice(at, at + 4)])
	return 1


# The vector procs that replace engine methods, on edge cases (zeros, signed zeros, halves, units,
# infinities and NaNs, zero times and steps, normals that are not normalized) and then on seeded
# random vectors, some with integer and half components so floor, round and snapped meet ties.
func _check_replaced_vectors(b2: Bag) -> int:
	var failures := 0
	var inf := INF
	# GDScript pools equal constants, so a literal -0.0 becomes +0.0; build it at run time.
	var neg_zero := -float(Time.get_ticks_msec() * 0)
	var edges: Array[Vector4] = [Vector4.ZERO, Vector4(neg_zero, 0, neg_zero, 0), Vector4(1, 0, 0, 0),
		Vector4(0, 1, 0, 0), Vector4(0.5, -0.5, 2.5, -2.5), Vector4(1.5, -1.5, 3, -3),
		Vector4(inf, 1, 2, 3), Vector4(1, -inf, 2, 3), Vector4(NAN, 0, 0, 0), Vector4(3, 4, 0, 0),
		Vector4(-3, 4, -12, 0.25), Vector4(1e-6, -1e-6, 1e-7, 0), Vector4(1e20, 1e20, -1e20, 1e20)]
	var normals2: Array[Vector2] = [Vector2(1, 0), Vector2(0.6, 0.8), Vector2(2, 0), Vector2.ZERO, Vector2(1.0002, 0)]
	var normals3: Array[Vector3] = [Vector3(0, 0, 1), Vector3(0.6, 0, -0.8), Vector3(1, 1, 0), Vector3.ZERO, Vector3(0, 0, 1.0002)]
	var scalars: Array = [[0.5, 1.0, -1.0, 2.0], [0.0, 0.0, 0.0, 0.0], [1.0, 0.5, 0.0, 1.0],
		[-0.25, 2.5, 1.0, 1.0], [1.5, -3.0, 2.0, -2.0], [0.0, 0.25, -0.5, 0.75]]
	for i: int in edges.size():
		for j: int in [0, 3, 5, 9]:
			var a := edges[i]
			var b := edges[(i + j) % edges.size()]
			var s: Array = scalars[(i + j) % scalars.size()]
			failures += _check_vector_case(b2, a, b, edges[(i + 2) % edges.size()], edges[(i + 7) % edges.size()],
				normals2[(i + j) % normals2.size()], normals3[(i + j) % normals3.size()], s[0], s[1], s[2], s[3])
	# 5.35 / 0.1 and -4.05 / 0.3 land on a tie only when snapped divides in double.
	failures += _check_vector_case(b2, Vector4(5.35, -4.05, 5.35, -4.05), Vector4(0.1, 0.3, 0.1, 0.3),
		edges[2], edges[3], normals2[0], normals3[0], 0.5, 0.1, 0.0, 1.0)
	# A delta equal to the length must return the target exactly, not v + vd / l * delta.
	failures += _check_vector_case(b2, Vector4.ZERO, Vector4(1, 1, 0, 0), edges[2], edges[3],
		normals2[0], normals3[0], 0.5, Vector2(1, 1).length(), 0.0, 1.0)
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261112
	for round: int in 2000:
		var v: Array[Vector4] = []
		for k: int in 4:
			var e := Vector4()
			for m: int in 4:
				match rng.randi_range(0, 5):
					0: e[m] = float(rng.randi_range(-4, 4))
					1: e[m] = rng.randi_range(-8, 8) * 0.5
					_: e[m] = rng.randf_range(-10, 10)
			v.append(e)
		var n2 := Vector2.from_angle(rng.randf_range(-PI, PI))
		var n3 := Vector3(rng.randf_range(-1, 1), rng.randf_range(-1, 1), rng.randf_range(-1, 1)).normalized()
		if round % 4 == 0:
			v[1] = v[0] * rng.randf_range(-2, 2)
		failures += _check_vector_case(b2, v[0], v[1], v[2], v[3], n2, n3, rng.randf_range(-0.5, 1.5),
			rng.randf_range(-6, 6), rng.randf_range(-3, 1), rng.randf_range(0, 4))
	return failures


# Appends `v` to `out` as integers: a vector by component, a float as its bits, an int as itself.
func _put_int_result(out: PackedInt64Array, v: Variant) -> void:
	match typeof(v):
		TYPE_VECTOR2I:
			out.append_array([v.x, v.y])
		TYPE_VECTOR3I:
			out.append_array([v.x, v.y, v.z])
		TYPE_VECTOR4I:
			out.append_array([v.x, v.y, v.z, v.w])
		TYPE_FLOAT:
			out.append(PackedFloat64Array([v]).to_byte_array().decode_s64(0))
		_:
			out.append(int(v))


# The engine's Vector2i, Vector3i and Vector4i methods in the order Bag.replaced_vectorsi calls
# the Odin procs.
func _vectori_results(a: Vector4i, b: Vector4i, c: Vector4i, x: int, y: int, f: Vector4) -> PackedInt64Array:
	var o := PackedInt64Array()
	var a2 := Vector2i(a.x, a.y)
	var b2 := Vector2i(b.x, b.y)
	var c2 := Vector2i(c.x, c.y)
	for v: Variant in [Vector2i(), Vector2i(a2), Vector2i(Vector2(f.x, f.y)), Vector2i(x, y), a2.aspect(),
			a2.max_axis_index(), a2.min_axis_index(), a2.distance_to(b2), a2.distance_squared_to(b2),
			a2.length(), a2.length_squared(), a2.sign(), a2.abs(), a2.clamp(b2, c2), a2.clampi(x, y),
			a2.snapped(b2), a2.snappedi(x), a2.min(b2), a2.mini(x), a2.max(b2), a2.maxi(x)]:
		_put_int_result(o, v)
	var a3 := Vector3i(a.x, a.y, a.z)
	var b3 := Vector3i(b.x, b.y, b.z)
	var c3 := Vector3i(c.x, c.y, c.z)
	for v: Variant in [Vector3i(), Vector3i(a3), Vector3i(Vector3(f.x, f.y, f.z)), Vector3i(x, y, x),
			a3.max_axis_index(), a3.min_axis_index(), a3.distance_to(b3), a3.distance_squared_to(b3),
			a3.length(), a3.length_squared(), a3.sign(), a3.abs(), a3.clamp(b3, c3), a3.clampi(x, y),
			a3.snapped(b3), a3.snappedi(x), a3.min(b3), a3.mini(x), a3.max(b3), a3.maxi(x)]:
		_put_int_result(o, v)
	for v: Variant in [Vector4i(), Vector4i(a), Vector4i(f), Vector4i(x, y, y, x),
			a.max_axis_index(), a.min_axis_index(), a.distance_to(b), a.distance_squared_to(b),
			a.length(), a.length_squared(), a.sign(), a.abs(), a.clamp(b, c), a.clampi(x, y),
			a.snapped(b), a.snappedi(x), a.min(b), a.mini(x), a.max(b), a.maxi(x)]:
		_put_int_result(o, v)
	return o


func _check_vectori_case(b2: Bag, a: Vector4i, b: Vector4i, c: Vector4i, x: int, y: int, f: Vector4) -> int:
	var want := _vectori_results(a, b, c, x, y, f)
	var got: PackedInt64Array = b2.replaced_vectorsi(a, b, c, x, y, f)
	if got == want:
		return 0
	var at := 0
	while at < mini(got.size(), want.size()) and got[at] == want[at]:
		at += 1
	print("FAIL: Bag.replaced_vectorsi(%s, %s, %s, %d, %d, %s) differs at %d of %d: %s, not %s" % [a, b, c, x, y, f, at, want.size(), got.slice(at, at + 4), want.slice(at, at + 4)])
	return 1


# The int vector procs that replace engine methods, on edge cases (zero, units, the int32 limits,
# whose differences and snaps wrap, zero and negative steps, scalars past int32 that truncate,
# floats that truncate or fall out of range) and then on seeded random vectors.
func _check_replaced_vectorsi(b2: Bag) -> int:
	var failures := 0
	var top := 2147483647
	var low := -2147483648
	var edges: Array[Vector4i] = [Vector4i.ZERO, Vector4i(1, -1, 0, 2), Vector4i(2, 2, 2, 2),
		Vector4i(-7, 7, 3, -3), Vector4i(top, low, top, low), Vector4i(low, top, -1, 1),
		Vector4i(top, top, low, low), Vector4i(46341, -46341, 65536, -65536), Vector4i(0, 0, 1, 1),
		Vector4i(5, 3, 5, 3), Vector4i(-2, -4, -6, -8), Vector4i(1073741824, -1073741824, 3, 0)]
	var scalars: Array = [[0, 0], [1, -1], [2, 5], [-3, 3], [top, low], [4294967298, -4294967291],
		[3, 2], [-1, 7]]
	var floats: Array[Vector4] = [Vector4(0.5, -0.5, 1.9, -1.9), Vector4(INF, -INF, NAN, 0),
		Vector4(3e9, -3e9, 2147483520.0, -2147483648.0), Vector4(1e-30, -1e30, 7, -7.99),
		Vector4(2147483648.0, -2147483904.0, 2147483392.0, 0.5)]
	for i: int in edges.size():
		for j: int in [0, 1, 4, 7]:
			var s: Array = scalars[(i + j) % scalars.size()]
			failures += _check_vectori_case(b2, edges[i], edges[(i + j) % edges.size()],
				edges[(i + j + 3) % edges.size()], s[0], s[1], floats[(i + j) % floats.size()])
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261113
	for round: int in 2000:
		var v: Array[Vector4i] = []
		for k: int in 3:
			var e := Vector4i()
			for m: int in 4:
				match rng.randi_range(0, 4):
					0: e[m] = rng.randi_range(-2147483648, 2147483647)
					1: e[m] = [top, low, 0][rng.randi_range(0, 2)]
					_: e[m] = rng.randi_range(-9, 9)
			v.append(e)
		var f := Vector4(rng.randf_range(-20, 20), rng.randf_range(-3e9, 3e9), rng.randf_range(-1, 1), rng.randf_range(-1e5, 1e5))
		failures += _check_vectori_case(b2, v[0], v[1], v[2], rng.randi_range(-9, 9), rng.randi_range(-9, 9), f)
	return failures



# Appends `v` as Bag.replaced_colors does: a Color by the bits of each float component, a float
# as its bits, a bool or int as itself, and every NaN as one value.
func _put_color_result(out: PackedInt64Array, v: Variant) -> void:
	match typeof(v):
		TYPE_COLOR:
			for k: int in 4:
				var e: float = v[k]
				out.append(0x7fc00000 if is_nan(e) else PackedFloat32Array([e]).to_byte_array().decode_u32(0))
		TYPE_FLOAT:
			out.append(0x7ff8000000000000 if is_nan(v) else PackedFloat64Array([v]).to_byte_array().decode_s64(0))
		TYPE_ARRAY:
			assert(typeof(v[0]) == TYPE_COLOR, "a marked result must be stored as f32 bits")
			var from := out.size()
			_put_color_result(out, v[0])
			_trig_spans.append_array([from, out.size(), int(v[1])])
		_:
			out.append(int(v))


# The engine's Color methods in the order Bag.replaced_colors calls the Odin procs.
func _color_results(a: Color, b: Color, c: Color, x: float, n: int) -> PackedInt64Array:
	var o := PackedInt64Array()
	for v: Variant in [Color(), Color(a), Color(a, x), Color(x, b.g, b.b), Color(x, b.g, b.b, c.a),
			a.to_argb32(), a.to_abgr32(), a.to_rgba32(), a.to_argb64(), a.to_abgr64(), a.to_rgba64(),
			a.clamp(b, c), a.inverted(), a.lerp(b, x), a.lightened(x), a.darkened(x), a.blend(b),
			a.get_luminance(), a.srgb_to_linear(), a.linear_to_srgb(), a.is_equal_approx(b),
			Color.hex(n), Color.hex64(n), Color.from_hsv(x, a.g, a.b, a.a),
			Color.from_hsv(a.r, b.g, a.b, x), Color.from_rgbe9995(n),
			Color.from_rgba8(n, n >> 40, n % 300, -n)]:
		_put_color_result(o, v)
	return o


func _check_color_case(b2: Bag, a: Color, b: Color, c: Color, x: float, n: int) -> int:
	var want := _color_results(a, b, c, x, n)
	var got: PackedInt64Array = b2.replaced_colors(a, b, c, x, n)
	if got == want:
		return 0
	var at := 0
	while at < mini(got.size(), want.size()) and got[at] == want[at]:
		at += 1
	print("FAIL: Bag.replaced_colors(%s, %s, %s, %s, %d) differs at %d of %d: %s, not %s" % [a, b, c, x, n, at, want.size(), got.slice(at, at + 4), want.slice(at, at + 4)])
	return 1


# The Color procs that replace engine methods, on edge cases (zero, white, signed zeros, values
# outside 0 to 1 and outside int32 once scaled, infinities, NaNs, the sRGB thresholds, channels a
# half step from a byte, transparent colors, and 17700158, the least float whose srgb_to_linear
# depends on the last bit of the double 1 / 1.055) and then on seeded random colors.
func _check_replaced_colors(b2: Bag) -> int:
	var failures := 0
	var nz := -float(Time.get_ticks_msec() * 0)
	var edges: Array[Color] = [Color(0, 0, 0, 0), Color(1, 1, 1, 1), Color(nz, nz, 0, nz),
		Color(0.5, 0.25, 0.75, 0.5),
		Color(0.5, 0.25, 0.75, 1), Color(-0.5, 1.5, 2, -1), Color(3e9, -3e9, 1e38, 16777216),
		Color(INF, -INF, NAN, 1), Color(0.04045, 0.0031308, 0.04044, 0.0031307),
		Color(0.5 / 255, 1.5 / 255, 254.5 / 255, 255.5 / 255), Color(0.3, 0.6, 0.9, 0),
		Color(1e-30, -1e-30, 65535.5, 300), Color(0.2, 0.9, 0.9, 1), Color(0.9, 0.2, 0.5, 0.7),
		Color(0.1, 0.1, 0.8, 0.3), Color(9.5, 0.75, 33, 2),
		Color(0.6, 17700158, 0.04, 1)]
	var xs: Array[float] = [0.0, 1.0, 0.25, -0.5, 2.5, INF, NAN, 1.0 / 6, 0.9999, 1e10, -1e-30,
		5.0 / 6, nz, 0.5, -INF, 0.75]
	var ns: Array[int] = [0, -1, 0xFF00FF80, 0x123456789abcdef0, 9223372036854775807,
		0x7fffffff, 4294967301, 0xF8000000, 0x0801FF3F, -0x7fffffffffffffff, 255, 300]
	for i: int in edges.size():
		for j: int in [0, 1, 4, 7, 11]:
			failures += _check_color_case(b2, edges[i], edges[(i + j) % edges.size()],
				edges[(i + j + 3) % edges.size()], xs[(i + j) % xs.size()], ns[(i + j) % ns.size()])
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261114
	for round: int in 2000:
		var v: Array[Color] = []
		for k: int in 3:
			var e := Color()
			for m: int in 4:
				match rng.randi_range(0, 5):
					0: e[m] = rng.randf_range(-3, 3)
					1: e[m] = rng.randi_range(0, 255) / 255.0 + [0.0, 0.5 / 255][rng.randi_range(0, 1)]
					2: e[m] = rng.randf_range(-1e10, 1e10)
					_: e[m] = rng.randf()
			v.append(e)
		var n := (rng.randi() << 32) | rng.randi()
		failures += _check_color_case(b2, v[0], v[1], v[2], rng.randf_range(-2, 2), n)
	return failures


# The engine's Color String methods and from_ok_hsl, then RID's, in the order
# Bag.replaced_color_texts calls the Odin procs: a String by its length and then its characters.
func _color_text_results(a: Color, s: String, d: Color, x: float, h: float, sat: float, l: float, r: RID) -> PackedInt64Array:
	var o: PackedInt64Array = PackedInt64Array()
	for t: String in [a.to_html(false), a.to_html(true)]:
		o.append(t.length())
		for k: int in t.length():
			o.append(t.unicode_at(k))
	for v: Variant in [Color.html(s), Color.html_is_valid(s), Color.from_string(s, d), Color(s),
			Color(s, x), _trig(Color.from_ok_hsl(h, sat, l, x)), r.is_valid(), r.get_id(), RID().is_valid(),
			RID().get_id(), RID(r).get_id()]:
		_put_color_result(o, v)
	return o


func _check_color_text_case(b2: Bag, a: Color, s: String, d: Color, x: float, h: float, sat: float, l: float, r: RID) -> int:
	var want: PackedInt64Array = _color_text_results(a, s, d, x, h, sat, l, r)
	var got: PackedInt64Array = b2.replaced_color_texts(a, s, d, x, h, sat, l, r)
	var at: int = _first_mismatch(got, want)
	if at < 0:
		return 0
	print("FAIL: Bag.replaced_color_texts(%s, %s, %s, %s, %s, %s, %s, %s) differs at %d of %d: %s, not %s" % [a, s.c_escape(), d, x, h, sat, l, r.get_id(), at, want.size(), got.slice(at, at + 4), want.slice(at, at + 4)])
	return 1


# The Color String procs, from_ok_hsl and the RID procs on edge cases and then on seeded random
# ones. Codes: every digit count around 3, 4, 6 and 8, with and without '#', an invalid digit in
# each place (a valid digit before an invalid one still parses, and an invalid one first gives a
# negative component), and characters whose low byte is a hex digit, which html reads as that
# digit but html_is_valid rejects. Names: each separator the lookup drops, mixed case, characters
# that upper-case to ASCII letters (U+0131, U+017F), a name one letter too long, an embedded NUL,
# characters of every UTF-8 length for the error text and the bounds between lengths, every name in
# the engine's table (core/math/color_names.inc), in its own spelling and lower-cased with spaces,
# and names past either end of the table. OkHSL: every hue, saturation and lightness below crossed
# with each other: lightness 0 and 1, saturation either side of 0.8, hues around and outside the
# circle, and NaN and infinite inputs.
func _check_replaced_color_texts(b2: Bag) -> int:
	var failures: int = 0
	var codes: Array[String] = ["", "#", "f", "#ff", "fff", "#fff", "#FfF8", "abcdef", "#AbCdEf12",
		"#12345", "1234567", "#123456789", "#gg0", "#0g0", "#00g", "#g00f", "#0g", "#fg0000",
		"#gf0000", "#ff00ffzz", "#ff00ff5z", "#00ff00g0", "\u0130" + "00", "#\u0129" + "12",
		"\u0161" + "bc", "#\u0146" + "6\u0146" + "6aa", "##fff", " #fff", "#fff ", "red", "Red",
		"Alice Blue", "alice-blue", "ALICE_BLUE", "a.l.i.c.e'blue", "  white  ", "whitesmoke",
		"web gray", "Rebecca_Purple", "nonexistent", "\u0131vory", "\u017Feashell",
		"red" + "\uFFFD", "medium spring green", "mediumspringgreenx", "transparent",
		"#transparent", "gold\u00E9n", "\u00ABred", "-_'. ", "#\u20AC12", "red\U01F600", "\u0800\uFFFDblue",
		"a\u007Fb\u0080\u07FF", "\U10FFFFz\U010000", "aaa", "zzz", "yellow green x"]
	var colors: Array[Color] = [Color(0, 0, 0, 0), Color(1, 1, 1, 1), Color(0.5, 0.25, 0.75, 0.5),
		Color(-0.5, 1.5, 2, -1), Color(INF, -INF, NAN, 1), Color(0.5 / 255, 1.5 / 255, 254.5 / 255, 255.5 / 255),
		Color(3e9, -3e9, 0.0019607844, 0.998), Color(0.1, 0.2, 0.3, 0.4)]
	var xs: Array[float] = [1.0, 0.5, 0.0, -0.5, 2.0, NAN, INF, 0.25]
	var hs: Array[float] = [0.0, 0.25, 0.5, 0.75, 1.0 / 3, 0.9, -0.3, 1.7, INF, NAN, 0.123, 0.61]
	var sats: Array[float] = [0.0, 0.5, 0.79, 0.8, 0.81, 1.0, 1.5, -0.2, NAN, 0.3]
	var ls: Array[float] = [0.0, 1.0, 0.5, 0.01, 0.99, 1e-6, -0.1, 1.2, NAN, 0.7, 0.3]
	var ids: Array[int] = [0, 1, -1, 0x123456789abcdef0, 9223372036854775807, -9223372036854775807 - 1]
	for i: int in codes.size():
		for j: int in [0, 3, 7]:
			var k: int = i + j
			failures += _check_color_text_case(b2, colors[k % colors.size()], codes[i],
				colors[(k + 1) % colors.size()], xs[k % xs.size()], hs[k % hs.size()],
				sats[k % sats.size()], ls[k % ls.size()], rid_from_int64(ids[k % ids.size()]))
	var names: Array[String] = ["ALICE_BLUE", "ANTIQUE_WHITE", "AQUA", "AQUAMARINE", "AZURE", "BEIGE", "BISQUE", "BLACK",
		"BLANCHED_ALMOND", "BLUE", "BLUE_VIOLET", "BROWN", "BURLYWOOD", "CADET_BLUE", "CHARTREUSE",
		"CHOCOLATE", "CORAL", "CORNFLOWER_BLUE", "CORNSILK", "CRIMSON", "CYAN", "DARK_BLUE", "DARK_CYAN",
		"DARK_GOLDENROD", "DARK_GRAY", "DARK_GREEN", "DARK_KHAKI", "DARK_MAGENTA", "DARK_OLIVE_GREEN",
		"DARK_ORANGE", "DARK_ORCHID", "DARK_RED", "DARK_SALMON", "DARK_SEA_GREEN", "DARK_SLATE_BLUE",
		"DARK_SLATE_GRAY", "DARK_TURQUOISE", "DARK_VIOLET", "DEEP_PINK", "DEEP_SKY_BLUE", "DIM_GRAY",
		"DODGER_BLUE", "FIREBRICK", "FLORAL_WHITE", "FOREST_GREEN", "FUCHSIA", "GAINSBORO", "GHOST_WHITE",
		"GOLD", "GOLDENROD", "GRAY", "GREEN", "GREEN_YELLOW", "HONEYDEW", "HOT_PINK", "INDIAN_RED",
		"INDIGO", "IVORY", "KHAKI", "LAVENDER", "LAVENDER_BLUSH", "LAWN_GREEN", "LEMON_CHIFFON",
		"LIGHT_BLUE", "LIGHT_CORAL", "LIGHT_CYAN", "LIGHT_GOLDENROD", "LIGHT_GRAY", "LIGHT_GREEN",
		"LIGHT_PINK", "LIGHT_SALMON", "LIGHT_SEA_GREEN", "LIGHT_SKY_BLUE", "LIGHT_SLATE_GRAY",
		"LIGHT_STEEL_BLUE", "LIGHT_YELLOW", "LIME", "LIME_GREEN", "LINEN", "MAGENTA", "MAROON",
		"MEDIUM_AQUAMARINE", "MEDIUM_BLUE", "MEDIUM_ORCHID", "MEDIUM_PURPLE", "MEDIUM_SEA_GREEN",
		"MEDIUM_SLATE_BLUE", "MEDIUM_SPRING_GREEN", "MEDIUM_TURQUOISE", "MEDIUM_VIOLET_RED",
		"MIDNIGHT_BLUE", "MINT_CREAM", "MISTY_ROSE", "MOCCASIN", "NAVAJO_WHITE", "NAVY_BLUE", "OLD_LACE",
		"OLIVE", "OLIVE_DRAB", "ORANGE", "ORANGE_RED", "ORCHID", "PALE_GOLDENROD", "PALE_GREEN",
		"PALE_TURQUOISE", "PALE_VIOLET_RED", "PAPAYA_WHIP", "PEACH_PUFF", "PERU", "PINK", "PLUM",
		"POWDER_BLUE", "PURPLE", "REBECCA_PURPLE", "RED", "ROSY_BROWN", "ROYAL_BLUE", "SADDLE_BROWN",
		"SALMON", "SANDY_BROWN", "SEA_GREEN", "SEASHELL", "SIENNA", "SILVER", "SKY_BLUE", "SLATE_BLUE",
		"SLATE_GRAY", "SNOW", "SPRING_GREEN", "STEEL_BLUE", "TAN", "TEAL", "THISTLE", "TOMATO",
		"TRANSPARENT", "TURQUOISE", "VIOLET", "WEB_GRAY", "WEB_GREEN", "WEB_MAROON", "WEB_PURPLE", "WHEAT",
		"WHITE", "WHITE_SMOKE", "YELLOW", "YELLOW_GREEN"]
	for i: int in names.size():
		var name: String = names[i] if i % 2 == 0 else names[i].to_lower().replace("_", " ")
		failures += _check_color_text_case(b2, colors[i % colors.size()], name, colors[(i + 1) % colors.size()],
			xs[i % xs.size()], hs[i % hs.size()], sats[i % sats.size()], ls[i % ls.size()], rid_from_int64(ids[i % ids.size()]))
	for h: float in hs:
		for sat: float in sats:
			for l: float in ls:
				failures += _check_color_text_case(b2, colors[2], "#fff", colors[3], 0.5, h, sat, l, rid_from_int64(1))
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 20261113
	var pool: String = "0123456789abcdefABCDEFgz#  -_.'\u0130\u0131\u017F\u0161REDBLUEgreen"
	for round: int in 500:
		var s: String = ""
		if rng.randi_range(0, 1) == 0:
			s = codes[rng.randi_range(0, codes.size() - 1)]
		for m: int in rng.randi_range(0, 9):
			s += pool[rng.randi_range(0, pool.length() - 1)]
		var e: Array[Color] = []
		for c: int in 2:
			var v: Color = Color()
			for m: int in 4:
				v[m] = rng.randf_range(-0.2, 1.2) if rng.randi_range(0, 3) != 0 else rng.randi_range(0, 255) / 255.0 + 0.5 / 255
			e.append(v)
		failures += _check_color_text_case(b2, e[0], s, e[1], rng.randf_range(-0.5, 1.5),
			rng.randf_range(-1.5, 1.5), rng.randf_range(-0.1, 1.1), rng.randf_range(-0.05, 1.05),
			rid_from_int64((rng.randi() << 32) | rng.randi()))
	return failures

func _put_basis_result(out: PackedInt64Array, v: Variant) -> void:
	match typeof(v):
		TYPE_BASIS:
			for e: Vector3 in [v.x, v.y, v.z]:
				_put_basis_result(out, e)
		TYPE_AABB, TYPE_RECT2, TYPE_RECT2I:
			_put_basis_result(out, v.position)
			_put_basis_result(out, v.size)
		TYPE_TRANSFORM3D:
			_put_basis_result(out, v.basis)
			_put_basis_result(out, v.origin)
		TYPE_TRANSFORM2D:
			for e: Vector2 in [v.x, v.y, v.origin]:
				_put_basis_result(out, e)
		TYPE_PROJECTION:
			for e: Vector4 in [v.x, v.y, v.z, v.w]:
				_put_basis_result(out, e)
		TYPE_PLANE:
			_put_basis_result(out, v.normal)
			_put_basis_result(out, v.d)
		TYPE_VECTOR2:
			for e: float in [v.x, v.y]:
				out.append(0x7fc00000 if is_nan(e) else PackedFloat32Array([e]).to_byte_array().decode_u32(0))
		TYPE_VECTOR3:
			for e: float in [v.x, v.y, v.z]:
				out.append(0x7fc00000 if is_nan(e) else PackedFloat32Array([e]).to_byte_array().decode_u32(0))
		TYPE_QUATERNION, TYPE_VECTOR4:
			for e: float in [v.x, v.y, v.z, v.w]:
				out.append(0x7fc00000 if is_nan(e) else PackedFloat32Array([e]).to_byte_array().decode_u32(0))
		TYPE_VECTOR2I:
			out.append(v.x)
			out.append(v.y)
		TYPE_FLOAT:
			out.append(0x7ff8000000000000 if is_nan(v) else PackedFloat64Array([v]).to_byte_array().decode_s64(0))
		TYPE_ARRAY:
			assert(typeof(v[0]) != TYPE_FLOAT, "a marked result must be stored as f32 bits")
			var from: int = out.size()
			_put_basis_result(out, v[0])
			_trig_spans.append_array([from, out.size(), int(v[1])])
		_:
			out.append(int(v))


# The engine's Basis methods in the order Bag.replaced_bases calls the Odin procs.
func _basis_results(a: Basis, b: Basis, v: Vector3, w: Vector3, x: float, n: int) -> PackedInt64Array:
	var vs: Array = [Basis(), Basis(a), Basis(Quaternion(v.x, v.y, v.z, x)), _trig(Basis(v, x)), Basis(w, v, w),
		a.inverse(), a.transposed(), a.orthonormalized(), a.determinant(), _trig(a.rotated(v, x)),
		a.scaled(v), a.scaled_local(v), a.get_scale(), a.get_euler(n)]
	for k: int in 6:
		vs.append(a.get_euler(k))
	vs.append_array([a.tdotx(v), a.tdoty(v), a.tdotz(v), _trig(a.slerp(b, x)), a.is_conformal(),
		a.is_equal_approx(b), a.is_finite(), a.is_orthonormal(), a.get_rotation_quaternion(),
		Basis.looking_at(v, w, false), Basis.looking_at(v, w, true), Basis.from_scale(v),
		_trig(Basis.from_euler(v, n))])
	for k: int in 6:
		vs.append(_trig(Basis.from_euler(v, k)))
	var o := PackedInt64Array()
	for e: Variant in vs:
		_put_basis_result(o, e)
	return o


func _check_basis_case(b2: Bag, a: Basis, b: Basis, v: Vector3, w: Vector3, x: float, n: int) -> int:
	var want := _basis_results(a, b, v, w, x, n)
	var got: PackedInt64Array = b2.replaced_bases(a, b, v, w, x, n)
	var at: int = _first_mismatch(got, want)
	if at < 0:
		return 0
	print("FAIL: Bag.replaced_bases(%s, %s, %s, %s, %s, %d) differs at %d of %d: %s, not %s" % [a, b, v, w, x, n, at, want.size(), got.slice(at, at + 4), want.slice(at, at + 4)])
	return 1


# A random basis: a rotation, a scaled or reflected rotation, a rotation about one axis exactly,
# or arbitrary entries.
func _random_basis(rng: RandomNumberGenerator) -> Basis:
	var e := Vector3(rng.randf_range(-4, 4), rng.randf_range(-4, 4), rng.randf_range(-4, 4))
	match rng.randi_range(0, 4):
		0:
			return Basis.from_euler(e, rng.randi_range(0, 5))
		1:
			return Basis.from_euler(e).scaled(Vector3(rng.randf_range(-3, 3), rng.randf_range(-3, 3), rng.randf_range(-3, 3)))
		2:
			return Basis([Vector3.RIGHT, Vector3.UP, Vector3.BACK][rng.randi_range(0, 2)], e.x)
		3:
			return Basis.from_euler(e).orthonormalized()
	return Basis(e, Vector3(rng.randf_range(-3, 3), rng.randf_range(-3, 3), rng.randf_range(-3, 3)),
		Vector3(rng.randf_range(-3, 3), rng.randf_range(-3, 3), rng.randf_range(-3, 3)))


# The Basis procs that replace engine methods, on edge cases (the identity, zero and singular
# bases, rotations about one axis that take get_euler's shortcuts, gimbal-locked and half-turn
# rotations, scaled and reflected rotations, signed zeros, huge entries, infinities and NaNs, with
# normalized, unnormalized, zero, parallel and non-finite vectors and every Euler order) and then
# on seeded random bases.
func _check_replaced_bases(b2: Bag) -> int:
	var failures := 0
	var nz := -float(Time.get_ticks_msec() * 0)
	var r := Basis.from_euler(Vector3(0.3, -1.2, 2.0))
	var edges: Array[Basis] = [Basis(), Basis(Vector3.ZERO, Vector3.ZERO, Vector3.ZERO), r,
		Basis(Vector3(1, 2, 3), Vector3(2, 4, 6), Vector3(0, 1, 0)), Basis(Vector3.UP, 0.7),
		Basis(Vector3.RIGHT, 0.7), Basis(Vector3.BACK, 0.7), Basis.from_euler(Vector3(0, PI / 2, 0), 0),
		Basis.from_euler(Vector3(PI / 2, 0.4, 0)), Basis(Vector3(0, 0.6, 0.8), PI),
		Basis(Vector3.RIGHT, PI), r.scaled(Vector3(2, -0.5, 3)), r * Basis.from_scale(Vector3(-1, 1, 1)),
		Basis(Vector3(nz, 1, nz), Vector3(1, nz, 0), Vector3(0, 0, nz)),
		Basis(Vector3(1e30, 1, 0), Vector3(0, 1e30, 0), Vector3(0, 0, 1e30)),
		Basis(Vector3(INF, 0, 0), Vector3(0, NAN, 0), Vector3(0, 0, 1)), r.rotated(Vector3.UP, 1e-6)]
	var vs: Array[Vector3] = [Vector3.UP, Vector3(0.6, 0, 0.8), Vector3.ZERO, Vector3(1, 1, 1),
		Vector3(0, 2, 0), Vector3(INF, 0, 0), Vector3(NAN, 1, 0), Vector3(nz, nz, 1),
		Vector3(1e-30, 0, 0), Vector3(0.3, -1.2, 2.0), Vector3(0, PI / 2, 0), Vector3(-0.48, 0.6, 0.64)]
	var xs: Array[float] = [0.0, 1.0, 0.5, -0.25, PI, 2.5, INF, NAN, nz, 1e-7, 0.999]
	var ns: Array[int] = [0, 1, 2, 3, 4, 5, 6, -1, (1 << 32) + 2, 2]
	for i: int in edges.size():
		for j: int in [0, 1, 4, 7, 11]:
			failures += _check_basis_case(b2, edges[i], edges[(i + j) % edges.size()],
				vs[(i + j) % vs.size()], vs[(i + 2 * j + 1) % vs.size()], xs[(i + j) % xs.size()],
				ns[(i + j) % ns.size()])
	# Exact cases: every Euler sine entry at 1 - 0.00000025 and one ulp to either side, both signs;
	# cyclic and half-turn permutations, whose traces are 0 and -1 with tied diagonal entries, and a
	# rotation whose quaternion has equal y and z, with tied diagonal entries but no symmetry;
	# orthogonal quaternions for slerp; and bases that differ, or are not finite or orthonormal,
	# in one entry only.
	var limit := PackedByteArray([0, 0, 0, 0])
	for bits: int in [0x3f7ffffb, 0x3f7ffffc, 0x3f7ffffd]:
		limit.encode_u32(0, bits)
		for sg: float in [1.0, -1.0]:
			var e := limit.decode_float(0) * sg
			for k: int in 6:
				failures += _check_basis_case(b2, Basis(Vector3(e, e, e), Vector3(e, e, e), Vector3(e, e, e)),
					r, Vector3.UP, Vector3.BACK, 0.5, k)
	var cyc := Basis(Vector3(0, 0, 1), Vector3(1, 0, 0), Vector3(0, 1, 0))
	var swap := Basis(Vector3(-1, 0, 0), Vector3(0, 0, 1), Vector3(0, 1, 0))
	var flip_x := Basis(Vector3(1, 0, 0), Vector3(0, -1, 0), Vector3(0, 0, -1))
	var last := Basis(r.x, r.y, Vector3(r.z.x, r.z.y, r.z.z + 0.5))
	var inf_z := Basis(Vector3.RIGHT, Vector3.UP, Vector3(0, 0, INF))
	var skew_xz := Basis(Vector3.RIGHT, Vector3.UP, Vector3(0.6, 0, 0.8))
	var tie := Basis(Quaternion(0.3, 0.6, 0.6, sqrt(0.19)))
	for pair: Array in [[cyc, swap], [swap, cyc], [Basis(), flip_x], [flip_x, Basis()],
			[r, last], [inf_z, r], [skew_xz, r], [cyc.transposed(), swap.transposed()], [tie, cyc], [tie.transposed(), r]]:
		failures += _check_basis_case(b2, pair[0], pair[1], Vector3.UP, Vector3.BACK, 0.25, 0)
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261112
	# Rotations whose quaternions have equal y and z, so their diagonal ties in the second and
	# third entries without the matrix being symmetric.
	for round: int in 200:
		var q := Quaternion(rng.randf_range(-1, 1), rng.randf_range(-1, 1), 0, rng.randf_range(-0.5, 0.5))
		q.z = q.y
		failures += _check_basis_case(b2, Basis(q.normalized()), r, Vector3.UP, Vector3.BACK, 0.25, 0)
	for round: int in 1500:
		var v := Vector3(rng.randf_range(-3, 3), rng.randf_range(-3, 3), rng.randf_range(-3, 3))
		if rng.randi_range(0, 1) == 0:
			v = v.normalized()
		var w := Vector3(rng.randf_range(-3, 3), rng.randf_range(-3, 3), rng.randf_range(-3, 3))
		failures += _check_basis_case(b2, _random_basis(rng), _random_basis(rng), v, w,
			rng.randf_range(-2, 2), rng.randi_range(0, 5))
	return failures


# The engine's Transform2D methods in the order Bag.replaced_transforms2d calls the Odin procs.
func _transform2d_results(a: Transform2D, b: Transform2D, p: Vector2, q: Vector2, x: float, y: float) -> PackedInt64Array:
	var vs: Array = [Transform2D(), Transform2D(a), _trig(Transform2D(x, p)), _trig(Transform2D(x, p, y, q)), Transform2D(p, q, p),
		a.inverse(), a.affine_inverse(), a.get_rotation(), a.get_origin(), a.get_scale(), a.get_skew(),
		a.orthonormalized(), _trig(a.rotated(x)), _trig(a.rotated_local(x)), a.scaled(p), a.scaled_local(p),
		a.translated(p), a.translated_local(p), a.determinant(), a.basis_xform(p), a.basis_xform_inv(p),
		_trig(a.interpolate_with(b, x)), a.is_conformal(), a.is_equal_approx(b), a.is_finite(), _trig(a.looking_at(p))]
	var o: PackedInt64Array = PackedInt64Array()
	for e: Variant in vs:
		_put_basis_result(o, e)
	return o


# The engine's Transform3D methods in the order Bag.replaced_transforms3d calls the Odin procs.
func _transform3d_results(a: Transform3D, b: Transform3D, v: Vector3, w: Vector3, m: Projection, x: float) -> PackedInt64Array:
	var vs: Array = [Transform3D(), Transform3D(a), Transform3D(b.basis, v), Transform3D(v, w, a.origin, b.origin),
		Transform3D(m), a.inverse(), a.affine_inverse(), a.orthonormalized(), _trig(a.rotated(v, x)),
		_trig(a.rotated_local(v, x)), a.scaled(v), a.scaled_local(v), a.translated(v), a.translated_local(v),
		a.looking_at(v, w, false), a.looking_at(v, w, true), _trig(a.interpolate_with(b, x)),
		a.is_equal_approx(b), a.is_finite()]
	var o: PackedInt64Array = PackedInt64Array()
	for e: Variant in vs:
		_put_basis_result(o, e)
	return o


func _check_transform2d_case(b2: Bag, a: Transform2D, b: Transform2D, p: Vector2, q: Vector2, x: float, y: float) -> int:
	var want: PackedInt64Array = _transform2d_results(a, b, p, q, x, y)
	var got: PackedInt64Array = b2.replaced_transforms2d(a, b, p, q, x, y)
	var at: int = _first_mismatch(got, want)
	if at < 0:
		return 0
	print("FAIL: Bag.replaced_transforms2d(%s, %s, %s, %s, %s, %s) differs at %d of %d: %s, not %s" % [a, b, p, q, x, y, at, want.size(), got.slice(at, at + 4), want.slice(at, at + 4)])
	return 1


func _check_transform3d_case(b2: Bag, a: Transform3D, b: Transform3D, v: Vector3, w: Vector3, m: Projection, x: float) -> int:
	var want: PackedInt64Array = _transform3d_results(a, b, v, w, m, x)
	var got: PackedInt64Array = b2.replaced_transforms3d(a, b, v, w, m, x)
	var at: int = _first_mismatch(got, want)
	if at < 0:
		return 0
	print("FAIL: Bag.replaced_transforms3d(%s, %s, %s, %s, %s) differs at %d of %d: %s, not %s" % [a, b, v, w, x, at, want.size(), got.slice(at, at + 4), want.slice(at, at + 4)])
	return 1


# A random Transform2D: a rotation, a rotation with scale and skew (flipped when a scale is
# negative), or arbitrary columns.
func _random_transform2d(rng: RandomNumberGenerator) -> Transform2D:
	var o: Vector2 = Vector2(rng.randf_range(-5, 5), rng.randf_range(-5, 5))
	var kind: int = rng.randi_range(0, 2)
	if kind == 0:
		return Transform2D(rng.randf_range(-7, 7), o)
	if kind == 1:
		return Transform2D(rng.randf_range(-7, 7), Vector2(rng.randf_range(-3, 3), rng.randf_range(-3, 3)),
			rng.randf_range(-1.5, 1.5), o)
	return Transform2D(Vector2(rng.randf_range(-3, 3), rng.randf_range(-3, 3)),
		Vector2(rng.randf_range(-3, 3), rng.randf_range(-3, 3)), o)


# The Transform2D and Transform3D procs that replace engine methods, on edge cases (the identity,
# zero and singular bases, rotations by exact angles, skewed, scaled and flipped bases, signed
# zeros, huge entries, infinities and NaNs, targets at the origin, colinear up vectors, angles a
# whole number of turns apart) and then on seeded random transforms.
func _check_replaced_transforms(b2: Bag) -> int:
	var failures: int = 0
	var nz: float = -float(Time.get_ticks_msec() * 0)
	var t: Transform2D = Transform2D(0.7, Vector2(2, -0.5), 0.3, Vector2(1, 2))
	var edges2: Array[Transform2D] = [Transform2D(), Transform2D(Vector2.ZERO, Vector2.ZERO, Vector2.ZERO), t,
		Transform2D(0.7, Vector2(1, 2)), Transform2D(Vector2(1, 2), Vector2(2, 4), Vector2(3, 0)),
		Transform2D(PI, Vector2(-1, 1), 0, Vector2.ZERO), Transform2D(PI / 2, Vector2(3, 3), 0, Vector2(0, 1)),
		Transform2D(Vector2(nz, 1), Vector2(1, nz), Vector2(nz, nz)), Transform2D(-2.0, Vector2(0, 2), 0.5, Vector2.ONE),
		Transform2D(Vector2(1e30, 0), Vector2(0, 1e30), Vector2(1e30, 1)), Transform2D(Vector2(INF, 0), Vector2(0, 1), Vector2.ZERO),
		Transform2D(Vector2(1, NAN), Vector2(0, 1), Vector2.ZERO), t.rotated(1e-6), Transform2D(0.0, Vector2(1, -1), PI / 2, Vector2.ZERO),
		Transform2D(Vector2(3, 0), Vector2(1, 2), Vector2(2, 2))]
	var ps: PackedVector2Array = PackedVector2Array([Vector2.ZERO, Vector2(1, 0), Vector2(3, 4), Vector2(1, 2), Vector2(INF, 0),
		Vector2(NAN, 1), Vector2(nz, nz), Vector2(1e-30, 0), Vector2(-2, 0.5), Vector2(0, -1)])
	var xs: PackedFloat64Array = PackedFloat64Array([0.0, 1.0, 0.5, -0.25, PI, 2.5, INF, NAN, nz, 1e-7, TAU, -3 * TAU + 0.1, 0.999])
	for i: int in edges2.size():
		for j: int in [0, 1, 4, 7, 11]:
			failures += _check_transform2d_case(b2, edges2[i], edges2[(i + j) % edges2.size()],
				ps[(i + j) % ps.size()], ps[(i + 2 * j + 1) % ps.size()], xs[(i + j) % xs.size()],
				xs[(i + 3 * j + 2) % xs.size()])
	var r: Basis = Basis.from_euler(Vector3(0.3, -1.2, 2.0))
	var edges3: Array[Transform3D] = [Transform3D(), Transform3D(Basis(), Vector3(1, 2, 3)),
		Transform3D(r, Vector3(1, 2, 3)), Transform3D(Basis(Vector3.ZERO, Vector3.ZERO, Vector3.ZERO), Vector3.ONE),
		Transform3D(Basis(Vector3(1, 2, 3), Vector3(2, 4, 6), Vector3(0, 1, 0)), Vector3(0, 0, -1)),
		Transform3D(r.scaled(Vector3(2, -0.5, 3)), Vector3(nz, 0, 0)), Transform3D(r * Basis.from_scale(Vector3(-1, 1, 1)), Vector3.UP),
		Transform3D(Basis(Vector3.UP, PI), Vector3(0, 1, 0)), Transform3D(Basis(Vector3(1e30, 1, 0), Vector3(0, 1e30, 0), Vector3(0, 0, 1e30)), Vector3.ZERO),
		Transform3D(Basis(Vector3(INF, 0, 0), Vector3(0, NAN, 0), Vector3(0, 0, 1)), Vector3.ZERO),
		Transform3D(r, Vector3(INF, 0, NAN)), Transform3D(r.rotated(Vector3.UP, 1e-6), Vector3(1, 2, 3.00001))]
	var vs: PackedVector3Array = PackedVector3Array([Vector3.UP, Vector3(0.6, 0, 0.8), Vector3.ZERO, Vector3(1, 2, 3), Vector3(0, 2, 0),
		Vector3(INF, 0, 0), Vector3(NAN, 1, 0), Vector3(nz, nz, 1), Vector3(1e-30, 0, 0), Vector3(-0.48, 0.6, 0.64)])
	var ms: Array[Projection] = [Projection(), Projection(Transform3D(r, Vector3(1, 2, 3))),
		Projection.create_perspective(70, 1.5, 0.1, 100), Projection(Vector4(1, 2, 3, 4), Vector4(5, 6, 7, 8),
		Vector4(9, 10, 11, 12), Vector4(13, NAN, INF, nz))]
	for i: int in edges3.size():
		for j: int in [0, 1, 4, 7, 11]:
			failures += _check_transform3d_case(b2, edges3[i], edges3[(i + j) % edges3.size()],
				vs[(i + j) % vs.size()], vs[(i + 2 * j + 1) % vs.size()], ms[(i + j) % ms.size()],
				xs[(i + j) % xs.size()])
	# Exact cases: targets at, or within approximate equality of, the origin; up vectors colinear
	# with the target; and transforms that differ in one entry only.
	var at: Transform3D = Transform3D(r, Vector3(1, 2, 3))
	for target: Vector3 in [Vector3(1, 2, 3), Vector3(1, 2, 3.000001), Vector3(1, 2, 4), Vector3(1, 5, 3)]:
		failures += _check_transform3d_case(b2, at, Transform3D(r, Vector3(1, 2, 3.5)), target, Vector3.UP, ms[0], 0.25)
	failures += _check_transform2d_case(b2, t, Transform2D(t.x, t.y, t.origin + Vector2(0, 0.5)), t.origin, Vector2.UP, 0.25, 0.1)
	# Columns whose normalized dot rounds just past 1 and -1 in single precision, so get_skew's
	# Math::acos clamps (the literals round to 0x3fa49248, 0x3f800001 and 0xbf7ffff9); skews of
	# exactly -PI/2 and PI/2, a whole PI apart for lerp_angle; a determinant of -0; and
	# non-finite origins.
	var sx: Vector2 = Vector2(9.0 / 7.0, 1.0)
	var clamp_hi: Transform2D = Transform2D(sx, Vector2(1.2857141, 1.0000001), Vector2.ZERO)
	var clamp_lo: Transform2D = Transform2D(sx, Vector2(-1.2857141, -0.9999996), Vector2.ZERO)
	var skew_neg: Transform2D = Transform2D(Vector2(1, 0), Vector2(1, 1e-20), Vector2.ZERO)
	var skew_pos: Transform2D = Transform2D(Vector2(1, 0), Vector2(-1, 1e-20), Vector2.ZERO)
	var pairs: Array[Array] = [[clamp_hi, clamp_lo], [clamp_lo, clamp_hi], [skew_neg, skew_pos], [skew_pos, skew_neg],
		[Transform2D(Vector2(nz, 1), Vector2(0, 1), Vector2(1, 2)), t], [Transform2D(0.5, Vector2(NAN, 1)), t],
		[Transform2D(0.5, Vector2(INF, 1)), t]]
	for pair: Array in pairs:
		failures += _check_transform2d_case(b2, pair[0], pair[1], Vector2(1, 2), Vector2(3, 4), 0.25, 0.75)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 20261113
	for round: int in 1500:
		var p: Vector2 = Vector2(rng.randf_range(-6, 6), rng.randf_range(-6, 6))
		var q: Vector2 = Vector2(rng.randf_range(-6, 6), rng.randf_range(-6, 6))
		failures += _check_transform2d_case(b2, _random_transform2d(rng), _random_transform2d(rng), p, q,
			rng.randf_range(-7, 7), rng.randf_range(-2, 2))
		var v: Vector3 = Vector3(rng.randf_range(-3, 3), rng.randf_range(-3, 3), rng.randf_range(-3, 3))
		if rng.randi_range(0, 1) == 0:
			v = v.normalized()
		var w: Vector3 = Vector3(rng.randf_range(-3, 3), rng.randf_range(-3, 3), rng.randf_range(-3, 3))
		var o: Vector3 = Vector3(rng.randf_range(-5, 5), rng.randf_range(-5, 5), rng.randf_range(-5, 5))
		var m: Projection = Projection(Vector4(rng.randf(), rng.randf(), rng.randf(), rng.randf()),
			Vector4(rng.randf(), rng.randf(), rng.randf(), rng.randf()),
			Vector4(rng.randf(), rng.randf(), rng.randf(), rng.randf()),
			Vector4(rng.randf(), rng.randf(), rng.randf(), rng.randf()))
		failures += _check_transform3d_case(b2, Transform3D(_random_basis(rng), o), Transform3D(_random_basis(rng), -o),
			v, w, m, rng.randf_range(-2, 2))
	return failures


# The engine's Quaternion methods in the order Bag.replaced_quaternions calls the Odin procs.
func _quaternion_results(a: Quaternion, b: Quaternion, c: Quaternion, d: Quaternion, m: Basis, v: Vector3, w: Vector3, x: float, n: int) -> PackedInt64Array:
	var vs: Array = [Quaternion(), Quaternion(a), Quaternion(m), _trig(Quaternion(v, x)), Quaternion(v, w), Quaternion(x, v.x, v.y, v.z),
		a.length(), a.length_squared(), a.normalized(), a.is_normalized(), a.is_equal_approx(b), a.is_finite(),
		a.inverse(), a.log(), _trig(a.exp()), a.angle_to(b), a.dot(b), _trig(a.slerp(b, x)), _trig(a.slerpni(b, x)),
		_trig(a.spherical_cubic_interpolate(b, c, d, x), _cubic_ulps(x)),
		_trig(a.spherical_cubic_interpolate_in_time(b, c, d, x, w.x, w.y, w.z), _cubic_ulps(x)),
		a.get_euler(n)]
	for k: int in 6:
		vs.append(a.get_euler(k))
	vs.append_array([_trig(Quaternion.from_euler(v)), a.get_axis(), a.get_angle()])
	var o: PackedInt64Array = PackedInt64Array()
	for e: Variant in vs:
		_put_basis_result(o, e)
	return o


func _check_quaternion_case(b2: Bag, a: Quaternion, b: Quaternion, c: Quaternion, d: Quaternion, m: Basis, v: Vector3, w: Vector3, x: float, n: int) -> int:
	var want: PackedInt64Array = _quaternion_results(a, b, c, d, m, v, w, x, n)
	var got: PackedInt64Array = b2.replaced_quaternions(a, b, c, d, m, v, w, x, n)
	var at: int = _first_mismatch(got, want)
	if at < 0:
		return 0
	print("FAIL: Bag.replaced_quaternions(%s, %s, %s, %s, %s, %s, %s, %s, %d) differs at %d of %d: %s, not %s" % [a, b, c, d, m, v, w, x, n, at, want.size(), got.slice(at, at + 4), want.slice(at, at + 4)])
	return 1


# A float from its single-precision bits.
func _f32_bits(bits: int) -> float:
	var buf: PackedByteArray = PackedByteArray([0, 0, 0, 0])
	buf.encode_u32(0, bits)
	return buf.decode_float(0)


# A random rotation quaternion, sometimes flipped in sign or scaled off unit length.
func _random_quaternion(rng: RandomNumberGenerator) -> Quaternion:
	var axis: Vector3 = Vector3(rng.randf_range(-1, 1), rng.randf_range(-1, 1), rng.randf_range(-1, 1)).normalized()
	if axis == Vector3.ZERO:
		axis = Vector3.UP
	var q: Quaternion = Quaternion(axis, rng.randf_range(-7, 7))
	var kind: int = rng.randi_range(0, 3)
	if kind == 0:
		return -q
	if kind == 1:
		return q * rng.randf_range(0.5, 1.5)
	return q


# The Quaternion procs that replace engine methods, on edge cases (the identity, zero, unnormalized,
# opposite and nearly equal quaternions, signed zeros, infinities and NaNs, parallel and opposite
# arcs) and exact limits, then on seeded random quaternions.
func _check_replaced_quaternions(b2: Bag) -> int:
	var failures: int = 0
	var nz: float = -float(Time.get_ticks_msec() * 0)
	var r: Quaternion = Quaternion.from_euler(Vector3(0.3, -1.2, 2.0))
	var edges: Array[Quaternion] = [Quaternion(), Quaternion(0, 0, 0, 0), r, -r, Quaternion(1, 1, 1, 1),
		Quaternion(0, 0, 0, -1), Quaternion(1, 0, 0, 0), Quaternion(0, 0.6, 0.8, 0), Quaternion(nz, nz, nz, 1),
		Quaternion(INF, 0, 0, 1), Quaternion(0, NAN, 0, 1), r * Quaternion(Vector3.UP, 1e-6),
		Quaternion(Vector3(0.6, 0, 0.8), PI), Quaternion(1e30, 0, 0, 1), Quaternion(0.5, 0.5, 0.5, 0.5)]
	var vs: PackedVector3Array = PackedVector3Array([Vector3.UP, Vector3(0.6, 0, 0.8), Vector3.ZERO, Vector3(1, 2, 3),
		Vector3(0, -2, 0), Vector3(INF, 0, 0), Vector3(NAN, 1, 0), Vector3(nz, nz, 1), Vector3(1e-30, 0, 0),
		Vector3(-0.48, 0.6, 0.64), Vector3(0.3, -1.2, 2.0), Vector3(0, PI / 2, 0)])
	var bases: Array[Basis] = [Basis(), Basis.from_euler(Vector3(0.3, -1.2, 2.0)), Basis(Vector3.UP, PI),
		Basis.from_scale(Vector3(2, 1, 1)), Basis(Vector3(INF, 0, 0), Vector3.UP, Vector3.BACK)]
	var xs: PackedFloat64Array = PackedFloat64Array([0.0, 1.0, 0.5, -0.25, PI, 2.5, INF, NAN, nz, 1e-7, TAU, 0.999])
	var ns: PackedInt64Array = PackedInt64Array([0, 1, 2, 3, 4, 5, 6, -1, (1 << 32) + 2, 2])
	for i: int in edges.size():
		for j: int in [0, 1, 4, 7, 11]:
			var e: int = edges.size()
			failures += _check_quaternion_case(b2, edges[i], edges[(i + j) % e], edges[(i + 2 * j + 1) % e],
				edges[(i + 3 * j + 2) % e], bases[(i + j) % bases.size()], vs[(i + j) % vs.size()],
				vs[(i + 2 * j + 1) % vs.size()], xs[(i + j) % xs.size()], ns[(i + j) % ns.size()])
	# Exact limits: get_axis's `1 - CMP_EPSILON` and exp's `CMP_EPSILON`, both compared in double,
	# with the floats either side (0x3f7fff58 and 0x3f7fff59 bracket 0.99999, 0x3727c5ac and
	# 0x3727c5ad bracket 0.00001); slerpni's 0.9999 and the shortest arc's 0.99999975 with the dot
	# a float either side; parallel and opposite arcs, opposite along each axis.
	for bits: int in [0x3f7fff58, 0x3f7fff59]:
		var w: float = _f32_bits(bits)
		for sg: float in [1.0, -1.0]:
			failures += _check_quaternion_case(b2, Quaternion(sqrt(1 - w * w), 0, 0, w * sg), r, r, r, bases[0],
				Vector3.UP, Vector3.BACK, 0.5, 0)
	for bits: int in [0x3727c5ac, 0x3727c5ad]:
		var t: float = _f32_bits(bits)
		failures += _check_quaternion_case(b2, Quaternion(t, 0, 0, 1), r, r, r, bases[0], Vector3.UP, Vector3.BACK, 0.5, 0)
		failures += _check_quaternion_case(b2, Quaternion(0, 0, -t, 0), r, r, r, bases[0], Vector3.UP, Vector3.BACK, 0.5, 0)
	for bits: int in [0x3f7ff972, 0x3f7ff973, 0x3f7ffffb, 0x3f7ffffc, 0x3f7ffffd]:
		var dw: float = _f32_bits(bits)
		var near: Quaternion = Quaternion(sqrt(1 - dw * dw), 0, 0, dw)
		failures += _check_quaternion_case(b2, Quaternion(), near, r, r, bases[0], Vector3.RIGHT,
			Vector3(dw, sqrt(1 - dw * dw), 0), 0.25, 0)
		failures += _check_quaternion_case(b2, Quaternion(), -near, r, r, bases[0], Vector3.RIGHT,
			Vector3(-dw, sqrt(1 - dw * dw), 0), 0.25, 0)
	for axis: Vector3 in [Vector3.RIGHT, Vector3.UP, Vector3.BACK, Vector3(1, 1, 1), Vector3(0.6, 0, -0.8)]:
		failures += _check_quaternion_case(b2, r, r, r, r, bases[0], axis, -axis, 0.5, 0)
		failures += _check_quaternion_case(b2, r, r, r, r, bases[0], axis, axis * 3, 0.5, 0)
	# The spherical cubic's sign flips on every pairing of half and quarter turns, whose dots after
	# the basis round trip are exactly +0 or -0, and of a NaN, whose dot's sign bit is set.
	var h: float = sqrt(0.5)
	var turns: Array[Quaternion] = [Quaternion(), Quaternion(1, 0, 0, 0), Quaternion(0, 1, 0, 0), Quaternion(0, 0, 1, 0),
		Quaternion(0, 0.6, 0.8, 0), Quaternion(h, 0, 0, h), Quaternion(0, h, 0, -h), Quaternion(0, 0, -h, h),
		Quaternion(0, NAN, 0, 1)]
	for i: int in turns.size():
		for j: int in turns.size():
			for k: int in turns.size():
				for l: int in turns.size():
					failures += _check_quaternion_case(b2, turns[i], turns[j], turns[k], turns[l], bases[0],
						Vector3.UP, Vector3(0.5, -1, 2), 0.3, 0)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 20261114
	for round: int in 1500:
		var v: Vector3 = Vector3(rng.randf_range(-3, 3), rng.randf_range(-3, 3), rng.randf_range(-3, 3))
		if rng.randi_range(0, 1) == 0:
			v = v.normalized()
		var w: Vector3 = Vector3(rng.randf_range(-3, 3), rng.randf_range(-3, 3), rng.randf_range(-3, 3))
		failures += _check_quaternion_case(b2, _random_quaternion(rng), _random_quaternion(rng), _random_quaternion(rng),
			_random_quaternion(rng), _random_basis(rng), v, w, rng.randf_range(-2, 2), rng.randi_range(0, 5))
	return failures



# GDScript's `*` in the order Bag.products_2d calls godot.mul.
func _products_2d(a: Transform2D, b: Transform2D, v: Vector2, r: Rect2, ps: PackedVector2Array, x: float) -> PackedInt64Array:
	return _basis_bits([a * b, a * v, a * r, a * x, v * a, r * a] + Array(a * ps) + Array(ps * a))


# GDScript's `*` in the order Bag.products_3d calls godot.mul.
func _products_3d(a: Transform3D, b: Transform3D, v: Vector3, box: AABB, plane: Plane, ps: PackedVector3Array, x: float) -> PackedInt64Array:
	return _basis_bits([a * b, a * v, a * box, a * plane, a * x, v * a, box * a, plane * a] + Array(a * ps) + Array(ps * a))


# GDScript's `*` in the order Bag.products_turns calls godot.mul.
func _products_turns(a: Basis, b: Basis, p: Quaternion, q: Quaternion, m: Projection, n: Projection, v: Vector3, w: Vector4, x: float) -> PackedInt64Array:
	return _basis_bits([a * b, a * v, a * x, v * a, p * q, p * v, p * x, x * p, v * p, m * n, m * w, w * m])


func _basis_bits(vs: Array) -> PackedInt64Array:
	var o: PackedInt64Array = PackedInt64Array()
	for e: Variant in vs:
		_put_basis_result(o, e)
	return o


func _check_product(of: String, args: Array, got: PackedInt64Array, want: PackedInt64Array) -> int:
	var at: int = _first_mismatch(got, want)
	if at < 0:
		return 0
	print("FAIL: Bag.%s(%s) differs at %d of %d: %s, not %s" % [of, args, at, want.size(), got.slice(at, at + 4), want.slice(at, at + 4)])
	return 1


# One round of godot.mul on every pair of types against GDScript's `*`, the numbers taken from `f`.
func _check_products_case(b2: Bag, f: Callable, p: Quaternion, q: Quaternion, count: int) -> int:
	var v2: Callable = func() -> Vector2: return Vector2(f.call(), f.call())
	var v3: Callable = func() -> Vector3: return Vector3(f.call(), f.call(), f.call())
	var v4: Callable = func() -> Vector4: return Vector4(f.call(), f.call(), f.call(), f.call())
	var ps2: PackedVector2Array = PackedVector2Array()
	var ps3: PackedVector3Array = PackedVector3Array()
	for i: int in count:
		ps2.append(v2.call())
		ps3.append(v3.call())
	var a2: Array = [Transform2D(v2.call(), v2.call(), v2.call()), Transform2D(v2.call(), v2.call(), v2.call()), v2.call(),
		Rect2(v2.call(), v2.call()), ps2, f.call()]
	var a3: Array = [Transform3D(v3.call(), v3.call(), v3.call(), v3.call()), Transform3D(v3.call(), v3.call(), v3.call(), v3.call()),
		v3.call(), AABB(v3.call(), v3.call()), Plane(v3.call(), f.call()), ps3, f.call()]
	var at: Array = [Basis(v3.call(), v3.call(), v3.call()), Basis(v3.call(), v3.call(), v3.call()), p, q,
		Projection(v4.call(), v4.call(), v4.call(), v4.call()), Projection(v4.call(), v4.call(), v4.call(), v4.call()),
		v3.call(), v4.call(), f.call()]
	return (_check_product("products_2d", a2, b2.products_2d.callv(a2), _products_2d.callv(a2))
		+ _check_product("products_3d", a3, b2.products_3d.callv(a3), _products_3d.callv(a3))
		+ _check_product("products_turns", at, b2.products_turns.callv(at), _products_turns.callv(at)))


# godot.mul on seeded random numbers, then on numbers that are often zero of either sign, infinite,
# NaN, huge or tiny.
func _check_products(b2: Bag) -> int:
	var failures: int = 0
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 20261223
	var nz: float = -float(Time.get_ticks_msec() * 0)
	var odd: Array[float] = [0.0, nz, 1.0, -1.0, INF, -INF, NAN, 1e30, -1e-30, 3e38]
	var plain: Callable = func() -> float: return rng.randf_range(-3, 3)
	var rough: Callable = func() -> float: return odd[rng.randi() % odd.size()] if rng.randi_range(0, 3) == 0 else rng.randf_range(-3, 3)
	for round: int in 600:
		var p: Quaternion = Quaternion.from_euler(Vector3(plain.call(), plain.call(), plain.call()))
		failures += _check_products_case(b2, plain, p, _random_quaternion(rng), round % 7)
		failures += _check_products_case(b2, rough, p, Quaternion(rough.call(), rough.call(), rough.call(), rough.call()), round % 3)
	# One quaternion off unit length: it turns nothing, and each side logs its error.
	failures += _check_products_case(b2, plain, Quaternion(0, 0, 0.6, 0.9), Quaternion(), 1)
	return failures


# The engine's Plane methods in the order Bag.replaced_planes calls the Odin procs. A Plane goes in
# as its normal and then its distance, an intersection as its type and then the Vector3 it holds.
func _plane_results(a: Plane, b: Plane, c: Plane, v: Vector3, w: Vector3, u: Vector3, x: float) -> PackedInt64Array:
	var vs: Array = []
	for p: Plane in [Plane(), Plane(a), Plane(v), Plane(v, x), Plane(v, w), Plane(v, w, u), Plane(x, v.x, v.y, v.z),
			a.normalized()]:
		vs.append_array([p.normal, p.d])
	vs.append_array([a.get_center(), a.is_equal_approx(b), a.is_finite(), a.is_point_over(v), a.distance_to(v),
		a.has_point(v, x), a.has_point(v), a.project(v)])
	for hit: Variant in [a.intersect_3(b, c), a.intersects_ray(v, w), a.intersects_segment(v, w)]:
		vs.append(typeof(hit))
		if hit != null:
			vs.append(hit)
	var o: PackedInt64Array = PackedInt64Array()
	for e: Variant in vs:
		_put_basis_result(o, e)
	return o


func _check_plane_case(b2: Bag, a: Plane, b: Plane, c: Plane, v: Vector3, w: Vector3, u: Vector3, x: float) -> int:
	var want: PackedInt64Array = _plane_results(a, b, c, v, w, u, x)
	var got: PackedInt64Array = b2.replaced_planes(a, b, c, v, w, u, x)
	if got == want:
		return 0
	var at: int = 0
	while at < mini(got.size(), want.size()) and got[at] == want[at]:
		at += 1
	print("FAIL: Bag.replaced_planes(%s, %s, %s, %s, %s, %s, %s) differs at %d of %d: %s, not %s" % [a, b, c, v, w, u, x, at, want.size(), got.slice(at, at + 4), want.slice(at, at + 4)])
	return 1


# A random vector in [-3, 3] on each axis, normalized half the time.
func _random_plane_vector(rng: RandomNumberGenerator) -> Vector3:
	var v: Vector3 = Vector3(rng.randf_range(-3, 3), rng.randf_range(-3, 3), rng.randf_range(-3, 3))
	if rng.randi_range(0, 1) == 0:
		return v.normalized()
	return v


# The Plane procs that replace engine methods, on edge cases (zero, unnormalized and opposite
# planes, signed zeros, infinities and NaNs, parallel planes, rays and segments) and exact limits,
# then on seeded random planes.
func _check_replaced_planes(b2: Bag) -> int:
	var failures: int = 0
	var nz: float = -float(Time.get_ticks_msec() * 0)
	var edges: Array[Plane] = [Plane(), Plane.PLANE_XY, Plane.PLANE_YZ, Plane.PLANE_XZ, Plane(1, 2, 3, 4),
		Plane(0, -1, 0, 2.5), Plane(0.6, 0, 0.8, -1), Plane(nz, nz, nz, nz), Plane(INF, 0, 0, 1), Plane(0, NAN, 0, 1),
		Plane(0, 1, 0, INF), Plane(1e30, 1e30, 0, 1), Plane(1e-30, 0, 0, 1e-30), Plane(-0.48, 0.6, 0.64, 0.3)]
	var vs: PackedVector3Array = PackedVector3Array([Vector3.UP, Vector3(0.6, 0, 0.8), Vector3.ZERO, Vector3(1, 2, 3),
		Vector3(0, -2, 0), Vector3(INF, 0, 0), Vector3(NAN, 1, 0), Vector3(nz, nz, 1), Vector3(1e-30, 0, 0),
		Vector3(-0.48, 0.6, 0.64), Vector3(0.3, -1.2, 2.0), Vector3(2, 4, 6), Vector3(1e30, 0, 1e30)])
	var xs: PackedFloat64Array = PackedFloat64Array([0.0, 1.0, 0.5, -0.25, PI, 2.5, INF, NAN, nz, 1e-5, 1e-7, -3.0])
	for i: int in edges.size():
		for j: int in [0, 1, 4, 7, 11]:
			var e: int = edges.size()
			failures += _check_plane_case(b2, edges[i], edges[(i + j) % e], edges[(i + 2 * j + 1) % e],
				vs[(i + j) % vs.size()], vs[(i + 2 * j + 1) % vs.size()], vs[(i + 3 * j + 2) % vs.size()],
				xs[(i + j) % xs.size()])
	# Exact limits, with the floats either side: the ray's start CMP_EPSILON past the plane (0x3727c5ac
	# is CMP_EPSILON in single precision), the segment's crossing CMP_EPSILON before its start
	# (0xb727c5ac) and past its end (0x3f800054 is 1 + CMP_EPSILON), and the denominators that
	# is_zero_approx tests; from the origin along -Y the ray's distance is d, and to -Y the
	# segment's is -d.
	var o: Vector3 = Vector3.ZERO
	for bits: int in [0x3727c5ab, 0x3727c5ac, 0x3727c5ad, 0xb727c5ab, 0xb727c5ac, 0xb727c5ad, 0x3f800053, 0x3f800054,
			0x3f800055]:
		var t: float = _f32_bits(bits)
		failures += _check_plane_case(b2, Plane(Vector3.UP, t), Plane.PLANE_YZ, Plane.PLANE_XY, o, Vector3.DOWN, o, t)
		failures += _check_plane_case(b2, Plane(Vector3.UP, -t), Plane.PLANE_YZ, Plane.PLANE_XY, o, Vector3.DOWN, o, t)
		failures += _check_plane_case(b2, Plane.PLANE_XZ, Plane.PLANE_YZ, Plane(0, 0, t, 1), Vector3.ONE,
			Vector3(1, t, 0), o, t)
		failures += _check_plane_case(b2, Plane.PLANE_XZ, Plane.PLANE_YZ, Plane(0, 0, -t, 1), Vector3.ONE,
			Vector3(1, -t, 0), o, t)
	# has_point's tolerance equal to the distance, and a float either side of it.
	for bits: int in [0x3effffff, 0x3f000000, 0x3f000001]:
		failures += _check_plane_case(b2, Plane.PLANE_XZ, Plane.PLANE_YZ, Plane.PLANE_XY, Vector3(0, 0.5, 0),
			Vector3.DOWN, o, _f32_bits(bits))
		failures += _check_plane_case(b2, Plane.PLANE_XZ, Plane.PLANE_YZ, Plane.PLANE_XY, Vector3(0, -0.5, 0),
			Vector3.DOWN, o, _f32_bits(bits))
	# Collinear and coincident points for the three-point constructor.
	for u: Vector3 in [Vector3(1, 2, 3), Vector3(2, 4, 6), Vector3.ZERO, Vector3(-1, -2, -3)]:
		failures += _check_plane_case(b2, Plane.PLANE_XY, Plane.PLANE_XY, Plane.PLANE_XY, Vector3(1, 2, 3),
			Vector3(2, 4, 6), u, 1.0)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 20261115
	for round: int in 1500:
		var planes: Array[Plane] = []
		for k: int in 3:
			planes.append(Plane(_random_plane_vector(rng), rng.randf_range(-3, 3)))
		failures += _check_plane_case(b2, planes[0], planes[1], planes[2], _random_plane_vector(rng),
			_random_plane_vector(rng), _random_plane_vector(rng), rng.randf_range(-0.5, 2))
	return failures


# The engine's AABB methods in the order Bag.replaced_aabbs calls the Odin procs. An AABB goes in
# as its position and then its size, an intersection as its type and then the Vector3 it holds.
func _aabb_results(a: AABB, b: AABB, p: Plane, v: Vector3, w: Vector3, x: float, n: int) -> PackedInt64Array:
	var vs: Array = [AABB(), AABB(a), AABB(v, w), a.abs(), a.get_center(), a.get_volume(), a.has_volume(),
		a.has_surface(), a.has_point(v), a.is_equal_approx(b), a.is_finite(), a.intersects(b), a.encloses(b),
		a.intersects_plane(p), a.intersection(b), a.merge(b), a.expand(v), a.grow(x), a.get_support(w),
		a.get_longest_axis(), a.get_longest_axis_index(), a.get_longest_axis_size(), a.get_shortest_axis(),
		a.get_shortest_axis_index(), a.get_shortest_axis_size(), a.get_endpoint(n)]
	for hit: Variant in [a.intersects_segment(v, w), a.intersects_ray(v, w)]:
		vs.append(typeof(hit))
		if hit != null:
			vs.append(hit)
	var o: PackedInt64Array = PackedInt64Array()
	for e: Variant in vs:
		_put_basis_result(o, e)
	return o


func _check_aabb_case(b2: Bag, a: AABB, b: AABB, p: Plane, v: Vector3, w: Vector3, x: float, n: int) -> int:
	var want: PackedInt64Array = _aabb_results(a, b, p, v, w, x, n)
	var got: PackedInt64Array = b2.replaced_aabbs(a, b, p, v, w, x, n)
	if got == want:
		return 0
	var at: int = 0
	while at < mini(got.size(), want.size()) and got[at] == want[at]:
		at += 1
	print("FAIL: Bag.replaced_aabbs(%s, %s, %s, %s, %s, %s, %d) differs at %d of %d: %s, not %s" % [a, b, p, v, w, x, n, at, want.size(), got.slice(at, at + 4), want.slice(at, at + 4)])
	return 1


# A random point near a box in [-3, 3]: on a face of `a` a third of the time, so the boundary
# comparisons meet equal values, and with a zeroed axis a quarter of the time, so rays run parallel
# to a slab.
func _random_aabb_vector(rng: RandomNumberGenerator, a: AABB) -> Vector3:
	var v: Vector3 = Vector3(rng.randf_range(-4, 4), rng.randf_range(-4, 4), rng.randf_range(-4, 4))
	var k: int = rng.randi_range(0, 2)
	if rng.randi_range(0, 2) == 0:
		v[k] = a.position[k] + a.size[k] * rng.randi_range(0, 1)
	elif rng.randi_range(0, 3) == 0:
		v[k] = 0.0
	return v


# A random box in [-3, 3] with a size in [0, 3], a size axis zero a sixth of the time.
func _random_aabb(rng: RandomNumberGenerator) -> AABB:
	var s: Vector3 = Vector3(rng.randf_range(0, 3), rng.randf_range(0, 3), rng.randf_range(0, 3))
	if rng.randi_range(0, 5) == 0:
		s[rng.randi_range(0, 2)] = 0.0
	return AABB(Vector3(rng.randf_range(-3, 3), rng.randf_range(-3, 3), rng.randf_range(-3, 3)), s)


# The AABB procs that replace engine methods, on edge cases (empty, flat, negative-size, signed-zero,
# infinite and NaN boxes, touching and nested pairs, rays and segments along faces and axes, every
# endpoint index and ones out of range), then on seeded random boxes.
func _check_replaced_aabbs(b2: Bag) -> int:
	var failures: int = 0
	var nz: float = -float(Time.get_ticks_msec() * 0)
	var edges: Array[AABB] = [AABB(), AABB(Vector3.ZERO, Vector3.ONE), AABB(Vector3(-1, -2, -3), Vector3(2, 4, 6)),
		AABB(Vector3(1, 0, 0), Vector3.ONE), AABB(Vector3(0.5, 0.5, 0.5), Vector3(0.25, 0.25, 0.25)),
		AABB(Vector3.ZERO, Vector3(2, 0, 1)), AABB(Vector3(1, 1, 1), Vector3(-1, 2, 1)),
		AABB(Vector3(nz, nz, nz), Vector3(nz, 1, nz)), AABB(Vector3(-INF, 0, 0), Vector3(INF, 1, 1)),
		AABB(Vector3(0, NAN, 0), Vector3.ONE), AABB(Vector3.ZERO, Vector3(1, 1, NAN)),
		AABB(Vector3(1e30, -1e30, 0), Vector3(1e30, 1e30, 1e-30)), AABB(Vector3(0.1, 0.2, 0.3), Vector3(3, 3, 3))]
	var vs: PackedVector3Array = PackedVector3Array([Vector3.ZERO, Vector3.ONE, Vector3(0.5, 0.5, 0.5), Vector3(-1, 0.5, 0.5),
		Vector3(1, 0, 0), Vector3(0, 1, 0), Vector3(0, 0, -1), Vector3(2, 2, 2), Vector3(INF, 0, 0), Vector3(NAN, 1, 0),
		Vector3(nz, nz, 1), Vector3(-0.5, -0.5, -0.5), Vector3(0.3, -1.2, 2.0), Vector3(1e30, 0, 1e-30)])
	var planes: Array[Plane] = [Plane.PLANE_XY, Plane(Vector3.UP, 0.5), Plane(0.6, 0, 0.8, -1), Plane(0, 1, 0, 1),
		Plane(0, 0, 1, NAN), Plane(1, 1, 1, 10)]
	var xs: PackedFloat64Array = PackedFloat64Array([0.0, 1.0, 0.5, -0.25, PI, -3.0, INF, NAN, nz, 1e-7])
	var ns: PackedInt64Array = PackedInt64Array([0, 1, 2, 3, 4, 5, 6, 7, 8, -1, 4294967299])
	for i: int in edges.size():
		for j: int in [0, 1, 3, 5, 8, 11]:
			var e: int = edges.size()
			failures += _check_aabb_case(b2, edges[i], edges[(i + j) % e], planes[(i + j) % planes.size()],
				vs[(i + j) % vs.size()], vs[(i + 2 * j + 1) % vs.size()], xs[(i + j) % xs.size()], ns[(i + j) % ns.size()])
	# Every endpoint index on a box, and segments and rays along each axis from just outside each
	# face, inward and outward, so the slab tests meet equal values.
	var box: AABB = AABB(Vector3(-1, -2, -3), Vector3(2, 4, 6))
	for k: int in 3:
		for side: int in 2:
			for dirn: float in [-1.0, 1.0, 0.0]:
				var v: Vector3 = box.get_center()
				v[k] = box.position[k] + box.size[k] * side + (dirn if dirn != 0.0 else 1.0) * 0.5
				var w: Vector3 = Vector3.ZERO
				w[k] = -dirn
				failures += _check_aabb_case(b2, box, box, planes[0], v, w, 1.0, k * 2 + side)
				failures += _check_aabb_case(b2, box, box, planes[0], v, v + w * 3, 1.0, k * 2 + side)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 20261116
	for round: int in 1500:
		var a: AABB = _random_aabb(rng)
		var b: AABB = _random_aabb(rng)
		if rng.randi_range(0, 3) == 0:
			b = AABB(a.position + a.size * rng.randi_range(0, 1), b.size)
		var p: Plane = Plane(Vector3(rng.randf_range(-1, 1), rng.randf_range(-1, 1), rng.randf_range(-1, 1)).normalized(),
			rng.randf_range(-3, 3))
		failures += _check_aabb_case(b2, a, b, p, _random_aabb_vector(rng, a), _random_aabb_vector(rng, a),
			rng.randf_range(-0.5, 2), rng.randi_range(0, 7))
	# A ray start just outside a slab with a tiny inward direction on that axis: only an exact zero
	# test treats the axis as parallel and misses.
	var unit: AABB = AABB(Vector3.ZERO, Vector3.ONE)
	for d: float in [1e-31, 1e-35, 1e-38]:
		failures += _check_aabb_case(b2, unit, unit, planes[0], Vector3(-d * 0.1, -1, 0.5), Vector3(d, 1, 0), 1.0, 0)
		failures += _check_aabb_case(b2, unit, unit, planes[0], Vector3(0.5, -1, -d * 0.1), Vector3(0, 1, d), 1.0, 0)
	# Rays aimed at a corner with a scaled direction, so the entry distances of two or three axes
	# tie or differ by a rounding, and the tie decides which face the point is set onto.
	for round: int in 500:
		var a: AABB = _random_aabb(rng)
		var from: Vector3 = Vector3(rng.randf_range(-4, 4), rng.randf_range(-4, 4), rng.randf_range(-4, 4))
		var dir: Vector3 = (a.get_endpoint(rng.randi_range(0, 7)) - from) * rng.randf_range(0.3, 3)
		failures += _check_aabb_case(b2, a, a, planes[0], from, dir, 1.0, 0)
	return failures

# The engine's Rect2 methods in the order Bag.replaced_rect2s calls the Odin procs. A rect goes in
# as its position and then its size.
func _rect2_results(a: Rect2, b: Rect2, c: Rect2i, v: Vector2, w: Vector2, x: float, n: int) -> PackedInt64Array:
	var vs: Array = [Rect2(), Rect2(a), Rect2(c), Rect2(v, w), Rect2(x, v.x, w.y, -x), a.get_center(), a.get_area(),
		a.has_area(), a.has_point(v), a.is_equal_approx(b), a.is_finite(), a.intersects(b), a.intersects(b, true),
		a.encloses(b), a.intersection(b), a.merge(b), a.expand(v), a.get_support(w), a.grow(x), a.grow_side(n, x),
		a.grow_individual(x, v.x, w.y, -x), a.abs(), Rect2i(a)]
	var o: PackedInt64Array = PackedInt64Array()
	for e: Variant in vs:
		_put_basis_result(o, e)
	return o


func _check_rect2_case(b2: Bag, a: Rect2, b: Rect2, c: Rect2i, v: Vector2, w: Vector2, x: float, n: int) -> int:
	var want: PackedInt64Array = _rect2_results(a, b, c, v, w, x, n)
	var got: PackedInt64Array = b2.replaced_rect2s(a, b, c, v, w, x, n)
	if got == want:
		return 0
	var at: int = 0
	while at < mini(got.size(), want.size()) and got[at] == want[at]:
		at += 1
	print("FAIL: Bag.replaced_rect2s(%s, %s, %s, %s, %s, %s, %d) differs at %d of %d: %s, not %s" % [a, b, c, v, w, x, n, at, want.size(), got.slice(at, at + 4), want.slice(at, at + 4)])
	return 1


# The engine's Rect2i methods in the order Bag.replaced_rect2is calls the Odin procs.
func _rect2i_results(a: Rect2i, b: Rect2i, v: Vector2i, w: Vector2i, n: int, m: int) -> PackedInt64Array:
	var vs: Array = [Rect2i(), Rect2i(a), Rect2i(v, w), Rect2i(m, v.x, w.y, -m), a.get_center(), a.get_area(),
		a.has_area(), a.has_point(v), a.intersects(b), a.encloses(b), a.intersection(b), a.merge(b), a.expand(v),
		a.grow(m), a.grow_side(n, m), a.grow_individual(m, v.x, w.y, -m), a.abs()]
	var o: PackedInt64Array = PackedInt64Array()
	for e: Variant in vs:
		_put_basis_result(o, e)
	return o


func _check_rect2i_case(b2: Bag, a: Rect2i, b: Rect2i, v: Vector2i, w: Vector2i, n: int, m: int) -> int:
	var want: PackedInt64Array = _rect2i_results(a, b, v, w, n, m)
	var got: PackedInt64Array = b2.replaced_rect2is(a, b, v, w, n, m)
	if got == want:
		return 0
	var at: int = 0
	while at < mini(got.size(), want.size()) and got[at] == want[at]:
		at += 1
	print("FAIL: Bag.replaced_rect2is(%s, %s, %s, %s, %d, %d) differs at %d of %d: %s, not %s" % [a, b, v, w, n, m, at, want.size(), got.slice(at, at + 4), want.slice(at, at + 4)])
	return 1


# A random point near a rect in [-3, 3]: on an edge of `a` a third of the time, so the boundary
# comparisons meet equal values.
func _random_rect2_vector(rng: RandomNumberGenerator, a: Rect2) -> Vector2:
	var v: Vector2 = Vector2(rng.randf_range(-3, 3), rng.randf_range(-3, 3))
	var k: int = rng.randi_range(0, 1)
	if rng.randi_range(0, 2) == 0:
		v[k] = a.position[k] + a.size[k] * rng.randi_range(0, 1)
	return v


# A random rect in [-3, 3] with a size in [0, 3], a size axis zero a sixth of the time.
func _random_rect2(rng: RandomNumberGenerator) -> Rect2:
	var s: Vector2 = Vector2(rng.randf_range(0, 3), rng.randf_range(0, 3))
	if rng.randi_range(0, 5) == 0:
		s[rng.randi_range(0, 1)] = 0.0
	return Rect2(Vector2(rng.randf_range(-3, 3), rng.randf_range(-3, 3)), s)


# A random int rect in [-8, 8] with a size in [0, 8].
func _random_rect2i(rng: RandomNumberGenerator) -> Rect2i:
	return Rect2i(rng.randi_range(-8, 8), rng.randi_range(-8, 8), rng.randi_range(0, 8), rng.randi_range(0, 8))


# The Rect2 procs that replace engine methods, on edge cases (empty, flat, negative-size,
# signed-zero, infinite and NaN rects, touching and nested pairs, points on edges, every side and
# ones out of range, float-to-int conversions out of range), then on seeded random rects.
func _check_replaced_rect2s(b2: Bag) -> int:
	var failures: int = 0
	var nz: float = -float(Time.get_ticks_msec() * 0)
	var edges: Array[Rect2] = [Rect2(), Rect2(0, 0, 1, 1), Rect2(-1, -2, 2, 4), Rect2(1, 0, 1, 1), Rect2(0.5, 0.5, 0.25, 0.25),
		Rect2(0, 0, 2, 0), Rect2(1, 1, -1, 2), Rect2(nz, nz, nz, 1), Rect2(-INF, 0, INF, 1), Rect2(0, NAN, 1, 1),
		Rect2(0, 0, 1, NAN), Rect2(1e30, -1e30, 1e30, 1e-30), Rect2(0.1, 0.2, 3, 3), Rect2(-2.5e9, 2.2e9, 3e9, -7.9),
		Rect2(-2147483648.0, 2147483520.0, -2147483904.0, 2147483648.0), Rect2(0, 1, 1, 0)]
	var vs: PackedVector2Array = PackedVector2Array([Vector2.ZERO, Vector2.ONE, Vector2(0.5, 0.5), Vector2(-1, 0.5),
		Vector2(1, 0), Vector2(0, 1), Vector2(2, 2), Vector2(INF, 0), Vector2(NAN, 1), Vector2(nz, nz),
		Vector2(-0.5, -0.5), Vector2(0.3, -1.2), Vector2(1e30, 1e-30)])
	var cs: Array[Rect2i] = [Rect2i(), Rect2i(1, -2, 3, 4), Rect2i(-2147483648, 2147483647, 16777217, -16777217)]
	var xs: PackedFloat64Array = PackedFloat64Array([0.0, 1.0, 0.5, -0.25, PI, -3.0, INF, NAN, nz, 1e-7])
	var ns: PackedInt64Array = PackedInt64Array([0, 1, 2, 3, 4, -1, 4294967298])
	for i: int in edges.size():
		for j: int in [0, 1, 3, 5, 8, 11]:
			var e: int = edges.size()
			failures += _check_rect2_case(b2, edges[i], edges[(i + j) % e], cs[(i + j) % cs.size()],
				vs[(i + j) % vs.size()], vs[(i + 2 * j + 1) % vs.size()], xs[(i + j) % xs.size()], ns[(i + j) % ns.size()])
	for n: int in ns:
		failures += _check_rect2_case(b2, edges[2], edges[3], cs[1], vs[2], vs[3], 0.75, n)
	# Negative-zero growth on a negative-zero width: only adding left and right together first, as
	# the engine does, keeps the width's sign.
	failures += _check_rect2_case(b2, edges[7], edges[7], cs[0], vs[9], vs[9], nz, 0)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 20261117
	for round: int in 1500:
		var a: Rect2 = _random_rect2(rng)
		var b: Rect2 = _random_rect2(rng)
		if rng.randi_range(0, 3) == 0:
			b = Rect2(a.position + a.size * rng.randi_range(0, 1), b.size)
		failures += _check_rect2_case(b2, a, b, _random_rect2i(rng), _random_rect2_vector(rng, a),
			_random_rect2_vector(rng, a), rng.randf_range(-0.5, 2), rng.randi_range(0, 4))
	return failures


# The Rect2i procs that replace engine methods, on edge cases (empty, flat, negative-size and
# overflowing rects, touching and nested pairs, odd and negative sizes for the halving centre,
# every side and ones out of range, growth that wraps), then on seeded random rects.
func _check_replaced_rect2is(b2: Bag) -> int:
	var failures: int = 0
	var edges: Array[Rect2i] = [Rect2i(), Rect2i(0, 0, 1, 1), Rect2i(-1, -2, 2, 4), Rect2i(1, 0, 1, 1), Rect2i(0, 0, 2, 0),
		Rect2i(1, 1, -1, 2), Rect2i(3, -3, -5, -7), Rect2i(2147483647, -2147483648, 1, -1),
		Rect2i(-2147483648, 0, -2147483648, 3), Rect2i(-5, 5, 7, 9), Rect2i(0, 1, 1, 0)]
	var vs: Array[Vector2i] = [Vector2i.ZERO, Vector2i.ONE, Vector2i(-1, 1), Vector2i(1, 0), Vector2i(0, 1), Vector2i(2, 2),
		Vector2i(-5, 5), Vector2i(2, 14), Vector2i(2147483647, -2147483648), Vector2i(-3, -7)]
	var ns: PackedInt64Array = PackedInt64Array([0, 1, 2, 3, 4, -1, 4294967298])
	var ms: PackedInt64Array = PackedInt64Array([0, 1, -1, 3, -7, 2147483647, -2147483648, 4294967301, 1073741824])
	for i: int in edges.size():
		for j: int in [0, 1, 3, 5, 8]:
			var e: int = edges.size()
			failures += _check_rect2i_case(b2, edges[i], edges[(i + j) % e], vs[(i + j) % vs.size()],
				vs[(i + 2 * j + 1) % vs.size()], ns[(i + j) % ns.size()], ms[(i + j) % ms.size()])
	for n: int in ns:
		failures += _check_rect2i_case(b2, edges[2], edges[3], vs[2], vs[3], n, 5)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 20261118
	for round: int in 1500:
		var a: Rect2i = _random_rect2i(rng)
		var b: Rect2i = _random_rect2i(rng)
		var v: Vector2i = Vector2i(rng.randi_range(-10, 10), rng.randi_range(-10, 10))
		if rng.randi_range(0, 2) == 0:
			v = a.position + a.size * rng.randi_range(0, 1)
		failures += _check_rect2i_case(b2, a, b, v, Vector2i(rng.randi_range(-10, 10), rng.randi_range(-10, 10)),
			rng.randi_range(0, 4), rng.randi_range(-3, 3))
	return failures



# The engine's Projection methods in the order Bag.replaced_projections calls the Odin procs.
func _projection_results(a: Projection, t: Transform3D, r: Rect2, box: AABB, w: Vector2, q: Vector2, x: float,
		y: float, z: float, u: float, n: int, m: int, flip: bool) -> PackedInt64Array:
	var vs: Array = [Projection(), Projection(a), Projection(t), Projection(a.w, a.z, a.y, a.x),
		Projection.create_depth_correction(flip), Projection.create_light_atlas_rect(r),
		_trig(Projection.create_perspective(x, y, z, u, flip)), Projection.create_perspective_hmd(x, y, z, u, flip, n, w.x, w.y),
		Projection.create_for_hmd(n, y, w.x, q.x, q.y, x, z, u), Projection.create_orthogonal(w.x, q.x, w.y, q.y, z, u),
		Projection.create_orthogonal_aspect(x, y, z, u, flip), Projection.create_frustum(w.x, q.x, w.y, q.y, z, u),
		Projection.create_frustum_aspect(x, y, w, z, u, flip), Projection.create_fit_aabb(box), Projection.get_fovy(x, y),
		a.determinant(), a.perspective_znear_adjusted(z), a.get_projection_plane(n), a.flipped_y(), a.jitter_offseted(w),
		a.get_z_far(), a.get_z_near(), a.get_aspect(), a.get_fov(), a.is_orthogonal(), a.get_viewport_half_extents(),
		a.get_far_plane_half_extents(), a.inverse(), a.get_pixels_per_meter(m), a.get_lod_multiplier()]
	var o: PackedInt64Array = PackedInt64Array()
	for e: Variant in vs:
		_put_basis_result(o, e)
	return o


func _check_projection_case(b2: Bag, a: Projection, t: Transform3D, r: Rect2, box: AABB, w: Vector2, q: Vector2,
		x: float, y: float, z: float, u: float, n: int, m: int, flip: bool) -> int:
	var want: PackedInt64Array = _projection_results(a, t, r, box, w, q, x, y, z, u, n, m, flip)
	var got: PackedInt64Array = b2.replaced_projections(a, t, r, box, w, q, x, y, z, u, n, m, flip)
	var at: int = _first_mismatch(got, want)
	if at < 0:
		return 0
	print("FAIL: Bag.replaced_projections(%s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %d, %d, %s) differs at %d of %d: %s, not %s" % [
		a, t, r, box, w, q, x, y, z, u, n, m, flip, at, want.size(), got.slice(at, at + 4), want.slice(at, at + 4)])
	return 1


# A random projection: a perspective, a frustum, an orthogonal one, or loose columns in [-3, 3]
# with about a quarter of the entries zero, so the inverse meets both pivot swaps and skipped rows.
# One kind in five takes most entries from 0, -0, 1, -1, 2 and -2, so pivot candidates tie in
# magnitude and signed zeros meet in the elimination.
func _random_projection(rng: RandomNumberGenerator) -> Projection:
	var kind: int = rng.randi_range(0, 4)
	match kind:
		0:
			return Projection.create_perspective(rng.randf_range(10, 150), rng.randf_range(0.3, 3), rng.randf_range(0.01, 2),
				rng.randf_range(3, 500), rng.randi_range(0, 1) == 1)
		1:
			return Projection.create_frustum(rng.randf_range(-3, -0.1), rng.randf_range(0.1, 3), rng.randf_range(-3, -0.1),
				rng.randf_range(0.1, 3), rng.randf_range(0.01, 2), rng.randf_range(3, 500))
		2:
			return Projection.create_orthogonal(rng.randf_range(-3, -0.1), rng.randf_range(0.1, 3), rng.randf_range(-3, -0.1),
				rng.randf_range(0.1, 3), rng.randf_range(0.01, 2), rng.randf_range(3, 500))
	var c: Array[Vector4] = []
	for k: int in 4:
		var e: Vector4 = Vector4()
		for i: int in 4:
			if kind == 4 and rng.randi_range(0, 3) != 0:
				e[i] = [0.0, -float(Time.get_ticks_msec() * 0), 1.0, -1.0, 2.0, -2.0][rng.randi_range(0, 5)]
			else:
				e[i] = 0.0 if rng.randi_range(0, 3) == 0 else rng.randf_range(-3, 3)
		c.append(e)
	return Projection(c[0], c[1], c[2], c[3])


# The engine's packed array reads in the order Bag.replaced_packed calls the Odin procs: per array,
# size, is_empty, get (a String by its hash), has, find, rfind, count and bsearch.
func _packed_read_results(arrays: Array, values: Array, index: int, from: int, before: bool) -> PackedInt64Array:
	var out: PackedInt64Array = PackedInt64Array()
	for k: int in arrays.size():
		var a: Variant = arrays[k]
		var v: Variant = values[k]
		out.append(a.size())
		out.append(1 if a.is_empty() else 0)
		var g: Variant = a.get(index)
		if g is String:
			out.append(g.hash())
		elif g is Color:
			_put_basis_result(out, Vector4(g.r, g.g, g.b, g.a))
		else:
			_put_basis_result(out, g)
		out.append(1 if a.has(v) else 0)
		out.append(a.find(v, from))
		out.append(a.rfind(v, from))
		out.append(a.count(v))
		out.append(a.bsearch(v, before))
	return out


func _check_packed_case(b2: Bag, arrays: Array, values: Array, index: int, from: int, before: bool) -> int:
	var want: PackedInt64Array = _packed_read_results(arrays, values, index, from, before)
	var got: PackedInt64Array = b2.replaced_packed(arrays, values, index, from, before)
	if got == want:
		return 0
	var at: int = 0
	while at < mini(got.size(), want.size()) and got[at] == want[at]:
		at += 1
	print("FAIL: Bag.replaced_packed(%s, %s, %d, %d, %s) differs at %d of %d: %s, not %s" % [arrays, values, index, from, before, at, want.size(), got.slice(at, at + 4), want.slice(at, at + 4)])
	return 1


# Bag.replaced_packed_set against the engine's set at `index` and then `other` on a copy of each
# of `arrays`, which must come back unchanged themselves. Compared as bytes, so a NaN matches.
func _check_packed_set_case(b2: Bag, arrays: Array, values: Array, index: int, other: int) -> int:
	var before: PackedByteArray = var_to_bytes(arrays)
	var want: Array = []
	for k: int in arrays.size():
		var a: Variant = arrays[k].duplicate()
		a.set(index, values[k])
		a.set(other, values[k])
		want.append(a)
	var got: Array = b2.replaced_packed_set(arrays, values, index, other)
	if var_to_bytes(got) != var_to_bytes(want) or var_to_bytes(arrays) != before:
		print("FAIL: Bag.replaced_packed_set(%s, %s, %d, %d) gave %s, not %s" % [arrays, values, index, other, got, want])
		return 1
	return 0


# Bag.replaced_packed_fill against the engine's reverse and fill on copies of each of `arrays`,
# which must come back unchanged themselves: reversed twice, reversed and then filled with the
# value at the same place in `values`, and filled. Compared as bytes, so a NaN matches.
func _check_packed_fill_case(b2: Bag, arrays: Array, values: Array) -> int:
	var before: PackedByteArray = var_to_bytes(arrays)
	var want: Array = []
	for k: int in arrays.size():
		for round: int in 3:
			var a: Variant = arrays[k].duplicate()
			if round < 2:
				a.reverse()
			if round == 0:
				a.reverse()
			else:
				a.fill(values[k])
			want.append(a)
	var got: Array = b2.replaced_packed_fill(arrays, values)
	if var_to_bytes(got) != var_to_bytes(want) or var_to_bytes(arrays) != before:
		print("FAIL: Bag.replaced_packed_fill(%s, %s) gave %s, not %s" % [arrays, values, got, want])
		return 1
	return 0


# One packed array of each type, in the order of their Variant types, each of up to `most` elements
# drawn from `pools`, sorted when `sorted`.
func _random_packed_set(rng: RandomNumberGenerator, pools: Array, most: int, sorted: bool) -> Array:
	var arrays: Array = [PackedByteArray(), PackedInt32Array(), PackedInt64Array(), PackedFloat32Array(),
		PackedFloat64Array(), PackedStringArray(), PackedVector2Array(), PackedVector3Array(), PackedColorArray(),
		PackedVector4Array()]
	for k: int in arrays.size():
		var pool: Array = pools[k]
		var a: Variant = arrays[k]
		for i: int in rng.randi_range(0, most):
			a.append(pool[rng.randi() % pool.size()])
		if sorted:
			a.sort()
		arrays[k] = a
	return arrays


# The packed array reads of godot/packed.odin (get, has, find, rfind, count, bsearch, and the
# generated size and is_empty reading the stored size) against the engine's, on every packed type
# at once. Arrays: empty, sorted with repeats, and unsorted with NaN, -0 and the extremes, then
# seeded random ones, sorted and not, and long ones of up to 40 with a value at random places, so
# find and rfind scan whole blocks. Values: hits, misses, NaN, -0, and integers and doubles that
# the ptrcall converts into a hit (300 to byte 44, 2^32 + 3 to int32 3, 1e300 to float32 INF, the
# double 0.1 to float32 0.1). Indices and starts: either side of 0, of each end, and the int64
# extremes; bsearch both before and after.
# Bag.replaced_packed_duplicate against the engine's duplicate on empty, one-element and longer
# arrays of every packed type: the same elements, the storage shared as the engine shares it, so
# the same capacity, and an append to the copy that leaves the original as it was, which fails if
# the shared storage was not counted.
# Each packed array type built from each of a set of Arrays by Bag.replaced_packed_from_array,
# against the engine's constructor: the same bytes from var_to_bytes and the same capacity. The
# Arrays mix every element type each packed type converts, and those its conversion turns to zero
# or to a default, with the Strings, NaNs and out-of-range numbers that leave the whole Array to the
# engine. Returns the number of mismatches.
func _check_replaced_packed_from_array(b2: Bag) -> int:
	var failures: int = 0
	var types: Array[int] = [TYPE_PACKED_BYTE_ARRAY, TYPE_PACKED_INT32_ARRAY, TYPE_PACKED_INT64_ARRAY,
		TYPE_PACKED_FLOAT32_ARRAY, TYPE_PACKED_FLOAT64_ARRAY, TYPE_PACKED_STRING_ARRAY,
		TYPE_PACKED_VECTOR2_ARRAY, TYPE_PACKED_VECTOR3_ARRAY, TYPE_PACKED_COLOR_ARRAY, TYPE_PACKED_VECTOR4_ARRAY]
	var typed_ints: Array[int] = [1, -2, 300]
	var arrays: Array = [
		[], [0], range(40), typed_ints,
		[null, true, false, 7, -1, 255, 256, -129, 2147483648, -9223372036854775807 - 1, 0x7fffffffffffffff],
		[0.0, -0.0, 0.5, -0.5, -0.99, 255.9, 256.0, -1.0, 2147483647.5, -2147483648.5, 1e18, -1e18, 1e30],
		[NAN], [INF], [-INF], [9223372036854775808.0], [1, NAN], [2147483648.0], [-2147483649.0],
		["a"], ["", "abc", "\u00f1\u00fc", "check_packed_layout"], [1, "2"], ["1.5", 3],
		[Vector2(1.5, -2), Vector2i(3, -4), Vector3(1, 2, 3), Vector3i(-1, -2, -3), Vector4(1, 2, 3, 4), Vector4i(5, 6, 7, 8)],
		[Vector2(NAN, INF), Vector4(-0.0, 1e30, -1e30, 1e-30), Vector4i(2147483647, -2147483648, 0, 1)],
		[Color(0.1, 0.2, 0.3, 0.4), Color.RED, 0xff8000ff, -1, 0, null, Vector3.ONE, true, 1.5],
		[Color(NAN, 0, 0)], ["red"], [Color.RED, "#00ff00"],
		[{}, {1: 2}, [1], StringName("x"), NodePath("a/b"), RefCounted.new(), Callable(), Transform2D(), PackedByteArray([1])],
		[Basis(), Quaternion(), Plane(1, 2, 3, 4), Rect2(1, 2, 3, 4), AABB(), Projection(), RID()],
	]
	for type: int in types:
		for a: Array in arrays:
			var theirs: Variant = type_convert(a, type)
			var ours: Variant = b2.replaced_packed_from_array(type, a)
			if typeof(ours) != type or var_to_bytes(ours) != var_to_bytes(theirs) or b2.storage_capacity(ours) != b2.storage_capacity(theirs):
				print("FAIL: %s(%s): %s, the engine's %s" % [type_string(type), a, ours, theirs])
				failures += 1
	return failures


# Bag.array_copies_counted on Arrays empty, untyped, typed to a scalar, to a class and to a class
# with a script, and read-only: each copy counted and given back, and each last reference the Bag
# drops giving back what it held, so the RefCounted elements end on the count they started with.
# Returns the number of mismatches.
func _check_array_copies_counted(b2: Bag) -> int:
	var failures: int = 0
	var r: RefCounted = RefCounted.new()
	var typed_ints: Array[int] = [1, 2, 3]
	var typed_refs: Array[RefCounted] = [r, r]
	var script: Script = get_script()
	var scripted: Array = Array([self], TYPE_OBJECT, script.get_instance_base_type(), script)
	var read_only: Array = [r, "a", [r]]
	read_only.make_read_only()
	for a: Array in [[], [1, "a", 2.5], [r, {r: r}, [r]], typed_ints, typed_refs, scripted, read_only]:
		var refs: int = r.get_reference_count()
		if not b2.array_copies_counted(a) or r.get_reference_count() != refs:
			print("FAIL: Bag.array_copies_counted %s" % [a])
			failures += 1
	return failures


# Bag.dict_copies_counted on untyped, typed, class-typed, script-typed and read-only Dictionaries,
# with a RefCounted held as key and value, whose reference count must come back to what it was.
# Returns the number of failures.
func _check_dict_copies_counted(b2: Bag) -> int:
	var failures: int = 0
	var r: RefCounted = RefCounted.new()
	var typed: Dictionary[String, int] = {"a": 1, "b": 2}
	var classed: Dictionary[RefCounted, RefCounted] = {r: r}
	var script: Script = get_script()
	var scripted: Dictionary = Dictionary({self: 1}, TYPE_OBJECT, script.get_instance_base_type(), script, TYPE_INT, &"", null)
	var read_only: Dictionary = {r: [r], "a": {r: r}}
	read_only.make_read_only()
	for d: Dictionary in [{}, {1: "a", "b": 2.5, r: r}, typed, classed, scripted, read_only]:
		var refs: int = r.get_reference_count()
		if not b2.dict_copies_counted(d) or r.get_reference_count() != refs:
			print("FAIL: Bag.dict_copies_counted %s" % [d])
			failures += 1
	return failures


# Typed Arrays from Bag.replaced_array_typed against the engine's Array(base, type, class_name,
# script), for each base and each type it takes: builtin types the in-house constructor shares,
# copies or converts, including NaN, infinities and floats out of the int range, ones the engine
# converts or rejects, OBJECT types with a class name and a script. Each must have the same text
# as `var_to_str` writes it, which unlike == holds for NaN, element for element of the same type,
# be typed alike, have the same capacity and be writable, and popping from both must leave them
# the same and the base as it was, which fails if shared storage was not counted. Returns the
# number of mismatches.
func _check_replaced_array_typed(b2: Bag) -> int:
	var failures: int = 0
	var script: Script = get_script()
	var holder: RefCounted = RefCounted.new()
	var ints: Array[int] = [1, -2, 300]
	var strings: Array[String] = ["a", "", "bc"]
	var names: Array[StringName] = [&"x", &"y"]
	var nodes: Array[Node] = []
	var res: Resource = Resource.new()
	var img: Image = Image.new()
	var gone: Object = Object.new()
	gone.free()
	# The engine's release build reads a freed Object's memory to check it against a class.
	if not OS.is_debug_build():
		gone = null
	var resources: Array = Array([res, img, null], TYPE_OBJECT, &"Resource", null)
	var anys: Array = Array([res, img, holder], TYPE_OBJECT, &"", null)
	var many: Array = range(40)
	var floats: Array[float] = [0.0, -0.0, 0.5, -1.99, NAN, INF, -INF, 9.3e18, -9.3e18, -9.223372036854775808e18]
	var bools: Array[bool] = [true, false]
	var vecs: Array[Vector2] = [Vector2(1.9, -1.9), Vector2(NAN, 3e9), Vector2(-3e9, -2147483648.0)]
	var numbers: Array = [1, 2.5, true, false, -0.0, NAN, 123456789012345678, -INF, 1e300]
	var cases: Array = [
		[numbers, TYPE_BOOL], [numbers, TYPE_INT], [numbers, TYPE_FLOAT], [floats, TYPE_INT],
		[floats, TYPE_BOOL], [bools, TYPE_INT], [bools, TYPE_FLOAT], [ints, TYPE_BOOL], [many, TYPE_FLOAT],
		[[true, 1, 0.0], TYPE_BOOL], [vecs, TYPE_VECTOR2I], [[Vector2i(-2147483648, 2147483647)], TYPE_VECTOR2],
		[[Vector2(1, 2), Vector2i(3, 4)], TYPE_VECTOR2], [[Vector2(1.5, 2), Vector2i(3, 4)], TYPE_VECTOR2I],
		[[Vector3(1.5, -2.5, NAN), Vector3i(1, 2, 3)], TYPE_VECTOR3I], [[Vector3i(16777217, -1, 0)], TYPE_VECTOR3],
		[[Vector4(0.9, -0.9, 5e9, -5e9)], TYPE_VECTOR4I], [[Vector4i(1, 2, 3, 2147483647)], TYPE_VECTOR4],
		[[Rect2(0.5, -0.5, 1e10, 3)], TYPE_RECT2I], [[Rect2i(1, 2, 3, 4), Rect2(1, 2, 3, 4)], TYPE_RECT2],
		[[1, "a"], TYPE_INT], [[1, Vector2()], TYPE_FLOAT], [[Vector2(), 1], TYPE_VECTOR2I], [[null, 1], TYPE_INT],
		[["a", &"b"], TYPE_NODE_PATH], [[Transform3D()], TYPE_TRANSFORM2D], [[holder], TYPE_INT],
		[[], TYPE_NIL], [[], TYPE_INT], [[], TYPE_STRING], [[], TYPE_ARRAY], [[], TYPE_PACKED_INT64_ARRAY],
		[[0], TYPE_NIL], [[0], TYPE_INT], [[0], TYPE_FLOAT], [many, TYPE_NIL], [many, TYPE_INT],
		[ints, TYPE_NIL], [ints, TYPE_INT], [ints, TYPE_FLOAT],
		[strings, TYPE_NIL], [strings, TYPE_STRING], [strings, TYPE_STRING_NAME],
		[names, TYPE_NIL], [names, TYPE_STRING_NAME], [names, TYPE_STRING],
		[["a", "b"], TYPE_STRING], [["a", "b"], TYPE_STRING_NAME], [[&"p"], TYPE_STRING_NAME],
		[[1, 2.5], TYPE_NIL], [[1, 2.5], TYPE_FLOAT], [[[1], [2, 3]], TYPE_ARRAY], [[{1: 2}], TYPE_DICTIONARY],
		[[Vector2(1, 2), Vector2(-0.0, NAN)], TYPE_VECTOR2], [[Color.RED], TYPE_COLOR],
		[[PackedInt64Array([1, 2])], TYPE_PACKED_INT64_ARRAY], [[holder, null], TYPE_NIL], [nodes, TYPE_NIL],
		[[holder], TYPE_OBJECT, &"RefCounted"], [nodes, TYPE_OBJECT, &"Node"], [[], TYPE_OBJECT, &"Node"],
		[[self], TYPE_OBJECT, script.get_instance_base_type(), script],
		[[holder, null, res, img], TYPE_OBJECT, &"RefCounted"], [[res, img, null], TYPE_OBJECT, &"Resource"],
		[[res, holder], TYPE_OBJECT, &"Resource"], [[res, 1], TYPE_OBJECT, &"Resource"], [[gone], TYPE_OBJECT, &"RefCounted"],
		[[gone], TYPE_OBJECT, &""], [[holder, null], TYPE_OBJECT, &""], [[1], TYPE_OBJECT, &""], [[b2], TYPE_OBJECT, &"Bag"],
		[[b2, holder], TYPE_OBJECT, &"RefCounted"], [[b2, res], TYPE_OBJECT, &"Object"], [[], TYPE_OBJECT, &"Bag"],
		[resources, TYPE_OBJECT, &"Resource"], [resources, TYPE_OBJECT, &"RefCounted"], [resources, TYPE_OBJECT, &"Image"],
		[resources, TYPE_OBJECT, &""], [resources, TYPE_NIL], [resources, TYPE_INT], [anys, TYPE_OBJECT, &"Resource"],
		[anys, TYPE_OBJECT, &"RefCounted"], [anys, TYPE_OBJECT, &""], [[res, null], TYPE_OBJECT, &"Node"],
	]
	var held: int = holder.get_reference_count()
	for c: Array in cases:
		failures += _check_replaced_array_typed_case(b2, c)
	if holder.get_reference_count() != held:
		print("FAIL: Bag.replaced_array_typed left RefCounted at %d, not %d" % [holder.get_reference_count(), held])
		failures += 1
	return failures


# Typed Dictionaries from Bag.replaced_dict_typed against the engine's Dictionary(base, key_type,
# key_class_name, key_script, value_type, value_class_name, value_script), for each base and each
# pair of types it takes: builtin types the in-house constructor copies whole, ones it converts
# (bools, ints and floats, NaN and out-of-range floats, keys that convert to the same key, vectors
# and Rect2s), ones the engine converts or rejects, and OBJECT types with a class name and a script.
# Each must be alike (`_dicts_alike`), typed alike and writable, erasing a key from both must leave
# them alike, and the base must be as it was. Returns the number of mismatches.
func _check_replaced_dict_typed(b2: Bag) -> int:
	var failures: int = 0
	var script: Script = get_script()
	var holder: RefCounted = RefCounted.new()
	var int_strings: Dictionary[int, String] = {1: "a", -2: "", 300: "bc"}
	var many: Dictionary = {}
	for k: int in 40:
		many[k] = k * 3
	var res: Resource = Resource.new()
	var img: Image = Image.new()
	var gone: Object = Object.new()
	gone.free()
	var resource_map: Dictionary = Dictionary({res: img, img: null}, TYPE_OBJECT, &"Resource", null, TYPE_OBJECT, &"Resource", null)
	var any_map: Dictionary = Dictionary({res: img, img: 2}, TYPE_OBJECT, &"", null, TYPE_NIL, &"", null)
	var floats: Dictionary[float, float] = {0.0: 0.5, -0.5: -1.99, 1.5: NAN, 2.0: INF, -2.0: 9.3e18, 3.0: -9.3e18}
	var cases: Array = [
		[{}, TYPE_NIL, TYPE_NIL], [{}, TYPE_INT, TYPE_NIL], [{}, TYPE_NIL, TYPE_STRING], [{}, TYPE_INT, TYPE_STRING],
		[{1: 2, 3: 4}, TYPE_NIL, TYPE_NIL], [{1: 2, 3: 4}, TYPE_INT, TYPE_INT], [{1: 2, 3: 4}, TYPE_INT, TYPE_NIL],
		[{1: 2, 3: 4}, TYPE_NIL, TYPE_INT], [{1: 2, 3: 4}, TYPE_FLOAT, TYPE_FLOAT], [many, TYPE_INT, TYPE_INT],
		[many, TYPE_NIL, TYPE_NIL], [int_strings, TYPE_NIL, TYPE_NIL], [int_strings, TYPE_INT, TYPE_STRING],
		[int_strings, TYPE_INT, TYPE_NIL], [int_strings, TYPE_INT, TYPE_STRING_NAME],
		[{"a": 1, &"b": 2}, TYPE_NIL, TYPE_INT], [{"a": [1], "b": [2]}, TYPE_STRING, TYPE_ARRAY],
		[{Vector2(1, 2): Color.RED}, TYPE_VECTOR2, TYPE_COLOR], [{holder: null}, TYPE_NIL, TYPE_NIL],
		[{holder: 1}, TYPE_OBJECT, TYPE_INT, &"RefCounted"],
		[{1: holder}, TYPE_INT, TYPE_OBJECT, &"", null, &"RefCounted"],
		[{self: 1}, TYPE_OBJECT, TYPE_INT, script.get_instance_base_type(), script],
		[{1: 2.5, 2.0: true, false: -1.99}, TYPE_INT, TYPE_INT], [{1: "a", 1.0: "b", true: "c", 2: "d"}, TYPE_INT, TYPE_NIL],
		[{1: "a", 1.0: "b", true: "c"}, TYPE_FLOAT, TYPE_STRING], [{NAN: 1, INF: 2, -INF: 3, 9.3e18: 4}, TYPE_INT, TYPE_FLOAT],
		[floats, TYPE_INT, TYPE_FLOAT], [floats, TYPE_BOOL, TYPE_BOOL], [floats, TYPE_FLOAT, TYPE_INT],
		[{0: 0.0, 1: NAN, 2: -0.0}, TYPE_NIL, TYPE_BOOL], [many, TYPE_FLOAT, TYPE_FLOAT], [many, TYPE_FLOAT, TYPE_NIL],
		[{"a": Vector2(1.7, -2.2), "b": Vector2i(3, 4)}, TYPE_STRING, TYPE_VECTOR2I],
		[{"a": Rect2i(1, 2, 3, 4), "b": Rect2(NAN, 1e10, -0.5, 2)}, TYPE_NIL, TYPE_RECT2I],
		[{1: Vector3i(1, 2, 3)}, TYPE_FLOAT, TYPE_VECTOR3], [{1: Vector4(0.5, 1.5, -1.5, 3e9)}, TYPE_BOOL, TYPE_VECTOR4I],
		[{Vector2(1.2, 0): 1, Vector2(1.7, 0): 2}, TYPE_VECTOR2I, TYPE_INT], [{1: 1, 2: 2}, TYPE_NIL, TYPE_COLOR],
		[{"a": 1}, TYPE_INT, TYPE_INT], [{1: null}, TYPE_INT, TYPE_INT], [{null: 1}, TYPE_INT, TYPE_INT],
		[{1: "a"}, TYPE_INT, TYPE_STRING_NAME], [{1: holder}, TYPE_INT, TYPE_INT], [int_strings, TYPE_FLOAT, TYPE_STRING],
		[{holder: res, img: null}, TYPE_OBJECT, TYPE_OBJECT, &"RefCounted", null, &"Resource"],
		[{holder: res, 1: img}, TYPE_OBJECT, TYPE_OBJECT, &"RefCounted", null, &"Resource"],
		[{res: holder}, TYPE_OBJECT, TYPE_OBJECT, &"Resource", null, &"Resource"],
		[{1: gone}, TYPE_INT, TYPE_OBJECT, &"", null, &""], [{1: b2}, TYPE_INT, TYPE_OBJECT, &"", null, &"Bag"],
		[{1: b2, 2: null}, TYPE_FLOAT, TYPE_OBJECT, &"", null, &"RefCounted"], [{b2: 1.5}, TYPE_OBJECT, TYPE_INT, &"Object"],
		[resource_map, TYPE_OBJECT, TYPE_OBJECT, &"Resource", null, &"Resource"],
		[resource_map, TYPE_OBJECT, TYPE_OBJECT, &"RefCounted", null, &"Resource"],
		[resource_map, TYPE_OBJECT, TYPE_OBJECT, &"Resource", null, &"Image"],
		[resource_map, TYPE_OBJECT, TYPE_NIL, &"Resource"], [resource_map, TYPE_NIL, TYPE_NIL],
		[resource_map, TYPE_NIL, TYPE_OBJECT, &"", null, &""], [resource_map, TYPE_INT, TYPE_OBJECT, &"", null, &"Resource"],
		[any_map, TYPE_OBJECT, TYPE_OBJECT, &"Resource", null, &"Resource"],
		[any_map, TYPE_OBJECT, TYPE_FLOAT, &"RefCounted", null, &""],
	]
	var held: int = holder.get_reference_count()
	for c: Array in cases:
		var base: Dictionary = c[0]
		var key_class: StringName = c[3] if c.size() > 3 else &""
		var key_script: Variant = c[4] if c.size() > 4 else null
		var value_class: StringName = c[5] if c.size() > 5 else &""
		var before: String = var_to_str(base)
		var theirs: Dictionary = Dictionary(base, c[1], key_class, key_script, c[2], value_class, null)
		var ours: Variant = b2.replaced_dict_typed(base, c[1], key_class, key_script, c[2], value_class, null)
		var alike: bool = typeof(ours) == TYPE_DICTIONARY and _dicts_alike(b2, ours, theirs) and \
			ours.is_same_typed(theirs) and ours.get_typed_key_builtin() == c[1] and \
			ours.get_typed_value_builtin() == c[2] and ours.get_typed_key_class_name() == key_class and \
			ours.get_typed_value_class_name() == value_class and ours.get_typed_key_script() == key_script and \
			not ours.is_read_only()
		if alike and ours.size() > 0:
			var first: Variant = ours.keys()[0]
			ours.erase(first)
			theirs.erase(first)
			alike = _dicts_alike(b2, ours, theirs)
		alike = alike and var_to_str(base) == before
		if not alike:
			print("FAIL: Bag.replaced_dict_typed(%s, %s, %s): %s, not %s" % [base, c[1], c[2], ours, theirs])
			failures += 1
		failures += _check_dict_assign_typed(b2, base, [c[1], key_class, key_script, c[2], value_class])
	if holder.get_reference_count() != held:
		print("FAIL: Bag.replaced_dict_typed left RefCounted at %d, not %d" % [holder.get_reference_count(), held])
		failures += 1
	return failures


# One case of _check_replaced_array_typed: `c` is [base, builtin, class name, script], the last
# two optional. Its own function so the GDScript temporaries holding Objects die on return,
# before the caller counts references. Returns the number of mismatches.
func _check_replaced_array_typed_case(b2: Bag, c: Array) -> int:
	var failures: int = 0
	var base: Array = c[0]
	var class_name_: StringName = c[2] if c.size() > 2 else &""
	var script_: Variant = c[3] if c.size() > 3 else null
	var before: Array = base.duplicate()
	var theirs: Array = Array(base, c[1], class_name_, script_)
	var ours: Variant = b2.replaced_array_typed(base, c[1], class_name_, script_)
	var alike: bool = typeof(ours) == TYPE_ARRAY and var_to_str(ours) == var_to_str(theirs) and ours.is_same_typed(theirs) and \
		ours.get_typed_builtin() == c[1] and ours.get_typed_class_name() == class_name_ and \
		ours.get_typed_script() == script_ and not ours.is_read_only() and \
		b2.storage_capacity(ours) == b2.storage_capacity(theirs)
	for i: int in theirs.size() if alike else 0:
		alike = typeof(ours[i]) == typeof(theirs[i]) and var_to_str(ours[i]) == var_to_str(theirs[i])
		if not alike:
			break
	if alike and ours.size() > 0:
		ours.pop_back()
		theirs.pop_back()
		alike = var_to_str(ours) == var_to_str(theirs) and var_to_str(base) == var_to_str(before)
	if not alike:
		print("FAIL: Bag.replaced_array_typed(%s, %s): %s, not %s" % [base, c[1], ours, theirs])
		failures += 1
	failures += _check_array_assign_typed(b2, base, c[1], class_name_, script_)
	return failures


# `base` assigned (Bag.replaced_array_joins) to an Array typed `t`, `class_name_` and `script_`
# against the engine's assign: into an empty one, one whose storage another Array shares, which
# must keep its elements, and a read-only one, which the engine assigns too. Each must hold the same
# elements, each of the same type and text, in storage of the same capacity, and `base` must be as
# it was. Returns the number of mismatches.
func _check_array_assign_typed(b2: Bag, base: Array, t: int, class_name_: StringName, script_: Variant) -> int:
	var before: String = var_to_str(base)
	for how: int in 3:
		var theirs: Array = Array([], t, class_name_, script_)
		var ours: Array = Array([], t, class_name_, script_)
		var kept: Array = []
		if how == 1:
			theirs = Array(base, t, class_name_, script_)
			theirs.append_array(theirs)
			ours = theirs.duplicate()
			kept = ours.duplicate()
		elif how == 2:
			theirs.make_read_only()
			ours.make_read_only()
		var kept_text: String = var_to_str(kept)
		theirs.assign(base)
		b2.replaced_array_joins(ours, [base], [1, 0])
		var alike: bool = var_to_str(ours) == var_to_str(theirs) and ours.is_same_typed(theirs) and \
			b2.storage_capacity(ours) == b2.storage_capacity(theirs) and var_to_str(kept) == kept_text and \
			var_to_str(base) == before
		for i: int in theirs.size() if alike else 0:
			alike = alike and typeof(ours[i]) == typeof(theirs[i]) and var_to_str(ours[i]) == var_to_str(theirs[i])
		if not alike:
			print("FAIL: Bag.replaced_array_joins assign(%s) to %s (%d): %s, not %s" % [base, t, how, ours, theirs])
			return 1
	return 0


# `base` assigned (Bag.replaced_dict_rest) to a Dictionary typed as `types` (key builtin, class
# name and script, value builtin and class name) against the engine's assign: into an empty one,
# one with 40 keys before, whose capacity the assign keeps on 4.7 and drops on 4.8, and a
# read-only one, which the engine assigns too. Each must be alike (`_dicts_alike`), typed alike,
# and `base` must be as it was. Returns the number of mismatches.
func _check_dict_assign_typed(b2: Bag, base: Dictionary, types: Array) -> int:
	var before: String = var_to_str(base)
	var big: Dictionary = {}
	for k: int in 40:
		big[k] = k
	for how: int in 3:
		var theirs: Dictionary = Dictionary({}, types[0], types[1], types[2], types[3], types[4], null)
		var ours: Dictionary = Dictionary({}, types[0], types[1], types[2], types[3], types[4], null)
		if how == 1 and types[0] in [TYPE_NIL, TYPE_INT, TYPE_FLOAT] and types[3] in [TYPE_NIL, TYPE_INT, TYPE_FLOAT]:
			theirs.assign(big)
			ours.assign(big)
		elif how == 2:
			theirs.make_read_only()
			ours.make_read_only()
		theirs.assign(base)
		b2.replaced_dict_rest(ours, {}, base)
		if not (_dicts_alike(b2, ours, theirs) and ours.is_same_typed(theirs) and var_to_str(base) == before):
			print("FAIL: Bag.replaced_dict_rest assign(%s) to %s (%d): %s, not %s" % [base, types, how, ours, theirs])
			return 1
	return 0


# Whether Dictionaries `ours` and `theirs` hold the same keys in the same order, each key and value
# of the same type and text (var_to_str, so a NaN matches itself), in HashMaps of the same capacity.
func _dicts_alike(b2: Bag, ours: Dictionary, theirs: Dictionary) -> bool:
	if var_to_str(ours) != var_to_str(theirs) or ours.size() != theirs.size() or \
			b2.storage_capacity(ours) != b2.storage_capacity(theirs):
		return false
	var ks: Array = ours.keys()
	var ts: Array = theirs.keys()
	for i: int in ks.size():
		var ov: Variant = ours[ks[i]]
		var tv: Variant = theirs[ts[i]]
		if typeof(ks[i]) != typeof(ts[i]) or var_to_str(ks[i]) != var_to_str(ts[i]) or typeof(ov) != typeof(tv) or \
				var_to_str(ov) != var_to_str(tv):
			return false
	return true


# Empty Dictionaries from Bag.replaced_dict_new, by the generated default constructor and by the
# make_empty table, against the engine's Dictionary(): the same bytes, untyped and writable, and
# still alike after a key is set in both. Returns the number of mismatches.
func _check_replaced_dict_new(b2: Bag) -> int:
	var failures: int = 0
	for via_table: bool in [false, true]:
		var theirs: Dictionary = Dictionary()
		var ours: Variant = b2.replaced_dict_new(via_table)
		var alike: bool = typeof(ours) == TYPE_DICTIONARY and var_to_bytes(ours) == var_to_bytes(theirs) and \
			not ours.is_typed() and not ours.is_read_only() and ours.get_typed_key_builtin() == TYPE_NIL and \
			ours.get_typed_value_builtin() == TYPE_NIL
		if alike:
			for k: int in 40:
				ours[k] = str(k)
				theirs[k] = str(k)
			alike = var_to_bytes(ours) == var_to_bytes(theirs) and ours.size() == 40
		if not alike:
			print("FAIL: Bag.replaced_dict_new(%s): %s" % [via_table, ours])
			failures += 1
	return failures


# Empty Arrays from Bag.replaced_array_new, by the generated default constructor and by the
# make_empty table, against the engine's Array(): the same bytes and capacity, untyped and
# writable, and still alike after an append to both. Returns the number of mismatches.
func _check_replaced_array_new(b2: Bag) -> int:
	var failures: int = 0
	for via_table: bool in [false, true]:
		var theirs: Array = Array()
		var ours: Variant = b2.replaced_array_new(via_table)
		var alike: bool = typeof(ours) == TYPE_ARRAY and var_to_bytes(ours) == var_to_bytes(theirs) and \
			b2.storage_capacity(ours) == b2.storage_capacity(theirs) and not ours.is_typed() and \
			not ours.is_read_only() and ours.get_typed_builtin() == TYPE_NIL
		if alike:
			ours.append("x")
			theirs.append("x")
			alike = var_to_bytes(ours) == var_to_bytes(theirs) and ours.size() == 1
		if not alike:
			print("FAIL: Bag.replaced_array_new(%s): %s" % [via_table, ours])
			failures += 1
	return failures


# Arrays built from packed arrays of every type by Bag.replaced_array_from_packed, against the
# engine's constructor: the same bytes from var_to_bytes and the same capacity, untyped and
# writable, and still alike after an append to both, which leaves the packed array as it was.
# Returns the number of mismatches.
func _check_replaced_array_from_packed(b2: Bag) -> int:
	var failures: int = 0
	var packed: Array = [
		PackedByteArray(), PackedByteArray([0, 255]), PackedByteArray(range(40)),
		PackedInt32Array(), PackedInt32Array([-2147483648, 2147483647]), PackedInt32Array(range(40)),
		PackedInt64Array(), PackedInt64Array([-9223372036854775807 - 1, 0x7fffffffffffffff]), PackedInt64Array(range(40)),
		PackedFloat32Array(), PackedFloat32Array([NAN, INF, -INF, -0.0, 0.1, 1e-45]), PackedFloat32Array(range(40)),
		PackedFloat64Array(), PackedFloat64Array([NAN, INF, -0.0, 0.1, 5e-324]), PackedFloat64Array(range(40)),
		PackedStringArray(), PackedStringArray(["", "a", "\u00f1\u00fc", "a"]), PackedStringArray(range(40).map(str)),
		PackedVector2Array(), PackedVector2Array([Vector2(NAN, -0.0), Vector2(1.5, -2)]),
		PackedVector3Array(), PackedVector3Array([Vector3(1, 2, 3), Vector3(INF, 0, -0.0)]),
		PackedColorArray(), PackedColorArray([Color.RED, Color(0.1, 0.2, 0.3, NAN)]),
		PackedVector4Array(), PackedVector4Array([Vector4(1, 2, 3, 4), Vector4(-0.0, NAN, INF, -INF)]),
	]
	for p: Variant in packed:
		var before: PackedByteArray = var_to_bytes(p)
		var theirs: Array = Array(p)
		var ours: Variant = b2.replaced_array_from_packed(p)
		var alike: bool = typeof(ours) == TYPE_ARRAY and var_to_bytes(ours) == var_to_bytes(theirs) and \
			b2.storage_capacity(ours) == b2.storage_capacity(theirs) and not ours.is_typed() and not ours.is_read_only()
		if alike:
			ours.append("x")
			theirs.append("x")
			alike = var_to_bytes(ours) == var_to_bytes(theirs) and var_to_bytes(p) == before
		if not alike:
			print("FAIL: Array(%s): %s, the engine's %s" % [p, ours, theirs])
			failures += 1
	return failures


func _check_replaced_packed_duplicate(b2: Bag) -> int:
	var failures: int = 0
	var cases: Array = [
		[PackedByteArray(), 7], [PackedByteArray([1]), 7], [PackedByteArray(range(40)), 7],
		[PackedInt32Array(), 7], [PackedInt32Array([-1]), 7], [PackedInt32Array(range(40)), 7],
		[PackedInt64Array(), 7], [PackedInt64Array([-1]), 7], [PackedInt64Array(range(40)), 7],
		[PackedFloat32Array(), 0.5], [PackedFloat32Array([NAN]), 0.5], [PackedFloat32Array(range(40)), 0.5],
		[PackedFloat64Array(), 0.5], [PackedFloat64Array([-0.0]), 0.5], [PackedFloat64Array(range(40)), 0.5],
		[PackedStringArray(), "x"], [PackedStringArray(["a"]), "x"], [PackedStringArray(["a", "", "bc", "a"]), "x"],
		[PackedVector2Array(), Vector2(1, 2)], [PackedVector2Array([Vector2(NAN, 0)]), Vector2(1, 2)],
		[PackedVector3Array(), Vector3(1, 2, 3)], [PackedVector3Array([Vector3(0, 1, 2), Vector3()]), Vector3(1, 2, 3)],
		[PackedColorArray(), Color(1, 0, 0)], [PackedColorArray([Color(0, 0, 0, NAN)]), Color(1, 0, 0)],
		[PackedVector4Array(), Vector4(1, 2, 3, 4)], [PackedVector4Array([Vector4(), Vector4(1, 2, 3, 4)]), Vector4(1, 2, 3, 4)],
	]
	for c: Array in cases:
		var a: Variant = c[0]
		var size: int = a.size()
		var theirs: Variant = a.duplicate()
		var ours: Variant = b2.replaced_packed_duplicate(a)
		if typeof(ours) != typeof(a) or not _same_elements(Array(ours), Array(theirs)):
			print("FAIL: duplicate of %s: %s, the engine's %s" % [type_string(typeof(a)), ours, theirs])
			failures += 1
			continue
		if b2.storage_capacity(ours) != b2.storage_capacity(theirs):
			print("FAIL: duplicate of %s: capacity %d, the engine's %d" % [type_string(typeof(a)), b2.storage_capacity(ours), b2.storage_capacity(theirs)])
			failures += 1
		ours.append(c[1])
		if ours.size() != size + 1 or a.size() != size or not _same_elements(Array(a), Array(theirs)):
			print("FAIL: an append to the duplicate of %s changed the original: %s" % [type_string(typeof(a)), a])
			failures += 1
	return failures


func _check_replaced_packed(b2: Bag) -> int:
	var failures: int = 0
	var nz: float = -float(Time.get_ticks_msec() * 0)
	var lowest: int = -9223372036854775807 - 1
	var empty: Array = [PackedByteArray(), PackedInt32Array(), PackedInt64Array(), PackedFloat32Array(),
		PackedFloat64Array(), PackedStringArray(), PackedVector2Array(), PackedVector3Array(), PackedColorArray(),
		PackedVector4Array()]
	var sorted: Array = [PackedByteArray([1, 3, 3, 7, 44, 200]), PackedInt32Array([-5, 0, 3, 3, 7, 2147483647]),
		PackedInt64Array([-4611686018427387904, 0, 3, 3, 7, 4611686018427387904]),
		PackedFloat32Array([-INF, -1.5, 0.0, 0.1, 0.1, 7.0]), PackedFloat64Array([-INF, -1.5, 0.0, 0.1, 0.1, 7.0]),
		PackedStringArray(["", "A", "a", "ab", "ab", "bé", "\U01F600"]),
		PackedVector2Array([Vector2(0, 0), Vector2(0, 1), Vector2(1, -1), Vector2(1, -1), Vector2(2, 0)]),
		PackedVector3Array([Vector3(0, 0, 0), Vector3(0, 0, 1), Vector3(0, 1, -1), Vector3(0, 1, -1), Vector3(1, 0, 0)]),
		PackedColorArray([Color(0, 0, 0, 0), Color(0, 0, 0, 1), Color(0, 0, 1, 0), Color(0, 0, 1, 0), Color(0, 1, 0, 0),
			Color(1, 0, 0, 0)]),
		PackedVector4Array([Vector4(0, 0, 0, 0), Vector4(0, 0, 0, 1), Vector4(0, 0, 1, 0), Vector4(0, 0, 1, 0),
			Vector4(0, 1, 0, 0), Vector4(1, 0, 0, 0)])]
	var odd: Array = [PackedByteArray([44, 0, 255, 44, 3]), PackedInt32Array([3, -1, 3, 0, -2147483648]),
		PackedInt64Array([3, -1, 3, 0, lowest]), PackedFloat32Array([NAN, nz, 0.1, NAN, 0.0, INF]),
		PackedFloat64Array([NAN, nz, 0.1, NAN, 0.0, INF]), PackedStringArray(["b", "ab", "aB", "", "ab", "é"]),
		PackedVector2Array([Vector2(NAN, 0), Vector2(nz, 1), Vector2(0, 1), Vector2(0, NAN), Vector2(0, 1)]),
		PackedVector3Array([Vector3(nz, 0, 0), Vector3(0, NAN, 0), Vector3(0, 0, 0), Vector3(0, 0, NAN), Vector3(0, 0, 0)]),
		PackedColorArray([Color(0, 0, 0, NAN), Color(nz, 0, 0, 0), Color(0, 0, 0, 0), Color(0, 0, NAN, 0), Color(1, 1, 1, 1)]),
		PackedVector4Array([Vector4(0, 0, 0, NAN), Vector4(0, nz, 0, 0), Vector4(0, 0, 0, 0), Vector4(NAN, 0, 0, 0),
			Vector4(0, 0, 0, 0)])]
	var value_sets: Array[Array] = [
		[3, 3, 3, 0.1, 0.1, "ab", Vector2(1, -1), Vector3(0, 1, -1), Color(0, 0, 1, 0), Vector4(0, 0, 1, 0)],
		[0, 0, 0, nz, nz, "", Vector2(nz, 1), Vector3(0, 0, nz), Color(nz, 0, 0, 0), Vector4(0, 0, 0, nz)],
		[300, 4294967299, lowest, NAN, NAN, "A", Vector2(NAN, 0), Vector3(0, NAN, 0), Color(0, 0, 0, NAN),
			Vector4(NAN, 0, 0, 0)],
		[2, 2, 2, 1e300, 7.5, "zz", Vector2(5, 5), Vector3(5, 5, 5), Color(5, 5, 5, 5), Vector4(5, 5, 5, 5)],
		[-253, -2147483648, 4611686018427387904, -INF, -1.5, "\U01F600", Vector2(nz, nz), Vector3(nz, 1, -1),
			Color(0, 0, nz, 0), Vector4(0, 0, nz, 0)]]
	var indices: Array[int] = [-1, 0, 1, 4, 5, 6, 7, 100, lowest, 9223372036854775807]
	var froms: Array[int] = [-100, -7, -6, -5, -1, 0, 1, 3, 5, 6, 100, lowest, 9223372036854775807]
	# set, at two indices in turn: in range and out of it, on storage shared and then not.
	var places: Array[Array] = [[0, 1], [4, 0], [1, -1], [5, 3], [-1, 2], [100, lowest], [2, 2], [3, 9223372036854775807]]
	for arrays: Array in [empty, sorted, odd]:
		for vi: int in value_sets.size():
			for t: int in 3:
				var q: Array = places[(vi * 3 + t) % places.size()]
				failures += _check_packed_set_case(b2, arrays, value_sets[vi], q[0], q[1])
			failures += _check_packed_fill_case(b2, arrays, value_sets[vi])
	for arrays: Array in [empty, sorted, odd]:
		for vi: int in value_sets.size():
			for fi: int in froms.size():
				failures += _check_packed_case(b2, arrays, value_sets[vi], indices[(fi + vi) % indices.size()], froms[fi], true)
				failures += _check_packed_case(b2, arrays, value_sets[vi], 0, froms[fi], false)
	var pools: Array = [[0, 3, 44, 255, 7], [-1, 0, 3, 2147483647, -2147483648], [-1, 0, 3, 4611686018427387904, lowest],
		[0.0, nz, 0.1, NAN, -INF, 1.5], [0.0, nz, 0.1, NAN, -INF, 1.5], ["", "a", "A", "ab", "b", "é"],
		[Vector2(0, 0), Vector2(nz, 1), Vector2(0, 1), Vector2(NAN, 0), Vector2(1, -1)],
		[Vector3(0, 0, 0), Vector3(0, nz, 1), Vector3(0, 0, 1), Vector3(0, NAN, 0), Vector3(1, -1, 0)],
		[Color(0, 0, 0, 0), Color(0, 0, nz, 1), Color(0, 0, 0, 1), Color(0, 0, NAN, 0), Color(1, 0, 0, 0)],
		[Vector4(0, 0, 0, 0), Vector4(0, 0, nz, 1), Vector4(0, 0, 0, 1), Vector4(0, NAN, 0, 0), Vector4(1, 0, 0, 0)]]
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 20261113
	for i: int in 300:
		var arrays: Array = _random_packed_set(rng, pools, 9, i % 2 == 0)
		var values: Array = []
		for k: int in pools.size():
			var pool: Array = pools[k]
			values.append(pool[rng.randi() % pool.size()])
		failures += _check_packed_case(b2, arrays, values, rng.randi_range(-2, 10), rng.randi_range(-11, 11), rng.randi() % 2 == 0)
		failures += _check_packed_fill_case(b2, arrays, values)
	# Arrays of up to 40, so find and rfind scan whole blocks: a value outside the pools, absent or
	# set at up to two random places, and starts anywhere.
	var outside: Array = [9, 9, 9, 9.5, 9.5, "zz", Vector2(9, 9), Vector3(9, 9, 9), Color(9, 9, 9, 9), Vector4(9, 9, 9, 9)]
	for i: int in 300:
		var arrays: Array = _random_packed_set(rng, pools, 40, false)
		for k: int in arrays.size():
			var a: Variant = arrays[k]
			for t: int in rng.randi_range(0, 2):
				if not a.is_empty():
					a[rng.randi() % a.size()] = outside[k]
			arrays[k] = a
		failures += _check_packed_case(b2, arrays, outside, rng.randi_range(-2, 41), rng.randi_range(-42, 42), rng.randi() % 2 == 0)
	return failures


# The engine's Array reads in the order Bag.replaced_array calls the Odin procs: per array, size,
# is_empty, get(index), front and back, then per value find(value, from), rfind(value, from), count
# and has.
func _array_read_results(arrays: Array, values: Array, index: int, from: int) -> Array:
	var out: Array = []
	for a: Array in arrays:
		out.append_array([a.size(), a.is_empty(), a.get(index), a.front(), a.back()])
		for v: Variant in values:
			out.append_array([a.find(v, from), a.rfind(v, from), a.count(v), a.has(v)])
	return out


# 1 and a message when Bag.replaced_array differs from the engine on the case, compared by their
# encoding, so a NaN matches a NaN, -0 differs from 0 and a StringName from a String.
func _check_array_case(b2: Bag, arrays: Array, values: Array, index: int, from: int) -> int:
	var want: Array = _array_read_results(arrays, values, index, from)
	var got: Array = b2.replaced_array(arrays, values, index, from)
	if var_to_bytes(got) == var_to_bytes(want):
		return 0
	var at: int = 0
	while at < mini(got.size(), want.size()) and var_to_bytes(got[at]) == var_to_bytes(want[at]):
		at += 1
	print("FAIL: Bag.replaced_array(%s, %s, %d, %d) differs at %d of %d: %s, not %s" % [arrays, values, index, from, at, want.size(), got.slice(at, at + 4), want.slice(at, at + 4)])
	return 1


# The engine's Dictionary reads, in the order Bag.replaced_dict makes them.
func _dict_read_results(dicts: Array, keys: Array, key_sets: Array, default: Variant) -> Array:
	var out: Array = []
	for d: Dictionary in dicts:
		out.append_array([d.size(), d.is_empty()])
		for ks: Array in key_sets:
			out.append(d.has_all(ks))
		out.append_array([d.keys(), d.values()])
		for k: Variant in keys:
			out.append_array([d.has(k), d.get(k, default), d.has(k), d.get(k), d.find_key(k)])
	return out


# 1 and a message when Bag.replaced_dict differs from the engine on the case, compared by their
# encoding, so a NaN matches a NaN, -0 differs from 0 and a StringName from a String.
func _check_dict_case(b2: Bag, dicts: Array, keys: Array, key_sets: Array, default: Variant) -> int:
	var want: Array = _dict_read_results(dicts, keys, key_sets, default)
	var got: Array = b2.replaced_dict(dicts, keys, key_sets, default)
	if var_to_bytes(got) == var_to_bytes(want):
		return 0
	var at: int = 0
	while at < mini(got.size(), want.size()) and var_to_bytes(got[at]) == var_to_bytes(want[at]):
		at += 1
	print("FAIL: Bag.replaced_dict(%s, %s, %s, %s) differs at %d of %d: %s, not %s" % [dicts, keys, key_sets, default, at, want.size(), got.slice(at, at + 4), want.slice(at, at + 4)])
	return 1


# The Dictionary reads of godot/dictionary.odin (has, has_all, get, and the generated size and
# is_empty reading the stored size, find_key, keys and values), and dict_get, against the engine's.
# find_key searches for every key, among values of every type. Keys of every type the in-place lookup
# hashes (nil, bools, ints, floats with NaN and -0, Strings and StringNames of the same texts, which
# find each other, RIDs, and pairs of ints, floats, Strings and StringNames with equal hashes) and of
# types the engine hashes (vectors, arrays, callables). Objects hash by pointer in house: a
# RefCounted, a RegEx, an AStar2D (no Resources, which a deep duplicate copies), the Bag, and freed Objects, the second freed one and a live one
# likely made at the first one's address, so the same hash leaves the comparison to tell a freed
# Object (equal to every other freed one) from a live one.
# Dictionaries: empty, emptied by erasing, one of every key, one of 300 ints grown through several
# capacities and then thinned by erasing, which shifts later keys back in their probe runs, and
# typed ones, whose keys the engine converts (an int into a float key, a StringName into a String
# key) or rejects with its error, among them Object types of an engine class, of no class and of the
# Bag extension class, whose keys and values the engine checks. Then seeded random Dictionaries.
func _check_replaced_dict(b2: Bag) -> int:
	var failures: int = 0
	var nz: float = -float(Time.get_ticks_msec() * 0)
	var lowest: int = -9223372036854775807 - 1
	var rc: RefCounted = RefCounted.new()
	var rx: RegEx = RegEx.new()
	var star: AStar2D = AStar2D.new()
	var gone: Object = Object.new()
	gone.free()
	var gone_again: Object = Object.new()
	gone_again.free()
	var reborn: Object = Object.new()
	var pool: Array = [null, true, false, 0, 1, -1, 3, 100, lowest, 0.0, nz, 1.0, 1.5, NAN, INF, "", "a", "ab",
		"100", "\u0001x", &"", &"a", &"ab", &"100", RID(), rid_from_int64(5), rid_from_int64(7), Vector2(0, 1),
		Vector2i(0, 1), Color(1, 0, 0, 1), [1], {1: 2}, b2, Callable(b2, &"count"), rc, rx, star, gone, reborn]
	var everything: Dictionary = {}
	for i: int in pool.size():
		everything[pool[i]] = i
	var emptied: Dictionary = {1: 2, "a": 3}
	emptied.erase(1)
	emptied.erase("a")
	var ints: Dictionary = {}
	for i: int in 300:
		ints[i * 7919 - 1000] = i
	for i: int in range(0, 300, 3):
		ints.erase(i * 7919 - 1000)
	var typed_int: Dictionary[int, int] = {1: 2, 3: 4}
	var typed_float: Dictionary[float, String] = {1.0: "x", NAN: "n"}
	var typed_string: Dictionary[String, int] = {"a": 1, "ab": 2}
	var typed_name: Dictionary[StringName, int] = {&"a": 1, &"ab": 2}
	# Pairs of keys of one type whose hashes are equal, so only the comparison tells them apart.
	var colliding: Array = [27006, 122826, 145746.5, 524372.25, "aB", "b!"]
	var colliding_names: Dictionary = {&"aB": 1, &"b!": 2}
	var collisions: Dictionary = {}
	for i: int in colliding.size():
		collisions[colliding[i]] = i
	# Values of every type, each twice so find_key must return the first key, and values that are
	# equal only under hash_compare (-0 and 0, NaN and NaN) or only by text (a String and a StringName).
	var by_value: Dictionary = {}
	for i: int in pool.size():
		by_value[i] = pool[i]
	for i: int in pool.size():
		by_value[-1 - i] = pool[pool.size() - 1 - i]
	var signed_zero: Dictionary = {"z": nz, "n": NAN, "s": &"a"}
	var typed_values: Dictionary[int, float] = {1: nz, 2: NAN, 3: 1.0}
	var typed_names: Dictionary[String, StringName] = {"x": &"a", "y": &"ab"}
	var typed_refs: Dictionary[RefCounted, int] = {rc: 1, rx: 2, star: 3}
	var typed_regexes: Dictionary[RegEx, Object] = {rx: rc, RegEx.new(): null}
	var typed_objects: Dictionary[Object, RefCounted] = {b2: rx, rc: star, reborn: null}
	var typed_bags: Dictionary[Bag, Bag] = {b2: b2}
	var freed_keys: Dictionary = {gone: 1, rc: 2, reborn: 3}
	var dicts: Array = [{}, emptied, everything, ints, typed_int, typed_float, typed_string, typed_name,
		{"a": 1, &"ab": 2}, {&"a": 1, "ab": 2}, collisions, colliding_names, by_value, signed_zero,
		typed_values, typed_names, typed_refs, typed_regexes, typed_objects, typed_bags, freed_keys]
	var keys: Array = pool.duplicate()
	keys.append_array([1001, 6919, 7919 * 299 - 1000, 7919 * 3 - 1000, &"aB", &"b!", gone_again])
	keys.append_array(colliding)
	var key_sets: Array = [[], [1], [1, 3], [1, "a"], ["a", &"ab"], [0, Vector2(0, 1)], [Vector2(0, 1), 9],
		[9, Vector2(0, 1)], pool]
	failures += _check_dict_case(b2, dicts, keys, key_sets, "default")
	failures += _check_dict_case(b2, dicts, keys, key_sets, Vector2(1, 2))
	failures += _check_replaced_dict_store(b2, dicts, keys, pool)
	failures += _check_replaced_dict_ops(b2, dicts, keys, pool)
	failures += _check_replaced_dict_copies(b2, dicts, pool)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 20261114
	for i: int in 300:
		var some: Array = []
		for k: int in 3:
			var d: Dictionary = {}
			for j: int in rng.randi_range(0, 40):
				var key: Variant = pool[rng.randi() % pool.size()] if rng.randi() % 2 == 0 else rng.randi_range(-60, 60)
				d[key] = pool[rng.randi() % pool.size()]
			for j: int in rng.randi_range(0, 8):
				d.erase(rng.randi_range(-60, 60))
			some.append(d)
		var some_keys: Array = []
		for k: int in 12:
			some_keys.append(pool[rng.randi() % pool.size()] if rng.randi() % 2 == 0 else rng.randi_range(-60, 60))
		failures += _check_dict_case(b2, some, some_keys, [some_keys.slice(0, 3), some_keys.slice(3, 5)], pool[rng.randi() % pool.size()])
	failures += _check_replaced_dict_traits(b2, dicts, pool)
	reborn.free()
	return failures


func _dict_traits(d: Dictionary) -> Array:
	var out: Array = [d.hash(), d.get_typed_key_class_name(), d.get_typed_value_class_name()]
	out.append_array([d.get_typed_key_script(), d.get_typed_value_script()])
	d.make_read_only()
	out.append(d.is_read_only())
	return out


# Bag.replaced_dict_traits against the engine on two duplicates of `d`, or on `d` itself when it is
# read-only: the answers, the type of each script answered, and the read-only state left. Returns
# the number of mismatches.
func _check_dict_traits_case(b2: Bag, d: Dictionary) -> int:
	var want: Dictionary = d if d.is_read_only() else d.duplicate()
	var got: Dictionary = d if d.is_read_only() else d.duplicate()
	var want_out: Array = _dict_traits(want)
	var got_out: Array = b2.replaced_dict_traits(got)
	var same: bool = _same_elements(got_out, want_out) and got.is_read_only() == want.is_read_only()
	same = same and typeof(got_out[3]) == typeof(want_out[3]) and typeof(got_out[4]) == typeof(want_out[4])
	if not same:
		print("FAIL: Bag.replaced_dict_traits(%s) gave %s, not %s" % [d, got_out, want_out])
		return 1
	return 0


# The Dictionary hash, get_typed_key_class_name, get_typed_value_class_name, get_typed_key_script,
# get_typed_value_script and make_read_only that godot/dictionary.odin answers, on the Dictionaries
# of _check_replaced_dict: keys and values of every type, Dictionaries typed to builtins, to classes
# and to classes and scripts, Dictionaries and Arrays nested in each other either side of the depth
# where the engine's hash stops with its error, a read-only Dictionary, and seeded random ones.
func _check_replaced_dict_traits(b2: Bag, dicts: Array, pool: Array) -> int:
	var failures: int = 0
	var script: Script = get_script()
	var base: StringName = script.get_instance_base_type()
	var typed: Array = dicts.duplicate()
	typed.append_array([Dictionary({b2: 1}, TYPE_OBJECT, &"RefCounted", null, TYPE_INT, &"", null),
		Dictionary({1: self}, TYPE_INT, &"", null, TYPE_OBJECT, base, script),
		Dictionary({self: b2}, TYPE_OBJECT, base, script, TYPE_OBJECT, &"RefCounted", null),
		Dictionary({}, TYPE_OBJECT, &"Node", null, TYPE_RID, &"", null),
		{"a" + "\uFFFD" + "b": &"a", true: false, rid_from_int64(5): 1.5, NAN: -0.0}])
	for depth: int in [1, 2, 99, 100, 101, 102]:
		var nest: Dictionary = {1: "a"}
		var mixed: Variant = [1, "a"]
		for k: int in depth:
			nest = {k: nest, "k": k}
			mixed = {mixed: k} if k % 2 == 0 else [k, mixed]
		typed.append(nest)
		if mixed is Dictionary:
			typed.append(mixed)
		else:
			typed.append({0: mixed})
	for d: Dictionary in typed:
		failures += _check_dict_traits_case(b2, d)
	var read_only: Dictionary = {3: "b", "c": 2.5}
	read_only.make_read_only()
	failures += _check_dict_traits_case(b2, read_only)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 20261127
	for i: int in 300:
		var d: Dictionary = {}
		for j: int in rng.randi_range(0, 12):
			var value: Variant = pool[rng.randi() % pool.size()]
			if rng.randi() % 4 == 0:
				value = _random_array(rng, pool, 4, false)
			d[pool[rng.randi() % pool.size()] if rng.randi() % 2 == 0 else rng.randi_range(-60, 60)] = value
		failures += _check_dict_traits_case(b2, d)
	return failures


# The engine's Dictionary set, get_or_add, erase and clear, run as Bag.replaced_dict_ops runs them.
func _dict_ops(d: Dictionary, ops: PackedInt32Array, keys: Array, values: Array) -> Array:
	var out: Array = []
	for i: int in ops.size():
		match ops[i]:
			0:
				out.append(d.set(keys[i], values[i]))
			1:
				out.append(d.get_or_add(keys[i], values[i]))
			2:
				out.append(d.erase(keys[i]))
			3:
				d.clear()
	return out


# Bag.replaced_dict_ops against the engine on two duplicates of `d`, or on `d` itself when it is
# read-only: what each call returned and the Dictionary left. Then the engine's own probe must find
# every key of the Dictionary the bindings filled, and erasing its keys through the engine in a
# seeded order, half of them and then the rest, must leave both Dictionaries the same. Returns the
# number of mismatches.
func _check_dict_ops_case(b2: Bag, d: Dictionary, ops: PackedInt32Array, keys: Array, values: Array) -> int:
	var want: Dictionary = d if d.is_read_only() else d.duplicate()
	var got: Dictionary = d if d.is_read_only() else d.duplicate()
	var want_out: Array = _dict_ops(want, ops, keys, values)
	var got_out: Array = b2.replaced_dict_ops(got, ops, keys, values)
	if var_to_bytes([got_out, got]) != var_to_bytes([want_out, want]) or str(got) != str(want):
		print("FAIL: Bag.replaced_dict_ops(%s, %s, %s, %s) gave %s and left %s, not %s and %s" % [d, ops, keys, values, got_out, got, want_out, want])
		return 1
	return _check_dict_filed(got, want, "Bag.replaced_dict_ops")


# Whether the engine's own probe finds every key of `got`, which the bindings filled and which
# holds what `want` does, and erasing its keys through the engine in a seeded order, half of them
# and then the rest, leaves `got` and `want` the same. `what` names the source of `got` in the
# failure. Returns the number of mismatches.
func _check_dict_filed(got: Dictionary, want: Dictionary, what: String) -> int:
	if got.is_read_only():
		return 0
	var order: Array = got.keys()
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 20261126 + order.size()
	for i: int in range(order.size() - 1, 0, -1):
		var j: int = rng.randi_range(0, i)
		var swap: Variant = order[i]
		order[i] = order[j]
		order[j] = swap
	for k: Variant in order:
		if not got.has(k):
			print("FAIL: the engine does not find key %s of the Dictionary %s left: %s" % [k, what, got])
			return 1
	@warning_ignore("integer_division")
	var mid: int = order.size() / 2
	for half: int in 2:
		var from: int = 0 if half == 0 else mid
		var to: int = mid if half == 0 else order.size()
		for i: int in range(from, to):
			if got.erase(order[i]) != want.erase(order[i]):
				print("FAIL: the engine erased key %s differently from the Dictionary %s left: %s, not %s" % [order[i], what, got, want])
				return 1
		for k: Variant in order.slice(to):
			if not got.has(k):
				print("FAIL: the engine does not find key %s after erasing keys %s of the Dictionary %s left" % [k, order.slice(0, to), what])
				return 1
		if var_to_bytes(got) != var_to_bytes(want):
			print("FAIL: erasing keys %s through the engine left %s, not %s" % [order.slice(0, to), got, want])
			return 1
	return 0


# The Dictionary set, get_or_add, erase and clear that godot/dictionary.odin does, which add keys
# through the engine's Robin Hood filing and growth and take them out by its backward shift:
# Dictionaries grown key by key through every capacity up to 3079 slots, with ints, colliding keys,
# Strings and StringNames; grown and then erased in a seeded order and grown again; cleared and
# refilled; the Dictionaries of _check_replaced_dict, typed ones among them, whose keys and values
# the engine converts or rejects; Dictionaries typed to an Object value, which take nil in place
# and leave an Object to the engine's class check; a read-only Dictionary; and seeded random runs.
func _check_replaced_dict_ops(b2: Bag, dicts: Array, keys: Array, pool: Array) -> int:
	var failures: int = 0
	for n: int in [1, 17, 18, 35, 36, 72, 73, 144, 145, 291, 292, 577, 578, 1157, 1158, 2000]:
		var ops: PackedInt32Array = []
		var ks: Array = []
		var vs: Array = []
		for i: int in n:
			ops.append(i % 2)
			ks.append(i * 7919 - 1000 if i % 3 != 0 else ("k%d" % i if i % 2 == 0 else StringName("n%d" % i)))
			vs.append(i)
		failures += _check_dict_ops_case(b2, {}, ops, ks, vs)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 20261126
	# Grown, erased in a seeded order to empty, then grown again over the slots it left.
	for n: int in [5, 40, 300]:
		var ops: PackedInt32Array = []
		var ks: Array = []
		var vs: Array = []
		var grown: Array = []
		for i: int in n:
			grown.append(rng.randi_range(-100000, 100000))
		for k: Variant in grown:
			ops.append(0)
			ks.append(k)
			vs.append(str(k))
		grown.shuffle()
		for k: Variant in grown:
			ops.append(2)
			ks.append(k)
			vs.append(null)
		for k: Variant in grown:
			ops.append(1)
			ks.append(k)
			vs.append(k)
		ops.append(3)
		ks.append(null)
		vs.append(null)
		@warning_ignore("integer_division")
		for k: Variant in grown.slice(0, n / 2):
			ops.append(0)
			ks.append(k)
			vs.append([k])
		failures += _check_dict_ops_case(b2, {}, ops, ks, vs)
	var objects: Dictionary = Dictionary({1: b2}, TYPE_INT, &"", null, TYPE_OBJECT, &"RefCounted", null)
	var read_only: Dictionary = {3: "b", "c": 2.5}
	read_only.make_read_only()
	var cases: Array = dicts.duplicate()
	cases.append_array([objects, read_only])
	var values: Array = pool.duplicate()
	values.append(self)
	for d: Dictionary in cases:
		var ops: PackedInt32Array = []
		var ks: Array = []
		var vs: Array = []
		for i: int in keys.size():
			for op: int in [0, 1, 2]:
				ops.append(op)
				ks.append(keys[i])
				vs.append(values[(i + op) % values.size()])
		ops.append(3)
		ks.append(null)
		vs.append(null)
		failures += _check_dict_ops_case(b2, d, ops, ks, vs)
	for i: int in 300:
		var d: Dictionary = cases[rng.randi() % cases.size()]
		var ops: PackedInt32Array = []
		var ks: Array = []
		var vs: Array = []
		for j: int in rng.randi_range(0, 120):
			var roll: int = rng.randi() % 100
			ops.append(0 if roll < 40 else (1 if roll < 65 else (2 if roll < 98 else 3)))
			ks.append(pool[rng.randi() % pool.size()] if rng.randi() % 3 == 0 else rng.randi_range(-60, 60))
			vs.append(values[rng.randi() % values.size()])
		failures += _check_dict_ops_case(b2, d, ops, ks, vs)
	return failures


# The Dictionary duplicate, duplicate_deep, merged and merge that godot/dictionary.odin does, from
# Bag.replaced_dict_copies against the engine's: each of the Dictionaries of _check_replaced_dict,
# a Dictionary typed to Objects with a script and one with nested Arrays, Dictionaries and Objects
# as values, each merged with every other and with itself, with and without overwrite. Every copy
# must hold what the engine's does, typed as it is, its nested containers shared or copied as the
# engine's are, and filed where the engine's probe finds each key (_check_dict_filed). Returns the
# number of mismatches.
func _check_replaced_dict_copies(b2: Bag, dicts: Array, pool: Array) -> int:
	var failures: int = 0
	var script: Script = get_script()
	var scripted: Dictionary = Dictionary({}, TYPE_INT, &"", null, TYPE_OBJECT, &"SceneTree", script)
	scripted[4] = self
	var nested: Dictionary = {1: [1, 2], "d": {"x": [3]}, &"o": b2, 2.5: PackedInt32Array([7]), null: "n"}
	var big: Dictionary = {}
	for i: int in 300:
		big[i * 7919 - 1000 if i % 3 != 0 else "k%d" % i] = pool[i % pool.size()]
	var read_only: Dictionary = {3: "b", "c": 2.5}
	read_only.make_read_only()
	var cases: Array = dicts.duplicate()
	cases.append_array([scripted, nested, big, read_only])
	for d: Dictionary in cases:
		for other: Dictionary in cases:
			for overwrite: bool in [false, true]:
				failures += _check_dict_copies_case(b2, d, other, overwrite)
		failures += _check_dict_copies_case(b2, d, d, true)
	failures += _check_replaced_dict_rest(b2, cases, pool)
	return failures


# Bag.replaced_dict_rest against the engine's recursive_equal, sort and assign: each of `cases`
# compared with, and assigned, every other and itself, and sorted; then Dictionaries made to sort
# (ints, floats with a NaN, -0 and infinities, Strings, sorted already, a mix) and to compare
# (copies in another order or with one key moved, NaN and -0 values, a String against a StringName,
# String keys against StringName keys, a changed value), and
# assigns between typed and untyped ones. Returns the number of mismatches.
func _check_replaced_dict_rest(b2: Bag, cases: Array, pool: Array) -> int:
	var failures: int = 0
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 20261126
	var shuffled: Dictionary = {}
	var floats: Dictionary = {NAN: 1, -0.0: 2, INF: 3, -INF: 4}
	var texts: Dictionary = {}
	for i: int in 200:
		shuffled[rng.randi_range(-1000, 1000)] = i
		floats[rng.randf_range(-50.0, 50.0)] = i
		texts["k%d" % rng.randi_range(0, 500) if i % 4 != 0 else "K%d" % i] = i
	var in_order: Dictionary = {}
	for i: int in 40:
		in_order[i * 3] = i
	var reversed: Dictionary = {}
	var back: Array = shuffled.keys()
	back.reverse()
	for k: Variant in back:
		reversed[k] = shuffled[k]
	var mixed: Dictionary = {3: 1, 1.5: 2, "a": 3, &"b": 4, 0: 5}
	var signed: Dictionary = {"z": -0.0, "n": NAN, "s": "a"}
	var signed_other: Dictionary = {"n": NAN, "s": "a", "z": 0.0}
	var named: Dictionary = {"z": -0.0, "n": NAN, "s": &"a"}
	var changed: Dictionary = shuffled.duplicate()
	changed[changed.keys()[7]] = -5
	var typed_ints: Dictionary[int, int] = {3: 1, 1: 2}
	var typed_floats: Dictionary[float, int] = {3.5: 1, 1.0: 2}
	var typed_values: Dictionary[Variant, String] = {"a": "b"}
	var text_keys: Dictionary = {"a": 1, "b": 2, "c": 3}
	var name_keys: Dictionary[StringName, int] = {&"a": 1, &"b": 2, &"c": 3}
	var moved: Dictionary = {}
	for i: int in 40:
		moved[(i + 1) % 40 * 3] = (i + 1) % 40
	var more: Array = [shuffled, floats, texts, in_order, reversed, mixed, signed, signed_other, named,
		changed, typed_ints, typed_floats, typed_values, text_keys, name_keys, moved, {}]
	var all: Array = cases.duplicate()
	all.append_array(more)
	for d: Dictionary in all:
		for other: Dictionary in all:
			failures += _check_dict_rest_case(b2, d, other)
		failures += _check_dict_rest_case(b2, d, d)
		if not d.is_read_only():
			failures += _check_dict_rest_case(b2, d, d.duplicate())
	for i: int in 200:
		var d: Dictionary = {}
		for j: int in rng.randi_range(0, 30):
			d[rng.randi_range(-40, 40) if rng.randi() % 3 != 0 else "s%d" % rng.randi_range(0, 40)] = pool[rng.randi() % pool.size()]
		var e: Dictionary = {}
		var order: Array = d.keys()
		order.shuffle()
		for k: Variant in order:
			e[k] = d[k]
		failures += _check_dict_rest_case(b2, d, e)
	return failures


# One case of _check_replaced_dict_rest: a copy of `d` compared with `other`, another sorted, and
# `other` assigned to the first, each copy read-only when `d` is. Returns the number of mismatches.
func _check_dict_rest_case(b2: Bag, d: Dictionary, other: Dictionary) -> int:
	var want: Dictionary = d.duplicate()
	var got: Dictionary = d.duplicate()
	var want_sorted: Dictionary = d.duplicate()
	var got_sorted: Dictionary = d.duplicate()
	# Dictionary::assign does not check for read-only, so each side gets its own read-only copy.
	if d.is_read_only():
		for c: Dictionary in [want, got, want_sorted, got_sorted]:
			c.make_read_only()
	var mine: bool = is_same(d, other)
	var want_equal: bool = want.recursive_equal(want if mine else other, 0)
	want_sorted.sort()
	want.assign(want if mine else other)
	var got_equal: bool = b2.replaced_dict_rest(got, got_sorted, got if mine else other)
	var want_all: Array = [want_equal, want_sorted, want, want_sorted.keys(), want.keys()]
	var got_all: Array = [got_equal, got_sorted, got, got_sorted.keys(), got.keys()]
	if var_to_bytes(got_all) != var_to_bytes(want_all) or str(got_all) != str(want_all):
		print("FAIL: Bag.replaced_dict_rest(%s, %s) gave %s, not %s" % [d, other, got_all, want_all])
		return 1
	if _check_dict_filed(got_sorted, want_sorted, "Bag.replaced_dict_rest sort") != 0:
		return 1
	return _check_dict_filed(got, want, "Bag.replaced_dict_rest assign")


# The duplicate_deep mode to test a container of `values` with: every subresource copied, unless a
# value is a freed object. The engine then reads the freed memory to see whether it is a Resource
# (Variant::recursive_duplicate), which can crash, so that container keeps its objects as they are.
func _deep_mode(values: Array) -> int:
	for v: Variant in values:
		if typeof(v) == TYPE_OBJECT and not is_instance_valid(v):
			return Resource.DEEP_DUPLICATE_NONE
	return Resource.DEEP_DUPLICATE_ALL


# One case of _check_replaced_dict_copies: `d`, a copy of it when it is not read-only, with
# `other` merged into it by `overwrite`. Returns the number of mismatches.
func _check_dict_copies_case(b2: Bag, d: Dictionary, other: Dictionary, overwrite: bool) -> int:
	var want: Dictionary = d if d.is_read_only() else d.duplicate()
	var got: Dictionary = d if d.is_read_only() else d.duplicate()
	var same: bool = is_same(d, other)
	var mode: int = _deep_mode(d.keys() + d.values())
	var want_out: Array = [want.duplicate(), want.duplicate(true), want.duplicate_deep(mode),
		want.merged(want if same else other, overwrite)]
	want.merge(want if same else other, overwrite)
	var got_out: Array = b2.replaced_dict_copies(got, got if same else other, overwrite, mode)
	if var_to_bytes([got_out, got]) != var_to_bytes([want_out, want]) or str([got_out, got]) != str([want_out, want]):
		print("FAIL: Bag.replaced_dict_copies(%s, %s, %s) gave %s and left %s, not %s and %s" % [d, other, overwrite, got_out, got, want_out, want])
		return 1
	for i: int in got_out.size():
		var g: Dictionary = got_out[i]
		var w: Dictionary = want_out[i]
		var typing: Array = [g.get_typed_key_builtin(), g.get_typed_key_class_name(), g.get_typed_key_script(),
			g.get_typed_value_builtin(), g.get_typed_value_class_name(), g.get_typed_value_script(), g.is_read_only()]
		var want_typing: Array = [w.get_typed_key_builtin(), w.get_typed_key_class_name(), w.get_typed_key_script(),
			w.get_typed_value_builtin(), w.get_typed_value_class_name(), w.get_typed_value_script(), w.is_read_only()]
		if typing != want_typing:
			print("FAIL: copy %d of Bag.replaced_dict_copies(%s) is typed %s, not %s" % [i, d, typing, want_typing])
			return 1
		if i < 3:
			for k: Variant in g.keys():
				if g[k] is Array or g[k] is Dictionary:
					if is_same(g[k], d[k]) != is_same(w[k], d[k]):
						print("FAIL: copy %d of Bag.replaced_dict_copies(%s) shares its value at %s unlike the engine's" % [i, d, k])
						return 1
		if _check_dict_filed(g, w, "Bag.replaced_dict_copies") != 0:
			return 1
	return _check_dict_filed(got, want, "Bag.replaced_dict_copies merge")


# Dictionary.set, or with `add` Dictionary.get_or_add, from Bag.replaced_dict_store against the
# engine's: each of `values` stored at every one of `keys` in turn of a copy of each of `dicts`,
# comparing what every call returned and the Dictionary left. Returns the number of mismatches.
func _check_dict_store_case(b2: Bag, dicts: Array, keys: Array, values: Array, add: bool) -> int:
	for d: Dictionary in dicts:
		for v: Variant in values:
			var want: Dictionary = d.duplicate()
			var got: Dictionary = d.duplicate()
			var want_results: Array = []
			for k: Variant in keys:
				want_results.append(want.get_or_add(k, v) if add else want.set(k, v))
			var got_results: Array = b2.replaced_dict_store(got, keys, v, add)
			if var_to_bytes([got_results, got]) != var_to_bytes([want_results, want]) or str(got) != str(want):
				print("FAIL: Bag.replaced_dict_store(%s, %s, %s, %s) gave %s and left %s, not %s and %s" % [d, keys, v, add, got_results, got, want_results, want])
				return 1
	return 0


# The Dictionary.set and get_or_add that dict_stored_set and dict_stored_get_or_add answer, on the
# Dictionaries and keys of _check_replaced_dict: values of every type stored over values of every
# type at keys present and absent, in untyped and typed Dictionaries, a read-only one, and seeded
# random ones.
func _check_replaced_dict_store(b2: Bag, dicts: Array, keys: Array, pool: Array) -> int:
	var failures: int = 0
	var values: Array = [null, true, 3, 1.5, NAN, "", "ab", &"ab", rid_from_int64(5), Vector2(0, 1), Color(1, 0, 0, 1), [1], b2]
	for add: bool in [false, true]:
		failures += _check_dict_store_case(b2, dicts, keys, values, add)
	var read_only: Dictionary = {1: 2, "a": 3}
	read_only.make_read_only()
	var results: Array = b2.replaced_dict_store(read_only, [1, "a", 9], 5, false)
	results.append_array(b2.replaced_dict_store(read_only, [1, "a"], 5, true))
	if results != [false, false, false, 2, 3] or read_only != {1: 2, "a": 3}:
		print("FAIL: Bag.replaced_dict_store on a read-only Dictionary gave %s and left %s" % [results, read_only])
		failures += 1
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 20261117
	for i: int in 300:
		var d: Dictionary = {}
		for j: int in rng.randi_range(0, 40):
			var key: Variant = pool[rng.randi() % pool.size()] if rng.randi() % 2 == 0 else rng.randi_range(-60, 60)
			d[key] = pool[rng.randi() % pool.size()]
		var some_keys: Array = []
		for k: int in 12:
			some_keys.append(pool[rng.randi() % pool.size()] if rng.randi() % 2 == 0 else rng.randi_range(-60, 60))
		var some_values: Array = [pool[rng.randi() % pool.size()], pool[rng.randi() % pool.size()]]
		failures += _check_dict_store_case(b2, [d], some_keys, some_values, i % 2 == 1)
	return failures


# Up to `most` elements drawn from `pool`, as an untyped Array, or one typed as its first element's
# type when `typed` and the elements all share that type.
func _random_array(rng: RandomNumberGenerator, pool: Array, most: int, typed: bool) -> Array:
	var a: Array = []
	for i: int in rng.randi_range(0, most):
		a.append(pool[rng.randi() % pool.size()])
	if not typed or a.is_empty():
		return a
	var t: int = typeof(a[0])
	if t == TYPE_NIL or t == TYPE_OBJECT:
		return a
	var same: Array = a.filter(func(x: Variant) -> bool: return typeof(x) == t)
	return Array(same, t, &"", null)


# Whether `a` and `b` hold elements of the same types that print the same, which tells NaN from a
# number and -0 from 0 where `==` does not.
func _same_elements(a: Array, b: Array) -> bool:
	if a.size() != b.size() or a.get_typed_builtin() != b.get_typed_builtin():
		return false
	for i: int in a.size():
		if typeof(a[i]) != typeof(b[i]) or str(a[i]) != str(b[i]):
			return false
	return true


# Array.set from Bag.replaced_array_set against the engine's, each value of `values` stored at
# `index` and then at `other` of a copy of each of `arrays`: once on a copy that still shares its
# storage with the original, which the engine copies first, and once on a copy made to own its
# storage by reversing it twice. Returns the number of mismatches.
func _check_array_set_case(b2: Bag, arrays: Array, values: Array, index: int, other: int) -> int:
	for a: Array in arrays:
		for v: Variant in values:
			for own: bool in [false, true]:
				var want: Array = a.duplicate()
				var got: Array = a.duplicate()
				if own:
					want.reverse()
					want.reverse()
					got.reverse()
					got.reverse()
				want.set(index, v)
				want.set(other, v)
				b2.replaced_array_set(got, index, v)
				b2.replaced_array_set(got, other, v)
				if not _same_elements(got, want):
					print("FAIL: Bag.replaced_array_set(%s, %d and %d, %s) gave %s, not %s" % [a, index, other, v, got, want])
					return 1
	return 0


# Array.fill of each of `values`, and Array.reverse, from Bag.replaced_array_fill against the
# engine's on a copy of each of `arrays`: once on a copy that still shares its storage with the
# original, which the engine copies first, and once on a copy made to own its storage by reversing
# it twice. Returns the number of mismatches.
func _check_array_fill_case(b2: Bag, arrays: Array, values: Array) -> int:
	for a: Array in arrays:
		for vi: int in values.size() + 1:
			for own: bool in [false, true]:
				var want: Array = a.duplicate()
				var got: Array = a.duplicate()
				if own:
					want.reverse()
					want.reverse()
					got.reverse()
					got.reverse()
				var v: Variant = null if vi == values.size() else values[vi]
				if vi == values.size():
					want.reverse()
				else:
					want.fill(v)
				b2.replaced_array_fill(got, v, vi == values.size())
				if not _same_elements(got, want):
					print("FAIL: Bag.replaced_array_fill(%s, %s, %s) gave %s, not %s" % [a, v, vi == values.size(), got, want])
					return 1
	return 0


# The Array.fill and reverse that array_stored_fill and array_stored_reverse answer, on the Arrays
# and values of _check_replaced_array: every type filled over every type, in untyped and typed
# Arrays, a read-only Array, a duplicate, which must leave the original alone, and seeded random
# Arrays.
func _check_replaced_array_fill(b2: Bag, arrays: Array, pool: Array) -> int:
	var failures: int = _check_array_fill_case(b2, arrays, pool)
	var read_only: Array = [1, "a", 2.0]
	read_only.make_read_only()
	b2.replaced_array_fill(read_only, 5, false)
	b2.replaced_array_fill(read_only, null, true)
	if not _same_elements(read_only, [1, "a", 2.0]):
		print("FAIL: Bag.replaced_array_fill wrote to a read-only Array: %s" % [read_only])
		failures += 1
	for reverse: bool in [false, true]:
		var shared: Array = [1, "a", 3]
		var copy: Array = shared.duplicate()
		b2.replaced_array_fill(copy, 7, reverse)
		if shared != [1, "a", 3] or copy != ([3, "a", 1] if reverse else [7, 7, 7]):
			print("FAIL: Bag.replaced_array_fill on a duplicate gave %s and left %s" % [copy, shared])
			failures += 1
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 20261118
	for i: int in 300:
		var some: Array = []
		for k: int in 4:
			some.append(_random_array(rng, pool, 12, k % 2 == 1))
		failures += _check_array_fill_case(b2, some, [pool[rng.randi() % pool.size()], pool[rng.randi() % pool.size()]])
	return failures


# The edits of Bag.replaced_array_moves run by the engine on `a`: `ops` pairs of an edit and its
# index, `values` taken in turn. Returns what the edits return, as Bag.replaced_array_moves does.
func _array_moves(a: Array, ops: PackedInt64Array, values: Array) -> Array:
	var out: Array = []
	var next: int = 0
	for k: int in range(0, ops.size() - 1, 2):
		var op: int = ops[k]
		var at: int = ops[k + 1]
		var v: Variant = null
		if op <= 3 or op == 5:
			v = values[next]
			next += 1
		match op:
			0:
				out.append(a.insert(at, v))
			1:
				a.push_back(v)
			2:
				a.push_front(v)
			3:
				a.append(v)
			4:
				a.remove_at(at)
			5:
				a.erase(v)
			6:
				out.append(a.pop_at(at))
			7:
				out.append(a.pop_back())
			8:
				out.append(a.pop_front())
	return out


# Bag.replaced_array_moves against the engine on a copy of `a`, once sharing its storage with `a`
# and once owning it, made so by reversing it twice. Returns the number of mismatches.
func _check_array_moves_case(b2: Bag, a: Array, ops: PackedInt64Array, values: Array) -> int:
	for own: bool in [false, true]:
		var want: Array = a.duplicate()
		var got: Array = a.duplicate()
		if own:
			want.reverse()
			want.reverse()
			got.reverse()
			got.reverse()
		var want_out: Array = _array_moves(want, ops, values)
		var got_out: Array = b2.replaced_array_moves(got, ops, values)
		var got_capacity: int = b2.storage_capacity(got)
		var want_capacity: int = b2.storage_capacity(want)
		if not _same_elements(got, want) or not _same_elements(got_out, want_out) or got_capacity != want_capacity:
			print("FAIL: Bag.replaced_array_moves(%s, %s, %s) gave %s and %s of capacity %d, not %s and %s of capacity %d" % [a, ops, values, got, got_out, got_capacity, want, want_out, want_capacity])
			return 1
	return 0


# The Array insert, push_back, push_front, append, remove_at, erase, pop_at, pop_back and pop_front
# that godot/array.odin answers, on the Arrays and values of _check_replaced_array: each edit of
# each value at either end and inside, a read-only Array, a duplicate, which must leave the
# original alone, and seeded random edits, one case in three mostly removals so that the storage
# shrinks and empties. Indices stay in range, which the engine reports otherwise; values of a typed
# Array are of its type, which it converts or reports otherwise.
func _check_replaced_array_moves(b2: Bag, arrays: Array, pool: Array) -> int:
	var failures: int = 0
	for a: Array in arrays:
		var fits: Array = pool if not a.is_typed() else pool.filter(func(x: Variant) -> bool: return typeof(x) == a.get_typed_builtin())
		for v: Variant in fits:
			var n: int = a.size()
			var ops: PackedInt64Array = [0, 0, 0, n + 1, 0, -1, 1, 0, 2, 0, 3, 0, 5, 0, 7, 0, 8, 0]
			if n > 0:
				ops.append_array([6, n >> 1, 4, -1, 6, -1, 4, 0])
			failures += _check_array_moves_case(b2, a, ops, [v, v, v, v, v, v, v])
	var read_only: Array = [1, "a", 2.0]
	read_only.make_read_only()
	b2.replaced_array_moves(read_only, [1, 0, 7, 0, 5, 0], [5, 1])
	if not _same_elements(read_only, [1, "a", 2.0]):
		print("FAIL: Bag.replaced_array_moves wrote to a read-only Array: %s" % [read_only])
		failures += 1
	var shared: Array = [1, "a", 3, 4]
	var copy: Array = shared.duplicate()
	b2.replaced_array_moves(copy, [1, 0, 8, 0, 5, 0], [7, 3])
	if shared != [1, "a", 3, 4] or copy != ["a", 4, 7]:
		print("FAIL: Bag.replaced_array_moves on a duplicate gave %s and left %s" % [copy, shared])
		failures += 1
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 20261126
	for i: int in 200:
		var a: Array = _random_array(rng, pool, 12, i % 2 == 1)
		var fits: Array = pool if not a.is_typed() else pool.filter(func(x: Variant) -> bool: return typeof(x) == a.get_typed_builtin())
		if fits.is_empty():
			continue
		# The edits run on `shadow` as they are drawn, so each index is drawn in range.
		var shadow: Array = a.duplicate()
		var ops: PackedInt64Array = []
		var values: Array = []
		for k: int in 30:
			var n: int = shadow.size()
			var op: int = rng.randi_range(4, 8) if i % 3 == 0 and rng.randf() < 0.7 else rng.randi_range(0, 8)
			if op == 4 and n == 0:
				op = 1
			var at: int = 0
			if op == 0:
				at = rng.randi_range(-n, n)
			elif op == 4 or op == 6:
				at = rng.randi_range(-n, n - 1) if n > 0 else 0
			var step: Array = []
			if op <= 3 or op == 5:
				step.append(fits[rng.randi() % fits.size()])
			values.append_array(step)
			ops.append_array([op, at])
			_array_moves(shadow, PackedInt64Array([op, at]), step)
		failures += _check_array_moves_case(b2, a, ops, values)
	return failures


# The engine's run of the edits Bag.replaced_array_sizes takes on `a`, five numbers each: 0 clear,
# 1 resize, 2 duplicate and 3 slice. Returns the copies, in order.
func _array_sizes(a: Array, ops: PackedInt64Array) -> Array:
	var out: Array = []
	for k: int in range(0, ops.size() - 4, 5):
		match ops[k]:
			0:
				a.clear()
			1:
				a.resize(ops[k + 1])
			2:
				out.append(a.duplicate(ops[k + 1] != 0))
			3:
				out.append(a.slice(ops[k + 1], ops[k + 2], ops[k + 3], ops[k + 4] != 0))
	return out


# `x` as the 32-bit int the engine takes for a slice bound or step.
func _as_int32(x: int) -> int:
	return ((x + 0x80000000) & 0xFFFFFFFF) - 0x80000000


# Whether slicing an Array of `n` elements from `begin` to `end` by `step` leaves the engine silent:
# a step of 0, or bounds that run against the step once clamped, make it report an error.
func _slice_quiet(n: int, begin: int, end: int, step: int) -> bool:
	var first: int = _as_int32(begin)
	var last: int = _as_int32(end)
	var by: int = _as_int32(step)
	if by == 0:
		return false
	if n == 0 or (first < -n and by < 0) or (first >= n and by > 0):
		return true
	first = clampi(first, -n, n - 1)
	if first < 0:
		first += n
	last = clampi(last, -n - 1, n)
	if last < 0:
		last += n
	return not ((by > 0 and first > last) or (by < 0 and first < last))


# Bag.replaced_array_sizes against the engine on a copy of `a`, once sharing its storage with `a`
# and once owning it, made so by reversing it twice: the Array left, each copy, their capacities
# and their typing. Returns the number of mismatches.
func _check_array_sizes_case(b2: Bag, a: Array, ops: PackedInt64Array) -> int:
	for own: bool in [false, true]:
		var want: Array = a.duplicate()
		var got: Array = a.duplicate()
		if own:
			want.reverse()
			want.reverse()
			got.reverse()
			got.reverse()
		var want_out: Array = _array_sizes(want, ops)
		var got_out: Array = b2.replaced_array_sizes(got, ops)
		var same: bool = _same_elements(got, want) and b2.storage_capacity(got) == b2.storage_capacity(want)
		same = same and got_out.size() == want_out.size()
		for i: int in mini(got_out.size(), want_out.size()):
			var g: Array = got_out[i]
			var w: Array = want_out[i]
			same = same and _same_elements(g, w) and b2.storage_capacity(g) == b2.storage_capacity(w)
			same = same and g.is_same_typed(w) and g.get_typed_class_name() == w.get_typed_class_name()
			same = same and g.get_typed_script() == w.get_typed_script() and not g.is_read_only()
		if not same:
			print("FAIL: Bag.replaced_array_sizes(%s, %s) gave %s and %s of capacity %d, not %s and %s of capacity %d" % [a, ops, got, got_out, b2.storage_capacity(got), want, want_out, b2.storage_capacity(want)])
			return 1
	return 0


# The Array clear, resize, duplicate and slice that godot/array.odin answers, on the Arrays of
# _check_replaced_array and on Arrays typed to each kind whose resize fills with other than zeros,
# to a class and to a script: every size at either side of each end, slices at each step, from and
# to either side of each end and from bounds past 32 bits, which the engine truncates, a read-only
# Array, a deep copy of nested containers, which must not share them, and seeded random edits. Each
# slice is one the engine takes without an error.
func _check_replaced_array_sizes(b2: Bag, arrays: Array, pool: Array) -> int:
	var failures: int = 0
	var lowest: int = -9223372036854775807 - 1
	var script: Script = get_script()
	var typed: Array = arrays.duplicate()
	typed.append_array([Array([Color(1, 0, 0, 0.5), Color()], TYPE_COLOR, &"", null),
		Array([Quaternion(0, 0, 0, 2)], TYPE_QUATERNION, &"", null), Array([Transform3D()], TYPE_TRANSFORM3D, &"", null),
		Array([Plane(0, 1, 0, 0)], TYPE_PLANE, &"", null), Array([RID()], TYPE_RID, &"", null),
		Array([b2, null], TYPE_OBJECT, &"RefCounted", null), Array([self], TYPE_OBJECT, script.get_instance_base_type(), script),
		Array([[1], {1: 2}, PackedInt32Array([1])], TYPE_NIL, &"", null), Array([{1: [2]}], TYPE_DICTIONARY, &"", null)])
	var bounds: Array[int] = [-100, -6, -5, -4, -1, 0, 1, 3, 4, 5, 6, 100, lowest, 9223372036854775807, 4294967298, -4294967295]
	for a: Array in typed:
		var n: int = a.size()
		var ops: PackedInt64Array = [2, 0, 0, 0, 0, 2, 1, 0, 0, 0]
		for size: int in [n, n + 1, n + 7, maxi(n - 1, 0), 0, n + 2]:
			ops.append_array([1, size, 0, 0, 0, 2, 0, 0, 0, 0])
		ops.append_array([0, 0, 0, 0, 0, 2, 1, 0, 0, 0, 1, 3, 0, 0, 0])
		failures += _check_array_sizes_case(b2, a, ops)
		var slices: PackedInt64Array = []
		for begin: int in bounds:
			for end: int in bounds:
				for step: int in [1, 2, 3, -1, -2, 9223372036854775807, 4294967297]:
					if _slice_quiet(n, begin, end, step):
						slices.append_array([3, begin, end, step, (begin + end) & 1])
		failures += _check_array_sizes_case(b2, a, slices)
	var read_only: Array = [1, "a", 2.0]
	read_only.make_read_only()
	var copies: Array = b2.replaced_array_sizes(read_only, [0, 0, 0, 0, 0, 1, 7, 0, 0, 0, 2, 0, 0, 0, 0, 3, 0, 2, 1, 0])
	if not _same_elements(read_only, [1, "a", 2.0]) or copies.size() != 2 or copies[0].is_read_only() or copies[1] != [1, "a"]:
		print("FAIL: Bag.replaced_array_sizes on a read-only Array left %s and gave %s" % [read_only, copies])
		failures += 1
	var nested: Array = [[1], {1: [2]}, "a"]
	var deep: Array = b2.replaced_array_sizes(nested, [2, 1, 0, 0, 0, 3, 0, 3, 1, 1])
	for copy: Array in deep:
		copy[0].append(5)
		copy[1][1].append(5)
	var shallow: Array = b2.replaced_array_sizes(nested, [2, 0, 0, 0, 0])
	if nested != [[1], {1: [2]}, "a"] or not is_same(shallow[0][0], nested[0]):
		print("FAIL: Bag.replaced_array_sizes copies of %s shared or split their nested containers wrongly" % [nested])
		failures += 1
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 20261127
	for i: int in 300:
		var a: Array = _random_array(rng, pool, 12, i % 2 == 1)
		# The sizes run on `n` as the edits are drawn, so each slice is drawn quiet.
		var n: int = a.size()
		var ops: PackedInt64Array = []
		for k: int in 12:
			var op: int = rng.randi_range(0, 3) if rng.randf() < 0.3 else rng.randi_range(1, 3)
			var args: Array[int] = [rng.randi_range(0, 30), rng.randi_range(-20, 20), rng.randi_range(-4, 4), rng.randi_range(0, 1)]
			if op == 2:
				args[0] = rng.randi_range(0, 1)
			elif op == 3:
				args = [rng.randi_range(-20, 20), rng.randi_range(-20, 20), rng.randi_range(-4, 4), rng.randi_range(0, 1)]
				if not _slice_quiet(n, args[0], args[1], args[2]):
					continue
			if op == 0:
				n = 0
			elif op == 1:
				n = args[0]
			ops.append_array([op, args[0], args[1], args[2], args[3]])
		failures += _check_array_sizes_case(b2, a, ops)
	return failures


# The engine's run of the joins Bag.replaced_array_joins takes on `a`, two numbers each: 0
# append_array and 1 assign of an Array of `others`, 2 append_array and 3 assign of `a` itself.
func _array_joins(a: Array, others: Array, ops: PackedInt64Array) -> void:
	for k: int in range(0, ops.size() - 1, 2):
		match ops[k]:
			0:
				a.append_array(others[ops[k + 1]])
			1:
				a.assign(others[ops[k + 1]])
			2:
				a.append_array(a)
			3:
				a.assign(a)


# Whether the engine takes every element of `from` into `to` with no error: `to` untyped, typed as
# `from`, or typed to a builtin that each element of an untyped `from` already is.
func _joins_quiet(to: Array, from: Array) -> bool:
	if not to.is_typed() or to.is_same_typed(from):
		return true
	if from.is_typed() or to.get_typed_builtin() == TYPE_OBJECT:
		return false
	return from.all(func(x: Variant) -> bool: return typeof(x) == to.get_typed_builtin())


# Bag.replaced_array_joins against the engine on a copy of `a`, once sharing its storage with `a`
# and once owning it: the Array left, its capacity and typing, and `others` left as they were.
# Returns the number of mismatches.
func _check_array_joins_case(b2: Bag, a: Array, others: Array, ops: PackedInt64Array) -> int:
	for own: bool in [false, true]:
		var want: Array = a.duplicate()
		var got: Array = a.duplicate()
		if own:
			want.reverse()
			want.reverse()
			got.reverse()
			got.reverse()
		var want_others: Array = others.duplicate()
		var got_others: Array = others.duplicate()
		_array_joins(want, want_others, ops)
		b2.replaced_array_joins(got, got_others, ops)
		var same: bool = _same_elements(got, want) and b2.storage_capacity(got) == b2.storage_capacity(want)
		same = same and got.is_same_typed(want) and got.is_read_only() == want.is_read_only()
		for i: int in others.size():
			same = same and _same_elements(got_others[i], others[i]) and _same_elements(want_others[i], others[i])
		if not same:
			print("FAIL: Bag.replaced_array_joins(%s, %s, %s) gave %s of capacity %d, not %s of capacity %d" % [a, others, ops, got, b2.storage_capacity(got), want, b2.storage_capacity(want)])
			return 1
	return 0


# The Array append_array and assign that godot/array.odin answers, on the Arrays of
# _check_replaced_array and Arrays typed to a class and to a script: each Array joined with every
# other the engine takes quietly, with itself, empty with a shared or owned other, and seeded random
# pairs. A read-only Array takes no append_array, where the engine prints its error, and is still
# assigned, as the engine assigns it.
func _check_replaced_array_joins(b2: Bag, arrays: Array, pool: Array) -> int:
	var failures: int = 0
	var script: Script = get_script()
	var typed: Array = arrays.duplicate()
	typed.append_array([Array([b2, null], TYPE_OBJECT, &"RefCounted", null),
		Array([self], TYPE_OBJECT, script.get_instance_base_type(), script), [1, 2], [[1], {1: 2}]])
	for a: Array in typed:
		for j: int in typed.size():
			if not _joins_quiet(a, typed[j]):
				continue
			var ops: PackedInt64Array = [0, j, 2, 0, 1, j, 0, j, 3, 0, 2, 0]
			failures += _check_array_joins_case(b2, a, typed, ops)
			failures += _check_array_joins_case(b2, a, typed, [1, j, 2, 0])
	for j: int in typed.size():
		var empty: Array = Array([], typed[j].get_typed_builtin(), typed[j].get_typed_class_name(), typed[j].get_typed_script())
		failures += _check_array_joins_case(b2, empty, typed, [0, j, 0, j])
		failures += _check_array_joins_case(b2, [], typed, [0, j, 2, 0, 1, j])
	var read_only: Array = [1, "a", 2.0]
	read_only.make_read_only()
	b2.replaced_array_joins(read_only, [[3]], [0, 0, 2, 0])
	if not _same_elements(read_only, [1, "a", 2.0]):
		print("FAIL: Bag.replaced_array_joins appended onto a read-only Array, leaving %s" % [read_only])
		failures += 1
	failures += _check_array_joins_case(b2, read_only, [[3, "b"]], [1, 0])
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 20261128
	for i: int in 300:
		var a: Array = _random_array(rng, pool, 12, i % 2 == 1)
		var others: Array = [_random_array(rng, pool, 12, i % 3 == 1), a.duplicate(), a]
		var ops: PackedInt64Array = []
		for k: int in rng.randi_range(1, 6):
			var op: int = rng.randi_range(0, 3)
			var j: int = rng.randi_range(0, 2)
			if op < 2 and not _joins_quiet(a, others[j]):
				continue
			ops.append_array([op, j])
		failures += _check_array_joins_case(b2, a, others, ops)
	return failures


# The engine's run of Bag.replaced_array_orders on `a`: [min, max, the bsearch of each of `values`,
# then the same bsearches after sorting `a` in place].
func _array_orders(a: Array, values: Array, before: bool) -> Array:
	var out: Array = [a.min(), a.max()]
	for v: Variant in values:
		out.append(a.bsearch(v, before))
	_nan_aware_sort(a)
	for v: Variant in values:
		out.append(a.bsearch(v, before))
	return out


# Array.sort of `a` as the bindings sort it: the engine's sort, except an Array of ints and floats
# alone with a NaN among them, which takes the bindings' own order, set element by element. Values
# order as doubles in the order of `_nan_sorted_hex`, then an int before a float of the same double,
# then two ints by their own value.
func _nan_aware_sort(a: Array) -> void:
	var numbers: bool = not a.is_empty() and not a.is_read_only()
	var nan: bool = false
	for x: Variant in a:
		numbers = numbers and (x is int or x is float)
		nan = nan or (x is float and is_nan(x))
	if not numbers or not nan:
		a.sort()
		return
	var keys: PackedStringArray = PackedStringArray()
	for i: int in a.size():
		var x: Variant = a[i]
		var bytes: PackedByteArray = PackedFloat64Array([float(x)]).to_byte_array()
		var lo: int = bytes.decode_u32(0)
		var hi: int = bytes.decode_u32(4)
		var key: String = "0%08x%08x" % [hi | 0x80000000, lo]
		if is_nan(float(x)):
			key = "1%08x%08x" % [hi, lo]
		elif hi & 0x80000000 != 0:
			key = "0%08x%08x" % [~hi & 0xffffffff, ~lo & 0xffffffff]
		if x is int:
			var v: int = x
			key += "0%08x%08x" % [(v >> 32 & 0xffffffff) ^ 0x80000000, v & 0xffffffff]
		else:
			key += "1"
		keys.append(key + "|" + str(i))
	keys.sort()
	var kept: Array = a.duplicate()
	for i: int in keys.size():
		a[i] = kept[keys[i].get_slice("|", 1).to_int()]


# Bag.replaced_array_orders against the engine on a copy of `a`, once sharing its storage with `a`
# and once owning it, with `before` both ways: the answers, and the Array left with its capacity,
# typing and `a` as it was. Returns the number of mismatches.
func _check_array_orders_case(b2: Bag, a: Array, values: Array) -> int:
	var kept: Array = a.duplicate()
	for own: bool in [false, true]:
		for before: bool in [true, false]:
			var want: Array = a.duplicate()
			var got: Array = a.duplicate()
			if a.is_read_only():
				want = a
				got = a
			elif own:
				want.reverse()
				want.reverse()
				got.reverse()
				got.reverse()
			var want_out: Array = _array_orders(want, values, before)
			var stopped: int = _gate.bad_orders()
			var got_out: Array = b2.replaced_array_orders(got, values, before)
			# Elements with no one order, such as a null among numbers. The bindings then stop at the
			# array's end with an error, as the engine does except in its release build.
			if not OS.is_debug_build() and _gate.bad_orders() > stopped:
				continue
			var same: bool = _same_elements(got_out, want_out) and _same_elements(got, want)
			same = same and b2.storage_capacity(got) == b2.storage_capacity(want) and got.is_same_typed(want)
			same = same and _same_elements(a, kept)
			if not same:
				print("FAIL: Bag.replaced_array_orders(%s, %s, %s) gave %s leaving %s, not %s leaving %s" % [a, values, before, got_out, got, want_out, want])
				return 1
	return 0


# `n` numbers in an order the engine's quicksort cuts so badly that it changes to its heapsort,
# found as McIlroy's "A Killer Adversary for Quicksort" does: values are given out while the sort
# compares. Each four in a row become one value, some as ints, some as floats, so the places of
# equal elements show which steps ran: a wrong heapsort still ends in order.
func _slow_to_sort(n: int) -> Array:
	var values: Array[float] = []
	values.resize(n)
	values.fill(INF)
	var given: Array[int] = [0]
	var candidate: Array[int] = [0]
	var ids: Array = range(n)
	ids.sort_custom(func(x: int, y: int) -> bool:
		if values[x] == INF and values[y] == INF:
			values[x if x == candidate[0] else y] = given[0]
			given[0] += 1
		if values[x] == INF:
			candidate[0] = x
		elif values[y] == INF:
			candidate[0] = y
		return values[x] < values[y])
	var out: Array = []
	for v: float in values:
		var x: int = int(minf(v, n)) >> 2
		out.append(x if out.size() % 2 == 0 else float(x))
	return out


# The Array min, max, sort and bsearch that godot/array.odin answers, on the Arrays and values of
# _check_replaced_array: ints, floats and Strings at every size the sorts switch at, mixed ints and
# floats, floats holding NaNs of both signs and -0, alone and mixed with ints, which the bindings sort in
# their own order, the
# NaN, -0 and character 0 among others, typed Arrays given values
# of another type, a read-only Array, which the engine refuses to sort, and seeded random Arrays.
func _check_replaced_array_orders(b2: Bag, arrays: Array, pool: Array) -> int:
	var failures: int = 0
	for a: Array in arrays:
		failures += _check_array_orders_case(b2, a, pool)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 20261129
	var nul: String = "a" + "\uFFFD" + "b"
	for n: int in [0, 1, 2, 3, 16, 17, 127, 128, 129, 300, 8191, 8192, 13000]:
		var ints: Array = []
		var floats: Array = []
		var texts: Array = []
		for i: int in n:
			ints.append(rng.randi_range(-50, 50) if i % 2 == 0 else (rng.randi() << 31) - (rng.randi() << 30))
			floats.append(rng.randf_range(-100.0, 100.0) if i % 3 != 0 else float(rng.randi_range(-5, 5)))
			texts.append(str(rng.randi_range(0, 99)).repeat(rng.randi_range(0, 2)) + ("é" if i % 5 == 0 else ""))
		var values: Array = [0, -1, 1, 50, 0.5, -100.0, "", "5", "55", nul, 9223372036854775807]
		if n > 0:
			values.append_array([ints[n >> 1], floats[n >> 1], texts[n >> 1]])
		failures += _check_array_orders_case(b2, ints, values)
		failures += _check_array_orders_case(b2, floats, values)
		failures += _check_array_orders_case(b2, texts, values)
		if n > 0:
			var nans: Array = floats.duplicate()
			for i: int in range(0, n, 7):
				nans[i] = NAN if i % 2 == 0 else -NAN
			for i: int in range(3, n, 11):
				nans[i] = -0.0
			failures += _check_array_orders_case(b2, nans, values)
			var mixed_nans: Array = nans.duplicate()
			for i: int in range(1, n, 5):
				mixed_nans[i] = ints[i] if i % 3 != 0 else int(floats[i])
			mixed_nans[0] = NAN
			failures += _check_array_orders_case(b2, mixed_nans, values)
		if n > 300:
			continue
		failures += _check_array_orders_case(b2, Array(ints, TYPE_INT, &"", null), values)
		failures += _check_array_orders_case(b2, Array(floats, TYPE_FLOAT, &"", null), values)
		failures += _check_array_orders_case(b2, Array(texts, TYPE_STRING, &"", null), values)
		var mixed: Array = ints.duplicate()
		mixed.append_array(floats)
		failures += _check_array_orders_case(b2, mixed, values)
		for odd: Variant in [NAN, -0.0, nul, &"5", null, Vector2(1, 2)]:
			var bent: Array = (texts if odd is String or odd is StringName else floats).duplicate()
			bent.insert(bent.size() >> 1, odd)
			failures += _check_array_orders_case(b2, bent, values)
	# Bools, vectors, texts of both kinds, nested Arrays, and elements of many types at once. They draw
	# from a generator of their own, so the cases after them stay as they were.
	var draw: RandomNumberGenerator = RandomNumberGenerator.new()
	draw.seed = 20261223
	for n: int in [17, 40, 400]:
		for kind: int in 9:
			var mix: Array = []
			for i: int in n:
				var x: int = draw.randi() % 3 - 1
				var y: int = draw.randi() % 5
				match kind:
					0: mix.append(x > 0)
					1: mix.append(Vector2(x, -0.0 if y == 0 else NAN if y == 1 else 0.0))
					2: mix.append(Vector3(x, x, y))
					3: mix.append(Vector4(1, x, 0, y))
					4: mix.append(Vector2i(x, y))
					5: mix.append(Vector3i(x, 1, y) if i % 9 != 0 else Vector2i(x, y))
					6: mix.append(Vector4i(1, 2, x, y))
					7: mix.append(str(y * x) if i % 3 != 0 else StringName(str(y)))
					8: mix.append([x, y] if i % 2 == 0 else pool[draw.randi() % pool.size()])
			failures += _check_array_orders_case(b2, mix, [])
	failures += _check_array_orders_case(b2, _slow_to_sort(2000), [])
	# Two nulls among ints: the engine's last pass walks past the first element.
	draw.seed = 119
	var broken: Array = []
	for i: int in 33:
		broken.append(draw.randi() % 1000)
	broken[draw.randi() % 33] = null
	broken[draw.randi() % 33] = null
	failures += _check_array_orders_case(b2, broken, [])
	var read_only: Array = [3, 1, 2]
	read_only.make_read_only()
	failures += _check_array_orders_case(b2, read_only, [2, 0.5])
	for a: Array in [Array([], TYPE_OBJECT, &"RefCounted", null), Array([b2, null], TYPE_OBJECT, &"RefCounted", null)]:
		failures += _check_array_orders_case(b2, a, [b2, self, null, 1])
	for i: int in 300:
		var a: Array = _random_array(rng, pool, 12, i % 2 == 1)
		failures += _check_array_orders_case(b2, a, [pool[rng.randi() % pool.size()], pool[rng.randi() % pool.size()]])
	return failures

# The engine's run of Bag.replaced_array_traits on `a`: [hash, get_typed_class_name,
# get_typed_script, duplicate_deep with mode 0 and `deep_mode`, then make_read_only and is_read_only].
func _array_traits(a: Array, deep_mode: int) -> Array:
	var out: Array = [a.hash(), a.get_typed_class_name(), a.get_typed_script()]
	out.append(a.duplicate_deep(Resource.DEEP_DUPLICATE_NONE))
	out.append(a.duplicate_deep(deep_mode))
	a.make_read_only()
	out.append(a.is_read_only())
	return out


# Bag.replaced_array_traits against the engine on two duplicates of `a`, or on `a` itself when it is
# read-only: the answers, each deep copy's capacity and typing, the type of the script answered,
# and the read-only state left. Returns the number of mismatches.
func _check_array_traits_case(b2: Bag, a: Array) -> int:
	var want: Array = a if a.is_read_only() else a.duplicate()
	var got: Array = a if a.is_read_only() else a.duplicate()
	var mode: int = _deep_mode(a)
	var want_out: Array = _array_traits(want, mode)
	var got_out: Array = b2.replaced_array_traits(got, mode)
	var same: bool = _same_elements(got_out, want_out) and got.is_read_only() == want.is_read_only()
	same = same and got_out[2] == want_out[2]
	for k: int in [3, 4]:
		var x: Array = got_out[k]
		var y: Array = want_out[k]
		same = same and b2.storage_capacity(x) == b2.storage_capacity(y) and x.is_same_typed(y)
		same = same and x.get_typed_class_name() == y.get_typed_class_name() and x.get_typed_script() == y.get_typed_script()
	if not same:
		print("FAIL: Bag.replaced_array_traits(%s) gave %s, not %s" % [a, got_out, want_out])
		return 1
	return 0


# The Array hash, get_typed_class_name, get_typed_script, duplicate_deep and make_read_only that
# godot/array.odin answers, on the Arrays of _check_replaced_array: every type of element, Arrays
# typed to builtins, to a class and to a class and a script, nested Arrays either side of the depth
# where the engine's hash stops with its error, a read-only Array, and seeded random Arrays.
func _check_replaced_array_traits(b2: Bag, arrays: Array, pool: Array) -> int:
	var failures: int = 0
	var script: Script = get_script()
	var typed: Array = arrays.duplicate()
	typed.append_array([pool, Array([b2, null], TYPE_OBJECT, &"RefCounted", null),
		Array([self], TYPE_OBJECT, script.get_instance_base_type(), script), Array([], TYPE_OBJECT, &"Node", null),
		Array([RID(), rid_from_int64(5)], TYPE_RID, &"", null), ["a" + "\uFFFD" + "b", &"a", true, false]])
	for depth: int in [1, 2, 99, 100, 101, 102]:
		var nest: Array = [1, "a"]
		for k: int in depth:
			nest = [nest, k]
		typed.append(nest)
	for a: Array in typed:
		failures += _check_array_traits_case(b2, a)
	var read_only: Array = [3, "b", 2.5]
	read_only.make_read_only()
	failures += _check_array_traits_case(b2, read_only)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 20261126
	for i: int in 300:
		failures += _check_array_traits_case(b2, _random_array(rng, pool, 12, i % 2 == 1))
	return failures


# The Array.set that array_stored_set answers, on the Arrays and values of _check_replaced_array:
# every type stored over every type, in untyped and typed Arrays, at indices either side of each
# end, into a read-only Array, and on seeded random Arrays.
func _check_replaced_array_set(b2: Bag, arrays: Array, pool: Array) -> int:
	var failures: int = 0
	for pair: Array in [[0, 1], [1, 1], [-1, 4], [2, 100], [9223372036854775807, 0], [-9223372036854775807 - 1, 3]]:
		failures += _check_array_set_case(b2, arrays, pool, pair[0], pair[1])
	var read_only: Array = [1, "a", 2.0]
	read_only.make_read_only()
	b2.replaced_array_set(read_only, 0, 5)
	b2.replaced_array_set(read_only, 1, 5)
	if not _same_elements(read_only, [1, "a", 2.0]):
		print("FAIL: Bag.replaced_array_set wrote to a read-only Array: %s" % [read_only])
		failures += 1
	var shared: Array = [1, 2, 3]
	var copy: Array = shared.duplicate()
	b2.replaced_array_set(copy, 1, 7)
	if shared != [1, 2, 3] or copy != [1, 7, 3]:
		print("FAIL: Bag.replaced_array_set on a duplicate gave %s and left %s" % [copy, shared])
		failures += 1
	# A RefCounted over another in an Array[RefCounted]: the one the Array alone held is freed, the
	# new one gains the Array's reference, and a set of it over itself changes no count.
	var kept: RefCounted = RefCounted.new()
	var made: Array = _held_alone_and(kept)
	var refs: Array[RefCounted] = made[0]
	var old: WeakRef = made[1]
	made.clear()
	var count: int = kept.get_reference_count()
	b2.replaced_array_set(refs, 0, kept)
	var after: int = kept.get_reference_count()
	b2.replaced_array_set(refs, 1, kept)
	# Read before the element reads below, whose temporaries hold references until the function ends.
	var last: int = kept.get_reference_count()
	if old.get_ref() != null or refs[0] != kept or after != count + 1 or last != after:
		print("FAIL: Bag.replaced_array_set of a RefCounted gave counts %d, %d, %d" % [count, after, last])
		failures += 1
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 20261116
	for i: int in 300:
		var some: Array = []
		for k: int in 4:
			some.append(_random_array(rng, pool, 12, k % 2 == 1))
		var values: Array = []
		for k: int in 4:
			values.append(pool[rng.randi() % pool.size()])
		failures += _check_array_set_case(b2, some, values, rng.randi_range(-1, 12), rng.randi_range(0, 11))
	return failures


# An Array[RefCounted] of a new RefCounted it alone holds and then `kept`, and a WeakRef to the new
# one, returned together so no temporary of the caller's holds the new one.
func _held_alone_and(kept: RefCounted) -> Array:
	var refs: Array[RefCounted] = [RefCounted.new(), kept]
	return [refs, weakref(refs[0])]


# The Array reads of godot/array.odin (get, front, back, find, rfind, count, has, and the generated
# size and is_empty reading the stored size) against the engine's. Elements and values of every type
# the in-place search compares (nil, bools, ints, floats with NaN and -0, Strings and StringNames of
# the same texts, which compare equal across the two, the float and int vectors, rectangles, planes,
# quaternions, colors and RIDs) and of types the engine compares (transforms, bases, AABBs, node
# paths, arrays, dictionaries, packed arrays, objects, callables). Arrays: empty, mixed, ones of only
# Strings and StringNames, and typed ones, whose values the engine converts (an int into a float
# array, a StringName into a String array) or rejects with its error. Indices and starts: either side
# of 0, of each end, beyond a 32-bit int (the engine keeps the low bits of a start), and the int64
# extremes. Values that differ from a pool value only in their last component, and RIDs of two ids.
# Then seeded random arrays, typed and not.
# Array.pick_random of godot/array.odin against the engine's: the same picks in the same order from
# each non-empty Array of _check_replaced_array, with the global generator seeded the same before
# each run. An empty Array is left out: the engine answers it, with its error.
func _check_replaced_array_picks(b2: Bag, arrays: Array) -> int:
	var failures: int = 0
	for a: Array in arrays:
		if a.is_empty():
			continue
		for s: int in [1, 20261126, -7]:
			seed(s)
			var ours: Array = b2.replaced_array_picks(a, 64)
			seed(s)
			var theirs: Array = []
			for i: int in 64:
				theirs.append(a.pick_random())
			if not _same_elements(ours, theirs):
				print("FAIL: Array.pick_random of %s with seed %d: %s, the engine's %s" % [a, s, ours, theirs])
				failures += 1
	return failures


# The Array reads and writes of godot/array.odin against the engine's on `pool`, values of every
# type: RefCounted and RegEx, which count references, a plain Object and the Bag extension class,
# which do not. A freed Object is only set and filled, into an untyped Array and those typed to
# OBJECT: the engine's own `find` on an RID-typed Array converts it through Variant::operator RID,
# and a 4.7 release engine's deep `duplicate` casts it, and both crash. Arrays typed to OBJECT with no class name, to RefCounted, to
# RegEx, to Object and to Bag take them, each stored in house or left to the engine as it checks
# them, and every RefCounted's count must come back to what it was.
func _check_replaced_array(b2: Bag) -> int:
	var failures: int = 0
	var nz: float = -float(Time.get_ticks_msec() * 0)
	var lowest: int = -9223372036854775807 - 1
	var rc: RefCounted = RefCounted.new()
	var rx: RegEx = RegEx.new()
	var plain: Object = Object.new()
	var gone: Object = Object.new()
	gone.free()
	# The engine's release build reads a freed Object's memory to check it against a class.
	if not OS.is_debug_build():
		gone = null
	var pool: Array = [null, true, false, 0, 1, 3, -1, lowest, 0.0, nz, 1.0, 3.0, NAN, INF, "", "a", "ab", "A",
		&"", &"a", &"ab", Vector2(0, 1), Vector2(nz, 1), Vector2(NAN, 0), Vector2i(0, 1), Rect2(0, 0, 1, 1),
		Rect2(nz, 0, 1, NAN), Rect2i(0, 0, 1, 1), Vector3(0, 1, 2), Vector3(0, NAN, 2), Vector3i(0, 1, 2),
		Vector4(0, 0, 0, nz), Vector4(0, 0, 0, 0), Vector4i(1, 2, 3, 4), Plane(0, 1, 0, NAN), Plane(0, 1, 0, 0),
		Quaternion(0, 0, 0, 1), Color(1, 0, 0, 1), Color(nz, 0, 0, NAN), Color(0, 0, 0, NAN), RID(),
		Transform2D(), AABB(), Basis(), Transform3D(), ^"a", [1], {1: 2}, PackedInt32Array([1]), b2,
		Callable(b2, &"count"), Rect2i(0, 0, 1, 2), Vector3(0, 1, 3), Vector3i(0, 1, 3), Vector4(0, 0, 0, 1),
		Vector4i(1, 2, 3, 5), Quaternion(0, 0, 0, 2), Color(1, 0, 0, 0.5), rid_from_int64(5), rid_from_int64(7),
		rc, rx, plain]
	var counts: PackedInt64Array = [rc.get_reference_count(), rx.get_reference_count()]
	var mixed: Array = pool.duplicate()
	mixed.append_array([3, nz, NAN, "ab", &"ab", Vector2(NAN, 0), Color(0, 0, 0, NAN), [1], b2])
	var arrays: Array = [[], mixed, ["a", &"a", "ab", &"ab", ""], [&"ab", "ab", &"a"],
		Array([1, 3, 1, -1], TYPE_INT, &"", null), Array([1.0, NAN, nz, 3.0], TYPE_FLOAT, &"", null),
		Array(["a", "ab", "a"], TYPE_STRING, &"", null), Array([&"a", &"ab"], TYPE_STRING_NAME, &"", null),
		Array([Vector2(0, 1), Vector2(NAN, 0)], TYPE_VECTOR2, &"", null), Array([], TYPE_INT, &"", null),
		Array([b2, plain, rc, null], TYPE_OBJECT, &"", null), Array([rc, rx, null], TYPE_OBJECT, &"RefCounted", null),
		Array([rx], TYPE_OBJECT, &"RegEx", null), Array([plain, b2], TYPE_OBJECT, &"Object", null),
		Array([b2], TYPE_OBJECT, &"Bag", null)]
	var indices: Array[int] = [-1, 0, 1, 4, 5, 9, 100, lowest, 9223372036854775807]
	var froms: Array[int] = [-100, -61, -60, -5, -1, 0, 1, 3, 5, 59, 60, 100, lowest, 9223372036854775807,
		4294967298, -4294967295]
	for fi: int in froms.size():
		failures += _check_array_case(b2, arrays, pool, indices[fi % indices.size()], froms[fi])
	failures += _check_replaced_array_set(b2, arrays, pool)
	failures += _check_replaced_array_fill(b2, arrays, pool)
	failures += _check_replaced_array_moves(b2, arrays, pool)
	failures += _check_replaced_array_sizes(b2, arrays, pool)
	failures += _check_replaced_array_joins(b2, arrays, pool)
	failures += _check_replaced_array_orders(b2, arrays, pool)
	failures += _check_replaced_array_traits(b2, arrays, pool)
	failures += _check_replaced_array_picks(b2, arrays)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 20261113
	for i: int in 300:
		var some: Array = []
		for k: int in 4:
			some.append(_random_array(rng, pool, 12 if k < 3 else 40, k % 2 == 1))
		var values: Array = []
		for k: int in 8:
			values.append(pool[rng.randi() % pool.size()])
		failures += _check_array_case(b2, some, values, rng.randi_range(-2, 41), rng.randi_range(-42, 42))
	var objects: Array = [[1, rc]]
	for a: Array in arrays:
		if a.get_typed_builtin() == TYPE_OBJECT:
			objects.append(a)
	for a: Array in objects:
		var want: Array = a.duplicate()
		var got: Array = a.duplicate()
		want.set(0, gone)
		b2.replaced_array_set(got, 0, gone)
		var want_fill: Array = a.duplicate()
		var got_fill: Array = a.duplicate()
		want_fill.fill(gone)
		b2.replaced_array_fill(got_fill, gone, false)
		if not _same_elements(got, want) or not _same_elements(got_fill, want_fill):
			print("FAIL: a freed Object set and filled into %s gave %s and %s, not %s and %s" % [a, got, got_fill,
				want, want_fill])
			failures += 1
	pool.clear()
	mixed.clear()
	arrays.clear()
	objects.clear()
	if rc.get_reference_count() != counts[0] - 1 or rx.get_reference_count() != counts[1] - 1:
		print("FAIL: Array writes left RefCounted counts %d and %d, not %d and %d" % [rc.get_reference_count(),
			rx.get_reference_count(), counts[0] - 1, counts[1] - 1])
		failures += 1
	plain.free()
	return failures


# The Projection procs that replace engine methods, on edge cases (the identity, singular matrices
# that stop the inverse at each pivot, a permutation that needs every pivot swap, signed-zero,
# infinite and NaN entries, refused frustums, zero aspects and depth ranges, every plane, eye and
# out-of-range ones, pixel widths beyond a C int), then on seeded random projections.
func _check_replaced_projections(b2: Bag) -> int:
	var failures: int = 0
	var nz: float = -float(Time.get_ticks_msec() * 0)
	var edges: Array[Projection] = [Projection(), Projection.ZERO, Projection.create_perspective(75, 16.0 / 9.0, 0.05, 4000),
		Projection.create_orthogonal(-2, 2, -1, 1, 0.1, 100), Projection.create_frustum(-1, 2, -0.5, 1.5, 0.1, 50),
		Projection(Vector4(0, 1, 0, 0), Vector4(0, 0, 0, 1), Vector4(1, 0, 0, 0), Vector4(0, 0, 1, 0)),
		Projection(Vector4(0, 1, 0, 0), Vector4(0, 2, 0, 0), Vector4(1, 0, 1, 0), Vector4(0, 0, 0, 1)),
		Projection(Vector4(1, 2, 0, 0), Vector4(2, 4, 0, 0), Vector4(0, 0, 1, 0), Vector4(0, 0, 0, 1)),
		Projection(Vector4(1, 0, 0, 0), Vector4(0, 1, 0, 0), Vector4(0, 0, 1, 0), Vector4(0, 0, 0, 0)),
		Projection(Vector4(nz, 0, 0, 0), Vector4(0, nz, 0, nz), Vector4(nz, 0, -1, -1), Vector4(0, 0, nz, 0)),
		Projection(Vector4(1, NAN, 0, 0), Vector4(0, 1, 0, 0), Vector4(0, 0, INF, 0), Vector4(0, 0, 0, 1)),
		Projection(Vector4(1e30, 0, 0, 1e-30), Vector4(3, -1e30, 0, 0), Vector4(0, 2, 1e-30, -1), Vector4(-5, 0, 1e30, 0))]
	var ts: Array[Transform3D] = [Transform3D(), Transform3D(Basis(Vector3(1, 2, 3), Vector3(4, 5, 6), Vector3(7, 8, 9)),
		Vector3(-1, nz, NAN))]
	var rs: Array[Rect2] = [Rect2(0.25, 0.5, 0.5, 0.25), Rect2(nz, 1, -2, NAN)]
	var boxes: Array[AABB] = [AABB(Vector3(-1, -2, -3), Vector3(2, 4, 6)), AABB(Vector3.ZERO, Vector3(0, 1, nz)),
		AABB(Vector3(1e30, 0, 0), Vector3(1e30, INF, NAN))]
	var ws: PackedVector2Array = PackedVector2Array([Vector2(-1, -0.5), Vector2(1, 0.5), Vector2.ZERO, Vector2(nz, nz),
		Vector2(NAN, 1), Vector2(INF, -INF), Vector2(0.064, 0.0)])
	var qs: PackedVector2Array = PackedVector2Array([Vector2(1, 0.5), Vector2(-1, -0.5), Vector2(0.14, 0.04), Vector2.ZERO,
		Vector2(1e30, 1e-30)])
	var xs: PackedFloat64Array = PackedFloat64Array([75.0, 0.0, 180.0, -90.0, 360.0, 1e-30, NAN, INF, nz, 90.0, 1.0])
	var ys: PackedFloat64Array = PackedFloat64Array([16.0 / 9.0, 0.0, -1.0, 1.0, NAN, INF, nz, 1e-30, 3.0])
	var zs: PackedFloat64Array = PackedFloat64Array([0.05, 0.0, -1.0, 1.0, 100.0, NAN, nz])
	var us: PackedFloat64Array = PackedFloat64Array([4000.0, 0.05, 0.0, 1.0, INF, NAN, 100.0, 0.5])
	var ns: PackedInt64Array = PackedInt64Array([0, 1, 2, 3, 4, 5, 6, -1, 4294967297, 4294967298])
	var ms: PackedInt64Array = PackedInt64Array([0, 1, 1920, -7, 2147483647, -2147483648, 4294967396])
	for i: int in edges.size():
		for j: int in [0, 1, 3, 5, 8, 11]:
			var k: int = i + j
			failures += _check_projection_case(b2, edges[i], ts[k % ts.size()], rs[k % rs.size()], boxes[k % boxes.size()],
				ws[k % ws.size()], qs[(i + 2 * j + 1) % qs.size()], xs[k % xs.size()], ys[(i + 2 * j) % ys.size()],
				zs[k % zs.size()], us[(i + 3 * j) % us.size()], ns[k % ns.size()], ms[k % ms.size()], k % 2 == 1)
	for n: int in ns:
		for i: int in [2, 4]:
			failures += _check_projection_case(b2, edges[i], ts[1], rs[0], boxes[0], ws[0], qs[2], 90.0, 1.5, 0.1, 100.0, n,
				ms[n % ms.size()], n % 2 == 0)
	# A far plane past half the float range, so `-2 * far` overflows before the near plane scales
	# it, a size whose quotient by the aspect overflows before it is halved, and subnormal sizes,
	# whose quotient and half round differently in each order.
	var deep: Projection = Projection(Vector4(1, 0, 0, 0), Vector4(0, 1, 0, 0), Vector4(0, 0, 0, 1), Vector4(0, 0, -3e38, 0))
	for c: Array in [[75.0, 1.5, false, 1], [3e38, 0.85, true, 2], [3e-45, 1.495929, true, 0], [3e-45, 0.36658695, true, 1],
			[1e-38, 3.0, true, 2]]:
		failures += _check_projection_case(b2, deep, ts[0], rs[0], boxes[0], Vector2(-1, -1), Vector2(1, 1), c[0], c[1], 0.5,
			3e38, c[3], 1920, c[2])
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 20261119
	for round: int in 1500:
		var a: Projection = _random_projection(rng)
		var t: Transform3D = Transform3D(Basis(Vector3(rng.randf_range(-3, 3), rng.randf_range(-3, 3), rng.randf_range(-3, 3)),
			Vector3(rng.randf_range(-3, 3), rng.randf_range(-3, 3), rng.randf_range(-3, 3)),
			Vector3(rng.randf_range(-3, 3), rng.randf_range(-3, 3), rng.randf_range(-3, 3))),
			Vector3(rng.randf_range(-3, 3), rng.randf_range(-3, 3), rng.randf_range(-3, 3)))
		var r: Rect2 = Rect2(rng.randf_range(-1, 1), rng.randf_range(-1, 1), rng.randf_range(0, 1), rng.randf_range(0, 1))
		var box: AABB = AABB(Vector3(rng.randf_range(-3, 3), rng.randf_range(-3, 3), rng.randf_range(-3, 3)),
			Vector3(rng.randf_range(0.1, 3), rng.randf_range(0.1, 3), rng.randf_range(0.1, 3)))
		# Left and bottom below right and top, except one time in eight, when the frustum is refused.
		var w: Vector2 = Vector2(rng.randf_range(-3, -0.01), rng.randf_range(-3, -0.01))
		var q: Vector2 = Vector2(rng.randf_range(0.01, 3), rng.randf_range(0.01, 3))
		if rng.randi_range(0, 7) == 0:
			var swap: Vector2 = w
			w = q
			q = swap
		var near: float = rng.randf_range(0.01, 3)
		failures += _check_projection_case(b2, a, t, r, box, w, q, rng.randf_range(-30, 179), rng.randf_range(0.2, 3), near,
			near + rng.randf_range(0.5, 600), rng.randi_range(-1, 6), rng.randi_range(0, 4000), rng.randi_range(0, 1) == 1)
	return failures


func _check_untyped() -> int:
	var failures: int = 0
	var u: Variant = Walker.new()
	u.speed = 3
	u.steps = 2.9
	var moved: Variant = u.walk(Vector3.ZERO, 2)
	if typeof(moved) != TYPE_FLOAT or not is_equal_approx(moved, 6.0) or typeof(u.speed) != TYPE_FLOAT:
		print("FAIL: untyped walk answered %s (type %d), not the float 6" % [moved, typeof(moved)])
		failures += 1
	if typeof(u.steps) != TYPE_INT or u.steps != 3:
		print("FAIL: steps set from 2.9 then walked is %s, not the int 3" % u.steps)
		failures += 1
	u.steps = true
	if u.steps != 1:
		print("FAIL: steps set from true is %s, not 1" % u.steps)
		failures += 1
	var t: Variant = Ticker.new()
	for c: Array in [[1, true], [0.0, false], [2.5, true], [false, false]]:
		t.readied = c[0]
		if typeof(t.readied) != TYPE_BOOL or t.readied != c[1]:
			print("FAIL: readied set from %s is %s, not %s" % [c[0], t.readied, c[1]])
			failures += 1
	t.free()
	_checks_ended += 1
	return failures


# Each call gives back the temp memory it took: a small take, and one past the arena's 4 MiB block.
# Nothing is held between calls, not even what registering the classes took at load.
func _check_temp() -> int:
	var before: int = WalkMath.temp_in_use()
	if before != 0:
		print("FAIL: %d bytes of temp held between calls, not 0" % before)
		return 1
	for bytes: int in [64, 8 << 20, 64]:
		WalkMath.scratch(bytes)
		if WalkMath.temp_in_use() != before:
			print("FAIL: %d bytes of temp held after scratch(%d), not %d" % [WalkMath.temp_in_use(), bytes, before])
			return 1
	_checks_ended += 1
	return 0


# Coroutines on stacks of their own: locals survive a suspend, a resume from a deeper GDScript
# frame continues the same run, finished stacks are reused, and cancel ends a run at its wait. One
# run is left suspended, for unload to cancel.
func _check_coroutines() -> int:
	var failures: int = 0
	WalkMath.co_count(3)
	var steps: Array[int] = [WalkMath.co_state(0)]
	steps.append(WalkMath.co_resume() as int)
	steps.append(_co_resume_deeper(4) as int)
	steps.append(WalkMath.co_resume() as int)
	steps.append(WalkMath.co_state(0))
	if steps != [1, 1, 1, 0, 3] or WalkMath.co_state(1) != 1 or WalkMath.co_state(3) != 0:
		print("FAIL: coroutine run %s, %d finished, %d locals lost" % [steps, WalkMath.co_state(1), WalkMath.co_state(3)])
		failures += 1
	var stacks: int = WalkMath.co_state(4)
	for i: int in 1000:
		WalkMath.co_count(1)
		WalkMath.co_resume()
	if WalkMath.co_state(1) != 1001 or WalkMath.co_state(4) != stacks or stacks != 1:
		print("FAIL: 1000 coroutine runs finished %d and mapped %d stacks past %d" % [WalkMath.co_state(1) - 1, WalkMath.co_state(4) - stacks, stacks])
		failures += 1
	WalkMath.co_count(5)
	WalkMath.co_cancel()
	if WalkMath.co_state(2) != 1 or WalkMath.co_state(1) != 1001 or WalkMath.co_resume():
		print("FAIL: a cancelled coroutine: %d cancelled, %d finished" % [WalkMath.co_state(2), WalkMath.co_state(1)])
		failures += 1
	var sum: Variant = WalkMath.co_call(_co_sum.bind(1000))
	if sum != 500500 or WalkMath.co_state(4) != stacks:
		print("FAIL: a script 1000 calls deep in a coroutine answered %s" % sum)
		failures += 1
	WalkMath.co_count(5)
	_checks_ended += 1
	return failures


# A script recursion near the engine's limit of 1024 calls, which must fit a coroutine's stack.
func _co_sum(n: int) -> int:
	return 0 if n == 0 else n + _co_sum(n - 1)


func _co_resume_deeper(depth: int) -> bool:
	return WalkMath.co_resume() if depth == 0 else _co_resume_deeper(depth - 1)


# Called from Odin through Object.call.
func twice(x: float) -> float:
	return x * 2.0


func _physics_process(_delta: float) -> bool:
	_ticks += 1
	if _ticks == 1:
		Bag.areas_place(root.world_3d.space, root.world_2d.space)
		Bag.paths_place()
		Bag.agents_place()
		var joint_bad: int = Bag.joints_place(root.world_3d.space)
		if joint_bad != 0:
			print("FAIL: the bulk joint procs set or read %d values wrong" % joint_bad)
			_failures += 1
		joint_bad = Bag.joints_place_2d(root.world_2d.space)
		if joint_bad != 0:
			print("FAIL: the bulk 2D joint procs set or read %d values wrong" % joint_bad)
			_failures += 1
	elif _ticks == AREA_MOVE_TICK:
		var bad: int = Bag.areas_move()
		if bad != 0:
			print("FAIL: the areas logged %d entries wrong" % bad)
			_failures += 1
	elif _ticks == AREA_DONE_TICK:
		var bad: int = Bag.areas_done()
		if bad != 0:
			print("FAIL: the areas logged %d exits wrong" % bad)
			_failures += 1
		bad = Bag.paths_done()
		if bad != 0:
			print("FAIL: the batch path queries got %d paths wrong" % bad)
			_failures += 1
		bad = Bag.agents_done()
		if bad != 0:
			print("FAIL: the avoidance agents wrote %d velocities wrong" % bad)
			_failures += 1
		bad = Bag.joints_done()
		if bad != 0:
			print("FAIL: %d bodies moved wrong under the bulk joints" % bad)
			_failures += 1
		bad = Bag.joints_done_2d()
		if bad != 0:
			print("FAIL: %d bodies moved wrong under the bulk 2D joints" % bad)
			_failures += 1
	return false


# Frames run after `_initialize`, with the root in the tree: the first adds a Ticker and checks
# its `_ready` and `_input`, the fourth that its `_process` ran on the frames between.
func _process(_delta: float) -> bool:
	_frames += 1
	if _checks_ended != CHECKS or _frames > MAX_FRAMES:
		print("FAIL: a script error above stopped the checks (%d frames)" % _frames)
		quit(1)
		return true
	if _frames == 2:
		_failures += _check_abstract_kept()
	if _frames == 1:
		_add_ticker()
		_start_timed_wait()
		_failures += _check_wired()
		_failures += _check_swarm()
		_failures += _check_bones_2d()
	# The area checks wait on physics ticks, which come with time, not frames.
	if _frames < 4 or (_ticks < AREA_DONE_TICK and _frames < MAX_FRAMES):
		return false
	if _ticks < AREA_DONE_TICK:
		print("FAIL: %d physics ticks in %d frames, short of the area checks" % [_ticks, _frames])
		_failures += 1
	if Bag.proc_total() - _deferred_from != 7 or _deferred.get(&"slot_2") != 7:
		print("FAIL: Bag.defer's calls gave %d and %s, not 7 and 7" % [Bag.proc_total() - _deferred_from, _deferred.get(&"slot_2")])
		_failures += 1
	if _ticker.ticks < 2:
		print("FAIL: Ticker._process ran %d times in %d frames" % [_ticker.ticks, _frames])
		_failures += 1
	_failures += _check_readonly()
	_failures += _check_timed_wait()
	# godot.main_loop's startup ran once before the first frame, and its frame proc once a frame.
	if Bag.loop_startups() != 1 or Bag.loop_frames() < _frames - 1:
		print("FAIL: main loop ran startup %d times and frame %d times in %d frames" % [Bag.loop_startups(), Bag.loop_frames(), _frames])
		_failures += 1
	var used: PackedStringArray = Bag.classes_used()
	for c: String in ["RefCounted", "Node", "Object", "Resource", "Image", "FileAccess"]:
		if not used.has(c):
			print("FAIL: classes_used %s lacks %s" % [used, c])
			_failures += 1
	if used.has("Bag") or used.has("Walker"):
		print("FAIL: classes_used %s names an extension class" % used)
		_failures += 1
	_failures += _check_reports()
	_failures += _check_refused_calls()
	_failures += _check_abstract_end()
	_failures += _check_variant_ops()
	_failures += _check_encodings()
	OS.remove_logger(_gate)
	if _gate.count() > 0:
		print("FAIL: %d script errors above" % _gate.count())
		_failures += 1
	print("example: %s" % ("PASS" if _failures == 0 else "FAIL"))
	quit(0 if _failures == 0 else 1)
	return false


# Catches what godot.error, godot.warn and godot.script_error hand the engine.
class ReportLogger:
	extends Logger
	var seen: Array[Array] = []

	func _log_error(
		function: String,
		file: String,
		line: int,
		code: String,
		rationale: String,
		_editor_notify: bool,
		error_type: int,
		_script_backtraces: Array[ScriptBacktrace],
	) -> void:
		seen.append([error_type, function, file.get_file(), line, code, rationale])


# Counts the script errors reported while it is installed and not muted, from any thread. The
# parity checks provoke engine errors on purpose, so those pass; a script error never should, as
# it stops the check it happens in partway.
class ScriptErrorGate:
	extends Logger
	const BAD_ORDER: String = "bad comparison function"
	var _lock: Mutex = Mutex.new()
	var _count: int = 0
	var _bad_orders: int = 0
	var _muted: bool = false

	func _log_error(
		_function: String,
		_file: String,
		_line: int,
		code: String,
		rationale: String,
		_editor_notify: bool,
		error_type: int,
		_script_backtraces: Array[ScriptBacktrace],
	) -> void:
		if error_type != ERROR_TYPE_SCRIPT:
			if code.begins_with(BAD_ORDER) or rationale.begins_with(BAD_ORDER):
				_lock.lock()
				_bad_orders += 1
				_lock.unlock()
			return
		_lock.lock()
		if not _muted:
			_count += 1
		_lock.unlock()

	# Mutes the gate around a script error raised on purpose.
	func set_muted(muted: bool) -> void:
		_lock.lock()
		_muted = muted
		_lock.unlock()

	# The sorts that found their elements in no one order.
	func bad_orders() -> int:
		_lock.lock()
		var n: int = _bad_orders
		_lock.unlock()
		return n

	func count() -> int:
		_lock.lock()
		var n: int = _count
		_lock.unlock()
		return n


# Keeps the errors that name an abstract class, from any thread.
class AbstractLogger:
	extends Logger
	var _lock: Mutex = Mutex.new()
	var _seen: Array[Array] = []

	func _log_error(
		function: String,
		file: String,
		_line: int,
		code: String,
		rationale: String,
		_editor_notify: bool,
		error_type: int,
		_script_backtraces: Array[ScriptBacktrace],
	) -> void:
		if not code.contains("abstract"):
			return
		_lock.lock()
		_seen.append([error_type, function, file.get_file(), code, rationale])
		_lock.unlock()

	func seen() -> Array[Array]:
		_lock.lock()
		var out: Array[Array] = _seen.duplicate()
		_lock.unlock()
		return out


# AbstractShape is abstract, as GDScript's `@abstract` makes a class. A script that extends it
# works as any other; a bare `.new()` still runs, and its error comes at the end of the frame.
# The engine still reports the class instantiable and enabled, and, the class being virtual to
# it, gives no default values for its properties, as for the editor's docs.
func _start_abstract() -> int:
	var failures: int = 0
	_abstract_log = AbstractLogger.new()
	OS.add_logger(_abstract_log)
	_square = SQUARE_SHAPE.new()
	_square.side = 3.0
	if _square.area() != 9.0 or _square.get_script() != SQUARE_SHAPE:
		print("FAIL: a script extending AbstractShape gave area %s with script %s" % [_square.area(), _square.get_script()])
		failures += 1
	_bare_shape = AbstractShape.new()
	if _bare_shape.area() != -1.0:
		print("FAIL: a bare AbstractShape gave area %s, not -1" % _bare_shape.area())
		failures += 1
	# A threaded load: the loader makes the instance and reads its saved fields on its own thread.
	var asked: Error = ResourceLoader.load_threaded_request(LINED_SHEET)
	_lined_sheet = ResourceLoader.load_threaded_get(LINED_SHEET)
	if asked != OK or _lined_sheet == null or _lined_sheet.pages != 4 or _lined_sheet.get_script() == null:
		print("FAIL: the threaded load of %s gave %s (%s)" % [LINED_SHEET, _lined_sheet, error_string(asked)])
		failures += 1
	_bare_sheet = AbstractSheet.new()
	_bare_sheet.pages = 2
	WorkerThreadPool.wait_for_task_completion(WorkerThreadPool.add_task(_make_task_sheet))
	if not ClassDB.can_instantiate(&"AbstractShape") or not ClassDB.is_class_enabled(&"AbstractShape"):
		print("FAIL: AbstractShape instantiable %s, enabled %s; both should stay true" % [ClassDB.can_instantiate(&"AbstractShape"), ClassDB.is_class_enabled(&"AbstractShape")])
		failures += 1
	var shape_default: Variant = ClassDB.class_get_property_default_value(&"AbstractShape", &"side")
	var hints_default: Variant = ClassDB.class_get_property_default_value(&"Hints", &"mood")
	if shape_default != null or hints_default != 0:
		print("FAIL: default values AbstractShape.side %s, Hints.mood %s; not null and 0" % [shape_default, hints_default])
		failures += 1
	_checks_ended += 1
	return failures


# Odin classes from worker threads. Bag.threaded_sum runs its rounds in an Odin run_group, and a
# WorkerThreadPool group task here runs `_thread_round` from GDScript; each must sum what the same
# runs give one after another on this thread.
func _check_threads() -> int:
	var failures: int = 0
	var alone: int = Bag.threaded_sum(THREAD_ROUNDS, THREAD_PARTS, false)
	var spread: int = Bag.threaded_sum(THREAD_ROUNDS, THREAD_PARTS, true)
	if alone == 0 or spread != alone:
		print("FAIL: Bag.threaded_sum gave %d in a run_group and %d on one thread" % [spread, alone])
		failures += 1
	_thread_sums.resize(THREAD_PARTS)
	_thread_sums.fill(0)
	for i: int in THREAD_PARTS:
		_thread_round(i)
	var want: Array[int] = _thread_sums.duplicate()
	_thread_sums.fill(0)
	var group: int = WorkerThreadPool.add_group_task(_thread_round, THREAD_PARTS, THREAD_PARTS)
	WorkerThreadPool.wait_for_group_task_completion(group)
	if want.has(0) or _thread_sums != want:
		print("FAIL: the WorkerThreadPool rounds gave %s, not %s" % [_thread_sums, want])
		failures += 1
	if not Bag.on_main_thread():
		print("FAIL: Bag.on_main_thread said false on the main thread")
		failures += 1
	if _thread_records_wrong != 0:
		print("FAIL: %d WorkerThreadPool rounds took the wrong thread record" % _thread_records_wrong)
		failures += 1
	_checks_ended += 1
	return failures


# One run of the WorkerThreadPool check: Bags and Tallies made, their fields and `_set`/`_get`
# slots written and read, text formatted in Odin temp memory, a method called, each freed.
func _thread_round(i: int) -> void:
	var sum: int = 0
	for r: int in THREAD_ROUNDS:
		var b: Bag = Bag.new()
		b.level = (i * 31 + r) % 256
		b.note = i * 1000 + r
		b.set(&"slot_1", r)
		sum += b.level + b.note + int(b.get(&"slot_1")) + str(b).length() + b.kinds("x", r, 2.0).length()
		var t: Tally = Tally.new()
		sum += t.bump()
		t.free()
	var on_main: bool = OS.get_thread_caller_id() == OS.get_main_thread_id()
	_thread_lock.lock()
	if Bag.on_main_thread() != on_main:
		_thread_records_wrong += 1
	_thread_sums[i] = sum
	_thread_lock.unlock()


# The second frame: the bare AbstractShape and AbstractSheet, kept past the first, gave one error
# each naming the class, and the scripts' instances, the loaded one too, none. Then an
# AbstractShape made and dropped within this frame, which must give none.
func _check_abstract_kept() -> int:
	var failures: int = 0
	if _lined_sheet.pages != 4 or _bare_sheet.pages != 2 or _task_sheet.pages != 3:
		print("FAIL: the AbstractSheets read %d, %d and %d pages, not 4, 2 and 3" % [_lined_sheet.pages, _bare_sheet.pages, _task_sheet.pages])
		failures += 1
	var want: Array[Array] = [
		[Logger.ERROR_TYPE_ERROR, "check_abstract", "class.odin", ABSTRACT_TEXT % "AbstractShape", ""],
		[Logger.ERROR_TYPE_ERROR, "check_abstract", "class.odin", ABSTRACT_TEXT % "AbstractSheet", ""],
		[Logger.ERROR_TYPE_ERROR, "check_abstract", "class.odin", ABSTRACT_TEXT % "AbstractSheet", ""],
	]
	var got: Array[Array] = _abstract_log.seen()
	_bare_shape = null
	_bare_sheet = null
	_task_sheet = null
	_lined_sheet = null
	_make_dropped_shape()
	_abstract_step = 2
	if got != want:
		print("FAIL: after the first frame the abstract errors were %s, not %s" % [got, want])
		failures += 1
	return failures


# A bare AbstractSheet made on a worker thread, whose check runs on the main thread at the end of
# the frame.
func _make_task_sheet() -> void:
	_task_sheet = AbstractSheet.new()
	_task_sheet.pages = 3


# An AbstractShape freed before the end of the frame it was made in.
func _make_dropped_shape() -> void:
	var dropped: AbstractShape = AbstractShape.new()
	dropped.side = 1.0


# At the end: the AbstractShape dropped in the second frame gave no error, and the script's
# instance still works.
func _check_abstract_end() -> int:
	OS.remove_logger(_abstract_log)
	var got: int = _abstract_log.seen().size()
	if _abstract_step != 2 or got != 3 or _square.area() != 9.0:
		print("FAIL: the abstract checks reached step %d with %d errors and area %s, not 2, 3 and 9" % [_abstract_step, got, _square.area()])
		return 1
	return 0


func _takes_text(text: String) -> int:
	return text.length()


func _takes_nothing() -> int:
	return 1


# A call through a vararg wrapper that the engine refuses says which method and why, and answers
# nothing of use; one it takes logs nothing.
func _check_refused_calls() -> int:
	var logger: ReportLogger = ReportLogger.new()
	var freed: Node = Node.new()
	var on_freed: Callable = freed.get_name
	freed.free()
	OS.add_logger(logger)
	WalkMath.call_float(self, &"nope", 1.0)
	WalkMath.call_float(self, &"_takes_nothing", 1.0)
	WalkMath.call_float(self, &"_takes_text", 1.0)
	var few: Variant = WalkMath.co_call(_takes_text)
	var gone: Variant = WalkMath.co_call(on_freed)
	var fine: Variant = WalkMath.co_call(_takes_nothing)
	OS.remove_logger(logger)
	var want: Array[Array] = [
		["Object.call", "Can't call 'nope': there is no such method."],
		["Object.call", "Can't call '_takes_nothing': too many arguments, it takes 0."],
		["Object.call", "Can't call '_takes_text': argument 1 can't be converted to String."],
		["Callable.call", "Can't call '%s': too few arguments, it takes 1." % _takes_text],
		["Callable.call", "Can't call '%s': its object is null or freed." % on_freed],
	]
	var got: Array[Array] = []
	for e: Array in logger.seen:
		got.append([e[1], e[4]])
	if got != want or few or gone != null or fine != 1:
		print("FAIL: refused calls logged %s and answered %s, %s, %s, not %s" % [got, few, gone, fine, want])
		return 1
	return 0


# Bag.report logs one of each kind; each arrives with its type, place, cause and text. A line of
# -1 stands for any line in the Odin file.
func _check_reports() -> int:
	var logger: ReportLogger = ReportLogger.new()
	OS.add_logger(logger)
	_gate.set_muted(true)
	var temp: int = WalkMath.temp_in_use()
	for kind: int in 4:
		Bag.report(kind)
	var temp_after: int = WalkMath.temp_in_use()
	_gate.set_muted(false)
	OS.remove_logger(logger)
	if temp_after != temp:
		print("FAIL: Bag.report's errors, through the loggers, left temp at %d bytes, not %d" % [temp_after, temp])
		return 1
	var want: Array[Array] = [
		[Logger.ERROR_TYPE_ERROR, "bag_report", "extras.odin", -1, "kind == 0", "bag 0"],
		[Logger.ERROR_TYPE_WARNING, "bag_report", "extras.odin", -1, "kind == 1", "bag 1"],
		[Logger.ERROR_TYPE_SCRIPT, "jump", "bag.gd", 7, "kind == 2", "bag 2"],
		[Logger.ERROR_TYPE_ERROR, "bag_report", "extras.odin", -1, "bag 3", ""],
	]
	var got: Array[Array] = []
	for e: Array in logger.seen:
		var shown: Array = e.duplicate()
		if shown[2] == "extras.odin" and shown[3] > 0:
			shown[3] = -1
		got.append(shown)
	if got != want:
		print("FAIL: Bag.report logged %s, not %s" % [logger.seen, want])
		return 1
	return 0


# Bag.variant_ops runs each of the godot package's dynamic Variant ops; GDScript gives the same.
func _check_variant_ops() -> int:
	var want: Array = [
		7, true, false,  # 3 + 4, and 3 - "ab" refused
		60, true, 2, 0, true,  # walks [10, 20, 30], "ab", [] and 3
		"AB", true, false,  # "ab".to_upper(), "ab".no_such()
		Color.html("#ff0000"),
		true, false, true, false,  # has_method to_upper, no_such; Vector2 has x, w
		true, true, false,  # {"a": 1} has "a"; an int takes no keys
		2.0, true, false,  # Vector2(1, 2).y, .w
		Vector2(5, 2), true,  # .x = 5
		20, true, true, false, false,  # [10, 20, 30][1], [9]
		true, true, 5.0,  # [2] = 5
		[1], [5.0],  # deep and shallow duplicates of [[1]] after [0][0] = 5
		false, true,  # "" and "ab" as bools
		str(Vector2(5, 2)),
		hash("ab"), hash("ab"),
		true, false, true,  # can_convert String to int, strictly, float to int strictly
	]
	var got: Array = Bag.variant_ops()
	if got != want:
		print("FAIL: Bag.variant_ops gave %s, not %s" % [got, want])
		return 1
	return 0


# Bag.encodings runs the godot package's String encodings, and Bag.odin_callable tells its own
# Callables from others.
func _check_encodings() -> int:
	var text: String = "h\u00e9\u20ac\U01d11e"
	var want: Array = [
		5, text, true,  # to UTF-16 (the last character is a surrogate pair) and back
		"A", "A", false,  # a swapped byte order mark, big-endian, a lone surrogate
		text.length(), text, "a",  # to UTF-32 and back; a 0 ends it
		"h\u00e9", [104, 233, 32, 32],  # from Latin-1; to it, with spaces for what it lacks
		true,  # an Odin callable is its own
	]
	var got: Array = Bag.encodings()
	if got != want:
		print("FAIL: Bag.encodings gave %s, not %s" % [got, want])
		return 1
	if Bag.odin_callable(func() -> void: pass) or Bag.odin_callable(Callable()):
		print("FAIL: Bag.odin_callable claims a GDScript Callable")
		return 1
	return 0


# A Swarm of 37 bodies placed at (5, 0, 0): entering the tree makes the bodies above that spot and
# puts the swarm top-level at the world origin; one sync sends each body's transform, as the physics
# server reports it, as its instance's; leaving the tree frees the bodies.
# A godot:"readonly" field: a getter and no setter, `set` leaves it, shown read-only and not saved.
func _check_readonly() -> int:
	var ticks: int = _ticker.ticks
	_ticker.set(&"ticks", ticks + 100)
	var usage: int = -1
	for p: Dictionary in _ticker.get_property_list():
		if p.name == &"ticks":
			usage = p.usage
	var want: int = PROPERTY_USAGE_EDITOR | PROPERTY_USAGE_READ_ONLY
	if _ticker.ticks != ticks or _ticker.has_method(&"set_ticks") or not _ticker.has_method(&"get_ticks") or usage != want:
		print("FAIL: readonly ticks went %d to %d, setter %s, usage %d" % [ticks, _ticker.ticks, _ticker.has_method(&"set_ticks"), usage])
		return 1
	return 0


# Bag.skeleton_mismatches_2d on a Skeleton2D of four Bone2D bones, a chain of three and a lone one,
# each at rest at the identity. A Skeleton2D finds its bones only inside the tree, which the root is
# not in until the first frame.
func _check_bones_2d() -> int:
	var skeleton: Skeleton2D = Skeleton2D.new()
	var parent: Node = skeleton
	for _bone: int in 3:
		var chained: Bone2D = Bone2D.new()
		chained.rest = Transform2D.IDENTITY
		parent.add_child(chained)
		parent = chained
	var lone: Bone2D = Bone2D.new()
	lone.rest = Transform2D.IDENTITY
	skeleton.add_child(lone)
	root.add_child(skeleton)
	var bad: int = Bag.new().skeleton_mismatches_2d(skeleton)
	skeleton.free()
	if bad != 0:
		print("FAIL: the bulk Bone2D procs got %d values wrong" % bad)
		return 1
	return 0


func _check_swarm() -> int:
	var swarm: Swarm = Swarm.new()
	swarm.count = 37
	var mm: MultiMesh = MultiMesh.new()
	mm.mesh = BoxMesh.new()
	swarm.multimesh = mm
	swarm.position = Vector3(5, 0, 0)
	root.add_child(swarm)
	swarm.sync()
	var buffer: PackedFloat32Array = mm.buffer
	var failures: int = 0
	if mm.instance_count != 37 or buffer.size() != 37 * 12 or swarm.synced != 1 or swarm.global_position != Vector3():
		print("FAIL: Swarm has %d instances, %d floats, %d syncs, at %s" % [mm.instance_count, buffer.size(), swarm.synced, swarm.global_position])
		failures += 1
	else:
		var wrong: int = 0
		for i: int in 37:
			var t: Transform3D = PhysicsServer3D.body_get_state(swarm.body(i), PhysicsServer3D.BODY_STATE_TRANSFORM)
			var b: Basis = t.basis
			var want: PackedFloat32Array = [b.x.x, b.y.x, b.z.x, t.origin.x, b.x.y, b.y.y, b.z.y, t.origin.y, b.x.z, b.y.z, b.z.z, t.origin.z]
			if buffer.slice(12 * i, 12 * i + 12) != want:
				wrong += 1
		var first: Vector3 = Vector3(buffer[3], buffer[7], buffer[11])
		var last: Vector3 = Vector3(buffer[36 * 12 + 3], buffer[36 * 12 + 7], buffer[36 * 12 + 11])
		if wrong != 0 or first != Vector3(5, 0, 0) or last != Vector3(17, 0, 6):
			print("FAIL: Swarm sent %d wrong instances, first at %s, last at %s" % [wrong, first, last])
			failures += 1
	root.remove_child(swarm)
	if swarm.body(0) != RID() or swarm.synced != 0:
		print("FAIL: Swarm kept its bodies after leaving the tree")
		failures += 1
	swarm.free()
	return failures


# Sleeper's waits, as GDScript's `await`: each runs as a coroutine of its Sleeper and answers
# Sleeper.state's counts. A wait comes with its signal's values; it answers false when the signal's
# object is freed, the Sleeper is freed or the wait is cancelled, and takes its connection off.
func _check_waits() -> int:
	var failures: int = 0
	var sleeper: Sleeper = Sleeper.new()
	var w: Walker = Walker.new()
	sleeper.wait_walker(w)
	if not sleeper.waiting() or Sleeper.state(0) != 0:
		print("FAIL: a wait on a Walker did not wait")
		failures += 1
	w.walk(Vector3(1, 0, 0), 2.0)
	if sleeper.waiting() or Sleeper.state(0) != 1 or Sleeper.state(2) != 1 or Sleeper.state(3) != 1 or Sleeper.state(4) != 3000:
		print("FAIL: a wait on a Walker came with %s" % [[Sleeper.state(0), Sleeper.state(2), Sleeper.state(3), Sleeper.state(4)]])
		failures += 1
	if w.arrived.get_connections().size() != 0 or w.moved.get_connections().size() != 0:
		print("FAIL: a wait on a Walker left its connections")
		failures += 1
	# The signal's object freed mid-wait.
	sleeper.wait_walker(w)
	w = null
	if Sleeper.state(1) != 1 or Sleeper.state(0) != 1:
		print("FAIL: a wait whose Walker was freed: %d came, %d false" % [Sleeper.state(0), Sleeper.state(1)])
		failures += 1
	# Toggled, then a cancel.
	var button: CheckBox = CheckBox.new()
	var baseline: int = button.toggled.get_connections().size()
	sleeper.wait_toggled(button)
	button.button_pressed = true
	if Sleeper.state(0) != 2 or Sleeper.state(5) != 1 or button.toggled.get_connections().size() != baseline:
		print("FAIL: a wait on toggled: %d came, toggle %d" % [Sleeper.state(0), Sleeper.state(5)])
		failures += 1
	sleeper.wait_toggled(button)
	if button.toggled.get_connections().size() != baseline + 1:
		print("FAIL: a wait on toggled is not connected")
		failures += 1
	sleeper.cancel()
	button.button_pressed = false
	if Sleeper.state(1) != 2 or Sleeper.state(0) != 2 or sleeper.waiting() or button.toggled.get_connections().size() != baseline:
		print("FAIL: a cancelled wait: %d came, %d false, %d connections" % [Sleeper.state(0), Sleeper.state(1), button.toggled.get_connections().size() - baseline])
		failures += 1
	# The Sleeper freed mid-wait.
	sleeper.wait_toggled(button)
	sleeper.free()
	if Sleeper.state(1) != 3 or button.toggled.get_connections().size() != baseline:
		print("FAIL: a wait whose Sleeper was freed: %d false, %d connections" % [Sleeper.state(1), button.toggled.get_connections().size() - baseline])
		failures += 1
	button.button_pressed = true
	if Sleeper.state(0) != 2:
		print("FAIL: a freed Sleeper's wait came")
		failures += 1
	button.free()
	failures += _check_waits_kept()
	# Still waiting at unload, which cancels it.
	Sleeper.wait_unload()
	_checks_ended += 1
	return failures


# Values a coroutine keeps across a second wait: one of every type, made anew by each call. Built
# from `n`, so no part is a constant the script itself holds.
func _kept_values(n: int, object: Object) -> Array:
	var ints: Array = range(n, n + 40)
	return [
		n == 7, n, n + 0.5, "kept %d" % n, Vector2(n, 1), Vector2i(n, 1), Rect2(n, 1, 2, 3), Rect2i(n, 1, 2, 3),
		Vector3(n, 1, 2), Vector3i(n, 1, 2), Transform2D(1.0, Vector2(n, 1)), Vector4(n, 1, 2, 3), Vector4i(n, 1, 2, 3),
		Plane(Vector3.UP, n), Quaternion(Vector3.UP, 1.0), AABB(Vector3(n, 1, 2), Vector3.ONE), Basis(Vector3.UP, n),
		Transform3D(Basis(Vector3.UP, n), Vector3(n, 1, 2)), Projection(Transform3D(Basis(), Vector3(n, 1, 2))),
		Color(n, 1, 2), StringName("kept name %d" % n), NodePath("kept/path%d" % n), rid_from_int64(n), object,
		Callable(object, "get_class"), Signal(object, "value"), {"n": n}, ints,
		PackedByteArray(ints), PackedInt32Array(ints), PackedInt64Array(ints), PackedFloat32Array(ints),
		PackedFloat64Array(ints), PackedStringArray(ints.map(str)),
		PackedVector2Array(ints.map(func(i: int) -> Vector2: return Vector2(i, 1))),
		PackedVector3Array(ints.map(func(i: int) -> Vector3: return Vector3(i, 1, 2))),
		PackedColorArray(ints.map(func(i: int) -> Color: return Color(i, 1, 2))),
		PackedVector4Array(ints.map(func(i: int) -> Vector4: return Vector4(i, 1, 2, 3))),
	]


# Emits value `i`, whose only references are then the waiting coroutines'.
func _emit_kept(source: Object, i: int) -> void:
	source.emit_signal("value", _kept_values(7, source)[i])


# Adds 20 other values of `i`'s type to `to`.
func _add_kept(to: Array, object: Object, i: int) -> void:
	for n: int in 20:
		to.append(_kept_values(to.size() + 100, object)[i])


# What a wait brings stays whole while the coroutine keeps it, and a wait leaves nothing behind.
func _check_waits_kept() -> int:
	var failures: int = 0
	var source: Object = Object.new()
	source.add_user_signal("value", [{"name": "v", "type": TYPE_NIL}])
	source.add_user_signal("done")
	var sleepers: Array[Sleeper] = [Sleeper.new(), Sleeper.new()]
	var wanted: Array = _kept_values(7, source)
	for waiters: int in [1, 2]:
		for i: int in wanted.size():
			for any: bool in [false, true]:
				var type: int = TYPE_NIL if any else typeof(wanted[i])
				for k: int in waiters:
					sleepers[k].wait_kept(source, type)
				_emit_kept(source, i)
				# Others of its type take the memory of a value freed too early: before the
				# coroutines read it again, and once each waiter has dropped its copy.
				var others: Array = []
				_add_kept(others, source, i)
				source.emit_signal("done")
				for k: int in waiters:
					var seen: Variant = sleepers[k].kept()
					if sleepers[k].waiting() or typeof(seen) != typeof(wanted[i]) or seen != wanted[i]:
						print("FAIL: a kept %s, waiter %d of %d: %s" % [type_string(typeof(wanted[i])), k + 1, waiters, seen])
						failures += 1
					seen = null
					_add_kept(others, source, i)
	# The level after the first waits have filled the pools. A pool page holds 4096 values.
	for i: int in wanted.size():
		var type: int = typeof(wanted[i])
		var level: int = 0
		for n: int in 5100:
			if n == 100:
				level = Performance.get_monitor(Performance.MEMORY_STATIC) as int
			sleepers[0].wait_kept(source, type)
			source.emit_signal("value", wanted[i].duplicate() if type >= TYPE_DICTIONARY else wanted[i])
			source.emit_signal("done")
			sleepers[0].kept()
		var grown: int = (Performance.get_monitor(Performance.MEMORY_STATIC) as int) - level
		if grown > 8000:
			print("FAIL: 5000 waits for a %s left %d bytes" % [type_string(type), grown])
			failures += 1
	for s: Sleeper in sleepers:
		s.free()
	source.free()
	return failures


# A Sleeper in the tree that waits 0.02 s from the first frame; the last frame checks it came.
var _timed: Sleeper
var _timed_from: int = 0


func _start_timed_wait() -> void:
	_timed = Sleeper.new()
	root.add_child(_timed)
	_timed_from = Sleeper.state(0)
	_timed.wait_time(0.02)
	if not _timed.waiting() or Sleeper.state(0) != _timed_from:
		print("FAIL: wait_time did not wait")
		_failures += 1


# Arrays and Dictionaries the Odin side never assigned: empty wherever a script or the engine meets one.
func _check_unset() -> int:
	var failures: int = 0
	var blank: Blank = Blank.new()
	var ints: Array[int] = blank.ints()
	var ages: Dictionary[String, int] = blank.ages()
	var called: Array = [blank.call("list"), blank.call("table"), blank.call("ints"), blank.call("ages")]
	if blank.list() != [] or blank.table() != {} or ints != [] or ages != {} or blank.boxed() != [] or called != [[], {}, [], {}]:
		print("FAIL: unset containers returned as %s" % [[blank.list(), blank.table(), ints, ages, blank.boxed(), called]])
		failures += 1
	if not called[2].is_typed() or not called[3].is_typed():
		print("FAIL: an unset typed container returned untyped")
		failures += 1
	if blank.reads() != 0 or blank.writes() != 0 or blank.gives() != 0:
		print("FAIL: unset containers in Odin: %d reads, %d writes wrong, %d events" % [blank.reads(), blank.writes(), blank.gives()])
		failures += 1
	var told: Array[int] = [0]
	blank.emptied.connect(func() -> void: told[0] += 1)
	var listening: int = blank.listen()
	blank.drop()
	if listening != OK or told[0] != 1 or blank.heard != 1:
		print("FAIL: a signal without values: connect %d, heard %d by the script and %d by Odin" % [listening, told[0], blank.heard])
		failures += 1
	blank.rows.append(1)
	blank.marks.append(2)
	blank.names["a"] = 3
	if blank.rows != [1] or blank.marks != [2] or not blank.marks.is_typed() or blank.names != {"a": 3}:
		print("FAIL: unset fields read as %s" % [[blank.rows, blank.marks, blank.names]])
		failures += 1
	blank.drop()
	if blank.get("rows") != [] or not blank.get("marks").is_typed() or blank.get("names") != {}:
		print("FAIL: unset fields by name read as %s" % [[blank.get("rows"), blank.get("marks"), blank.get("names")]])
		failures += 1
	blank.drop()
	blank.rows = [4]
	if blank.rows != [4]:
		print("FAIL: an unset field set to [4] reads as %s" % [blank.rows])
		failures += 1
	var turn: Transform3D
	var flat: Transform2D
	var basis: Basis
	var spin: Quaternion
	var view: Projection
	var tint: Color
	var want: Dictionary = {"turn": turn, "flat": flat, "basis": basis, "spin": spin, "view": view, "tint": tint, "label": "", "at": Vector3()}
	failures += _starts_as(Unstarted.new(), want)
	want.merge({"tint": Color(1, 0, 0, 0), "at": Vector3(1, 2, 3), "spin": Quaternion(1, 0, 0, 0)}, true)
	failures += _starts_as(Started.new(), want)
	_checks_ended += 1
	return failures


# How many properties of a new object, or of its class as the inspector asks, differ from `want`.
func _starts_as(o: RefCounted, want: Dictionary) -> int:
	var failures: int = 0
	for key: String in want:
		var default: Variant = ClassDB.class_get_property_default_value(o.get_class(), key)
		if o.get(key) != want[key] or default != want[key]:
			print("FAIL: %s.%s starts as %s, the class says %s, not %s" % [o.get_class(), key, o.get(key), default, want[key]])
			failures += 1
	return failures


# A virtual that returns a plain address, which the engine reads the glyphs at.
func _check_glyphs() -> int:
	var failures: int = 0
	var server: Glyphs = Glyphs.new()
	var glyphs: Array[Dictionary] = server.shaped_text_get_glyphs(RID())
	if glyphs.size() != 2 or glyphs[0].advance != 4.5 or glyphs[0].index != 77 or glyphs[1].start != 5 or glyphs[1].index != 88:
		print("FAIL: the Odin text server's glyphs read as %s" % [glyphs])
		failures += 1
	var carets: Dictionary = server.shaped_text_get_carets(RID(), 7)
	var want: Dictionary = {
		"leading_rect": Rect2(7, 2, 3, 4),
		"leading_direction": TextServer.DIRECTION_LTR,
		"trailing_rect": Rect2(),
		"trailing_direction": TextServer.DIRECTION_RTL,
	}
	if carets != want:
		print("FAIL: the Odin text server's carets read as %s" % [carets])
		failures += 1
	_checks_ended += 1
	return failures


# Virtuals that take and fill the engine's buffers, counts and structures by address.
func _check_native() -> int:
	var failures: int = 0
	var stream: LoopStream = LoopStream.new()
	var sent: Array = [stream.put_data([1, 2, 3, 4, 5]), stream.get_data(2), stream.get_data(3), stream.get_data(1)[0]]
	if sent != [OK, [OK, PackedByteArray([1, 2])], [OK, PackedByteArray([3, 4, 5])], ERR_FILE_EOF]:
		print("FAIL: the Odin stream answered %s" % [sent])
		failures += 1
	var packet: LoopPacket = LoopPacket.new()
	var put: Array = [packet.put_packet([6, 7, 8]), packet.get_packet(), packet.get_packet_error()]
	if put != [OK, PackedByteArray([6, 7, 8]), OK]:
		print("FAIL: the Odin packet peer answered %s" % [put])
		failures += 1
	var space: FloorSpace = FloorSpace.new()
	var down: Dictionary = space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(0, 1, 0), Vector3(4, -3, 0)))
	if down.position != Vector3(1, 0, 0) or down.normal != Vector3.UP or down.collider != space or down.shape != 3 or down.face_index != 9:
		print("FAIL: the Odin space's ray hit %s" % [down])
		failures += 1
	if not space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3.UP, Vector3(0, 2, 0))).is_empty():
		print("FAIL: the Odin space's ray hit with nothing below it")
		failures += 1
	space.free()
	_checks_ended += 1
	return failures


func _check_timed_wait() -> int:
	var failures: int = 0
	if _timed.waiting() or Sleeper.state(0) != _timed_from + 1:
		print("FAIL: wait_time(0.02) did not come in %d frames" % _frames)
		failures += 1
	_timed.free()
	return failures


func _add_ticker() -> void:
	_ticker = Ticker.new()
	root.add_child(_ticker)
	if not _ticker.readied:
		print("FAIL: Ticker._ready did not run")
		_failures += 1
	var key: InputEventKey = InputEventKey.new()
	key.keycode = KEY_A
	key.pressed = true
	root.push_input(key)
	if _ticker.last_key != KEY_A:
		print("FAIL: Ticker._input got key %d, not %d" % [_ticker.last_key, KEY_A])
		_failures += 1
