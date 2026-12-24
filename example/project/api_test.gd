extends SceneTree

# The bindings' constants and default arguments (ApiCheck, src/api_check.odin) against this engine's
# own: every one the API dump lists, and every one ClassDB knows. An engine older than the bindings
# may lack some. Then a call that leaves an argument out, for each kind of default value.


func _initialize() -> void:
	var check: ApiCheck = ApiCheck.new()
	var version: Dictionary = Engine.get_version_info()
	var older: bool = Vector2i(version.major, version.minor) < check.version()
	var failures: PackedStringArray = _class_failures(check.class_constants(), older)
	failures.append_array(_builtin_failures(check.builtin_constants(), older))
	failures.append_array(_default_failures(check.default_values(), check.defaults(), older))
	failures.append_array(_call_failures(check.default_calls(), _own_calls()))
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


# Every default value of the bindings against the API dump's text of it, then every one of a class
# method against ClassDB's. `values` is value, text, value, text.
func _default_failures(values: Array, ours: Dictionary, older: bool) -> PackedStringArray:
	var failures: PackedStringArray = []
	for i: int in range(0, values.size(), 2):
		if not _same_default(values[i], str_to_var(values[i + 1])):
			failures.append("default %s is %s in the bindings" % [values[i + 1], var_to_str(values[i])])
	var same: int = 0
	var required: int = 0
	var seen: Dictionary[String, bool] = {}
	for c: String in ClassDB.get_class_list():
		var api: int = ClassDB.class_get_api_type(c)
		if api != ClassDB.API_CORE and api != ClassDB.API_EDITOR:
			continue
		# A class no API dump lists. 4.7 gives it two public methods, resume and is_valid.
		if c == "GDScriptFunctionState":
			continue
		for m: Dictionary in ClassDB.class_get_method_list(c, true):
			# An engine method the API dump leaves out, as LineEdit's _set_text.
			if m.name.begins_with("_"):
				continue
			var first: int = m.args.size() - m.default_args.size()
			for i: int in m.default_args.size():
				var key: String = "%s.%s/%d" % [c, m.name, first + i]
				seen[key] = true
				var row: int = ours.get(key, -2)
				if row == -2:
					failures.append("the bindings do not know the default of %s" % key)
				elif row == -1:
					required += 1
				elif not _same_default(values[row * 2], m.default_args[i]):
					failures.append("%s is %s, the engine's %s" % [key, var_to_str(values[row * 2]), var_to_str(m.default_args[i])])
				else:
					same += 1
	var builtin: int = 0
	var missing: PackedStringArray = []
	for key: String in ours:
		if not ClassDB.class_exists(key.get_slice(".", 0)):
			builtin += 1
		elif not seen.has(key):
			missing.append(key)
	print("api: %d defaults of class methods equal, %d required, %d of builtin methods, %d not in this engine %s" % [same, required, builtin, missing.size(), missing])
	if not older and not missing.is_empty():
		failures.append("defaults this engine lacks: %s" % missing)
	return failures


# Whether the engine reads `ours` as `theirs`. The engine lists a null object as nil, some empty
# StringNames as Strings, a float's default as an int, and one kept as a 32-bit float by that value.
func _same_default(ours: Variant, theirs: Variant) -> bool:
	if ours == null or theirs == null:
		return ours == null and theirs == null
	if typeof(ours) == TYPE_STRING_NAME and typeof(theirs) == TYPE_STRING:
		return String(ours) == theirs
	if typeof(ours) == TYPE_FLOAT and typeof(theirs) in [TYPE_INT, TYPE_FLOAT]:
		return ours == theirs or PackedFloat32Array([ours])[0] == theirs
	return typeof(ours) == typeof(theirs) and ours == theirs


# `found` is the Odin calls' [argument left out, argument passed] by name, `own` GDScript's result of
# the same call with the argument left out.
func _call_failures(found: Dictionary, own: Dictionary) -> PackedStringArray:
	var failures: PackedStringArray = []
	for name: String in own:
		if not found.has(name):
			failures.append("no Odin call for the default %s" % name)
		elif typeof(found[name][0]) != typeof(own[name]) or found[name][0] != own[name] or found[name][1] != own[name]:
			failures.append("default %s: Odin gives %s, passing it %s, GDScript %s" % [name, found[name][0], found[name][1], own[name]])
	var same: int = own.size() - failures.size()
	if found.size() != own.size():
		failures.append("%d Odin calls, %d of GDScript" % [found.size(), own.size()])
	print("api: %d calls with a default argument, each as the call that passes it and as GDScript's" % same)
	return failures


func _own_calls() -> Dictionary:
	var own: Dictionary = {}
	own["String"] = JSON.stringify(Vector2(1, 2))
	var label: Label = Label.new()
	own["StringName"] = label.get_theme_font_size("font_size")
	label.free()
	own["NodePath"] = get_multiplayer()
	var sum: Expression = Expression.new()
	sum.parse("[1 + 2]")
	own["Array"] = sum.execute()
	var query: PhysicsRayQueryParameters2D = PhysicsRayQueryParameters2D.create(Vector2(1, 2), Vector2(3, 4))
	own["TypedArray"] = query.exclude
	own["int"] = query.collision_mask
	own["Dictionary"] = DPITexture.create_from_string('<svg width="4" height="4" xmlns="http://www.w3.org/2000/svg"/>').get_color_map()
	var path: NavigationPathQueryResult2D = NavigationPathQueryResult2D.new()
	var ask: NavigationPathQueryParameters2D = NavigationPathQueryParameters2D.new()
	ask.map = root.find_world_2d().navigation_map
	NavigationServer2D.query_path(ask, path)
	own["Callable"] = path.path
	var block: PackedByteArray = []
	block.resize(16)
	block.fill(7)
	var aes: AESContext = AESContext.new()
	aes.start(AESContext.MODE_ECB_ENCRYPT, block)
	own["PackedByteArray"] = aes.update(block)
	aes.finish()
	own["PackedStringArray"] = sum.parse("6 * 7")
	var tool: SurfaceTool = SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	tool.add_triangle_fan([Vector3.ZERO, Vector3.RIGHT, Vector3.UP])
	own["PackedVectorArrays"] = tool.commit_to_arrays()
	var edit: CodeEdit = CodeEdit.new()
	edit.add_code_completion_option(CodeEdit.KIND_MEMBER, "speed", "speed")
	edit.update_code_completion_options(true)
	own["Object"] = edit.get_code_completion_options()
	edit.free()
	own["Variant nil"] = {}.get(1)
	own["Variant 0"] = RegEx.create_from_string("p(e+)").search("speed").get_string()
	var body: RID = PhysicsServer2D.body_create()
	var joint: RID = PhysicsServer2D.joint_create()
	PhysicsServer2D.joint_make_pin(joint, Vector2.ZERO, body)
	own["RID"] = PhysicsServer2D.joint_get_type(joint)
	PhysicsServer2D.free_rid(joint)
	PhysicsServer2D.free_rid(body)
	_own_value_calls(own)
	return own


func _own_value_calls(own: Dictionary) -> void:
	var curve: Curve2D = Curve2D.new()
	curve.add_point(Vector2(1, 2))
	own["Vector2"] = curve.get_point_in(0)
	var tiles: TileMapPattern = TileMapPattern.new()
	tiles.set_cell(Vector2i.ZERO, 5)
	own["Vector2i"] = tiles.get_cell_atlas_coords(Vector2i.ZERO)
	var node: Node3D = Node3D.new()
	node.look_at_from_position(Vector3(1, 2, 3), Vector3(4, 6, 9))
	own["Vector3"] = node.transform
	node.free()
	own["Color"] = Color(2, -1, 0.5, 3).clamp()
	var text: TextParagraph = TextParagraph.new()
	text.set_dropcap("A", ThemeDB.fallback_font, 32)
	own["Rect2"] = text.get_dropcap_size()
	var body: RID = PhysicsServer2D.body_create()
	var shape: RID = PhysicsServer2D.circle_shape_create()
	PhysicsServer2D.body_add_shape(body, shape)
	own["Transform2D"] = PhysicsServer2D.body_get_shape_transform(body, 0)
	PhysicsServer2D.free_rid(body)
	PhysicsServer2D.free_rid(shape)
	body = PhysicsServer3D.body_create()
	shape = PhysicsServer3D.sphere_shape_create()
	PhysicsServer3D.body_add_shape(body, shape)
	own["Transform3D"] = PhysicsServer3D.body_get_shape_transform(body, 0)
	PhysicsServer3D.free_rid(body)
	PhysicsServer3D.free_rid(shape)
	var star: AStar2D = AStar2D.new()
	star.add_point(1, Vector2.ZERO)
	star.add_point(2, Vector2.RIGHT)
	own["float"] = star.get_point_weight_scale(1)
	star.connect_points(1, 2, false)
	own["bool"] = star.are_points_connected(2, 1)
	own["enum"] = Geometry2D.offset_polyline([Vector2.ZERO, Vector2(10, 0)], 2)
	own["bitfield"] = ThemeDB.fallback_font.get_string_size("one two", HORIZONTAL_ALIGNMENT_FILL, 200)
