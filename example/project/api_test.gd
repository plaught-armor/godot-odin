extends SceneTree

# The bindings' constants (ApiCheck, src/api_check.odin) against this engine's own values: every one
# the API dump lists, and every one ClassDB knows. An engine older than the bindings may lack some.


func _init() -> void:
	var check: ApiCheck = ApiCheck.new()
	var version: Dictionary = Engine.get_version_info()
	var older: bool = Vector2i(version.major, version.minor) < check.version()
	var failures: PackedStringArray = _class_failures(check.class_constants(), older)
	failures.append_array(_builtin_failures(check.builtin_constants(), older))
	for line: String in failures:
		print("api: FAIL ", line)
	print("api: ", "PASS" if failures.is_empty() else "FAIL")
	quit(0 if failures.is_empty() else 1)


func _class_failures(ours: Dictionary, older: bool) -> PackedStringArray:
	var failures: PackedStringArray = []
	var same: int = 0
	var seen: Dictionary[String, bool] = {}
	for c: String in ClassDB.get_class_list():
		var api: int = ClassDB.class_get_api_type(c)
		if api != ClassDB.API_CORE and api != ClassDB.API_EDITOR:
			continue
		for n: String in ClassDB.class_get_integer_constant_list(c, true):
			if not ClassDB.class_get_integer_constant_enum(c, n, true).is_empty():
				continue
			var key: String = c + "." + n
			seen[key] = true
			var value: int = ClassDB.class_get_integer_constant(c, n)
			if not ours.has(key):
				failures.append("%s is not in the bindings" % key)
			elif ours[key] != value:
				failures.append("%s is %d, the engine's %d" % [key, ours[key], value])
			else:
				same += 1
	var missing: PackedStringArray = []
	for key: String in ours:
		if not seen.has(key):
			missing.append(key)
	print("api: %d class constants equal, %d not in this engine %s" % [same, missing.size(), missing])
	if not older and not missing.is_empty():
		failures.append("class constants this engine lacks: %s" % missing)
	return failures


func _builtin_failures(found: Dictionary, older: bool) -> PackedStringArray:
	var failures: PackedStringArray = found.wrong
	var missing: PackedStringArray = found.missing
	print("api: %d builtin constants equal, %d not in this engine %s" % [found.same, missing.size(), missing])
	if not older and not missing.is_empty():
		failures.append("builtin constants this engine lacks: %s" % missing)
	return failures
