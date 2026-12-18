extends SceneTree

# Runs Bag.saveload_check, which saves, loads and damages files in user:// through
# godot/saveload.odin, and counts the loads and saves it expects refused. Each refusal logs one
# engine error: the count seen here must match the count it returns.


class ErrorCounter:
	extends Logger
	var _lock: Mutex = Mutex.new()
	var _count: int = 0

	func _log_error(
		_function: String,
		_file: String,
		_line: int,
		_code: String,
		_rationale: String,
		_editor_notify: bool,
		error_type: int,
		_script_backtraces: Array[ScriptBacktrace],
	) -> void:
		if error_type != ERROR_TYPE_ERROR:
			return
		_lock.lock()
		_count += 1
		_lock.unlock()

	func count() -> int:
		_lock.lock()
		var n: int = _count
		_lock.unlock()
		return n


func _initialize() -> void:
	var counter: ErrorCounter = ErrorCounter.new()
	OS.add_logger(counter)
	var b: Bag = Bag.new()
	var verdict: String = b.saveload_check()
	OS.remove_logger(counter)
	var parts: PackedStringArray = verdict.split(" ")
	if parts[0] != "PASS":
		print("saveload: " + verdict)
	elif int(parts[1]) != counter.count():
		print("saveload: FAIL %s refusals logged %d errors" % [parts[1], counter.count()])
	else:
		print("saveload: PASS %s refusals" % parts[1])
	quit()
