extends SceneTree
# Writes everything the example extension registers with ClassDB, one line per item, to the file
# named after `--`: each class's parent, properties with their type, hint and usage, methods
# with their arguments, defaults, return and flags, signals, enums and constants, and the
# properties an instance adds at run time. example/build.sh compares it with golden/classdb.txt,
# so a change to what a class registers shows as a diff.
#
#   godot --headless --path project -s golden_classdb.gd -- out.txt
#
# Methods, signals and constants are sorted by name, since ClassDB keeps them in hash order.
# Properties keep their order, which the inspector shows. A method's `id` is left out: it is a
# hash that changes with any registration.


func _initialize() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	if args.size() != 1:
		printerr("golden_classdb: give the output file after --")
		quit(2)
		return
	var lines: PackedStringArray = []
	var classes: PackedStringArray = []
	for c: String in ClassDB.get_class_list():
		var api: int = ClassDB.class_get_api_type(c)
		if api == ClassDB.API_EXTENSION or api == ClassDB.API_EDITOR_EXTENSION:
			classes.append(c)
	classes.sort()
	for c: String in classes:
		_dump_class(c, lines)
	var f: FileAccess = FileAccess.open(args[0], FileAccess.WRITE)
	if f == null:
		printerr(
			"golden_classdb: cannot write %s: %s"
			% [args[0], error_string(FileAccess.get_open_error())]
		)
		quit(2)
		return
	f.store_string("\n".join(lines) + "\n")
	f.close()
	quit(0)


func _dump_class(c: String, lines: PackedStringArray) -> void:
	lines.append(
		"class %s : %s%s"
		% [
			c,
			ClassDB.get_parent_class(c),
			"" if ClassDB.can_instantiate(c) else " (not instantiable)",
		]
	)
	for p: Dictionary in ClassDB.class_get_property_list(c, true):
		lines.append("  property " + _prop(p))
		var setter: StringName = ClassDB.class_get_property_setter(c, p.name)
		var getter: StringName = ClassDB.class_get_property_getter(c, p.name)
		if not setter.is_empty() or not getter.is_empty():
			lines.append("    get %s set %s" % [getter, setter])
	for m: Dictionary in _by_name(ClassDB.class_get_method_list(c, true)):
		lines.append("  method " + _method(m))
	for s: Dictionary in _by_name(ClassDB.class_get_signal_list(c, true)):
		lines.append("  signal " + _method(s))
	var enums: PackedStringArray = ClassDB.class_get_enum_list(c, true)
	enums.sort()
	for e: String in enums:
		var values: PackedStringArray = ClassDB.class_get_enum_constants(c, e, true)
		var bits: String = " (bitfield)" if ClassDB.is_class_enum_bitfield(c, e, true) else ""
		lines.append("  enum %s%s: %s" % [e, bits, ", ".join(values)])
	var constants: PackedStringArray = ClassDB.class_get_integer_constant_list(c, true)
	constants.sort()
	for k: String in constants:
		lines.append("  constant %s = %d" % [k, ClassDB.class_get_integer_constant(c, k)])
	if ClassDB.can_instantiate(c):
		_dump_instance(c, lines)


func _by_name(list: Array[Dictionary]) -> Array[Dictionary]:
	list.sort_custom(
		func(a: Dictionary, b: Dictionary) -> bool:
			return String(a.name) < String(b.name),
	)
	return list


# The properties an instance lists beyond those ClassDB holds for its class and its ancestry:
# the ones `_get_property_list` adds, after `_validate_property` had its say. What an instance
# of the nearest engine ancestor lists (`script`, the category of each class) is the engine's
# and left out, so a new engine adds no lines.
func _dump_instance(c: String, lines: PackedStringArray) -> void:
	var known: Dictionary[StringName, bool] = { }
	for p: Dictionary in ClassDB.class_get_property_list(c):
		known[StringName(p.name)] = true
	var native: String = c
	while ClassDB.class_get_api_type(native) in [
		ClassDB.API_EXTENSION,
		ClassDB.API_EDITOR_EXTENSION,
	]:
		known[StringName(native)] = true
		native = ClassDB.get_parent_class(native)
	var base: Object = ClassDB.instantiate(native)
	for p: Dictionary in base.get_property_list():
		known[StringName(p.name)] = true
	if not (base is RefCounted):
		base.free()
	var o: Object = ClassDB.instantiate(c)
	for p: Dictionary in o.get_property_list():
		if not known.has(StringName(p.name)):
			lines.append("  instance property " + _prop(p))
	if not (o is RefCounted):
		o.free()


func _type(p: Dictionary) -> String:
	var s: String = type_string(p.type)
	var class_text: String = p.class_name
	if not class_text.is_empty():
		s += " class=%s" % class_text
	var hint_text: String = p.hint_string
	if p.hint != PROPERTY_HINT_NONE or not hint_text.is_empty():
		s += " hint=%d \"%s\"" % [p.hint, hint_text.c_escape()]
	return s + " usage=%d" % p.usage


func _prop(p: Dictionary) -> String:
	return "%s: %s" % [p.name, _type(p)]


func _method(m: Dictionary) -> String:
	var args: PackedStringArray = []
	for a: Dictionary in m.args:
		args.append(_prop(a))
	var s: String = "%s(%s)" % [m.name, ", ".join(args)]
	if m.has("default_args") and not m.default_args.is_empty():
		s += " defaults=%s" % var_to_str(m.default_args)
	if m.has("return"):
		s += " -> " + _type(m["return"])
	if m.has("flags"):
		s += " flags=%d" % m.flags
	return s
