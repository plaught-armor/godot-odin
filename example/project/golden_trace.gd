extends SceneTree
# Calls every method the example extension registers, with arguments made from each parameter's
# registered type, and sets and reads back every property, then writes each result, one line per
# call, to the file named after `--`. example/build.sh compares it with golden/trace.txt, so a
# change in what any method returns, or in the errors it logs, shows as a diff. A method added
# to the example is covered without editing this script; its line shows up in the diff.
#
#   godot --headless --path project -s golden_trace.gd -- out.txt
#
# Objects print as their class, never their id, and Callables print what calling them returns,
# so the trace is the same on every run.
#
#   godot --headless --path project -s golden_trace.gd -- --growth
#
# With --growth it writes no file: it runs the whole pass GROWTH_WARM times to fill the caches,
# then GROWTH_PASSES more, and fails when the live object, resource or node count changes, or the
# engine's static memory grows, between the end of the warm passes and the end of the rest. It
# sees what the engine allocates (Strings, arrays, Variants, objects), not the Odin heap. A
# method that leaks on each call shows here, even when the leak is gone by exit.

# Methods left out, as "Class.method", with why.
const SKIP: Dictionary[String, String] = {
	"Bag.misuse_task": "stops the debug build on purpose; task_guard_test.gd runs it",
	"Bag.misuse_bounds": "stops the debug build on purpose; bounds_test.gd runs it",
	"Bag.misuse_bounds_contextless": "stops the debug build on purpose; bounds_test.gd runs it",
	"Bag.misuse_panic": "stops the debug build on purpose; crash_test.gd runs it",
	"Bag.misuse_odin_parent": "logs a refusal on purpose; parent_test.gd runs it",
	"Bag.misuse_null": "stops the build on purpose; crash_test.gd runs it",
	"Bag.misuse_overflow": "stops the build on purpose; crash_test.gd runs it",
	"Bag.misuse_overrun": "stops the build on purpose; crash_test.gd runs it",
	"Bag.misuse_heap": "stops the build on purpose; crash_test.gd runs it",
	"WalkMath.co_call": "takes a script to call; test.gd checks it",
	"Bag.lib_path": "the absolute path of the build",
	"Bag.scene_paths": "needs the scenepaths scenes; test.gd runs it",
	"Bag.scene_paths_broken": "logs errors on purpose; test.gd runs it",
	"Bag.defer": "runs after this script quits",
	"Bag.saveload_check": "logs 1500 errors on purpose and writes user:// files; saveload_test.gd runs it",
	"Bag.netsync_check": "opens UDP sockets on 127.0.0.1 and runs for seconds; netsync_test.gd runs it",
	"Bag.parallel_sum": "worker threads; test.gd checks it",
	"Bag.parallel_visits": "worker threads; test.gd checks it",
	"Bag.nested_visits": "worker threads; test.gd checks it",
	"Bag.nested_buried": "worker threads; test.gd checks it",
	"Bag.nested_depth": "worker threads; test.gd checks it",
	"Bag.wait_older": "logs an error on purpose; test.gd checks it",
	"Bag.misuse_tasks": "stops the build on purpose; crash_test.gd runs it",
	"Bag.replaced_array_picks": "draws from the global generator, which the engine seeds at random; test.gd checks it",
	"Bag.physics_mismatches": "needs the scene's physics spaces; test.gd checks it",
	"Bag.areas_place": "needs the scene's physics spaces and steps; test.gd checks it",
	"Bag.areas_move": "pairs with areas_place; test.gd checks it",
	"Bag.areas_done": "pairs with areas_place; test.gd checks it",
	"Bag.paths_place": "needs the maps to sync over physics ticks; test.gd checks it",
	"Bag.paths_done": "pairs with paths_place; test.gd checks it",
	"Bag.agents_place": "needs the server to step its agents over physics ticks; test.gd checks it",
	"Bag.agents_done": "pairs with agents_place; test.gd checks it",
	"Bag.joints_place": "needs the space to step its bodies over physics ticks; test.gd checks it",
	"Bag.joints_done": "pairs with joints_place; test.gd checks it",
	"Bag.joints_place_2d": "needs the 2D space to step its bodies over physics ticks; test.gd checks it",
	"Bag.joints_done_2d": "pairs with joints_place_2d; test.gd checks it",
	"Bag.skeleton_mismatches": "needs a Skeleton3D with bones in the tree; test.gd checks it",
	"Bag.skeleton_mismatches_2d": "needs a Skeleton2D with bones in the tree; test.gd checks it",
	"Bag.server_skeleton_mismatches": "needs a real renderer, which keeps skeleton data; skeleton_render_test.gd checks it",
	"Bag.worker_temp_freed": "worker threads; test.gd checks it",
	"Bag.multimesh_fill": "needs a multimesh; test.gd checks it",
	"Bag.multimesh_move": "asserts without a filled batch; test.gd checks it",
	"Bag.multimesh_done": "pairs with multimesh_fill; test.gd checks it",
	"Bag.canvas_place": "needs a canvas and a renderer; canvas_render_test.gd checks it",
	"Bag.canvas_done": "pairs with canvas_place; canvas_render_test.gd checks it",
	"Bag.light_place": "needs a renderer to see the lights; light_render_test.gd checks it",
	"Bag.light_done": "pairs with light_place; light_render_test.gd checks it",
	"Bag.canvas_light_place": "needs a renderer to see the lights; canvas_light_render_test.gd checks it",
	"Bag.canvas_light_done": "pairs with canvas_light_place; canvas_light_render_test.gd checks it",
	"Bag.canvas_occluder_place": "needs a renderer to see the shadows; canvas_occluder_render_test.gd checks it",
	"Bag.canvas_occluder_done": "pairs with canvas_occluder_place; canvas_occluder_render_test.gd checks it",
	"Bag.light_kinds_place": "needs a renderer to see the lights; light_kinds_render_test.gd checks it",
	"Bag.light_kinds_done": "pairs with light_kinds_place; light_kinds_render_test.gd checks it",
	"Bag.area_light_place": "needs a renderer to see the lights; area_light_render_test.gd checks it",
	"Bag.area_light_done": "pairs with area_light_place; area_light_render_test.gd checks it",
	"Bag.light_looks_place": "needs a renderer to see the lights; light_looks_render_test.gd checks it",
	"Bag.light_looks_done": "pairs with light_looks_place; light_looks_render_test.gd checks it",
	"Bag.light_shadows_place": "needs a renderer to see the shadows; light_shadows_render_test.gd checks it",
	"Bag.light_shadows_done": "pairs with light_shadows_place; light_shadows_render_test.gd checks it",
	"Bag.light_gi_place": "needs SDFGI to see the bounce; light_gi_render_test.gd checks it",
	"Bag.light_gi_dim": "turns down a light light_gi_place made; light_gi_render_test.gd checks it",
	"Bag.light_gi_done": "pairs with light_gi_place; light_gi_render_test.gd checks it",
	"Bag.lightmap_place": "needs a renderer to read the lightmaps; lightmap_render_test.gd checks it",
	"Bag.lightmap_done": "pairs with lightmap_place; lightmap_render_test.gd checks it",
	"Bag.lightmap_probe_place": "needs a renderer to see the probes' light; lightmap_probe_render_test.gd checks it",
	"Bag.lightmap_probe_done": "pairs with lightmap_probe_place; lightmap_probe_render_test.gd checks it",
	"Bag.visibility_notifier_place": "needs a renderer to cull the notifiers; visibility_notifier_render_test.gd checks it",
	"Bag.visibility_notifier_hide": "pairs with visibility_notifier_place; visibility_notifier_render_test.gd checks it",
	"Bag.visibility_notifier_counts": "pairs with visibility_notifier_place; visibility_notifier_render_test.gd checks it",
	"Bag.visibility_notifier_done": "pairs with visibility_notifier_place; visibility_notifier_render_test.gd checks it",
	"Bag.canvas_notifier_place": "needs a renderer to cull the notifiers; canvas_notifier_render_test.gd checks it",
	"Bag.canvas_notifier_hide": "pairs with canvas_notifier_place; canvas_notifier_render_test.gd checks it",
	"Bag.canvas_notifier_done": "pairs with canvas_notifier_place; canvas_notifier_render_test.gd checks it",
	"Bag.camera_place": "needs a renderer to draw through the cameras; camera_render_test.gd checks it",
	"Bag.camera_done": "pairs with camera_place; camera_render_test.gd checks it",
	"Bag.decal_place": "needs a renderer to draw the decals; decal_render_test.gd checks it",
	"Bag.decal_done": "pairs with decal_place; decal_render_test.gd checks it",
	"Bag.reflection_probe_place": "needs a renderer to draw the probes; reflection_probe_render_test.gd checks it",
	"Bag.reflection_probe_done": "pairs with reflection_probe_place; reflection_probe_render_test.gd checks it",
	"Bag.fog_volume_place": "needs Forward+ volumetric fog to draw the volumes; fog_volume_render_test.gd checks it",
	"Bag.fog_volume_done": "pairs with fog_volume_place; fog_volume_render_test.gd checks it",
	"Bag.occluder_place": "needs a renderer to cull behind the occluders; occluder_render_test.gd checks it",
	"Bag.occluder_done": "pairs with occluder_place; occluder_render_test.gd checks it",
	"Bag.voxel_gi_place": "needs a renderer to see the bounced light; voxel_gi_render_test.gd checks it",
	"Bag.voxel_gi_done": "pairs with voxel_gi_place; voxel_gi_render_test.gd checks it",
	"Bag.particles_place": "needs a renderer to see the particles; particles_render_test.gd checks it",
	"Bag.particles_stop": "pairs with particles_place; particles_render_test.gd checks it",
	"Bag.particles_done": "pairs with particles_place; particles_render_test.gd checks it",
	"Bag.canvas_particles_place": "needs a renderer to see the particles; canvas_particles_render_test.gd checks it",
	"Bag.canvas_particles_stop": "pairs with canvas_particles_place; canvas_particles_render_test.gd checks it",
	"Bag.canvas_particles_done": "pairs with canvas_particles_place; canvas_particles_render_test.gd checks it",
	"Bag.particle_colliders_place": "needs a renderer to see the particles; particle_colliders_render_test.gd checks it",
	"Bag.particle_colliders_shift": "pairs with particle_colliders_place; particle_colliders_render_test.gd checks it",
	"Bag.particle_colliders_done": "pairs with particle_colliders_place; particle_colliders_render_test.gd checks it",
	"Bag.particle_height_fields_place": "needs a renderer to see the particles; particle_height_fields_render_test.gd checks it",
	"Bag.particle_height_fields_shift": "pairs with particle_height_fields_place; particle_height_fields_render_test.gd checks it",
	"Bag.particle_height_fields_done": "pairs with particle_height_fields_place; particle_height_fields_render_test.gd checks it",
	"Bag.particle_fields_place": "needs a renderer to see the particles; particle_fields_render_test.gd checks it",
	"Bag.particle_fields_swap": "pairs with particle_fields_place; particle_fields_render_test.gd checks it",
	"Bag.particle_fields_done": "pairs with particle_fields_place; particle_fields_render_test.gd checks it",
	"Bag.particle_cycles_place": "needs a renderer to see the particles; particle_cycles_render_test.gd checks it",
	"Bag.particle_cycles_done": "pairs with particle_cycles_place; particle_cycles_render_test.gd checks it",
	"Bag.particle_steps_place": "needs a renderer to see the particles; particle_steps_render_test.gd checks it",
	"Bag.particle_steps_done": "pairs with particle_steps_place; particle_steps_render_test.gd checks it",
	"Bag.particle_orders_place": "needs a renderer to see the particles; particle_orders_render_test.gd checks it",
	"Bag.particle_orders_done": "pairs with particle_orders_place; particle_orders_render_test.gd checks it",
	"Bag.particle_queries_place": "needs a renderer to see the particles; particle_queries_render_test.gd checks it",
	"Bag.particle_queries_process": "pairs with particle_queries_place; particle_queries_render_test.gd checks it",
	"Bag.particle_queries_read": "pairs with particle_queries_place; particle_queries_render_test.gd checks it",
	"Bag.particle_queries_done": "pairs with particle_queries_place; particle_queries_render_test.gd checks it",
	"Bag.particle_attractors_place": "needs a renderer to see the particles; particle_attractors_render_test.gd checks it",
	"Bag.particle_attractors_pull": "pairs with particle_attractors_place; particle_attractors_render_test.gd checks it",
	"Bag.particle_attractors_done": "pairs with particle_attractors_place; particle_attractors_render_test.gd checks it",
	"Bag.particle_timing_place": "needs a renderer to see the particles; particle_timing_render_test.gd checks it",
	"Bag.particle_timing_shift": "pairs with particle_timing_place; particle_timing_render_test.gd checks it",
	"Bag.particle_timing_done": "pairs with particle_timing_place; particle_timing_render_test.gd checks it",
	"Bag.particle_emission_place": "needs a renderer to see the particles; particle_emission_render_test.gd checks it",
	"Bag.particle_emission_move": "pairs with particle_emission_place; particle_emission_render_test.gd checks it",
	"Bag.particle_emission_done": "pairs with particle_emission_place; particle_emission_render_test.gd checks it",
	"Bag.particle_draw_place": "needs a renderer to see the particles; particle_draw_render_test.gd checks it",
	"Bag.particle_draw_change": "pairs with particle_draw_place; particle_draw_render_test.gd checks it",
	"Bag.particle_draw_done": "pairs with particle_draw_place; particle_draw_render_test.gd checks it",
	"Bag.particle_subemit_place": "needs a renderer to see the particles; particle_subemit_render_test.gd checks it",
	"Bag.particle_subemit_fire": "pairs with particle_subemit_place; particle_subemit_render_test.gd checks it",
	"Bag.particle_subemit_done": "pairs with particle_subemit_place; particle_subemit_render_test.gd checks it",
	"ExamplePlugin.*": "an editor class",
	"Sleeper.*": "its waits need signals, frames and the tree; test.gd checks them",
}

const GROWTH_WARM: int = 2
const GROWTH_PASSES: int = 3

# Arguments that differ from the generated ones, as "Class.method": [args].
var overrides: Dictionary[String, Array] = { }

# The node tree Node arguments come from: a Node named Root with a Body (Node3D), an Inner
# (Ticker) and a Ghost under it.
var tree_root: Node

var lines: PackedStringArray = []

# The uncounted objects _object_for made as arguments, freed after each class so a pass leaves none behind.
var made_objects: Array[Object] = []

# The value made for a parameter of each builtin type that needs no context.
var values: Dictionary[int, Variant] = {
	TYPE_NIL: 7,
	TYPE_BOOL: true,
	TYPE_INT: 3,
	TYPE_FLOAT: 1.5,
	TYPE_STRING: "Ab, cd ef",
	TYPE_STRING_NAME: &"jump",
	TYPE_NODE_PATH: ^"Body",
	TYPE_VECTOR2: Vector2(1, 2),
	TYPE_VECTOR2I: Vector2i(1, 2),
	TYPE_VECTOR3: Vector3(1, 2, 3),
	TYPE_VECTOR3I: Vector3i(1, 2, 3),
	TYPE_VECTOR4: Vector4(1, 2, 3, 4),
	TYPE_VECTOR4I: Vector4i(1, 2, 3, 4),
	TYPE_RECT2: Rect2(1, 2, 3, 4),
	TYPE_RECT2I: Rect2i(1, 2, 3, 4),
	TYPE_TRANSFORM2D: Transform2D(0.5, Vector2(2, 3), 0.25, Vector2(1, 2)),
	TYPE_PLANE: Plane(Vector3(0, 1, 0), 2),
	TYPE_QUATERNION: Quaternion(Vector3(0, 1, 0), 0.5),
	TYPE_AABB: AABB(Vector3(1, 2, 3), Vector3(4, 5, 6)),
	TYPE_BASIS: Basis(Vector3(0, 1, 0), 0.5),
	TYPE_TRANSFORM3D: Transform3D(Basis(Vector3(0, 1, 0), 0.5), Vector3(1, 2, 3)),
	TYPE_PROJECTION: Projection.create_perspective(60, 1.5, 0.1, 100),
	TYPE_COLOR: Color(0.25, 0.5, 0.75, 1),
	TYPE_RID: RID(),
	TYPE_PACKED_BYTE_ARRAY: PackedByteArray([1, 2, 250]),
	TYPE_PACKED_INT32_ARRAY: PackedInt32Array([1, -2, 3]),
	TYPE_PACKED_INT64_ARRAY: PackedInt64Array([1, -2, 3]),
	TYPE_PACKED_FLOAT32_ARRAY: PackedFloat32Array([1.5, -2, 3]),
	TYPE_PACKED_FLOAT64_ARRAY: PackedFloat64Array([1.5, -2, 3.25]),
	TYPE_PACKED_STRING_ARRAY: PackedStringArray(["Ab", "c d", "12"]),
	TYPE_PACKED_VECTOR2_ARRAY: PackedVector2Array([Vector2(1, 2), Vector2(3, 4)]),
	TYPE_PACKED_VECTOR3_ARRAY: PackedVector3Array([Vector3(1, 2, 3)]),
	TYPE_PACKED_COLOR_ARRAY: PackedColorArray([Color(0.25, 0.5, 0.75)]),
	TYPE_PACKED_VECTOR4_ARRAY: PackedVector4Array([Vector4(1, 2, 3, 4)]),
}


func _initialize() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	if args.size() != 1:
		printerr("golden_trace: give the output file after --")
		quit(2)
		return
	tree_root = _make_tree()
	overrides = {
		"WalkMath.call_float": [Walker.new(), &"walk", 2.0],
		"WalkMath.speed_of": [Walker.new()],
		"WalkMath.is_walker": [Walker.new()],
		"Bag.find_2d": [tree_root, "Body"],
		"Bag.find_ghost": [tree_root, "Ghost"],
		"Bag.load_kinds": ["res://none.tres"],
		"Bag.load_speed": ["res://none.tres"],
		"Bag.file_sum": ["res://none.txt"],
		# A live object's id, and the Callable hash made from it, change with every object made
		# before it, so the trace passes ones with no object; test.gd checks live ones.
		"Bag.replaced_callables": [Callable(), Signal()],
	}
	var classes: PackedStringArray = _extension_classes()
	if args[0] == "--growth":
		# Each bare AbstractShape or AbstractSheet queues its end-of-frame check, which the engine
		# holds, and the Callable it carries, until the frame ends; the growth passes all run in
		# one frame.
		var grown: PackedStringArray = classes.duplicate()
		grown.erase("AbstractShape")
		grown.erase("AbstractSheet")
		var code: int = _check_growth(grown)
		tree_root.free()
		quit(code)
		return
	_trace_all(classes)
	tree_root.free()
	var f: FileAccess = FileAccess.open(args[0], FileAccess.WRITE)
	if f == null:
		printerr(
			"golden_trace: cannot write %s: %s"
			% [args[0], error_string(FileAccess.get_open_error())]
		)
		quit(2)
		return
	f.store_string("\n".join(lines) + "\n")
	f.close()
	quit(0)


func _extension_classes() -> PackedStringArray:
	var classes: PackedStringArray = []
	for c: String in ClassDB.get_class_list():
		var api: int = ClassDB.class_get_api_type(c)
		if api == ClassDB.API_EXTENSION or api == ClassDB.API_EDITOR_EXTENSION:
			classes.append(c)
	classes.sort()
	return classes


func _trace_all(classes: PackedStringArray) -> void:
	lines = []
	for c: String in classes:
		if SKIP.has(c + ".*"):
			continue
		_trace_class(c)


# Runs the warm passes, then the measured ones, and prints one verdict line. Returns the exit code.
func _check_growth(classes: PackedStringArray) -> int:
	for i: int in GROWTH_WARM:
		_trace_all(classes)
	# The lines are let go before each reading, so both see the same memory. Memory is read after
	# the first counts are made and before the second, so the arrays holding them cancel out.
	lines = []
	var before: PackedInt64Array = _object_counts()
	var memory_before: int = OS.get_static_memory_usage()
	for i: int in GROWTH_PASSES:
		_trace_all(classes)
	lines = []
	var added: int = OS.get_static_memory_usage() - memory_before
	var after: PackedInt64Array = _object_counts()
	var names: PackedStringArray = ["objects", "resources", "nodes", "orphan nodes"]
	for k: int in names.size():
		if after[k] != before[k]:
			print("growth: FAIL %s %d then %d" % [names[k], before[k], after[k]])
			return 1
	# After the warm passes a pass gives back all it takes, so no growth is allowed: one String
	# one method leaks fails it.
	if added > 0:
		print("growth: FAIL static memory grew %d bytes over %d passes" % [added, GROWTH_PASSES])
		return 1
	print("growth: PASS %d passes, %d objects, static memory %+d bytes" % [
		GROWTH_PASSES, after[0], added,
	])
	return 0


# The live object, resource, node and orphan node counts.
func _object_counts() -> PackedInt64Array:
	return PackedInt64Array([
		int(Performance.get_monitor(Performance.OBJECT_COUNT)),
		int(Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT)),
		int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)),
		int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)),
	])


func _make_tree() -> Node:
	var root: Node = Node.new()
	root.name = &"Root"
	var body: Node3D = Node3D.new()
	body.name = &"Body"
	root.add_child(body)
	var inner: Node = ClassDB.instantiate(&"Ticker")
	inner.name = &"Inner"
	root.add_child(inner)
	var ghost: Node = ClassDB.instantiate(&"Ghost")
	ghost.name = &"Ghost"
	root.add_child(ghost)
	return root


func _trace_class(c: String) -> void:
	lines.append("class " + c)
	var o: Object = ClassDB.instantiate(c) if ClassDB.can_instantiate(c) else null
	if o != null:
		# An instance id changes with every object made before it, so it is cut from the text.
		var id_pattern: RegEx = RegEx.create_from_string("#-?\\d+")
		lines.append("  str " + _show(id_pattern.sub(o.to_string(), "#id", true)))
		_trace_properties(c, o)
	var methods: Array[Dictionary] = ClassDB.class_get_method_list(c, true)
	methods.sort_custom(
		func(a: Dictionary, b: Dictionary) -> bool:
			return String(a.name) < String(b.name),
	)
	for m: Dictionary in methods:
		var key: String = "%s.%s" % [c, m.name]
		if SKIP.has(key) or String(m.name).begins_with("_"):
			continue
		var call_args: Array = overrides[key] if overrides.has(key) else _args_for(m.args)
		var got: Variant
		if m.flags & METHOD_FLAG_STATIC:
			got = ClassDB.class_call_static.callv([c, m.name] + call_args)
		elif o != null:
			got = o.callv(m.name, call_args)
		else:
			continue
		lines.append("  %s(%s) = %s" % [m.name, _show_list(call_args), _show(got)])
	if o != null and not (o is RefCounted):
		o.free()
	# Before the objects it was given: a field typed Object reads its object when the instance goes.
	o = null
	for made: Variant in made_objects:
		if is_instance_valid(made):
			made.free()
	made_objects.clear()


# Sets each property ClassDB holds to a made value and reads it back, then reads each property
# an instance adds.
func _trace_properties(c: String, o: Object) -> void:
	var returns: Dictionary[StringName, Dictionary] = { }
	for m: Dictionary in ClassDB.class_get_method_list(c, true):
		returns[m.name] = m.return
	for p: Dictionary in ClassDB.class_get_property_list(c, true):
		if p.usage & PROPERTY_USAGE_CATEGORY or p.usage & PROPERTY_USAGE_GROUP:
			continue
		var before: Variant = o.get(p.name)
		# The getter names a container's element types; the property encodes them for the inspector.
		o.set(p.name, _value_for(returns.get(ClassDB.class_get_property_getter(c, p.name), p)))
		lines.append("  property %s: %s then %s" % [p.name, _show(before), _show(o.get(p.name))])
	for p: Dictionary in o.get_property_list():
		if String(p.name).begins_with("slot_") or String(p.name).begins_with("tint_"):
			lines.append("  instance %s = %s" % [p.name, _show(o.get(p.name))])


func _args_for(params: Array) -> Array:
	var out: Array = []
	for p: Dictionary in params:
		out.append(_value_for(p))
	return out


# A value of the parameter's registered type: small, with no two elements alike, so a result
# shows which input it came from.
func _value_for(p: Dictionary) -> Variant:
	var t: int = p.type
	if t == TYPE_CALLABLE:
		return _echo
	if t == TYPE_SIGNAL:
		return Signal(tree_root, &"renamed")
	if t == TYPE_OBJECT:
		return _object_for(p.class_name)
	if t == TYPE_DICTIONARY:
		return _dict_for(p.hint, p.hint_string)
	if t == TYPE_ARRAY:
		return _array_for(p.hint, p.hint_string)
	return values.get(t)


func _echo(x: Variant = 2.0) -> Variant:
	return x


func _object_for(class_text: String) -> Object:
	if class_text.is_empty():
		return null
	if class_text == "Node":
		return tree_root
	if class_text == "Image":
		return Image.create_empty(2, 2, false, Image.FORMAT_RGBA8)
	if ClassDB.class_exists(class_text) and ClassDB.can_instantiate(class_text):
		var o: Object = ClassDB.instantiate(class_text)
		if o is Node:
			tree_root.add_child(o)
		if not (o is RefCounted):
			made_objects.append(o)
		return o
	return null


func _element(type_text: String, i: int) -> Variant:
	match type_text:
		"int":
			return i
		"float":
			return i + 0.5
		"String":
			return "w%d" % i
		"StringName":
			return StringName("w%d" % i)
	return _object_for(type_text)


func _array_for(hint: int, hint_text: String) -> Array:
	if hint != PROPERTY_HINT_ARRAY_TYPE or hint_text.is_empty():
		return [1, 2, 3]
	var a: Array = []
	for i: int in 3:
		a.append(_element(hint_text, i + 1))
	var e: Variant = a[0]
	if e is Object:
		return Array(a, TYPE_OBJECT, StringName(hint_text), null)
	return Array(a, typeof(e), &"", null)


func _dict_for(hint: int, hint_text: String) -> Dictionary:
	if hint != PROPERTY_HINT_DICTIONARY_TYPE or not hint_text.contains(";"):
		return { "a": 1, "b": 2 }
	var kv: PackedStringArray = hint_text.split(";")
	var d: Dictionary = { }
	for i: int in 2:
		d[_element(kv[0], i + 1)] = _element(kv[1], i + 1)
	var k: Variant = d.keys()[0]
	var v: Variant = d.values()[0]
	return Dictionary(d, typeof(k), &"", null, typeof(v), &"", null)


func _show_list(values: Array) -> String:
	var parts: PackedStringArray = []
	for v: Variant in values:
		parts.append(_show(v))
	return ", ".join(parts)


func _show(v: Variant) -> String:
	if v is Object:
		var o: Object = v
		return "<%s>" % o.get_class() if o != null else "null"
	if v is Callable:
		var c: Callable = v
		if not c.is_valid():
			return "Callable(invalid)"
		var call_args: Array = []
		for i: int in c.get_argument_count():
			call_args.append(i + 2)
		return "Callable(%s) -> %s" % [_show_list(call_args), _show(c.callv(call_args))]
	if v is Array:
		var a: Array = v
		var head: String = "Array"
		if a.is_typed():
			head += "[%s]" % (
				a.get_typed_class_name()
				if a.get_typed_builtin() == TYPE_OBJECT
				else type_string(a.get_typed_builtin())
			)
		return "%s(%s)" % [head, _show_list(a)]
	if v is Dictionary:
		var d: Dictionary = v
		var parts: PackedStringArray = []
		for k: Variant in d:
			parts.append("%s: %s" % [_show(k), _show(d[k])])
		return "{%s}" % ", ".join(parts)
	return var_to_str(v)
