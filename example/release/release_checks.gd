# The checks of test.gd that compare the bindings' own builtin procs with the engine's, in the game
# exported in release: the engine and the library both run code there that no debug run has. Its two
# arguments are a part and the number of parts, so that example/build.sh can run the parts at once.
class_name ReleaseChecks
extends "res://test.gd"

# These read counters that only a library built with -debug keeps.
const DEBUG_ONLY: Array[String] = ["_check_array_copies_counted", "_check_dict_copies_counted"]


func _initialize() -> void:
	OS.add_logger(_gate)
	var args: PackedStringArray = OS.get_cmdline_user_args()
	var part: int = args[0].to_int()
	var parts: int = args[1].to_int()
	var found: int = 0
	var ran: int = 0
	for m: Dictionary in (get_script() as Script).get_script_method_list():
		var method: String = m.name
		if not method.begins_with("_check_") or method in DEBUG_ONLY or m.args.size() != 1 or m.args[0].class_name != &"Bag":
			continue
		found += 1
		if found % parts != part:
			continue
		var start: int = Time.get_ticks_msec()
		var failures: int = call(method, Bag.new())
		print("release check: %s %d in %d ms" % [method, failures, Time.get_ticks_msec() - start])
		_failures += failures
		ran += 1
	OS.remove_logger(_gate)
	_failures += _gate.count()
	print("release checks %d of %d: %s (%d run)" % [part, parts, "PASS" if _failures == 0 and ran > 0 else "FAIL", ran])
	quit(0 if _failures == 0 and ran > 0 else 1)


# test.gd's own frames check what its _initialize began.
func _process(_delta: float) -> bool:
	return false


func _physics_process(_delta: float) -> bool:
	return false
