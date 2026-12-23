extends SceneTree

# Loads example/refused, whose class registers the field tags the environment's REFUSED names. A
# refused tag stops the process inside the load, so any line of this script's for a case other than
# `fits` and `singletons` is a failure. `fits` puts a range on every type the inspector reads one on.
# `singletons` registers a name that is taken, one that is no identifier and one of its own, and the
# unload may take back only the last.


func _init() -> void:
	var path: String = ProjectSettings.globalize_path("res://../refused/refused.gdextension")
	var loaded: int = GDExtensionManager.load_extension(path)
	if loaded != GDExtensionManager.LOAD_STATUS_OK:
		print("refused: FAIL load status %d" % loaded)
		quit(1)
		return
	if OS.get_environment("REFUSED") == "singletons":
		_check_singletons(path)
		return
	if OS.get_environment("REFUSED") != "fits":
		var f: Dictionary = ClassDB.class_get_property_list("Refused", true).back()
		print("refused: FAIL registered with hint %d \"%s\"" % [f.hint, f.hint_string])
		quit(1)
		return
	var types: Dictionary[int, bool] = { }
	var bad: PackedStringArray = []
	for p: Dictionary in ClassDB.class_get_property_list("Refused", true):
		if p.usage & PROPERTY_USAGE_CATEGORY:
			continue
		types[p.type] = true
		if p.hint != PROPERTY_HINT_RANGE or p.hint_string != "0,9":
			bad.append(p.name)
	var fits: bool = bad.is_empty() and types.size() == 17
	print("refused: PASS fits" if fits else "refused: FAIL %d types, no range on %s" % [types.size(), ", ".join(bad)])
	quit(0 if fits else 1)


func _check_singletons(path: String) -> void:
	var tally: Object = Engine.get_singleton(&"ExampleTally")
	var own: bool = Engine.has_singleton(&"RefusedOwn")
	var unloaded: int = GDExtensionManager.unload_extension(path)
	var left: bool = Engine.has_singleton(&"RefusedOwn")
	var kept: bool = Engine.has_singleton(&"ExampleTally") and Engine.get_singleton(&"ExampleTally") == tally
	var good: bool = own and not left and kept and unloaded == GDExtensionManager.LOAD_STATUS_OK
	print("refused: PASS singletons" if good else "refused: FAIL unload %d, own %s then %s, the other library's kept %s" % [unloaded, own, left, kept])
	quit(0 if good else 1)
