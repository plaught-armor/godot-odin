extends SceneTree

# Loads example/refused, whose class registers the field tags the environment's REFUSED names. A
# refused tag stops the process inside the load, so any line of this script's for a case other than
# `fits` is a failure. `fits` puts a range on every type the inspector reads one on.


func _init() -> void:
	var path: String = ProjectSettings.globalize_path("res://../refused/refused.gdextension")
	var loaded: int = GDExtensionManager.load_extension(path)
	if loaded != GDExtensionManager.LOAD_STATUS_OK:
		print("refused: FAIL load status %d" % loaded)
		quit(1)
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
