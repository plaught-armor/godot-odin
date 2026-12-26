// The class hooks beyond fields and methods: dynamic properties, revert values, property
// validation, `_to_string`, a virtual for scripts to override, flags, a typed Dictionary, an
// engine singleton, a runtime-only class and an editor plugin.
package example

import "../../godot"
import "../../godot/AABB"
import "../../godot/Array"
import "../../godot/BaseButton"
import "../../godot/Basis"
import "../../godot/Callable"
import "../../godot/Color"
import "../../godot/Dictionary"
import "../../godot/FileAccess"
import "../../godot/Image"
import "../../godot/NavigationMesh"
import "../../godot/NavigationPathQueryParameters2D"
import "../../godot/NavigationPathQueryParameters3D"
import "../../godot/NavigationPolygon"
import "../../godot/NavigationServer2D"
import "../../godot/NavigationServer3D"
import "../../godot/Node"
import "../../godot/Node2D"
import "../../godot/NodePath"
import "../../godot/Object"
import "../../godot/PackedByteArray"
import "../../godot/PackedColorArray"
import "../../godot/PackedFloat32Array"
import "../../godot/PackedFloat64Array"
import "../../godot/PackedInt32Array"
import "../../godot/PackedInt64Array"
import "../../godot/PackedStringArray"
import "../../godot/PackedVector2Array"
import "../../godot/PackedVector3Array"
import "../../godot/PackedVector4Array"
import "../../godot/PhysicsDirectSpaceState2D"
import "../../godot/PhysicsDirectSpaceState3D"
import "../../godot/PhysicsRayQueryParameters2D"
import "../../godot/PhysicsRayQueryParameters3D"
import "../../godot/PhysicsServer2D"
import "../../godot/PhysicsServer3D"
import "../../godot/PhysicsShapeQueryParameters2D"
import "../../godot/PhysicsShapeQueryParameters3D"
import "../../godot/Plane"
import "../../godot/Projection"
import "../../godot/Quaternion"
import "../../godot/Rect2"
import "../../godot/Rect2i"
import "../../godot/RenderingServer"
import "../../godot/RID"
import "../../godot/Signal"
import "../../godot/Skeleton2D"
import "../../godot/Skeleton3D"
import "../../godot/String"
import "../../godot/StringName"
import "../../godot/Transform2D"
import "../../godot/Transform3D"
import "../../godot/Vector2"
import "../../godot/Vector2i"
import "../../godot/Vector3"
import "../../godot/Vector3i"
import "../../godot/Vector4"
import "../../godot/Vector4i"
import gde "../../gdextension"
import "base:intrinsics"
import "base:runtime"
import "core:fmt"
import "core:math"
import "core:strings"
import "core:time"

// The flags a Bag can carry; bit_set[Mark] crosses as their bitfield.
Mark :: enum {
	RED,
	GREEN,
	BLUE,
}

// Names with digits and runs of `_`, whose ENUM hint must read as String.capitalize reads them.
Stance :: enum {
	SWING_1,
	ITEM2,
	A2B,
	HOLE__UP,
}

SLOTS :: 4

// A bag of four numbered slots, read and written as the properties `slot_0` to `slot_3`.
Bag :: struct {
	// Flags, a checklist in the inspector.
	marks:  bit_set[Mark],
	// Names to counts.
	counts: godot.Dictionary `dict:"String,int"`,
	// An unsigned byte, which reads back past 127.
	level:  u8,
	// Shown in the inspector only while `show_note` is set.
	note:   i64,
	show_note: bool,
	// An object of its own, made with the bag and released with it.
	box:    godot.RefCounted `godot:"new"`,
	slots:  [SLOTS]i64 `godot:"-"`,
	// A tint, read and written as the indexed properties `tint_r`, `tint_g` and `tint_b`.
	tint:   [3]f64 `godot:"-"`,
}

slot_names: [SLOTS]godot.StringName
note_name: godot.StringName
score_virtual: ^godot.StringName
area_virtual: ^godot.StringName
tally: gde.ObjectPtr
bump_name: godot.StringName

// An Object the extension makes once and gives the engine as the singleton `ExampleTally`.
Tally :: struct {
	calls: i64 `godot:"-"`,
}

// A Node that exists only in a running game: in the editor its instances are placeholders.
Ghost :: struct {
	seen: i64,
}

// The registered Ghost class, for `get_node` to find Ghost structs.
ghost_class: ^godot.Class(Ghost)

// An abstract class, as GDScript's `@abstract` makes one: scripts extend it and give `_area`, and a
// bare instance is an error one frame after it is made.
Abstract_Shape :: struct {
	side: f64,
}

// An abstract Resource, for a threaded load of a saved instance of a script that extends it: the
// loader makes the instance, and checks it, on its own thread.
Abstract_Sheet :: struct {
	pages: i64,
}

// One field per inspector hint the `hint` tag names, under a category, and a field saved but not shown.
Hints :: struct {
	notes:  godot.String `category:"Text" hint:"multiline"`,
	nick:   godot.String `hint:"placeholder:Your name"`,
	secret: godot.String `hint:"password"`,
	image:  godot.String `hint:"file:*.png,*.jpg"`,
	folder: godot.String `hint:"dir"`,
	mood:   i64 `hint:"enum:Calm,Angry"`,
	pick:   godot.String `hint:"enum:Red,Blue"`,
	layers: i64 `hint:"layers_3d_physics"`,
	easing: f64 `hint:"exp_easing:attenuation"`,
	target: godot.NodePath `hint:"node_path:Button"`,
	press:  godot.Callable `hint:"tool_button:Press,Play"`,
	kept:   i64 `godot:"storage"`,
	stance: Stance,
}

// A Node wired before its `_ready`: its children found, a signal connected, a group joined.
Wired :: struct {
	body:    godot.Node3D `onready:"Body"`,
	inner:   ^Ticker `onready:"Inner"`,
	// What was found when NOTIFICATION_READY came: 1 for body, 2 for inner.
	seen:    i64,
	renames: i64,
	pings:   i64,
}

// How many Wired instances `init` and `destroy` have seen, so a test can check each runs once.
wired_inits: i64
wired_destroys: i64

wired_init :: proc(self: ^Wired) {
	wired_inits += 1
}

wired_destroy :: proc(self: ^Wired) {
	wired_destroys += 1
}

// How many Wired instances have been made so far.
wired_made :: proc() -> i64 {
	return wired_inits
}

// How many Wired instances have been freed so far.
wired_gone :: proc() -> i64 {
	return wired_destroys
}

wired_notification :: proc(self: ^Wired, what: i64) {
	if what != godot.Node_NOTIFICATION_READY { return }
	self.seen = wired_found(self)
}

// What the onready fields hold now: 1 for body, 2 for inner.
wired_found :: proc(self: ^Wired) -> i64 {
	return (self.body != nil ? 1 : 0) | (self.inner != nil ? 2 : 0)
}

wired_on_body_renamed :: proc(self: ^Wired) {
	self.renames += 1
}

// An RPC: any peer may send it, unreliable but in order on channel 1, and it runs on the caller
// too. Returns the pings so far.
wired_ping :: proc(self: ^Wired, n: i64) -> i64 {
	self.pings += n
	return self.pings
}

// The RPC configs the node holds, one per RPC method, which `ping` registered.
wired_rpcs :: proc(self: ^Wired) -> godot.Variant {
	return Node.get_node_rpc_config(godot.Node(godot.object_of(self)))
}

// The editor plugin the extension adds to the editor.
ExamplePlugin :: struct {}

register_extras :: proc() {
	for i in 0 ..< SLOTS { slot_names[i] = godot.static_name(fmt.ctprintf("slot_%d", i)) }
	note_name = godot.static_name("note")
	godot.main_loop(loop_startup, loop_shutdown, loop_frame)
	godot.uses_classes("Image", "FileAccess")
	b := godot.class(Bag, "Bag", "RefCounted", nil, godot.Options(Bag){
		get = bag_get,
		set = bag_set,
		property_list = bag_property_list,
		can_revert = bag_can_revert,
		get_revert = bag_get_revert,
		validate = bag_validate,
		to_string = bag_to_string,
	})
	godot.enumerate_flags(b, "Mark", Mark)
	godot.fields(b)
	godot.fields(godot.class(Hints, "Hints", "RefCounted"))
	shape := godot.class(Abstract_Shape, "AbstractShape", "RefCounted", nil, godot.Options(Abstract_Shape){abstract = true})
	godot.fields(shape)
	area_virtual = godot.script_virtual(shape, "_area", proc(self: ^Abstract_Shape) -> f64)
	godot.method(shape, "area", shape_area)
	godot.fields(godot.class(Abstract_Sheet, "AbstractSheet", "Resource", nil, godot.Options(Abstract_Sheet){abstract = true}))
	godot.method(b, "score", bag_score, {"x"})
	godot.method(b, "has_marks", bag_has_marks, {"marks"})
	godot.method(b, "total", bag_total, {"xs"})
	godot.method(b, "doubled", bag_doubled, {"xs"})
	godot.method(b, "squares", bag_squares, {"n"})
	godot.method(b, "colors", bag_colors)
	godot.method(b, "vowels", bag_vowels, {"s"})
	godot.method(b, "second", bag_second, {"xs"})
	godot.method(b, "redden", bag_redden, {"img"})
	godot.method(b, "file_sum", bag_file_sum, {"path"})
	godot.method(b, "shout", bag_shout, {"s"})
	godot.method(b, "parallel_sum", bag_parallel_sum, {"n"})
	godot.method(b, "parallel_visits", bag_parallel_visits, {"count", "chunk"})
	godot.method(b, "nested_visits", bag_nested_visits, {"outer", "single"})
	godot.method(b, "nested_buried", bag_nested_buried, {"threads", "low"})
	godot.method(b, "nested_depth", bag_nested_depth, {"tasks"})
	godot.method(b, "wait_older", bag_wait_older)
	godot.method(b, "misuse_tasks", bag_misuse_tasks)
	godot.method(b, "physics_mismatches", bag_physics_mismatches, {"space_3d", "space_2d"})
	godot.method(b, "ray_mismatches", bag_ray_mismatches, {"space_3d", "space_2d"})
	godot.method(b, "shape_mismatches", bag_shape_mismatches, {"space_3d", "space_2d"})
	godot.method(b, "areas_place", bag_areas_place, {"space_3d", "space_2d"})
	godot.method(b, "areas_move", bag_areas_move)
	godot.method(b, "areas_done", bag_areas_done)
	godot.method(b, "joints_place", bag_joints_place, {"space"})
	godot.method(b, "joints_done", bag_joints_done)
	godot.method(b, "joints_place_2d", bag_joints_place_2d, {"space"})
	godot.method(b, "joints_done_2d", bag_joints_done_2d)
	godot.method(b, "paths_place", bag_paths_place)
	godot.method(b, "paths_done", bag_paths_done)
	godot.method(b, "handle_mismatches", bag_handle_mismatches)
	godot.method(b, "agents_place", bag_agents_place)
	godot.method(b, "agents_done", bag_agents_done)
	godot.method(b, "instance_mismatches", bag_instance_mismatches, {"mesh", "scenario"})
	godot.method(b, "skeleton_mismatches", bag_skeleton_mismatches, {"skeleton"})
	godot.method(b, "skeleton_mismatches_2d", bag_skeleton_mismatches_2d, {"skeleton"})
	godot.method(b, "server_skeleton_mismatches", bag_server_skeleton_mismatches)
	godot.method(b, "worker_temp_freed", bag_worker_temp_freed)
	godot.method(b, "threaded_sum", bag_threaded_sum, {"rounds", "parts", "threaded"})
	godot.method(b, "on_main_thread", bag_on_main_thread)
	godot.method(b, "task_text", bag_task_text, {"x"})
	godot.method(b, "misuse_task", bag_misuse_task)
	godot.method(b, "misuse_bounds", bag_misuse_bounds, {"i"})
	godot.method(b, "misuse_bounds_contextless", bag_misuse_bounds_contextless, {"i"})
	godot.method(b, "misuse_panic", bag_misuse_panic, {"what"})
	godot.method(b, "misuse_null", bag_misuse_null, {"at"})
	godot.method(b, "misuse_overflow", bag_misuse_overflow, {"depth"})
	godot.method(b, "misuse_co_overflow", bag_misuse_co_overflow, {"depth"})
	godot.method(b, "misuse_co_stride", bag_misuse_co_stride, {"depth"})
	godot.method(b, "misuse_overrun", bag_misuse_overrun)
	godot.method(b, "misuse_heap", bag_misuse_heap)
	godot.method(b, "misuse_odin_parent", bag_misuse_odin_parent, {"child", "parent"})
	godot.method(b, "bump_all", bag_bump_all, {"xs"})
	godot.method(b, "range_of", bag_range_of, {"n"})
	godot.method(b, "weighted", bag_weighted, {"d"})
	godot.method(b, "typed_range", bag_typed_range, {"n"})
	godot.method(b, "typed_words", bag_typed_words)
	godot.method(b, "typed_nodes", bag_typed_nodes, {"n"})
	godot.method(b, "typed_bump", bag_typed_bump, {"xs"})
	godot.method(b, "typed_shout", bag_typed_shout, {"xs"})
	godot.method(b, "follow", bag_follow, {"walker"})
	godot.method(b, "following", bag_following, {"walker"})
	godot.method(b, "unfollow", bag_unfollow, {"walker"})
	godot.method(b, "hear", bag_hear, {"speaker"})
	godot.method(b, "watch_button", bag_watch_button, {"button"})
	godot.method(b, "press_button", bag_press_button, {"button", "on"})
	godot.method(b, "named", bag_named, {"s"})
	godot.method(b, "pathed", bag_pathed, {"s"})
	godot.method(b, "find_2d", bag_find_2d, {"root", "path"})
	godot.method(b, "find_ghost", bag_find_ghost, {"root", "path"})
	godot.method(b, "ghost_seen", bag_ghost_seen, {"root"})
	godot.method(b, "scene_paths", bag_scene_paths, {"level", "plus"})
	godot.method(b, "scene_paths_broken", bag_scene_paths_broken, {"level", "hero"})
	godot.method(b, "is_jump", bag_is_jump, {"name"})
	godot.method(b, "texts", bag_texts, {"name", "path"})
	godot.method(b, "say", bag_say, {"n"})
	godot.method(b, "adder", bag_adder, {"n"})
	godot.method(b, "slot_adder", bag_slot_adder, {"slot"})
	godot.method(b, "bumper", bag_bumper)
	godot.method(b, "ticker", bag_ticker)
	godot.method(b, "answers", bag_answers, {"which"})
	godot.method(b, "variant_calls", bag_variant_calls)
	godot.method(b, "defer", bag_defer, {"n"})
	godot.method(b, "proc_total", bag_proc_total)
	godot.method(b, "counter", bag_counter, {"start"})
	godot.method(b, "counter_last", bag_counter_last)
	godot.method(b, "counters_released", bag_counters_released)
	godot.method(b, "loop_startups", bag_loop_startups)
	godot.method(b, "loop_frames", bag_loop_frames)
	godot.method(b, "classes_used", bag_classes_used)
	godot.method(b, "dict_squares", bag_dict_squares, {"n"})
	godot.method(b, "dict_words", bag_dict_words)
	godot.method(b, "dict_loose", bag_dict_loose)
	godot.method(b, "load_kinds", bag_load_kinds, {"path"})
	godot.method(b, "load_speed", bag_load_speed, {"path"})
	godot.method(b, "preloaded", bag_preloaded)
	godot.method(b, "preload_wrong", bag_preload_wrong)
	godot.method(b, "greet", bag_greet, {"name"})
	godot.method(b, "kinds", bag_kinds, {"label"})
	godot.method(b, "describe", bag_describe, {"node", "n"})
	godot.method(b, "text_size", bag_text_size, {"s"})
	godot.method(b, "same_text", bag_same_text, {"a", "b"})
	godot.method(b, "lone_byte_matches", bag_lone_byte_matches)
	godot.method(b, "text_ends", bag_text_ends, {"s", "part"})
	godot.method(b, "which", bag_which, {"s"})
	godot.method(b, "which_name", bag_which_name, {"name"})
	godot.method(b, "replaced_ops", bag_replaced_ops, {"s", "part", "from", "to"})
	godot.method(b, "replaced_strs", bag_replaced_strs, {"s", "part", "with", "allow_empty", "maxsplit"})
	godot.method(b, "formatted", bag_formatted, {"s", "values", "placeholder"})
	godot.method(b, "formatted_name", bag_formatted_name, {"n", "values", "placeholder"})
	godot.method(b, "multibyte", bag_multibyte, {"s", "n", "bytes", "encoding"})
	godot.method(b, "lifetimes", bag_lifetimes, {"s", "n", "unique"})
	godot.method(b, "replaced_matches", bag_replaced_matches, {"s", "n", "other"})
	godot.method(b, "replaced_slices", bag_replaced_slices, {"s", "n", "from", "len"})
	godot.method(b, "replaced_case", bag_replaced_case, {"s", "n"})
	godot.method(b, "replaced_trims", bag_replaced_trims, {"s", "n", "other", "slice", "left", "right"})
	godot.method(b, "replaced_strips", bag_replaced_strips, {"s", "n", "chars"})
	godot.method(b, "replaced_recase", bag_replaced_recase, {"s", "n"})
	godot.method(b, "replaced_file_paths", bag_replaced_file_paths, {"s", "n"})
	godot.method(b, "replaced_naturals", bag_replaced_naturals, {"s", "n", "to"})
	godot.method(b, "replaced_path_join", bag_replaced_path_join, {"s", "n", "path"})
	godot.method(b, "replaced_texts", bag_replaced_texts, {"s", "n", "prefix", "delimiter", "slice"})
	godot.method(b, "replaced_similarity", bag_replaced_similarity, {"s", "n", "text"})
	godot.method(b, "replaced_splits", bag_replaced_splits, {"s", "n", "delimiter", "allow_empty", "maxsplit", "parts"})
	godot.method(b, "replaced_split_floats", bag_replaced_split_floats, {"s", "n", "delimiter", "allow_empty", "maxsplit"})
	godot.method(b, "replaced_pads", bag_replaced_pads, {"s", "n", "min_length", "character", "digits"})
	godot.method(b, "replaced_char_sets", bag_replaced_char_sets, {"s", "n", "keys", "with"})
	godot.method(b, "replaced_edits", bag_replaced_edits, {"s", "n", "count", "position", "what", "chars", "key", "with"})
	godot.method(b, "replaced_name_ops", bag_replaced_name_ops, {"n", "part", "from", "to"})
	godot.method(b, "replaced_numbers", bag_replaced_numbers, {"texts"})
	godot.method(b, "replaced_scalars", bag_replaced_scalars, {"texts"})
	godot.method(b, "replaced_utilities", bag_replaced_utilities, {"xs", "ns"})
	godot.method(b, "variant_utilities", bag_variant_utilities, {"cases"})
	godot.method(b, "replaced_decodes", bag_replaced_decodes, {"bytes"})
	godot.method(b, "replaced_encodes", bag_replaced_encodes, {"bytes", "ints", "floats", "at", "other"})
	godot.method(b, "replaced_var_decodes", bag_replaced_var_decodes, {"bytes", "offsets"})
	godot.method(b, "replaced_var_encodes", bag_replaced_var_encodes, {"bytes", "values", "at", "other"})
	godot.method(b, "replaced_recasts", bag_replaced_recasts, {"bytes"})
	godot.method(b, "replaced_byte_arrays", bag_replaced_byte_arrays, {"i32s", "i64s", "f32s", "f64s", "v2s", "v3s", "colors", "v4s", "strs"})
	godot.method(b, "replaced_moves", bag_replaced_moves, {"ops", "bytes", "i32s", "i64s", "f32s", "f64s", "v2s", "v3s", "colors", "v4s"})
	godot.method(b, "replaced_bswaps", bag_replaced_bswaps, {"bytes", "offset", "count", "other", "other_count"})
	godot.method(b, "replaced_container_flags", bag_replaced_container_flags, {"a", "d"})
	godot.method(b, "replaced_validity", bag_replaced_validity, {"texts"})
	godot.method(b, "replaced_validates", bag_replaced_validates, {"texts"})
	godot.method(b, "replaced_escapes", bag_replaced_escapes, {"texts"})
	godot.method(b, "replaced_uri_decodes", bag_replaced_uri_decodes, {"texts"})
	godot.method(b, "replaced_buffers", bag_replaced_buffers, {"texts"})
	godot.method(b, "replaced_digests", bag_replaced_digests, {"texts"})
	godot.method(b, "replaced_sizes", bag_replaced_sizes, {"sizes"})
	godot.method(b, "replaced_byte_texts", bag_replaced_byte_texts, {"digits"})
	godot.method(b, "replaced_packed_copies", bag_replaced_packed_copies, {"digits", "ranges"})
	godot.method(b, "replaced_packed_edits", bag_replaced_packed_edits, {"digits", "ranges"})
	godot.method(b, "replaced_packed_sorts", bag_replaced_packed_sorts, {"digits"})
	godot.method(b, "replaced_string_sorts", bag_replaced_string_sorts, {"texts"})
	godot.method(b, "replaced_int_texts", bag_replaced_int_texts, {"numbers", "base", "capitalize_hex"})
	godot.method(b, "replaced_chrs", bag_replaced_chrs, {"codes"})
	godot.method(b, "replaced_scientifics", bag_replaced_scientifics, {"numbers"})
	godot.method(b, "replaced_float_texts", bag_replaced_float_texts, {"numbers", "decimals"})
	godot.method(b, "replaced_same_typed", bag_replaced_same_typed, {"a", "b", "d", "e"})
	godot.method(b, "replaced_callables", bag_replaced_callables, {"c", "s"})
	godot.method(b, "replaced_callable_create", bag_replaced_callable_create, {"variant", "method"})
	godot.method(b, "replaced_decompress", bag_replaced_decompress, {"bytes", "size", "mode", "grow"})
	godot.method(b, "decompressed_in_house", bag_decompressed_in_house)
	godot.method(b, "replaced_packed_set", bag_replaced_packed_set, {"arrays", "values", "index", "other"})
	godot.method(b, "replaced_packed_fill", bag_replaced_packed_fill, {"arrays", "values"})
	godot.method(b, "replaced_array_fill", bag_replaced_array_fill, {"a", "value", "reverse"})
	godot.method(b, "replaced_array_moves", bag_replaced_array_moves, {"a", "ops", "values"})
	godot.method(b, "replaced_array_sizes", bag_replaced_array_sizes, {"a", "ops"})
	godot.method(b, "replaced_array_joins", bag_replaced_array_joins, {"a", "others", "ops"})
	godot.method(b, "replaced_array_orders", bag_replaced_array_orders, {"a", "values", "before"})
	godot.method(b, "replaced_array_traits", bag_replaced_array_traits, {"a", "deep_mode"})
	godot.method(b, "storage_capacity", bag_storage_capacity, {"v"})
	godot.method(b, "replaced_packed_duplicate", bag_replaced_packed_duplicate, {"v"})
	godot.method(b, "replaced_paths", bag_replaced_paths, {"texts"})
	godot.method(b, "replaced_path_slices", bag_replaced_path_slices, {"texts", "jobs"})
	godot.method(b, "replaced_path_texts", bag_replaced_path_texts, {"texts"})
	godot.method(b, "path_copies_counted", bag_path_copies_counted, {"texts"})
	godot.method(b, "parsed_paths", bag_parsed_paths, {"texts"})
	godot.method(b, "packed_copies_counted", bag_packed_copies_counted, {"v"})
	godot.method(b, "replaced_packed_from_array", bag_replaced_packed_from_array, {"type", "a"})
	godot.method(b, "replaced_array_from_packed", bag_replaced_array_from_packed, {"p"})
	godot.method(b, "array_copies_counted", bag_array_copies_counted, {"a"})
	godot.method(b, "replaced_array_new", bag_replaced_array_new, {"via_table"})
	godot.method(b, "dict_copies_counted", bag_dict_copies_counted, {"d"})
	godot.method(b, "replaced_dict_new", bag_replaced_dict_new, {"via_table"})
	godot.method(b, "replaced_array_typed", bag_replaced_array_typed, {"base", "type", "class_name", "script"})
	godot.method(b, "replaced_dict_typed", bag_replaced_dict_typed, {"base", "key_type", "key_class_name", "key_script", "value_type", "value_class_name", "value_script"})
	godot.method(b, "multimesh_fill", bag_multimesh_fill, {"multimesh", "is_2d", "colors", "custom", "allocate", "interpolated", "axes", "tints", "visible"})
	godot.method(b, "multimesh_move", bag_multimesh_move, {"origins", "visible", "teleport"})
	godot.method(b, "multimesh_done", bag_multimesh_done)
	godot.method(b, "canvas_place", bag_canvas_place, {"canvas"})
	godot.method(b, "canvas_done", bag_canvas_done)
	godot.method(b, "compute_check", bag_compute_check, {"rd"})
	godot.method(b, "saveload_check", bag_saveload_check)
	godot.method(b, "netsync_check", bag_netsync_check)
	godot.method(b, "light_place", bag_light_place, {"scenario"})
	godot.method(b, "light_done", bag_light_done)
	godot.method(b, "canvas_light_place", bag_canvas_light_place, {"canvas", "texture"})
	godot.method(b, "canvas_light_done", bag_canvas_light_done)
	godot.method(b, "canvas_occluder_place", bag_canvas_occluder_place, {"canvas", "texture"})
	godot.method(b, "canvas_occluder_done", bag_canvas_occluder_done)
	godot.method(b, "light_kinds_place", bag_light_kinds_place, {"spot_scenario", "sun_scenario", "canvas"})
	godot.method(b, "light_kinds_done", bag_light_kinds_done)
	godot.method(b, "area_light_place", bag_area_light_place, {"scenario"})
	godot.method(b, "area_light_done", bag_area_light_done)
	godot.method(b, "light_looks_place", bag_light_looks_place, {"scenario", "sun_scenario"})
	godot.method(b, "light_looks_done", bag_light_looks_done)
	godot.method(b, "light_shadows_place", bag_light_shadows_place, {"scenario", "omni_scenario", "split2_scenario", "split4_scenario", "projector"})
	godot.method(b, "light_shadows_done", bag_light_shadows_done)
	godot.method(b, "light_gi_place", bag_light_gi_place, {"disabled_scenario", "static_scenario", "cascade_scenario"})
	godot.method(b, "light_gi_dim", bag_light_gi_dim)
	godot.method(b, "light_gi_done", bag_light_gi_done)
	godot.method(b, "lightmap_place", bag_lightmap_place, {"scenario", "exposure_scenario", "texture", "full", "half", "layer", "exposed"})
	godot.method(b, "lightmap_done", bag_lightmap_done)
	godot.method(b, "decal_place", bag_decal_place, {"scenario", "dark_scenario", "red", "white", "blue"})
	godot.method(b, "decal_done", bag_decal_done)
	godot.method(b, "reflection_probe_place", bag_reflection_probe_place, {"scenario", "green_scenario", "lit_scenario"})
	godot.method(b, "reflection_probe_done", bag_reflection_probe_done)
	godot.method(b, "fog_volume_place", bag_fog_volume_place, {"scenario", "red", "blue"})
	godot.method(b, "fog_volume_done", bag_fog_volume_done)
	godot.method(b, "occluder_place", bag_occluder_place, {"scenario"})
	godot.method(b, "occluder_done", bag_occluder_done)
	godot.method(b, "voxel_gi_place", bag_voxel_gi_place, {"scenario", "second_scenario", "source"})
	godot.method(b, "voxel_gi_done", bag_voxel_gi_done)
	godot.method(b, "lightmap_probe_place", bag_lightmap_probe_place, {"scenario"})
	godot.method(b, "lightmap_probe_done", bag_lightmap_probe_done)
	godot.method(b, "visibility_notifier_place", bag_visibility_notifier_place, {"scenario"})
	godot.method(b, "visibility_notifier_hide", bag_visibility_notifier_hide)
	godot.method(b, "visibility_notifier_counts", bag_visibility_notifier_counts)
	godot.method(b, "visibility_notifier_done", bag_visibility_notifier_done)
	godot.method(b, "canvas_notifier_place", bag_canvas_notifier_place, {"canvas"})
	godot.method(b, "canvas_notifier_hide", bag_canvas_notifier_hide)
	godot.method(b, "canvas_notifier_done", bag_canvas_notifier_done)
	godot.method(b, "camera_place", bag_camera_place, {"viewports", "env", "attributes"})
	godot.method(b, "camera_done", bag_camera_done)
	godot.method(b, "particles_place", bag_particles_place, {"scenario", "process_material", "mesh"})
	godot.method(b, "particles_stop", bag_particles_stop)
	godot.method(b, "particles_done", bag_particles_done)
	godot.method(b, "canvas_particles_place", bag_canvas_particles_place, {"canvas", "process_material", "mesh"})
	godot.method(b, "canvas_particles_stop", bag_canvas_particles_stop)
	godot.method(b, "canvas_particles_done", bag_canvas_particles_done)
	godot.method(b, "particle_colliders_place", bag_particle_colliders_place, {"scenario", "process_material", "mesh"})
	godot.method(b, "particle_colliders_shift", bag_particle_colliders_shift)
	godot.method(b, "particle_colliders_done", bag_particle_colliders_done)
	godot.method(b, "particle_height_fields_place", bag_particle_height_fields_place, {"scenario", "process_material", "mesh"})
	godot.method(b, "particle_height_fields_shift", bag_particle_height_fields_shift)
	godot.method(b, "particle_height_fields_done", bag_particle_height_fields_done)
	godot.method(b, "particle_fields_place", bag_particle_fields_place, {"scenario", "process_material", "mesh", "first", "second", "vector"})
	godot.method(b, "particle_fields_swap", bag_particle_fields_swap, {"first", "second", "vector"})
	godot.method(b, "particle_fields_done", bag_particle_fields_done)
	godot.method(b, "particle_cycles_place", bag_particle_cycles_place, {"scenario", "process_material", "mesh"})
	godot.method(b, "particle_cycles_done", bag_particle_cycles_done)
	godot.method(b, "particle_steps_place", bag_particle_steps_place, {"scenario", "process_material", "shrinking_material", "mesh"})
	godot.method(b, "particle_steps_done", bag_particle_steps_done)
	godot.method(b, "particle_orders_place", bag_particle_orders_place, {"scenario", "turned_material", "rising_material", "bar", "cube"})
	godot.method(b, "particle_orders_done", bag_particle_orders_done)
	godot.method(b, "particle_queries_place", bag_particle_queries_place, {"scenario", "still_material", "moving_material", "mesh"})
	godot.method(b, "particle_queries_process", bag_particle_queries_process)
	godot.method(b, "particle_queries_read", bag_particle_queries_read)
	godot.method(b, "particle_queries_done", bag_particle_queries_done)
	godot.method(b, "particle_attractors_place", bag_particle_attractors_place, {"scenario", "process_material", "mesh"})
	godot.method(b, "particle_attractors_pull", bag_particle_attractors_pull)
	godot.method(b, "particle_attractors_done", bag_particle_attractors_done)
	godot.method(b, "particle_timing_place", bag_particle_timing_place, {"scenario", "process_material", "mesh"})
	godot.method(b, "particle_timing_shift", bag_particle_timing_shift)
	godot.method(b, "particle_timing_done", bag_particle_timing_done)
	godot.method(b, "particle_emission_place", bag_particle_emission_place, {"scenario", "process_material", "mesh"})
	godot.method(b, "particle_emission_move", bag_particle_emission_move)
	godot.method(b, "particle_emission_done", bag_particle_emission_done)
	godot.method(b, "particle_draw_place", bag_particle_draw_place, {"scenario", "still_material", "moving_material", "box", "tube", "trails"})
	godot.method(b, "particle_draw_change", bag_particle_draw_change, {"big_box", "trails"})
	godot.method(b, "particle_draw_done", bag_particle_draw_done)
	godot.method(b, "particle_subemit_place", bag_particle_subemit_place, {"scenario", "parent_material", "child_material", "still_material", "red_box", "green_box"})
	godot.method(b, "particle_subemit_fire", bag_particle_subemit_fire)
	godot.method(b, "particle_subemit_done", bag_particle_subemit_done)
	godot.method(b, "name_copies_counted", bag_name_copies_counted, {"texts"})
	godot.method(b, "string_copies_counted", bag_string_copies_counted, {"texts"})
	godot.method(b, "variants_counted", bag_variants_counted, {"texts"})
	godot.method(b, "replaced_name_strs", bag_replaced_name_strs, {"n", "part", "with", "allow_empty", "maxsplit"})
	godot.method(b, "replaced_vectors", bag_replaced_vectors, {"a", "b", "c", "d", "n2", "n3", "w", "x", "y", "z"})
	godot.method(b, "replaced_vectorsi", bag_replaced_vectorsi, {"a", "b", "c", "x", "y", "f"})
	godot.method(b, "replaced_colors", bag_replaced_colors, {"a", "b", "c", "x", "n"})
	godot.method(b, "replaced_color_texts", bag_replaced_color_texts, {"a", "s", "d", "x", "h", "sat", "l", "r"})
	godot.method(b, "replaced_bases", bag_replaced_bases, {"a", "b", "v", "w", "x", "n"})
	godot.method(b, "replaced_transforms2d", bag_replaced_transforms2d, {"a", "b", "p", "q", "x", "y"})
	godot.method(b, "replaced_transforms3d", bag_replaced_transforms3d, {"a", "b", "v", "w", "m", "x"})
	godot.method(b, "replaced_quaternions", bag_replaced_quaternions, {"a", "b", "c", "d", "m", "v", "w", "x", "n"})
	godot.method(b, "products_2d", bag_products_2d, {"a", "b", "v", "r", "ps", "x"})
	godot.method(b, "products_3d", bag_products_3d, {"a", "b", "v", "box", "plane", "ps", "x"})
	godot.method(b, "products_turns", bag_products_turns, {"a", "b", "p", "q", "m", "n", "v", "w", "x"})
	godot.method(b, "replaced_planes", bag_replaced_planes, {"a", "b", "c", "v", "w", "u", "x"})
	godot.method(b, "replaced_aabbs", bag_replaced_aabbs, {"a", "b", "p", "v", "w", "x", "n"})
	godot.method(b, "replaced_rect2s", bag_replaced_rect2s, {"a", "b", "c", "v", "w", "x", "n"})
	godot.method(b, "replaced_rect2is", bag_replaced_rect2is, {"a", "b", "v", "w", "n", "m"})
	godot.method(b, "replaced_projections", bag_replaced_projections, {"a", "t", "r", "box", "w", "q", "x", "y", "z", "u", "n", "m", "flip"})
	godot.method(b, "replaced_packed", bag_replaced_packed, {"arrays", "values", "index", "from", "before"})
	godot.method(b, "replaced_array", bag_replaced_array, {"arrays", "values", "index", "from"})
	godot.method(b, "replaced_array_set", bag_replaced_array_set, {"a", "index", "value"})
	godot.method(b, "replaced_array_picks", bag_replaced_array_picks, {"a", "n"})
	godot.method(b, "replaced_dict", bag_replaced_dict, {"dicts", "keys", "key_sets", "default"})
	godot.method(b, "replaced_dict_store", bag_replaced_dict_store, {"d", "keys", "value", "add"})
	godot.method(b, "replaced_dict_traits", bag_replaced_dict_traits, {"d"})
	godot.method(b, "replaced_dict_ops", bag_replaced_dict_ops, {"d", "ops", "keys", "values"})
	godot.method(b, "replaced_dict_copies", bag_replaced_dict_copies, {"d", "other", "overwrite", "deep_mode"})
	godot.method(b, "replaced_dict_rest", bag_replaced_dict_rest, {"d", "s", "other"})
	godot.method(b, "layouts_proven", bag_layouts_proven)
	godot.method(b, "find_text", bag_find_text, {"s", "part", "from"})
	godot.method(b, "has_text", bag_has_text, {"s", "part"})
	godot.method(b, "rfind_text", bag_rfind_text, {"s", "part", "from"})
	godot.method(b, "nocase", bag_nocase, {"s", "part", "from"})
	godot.method(b, "count_text", bag_count_text, {"s", "part", "from", "to"})
	godot.method(b, "replace_text", bag_replace_text, {"s", "part", "with", "nocase"})
	godot.method(b, "split_text", bag_split_text, {"s", "part", "allow_empty", "maxsplit"})
	godot.method(b, "split_lengths", bag_split_lengths, {"s", "part"})
	godot.method(b, "split_strip", bag_split_strip, {"s", "part", "left", "right"})
	godot.method(b, "part_ints", bag_part_ints, {"s", "part"})
	godot.method(b, "part_is", bag_part_is, {"s", "part", "word"})
	godot.method(b, "part_floats", bag_part_floats, {"s", "part"})
	godot.method(b, "int_texts", bag_int_texts, {"numbers", "base", "capitalize_hex"})
	godot.method(b, "float_texts", bag_float_texts, {"numbers", "decimals"})
	godot.method(b, "real_texts", bag_real_texts, {"numbers", "trailing"})
	godot.property_indexed(b, "tint", {"tint_r", "tint_g", "tint_b"}, bag_get_tint, bag_set_tint, .PROPERTY_HINT_RANGE, "0,1")
	godot.method(b, "lib_path", bag_lib_path)
	godot.method(b, "report", bag_report, {"kind"})
	godot.method(b, "variant_ops", bag_variant_ops)
	godot.method(b, "encodings", bag_encodings)
	godot.method(b, "odin_callable", bag_odin_callable, {"c"})
	godot.method(b, "lookup", bag_lookup, {"d", "key"})
	godot.method(b, "tally", bag_tally, {"d", "word"})
	godot.method(b, "put", bag_put, {"d", "key", "value"})
	godot.method(b, "member", bag_member, {"v", "key"})
	godot.property(b, "brightness", bag_get_brightness, bag_set_brightness)
	godot.method(b, "temp_live", bag_temp_live)
	godot.method(b, "count", bag_count)
	score_virtual = godot.script_virtual(b, "_score", proc(self: ^Bag, x: i64) -> i64, {"x"})

	t := godot.class(Tally, "Tally", "Object")
	godot.method(t, "bump", tally_bump)
	bump_name = godot.static_name("bump")
	tally_name := godot.static_name("Tally")
	tally = gde.classdb_construct_object3(&tally_name)
	Object.notification(godot.Object(tally), 0, false)
	godot.register_singleton("ExampleTally", godot.Object(tally))

	ghost_class = godot.class(Ghost, "Ghost", "Node", nil, godot.Options(Ghost){runtime = true})
	godot.fields(ghost_class)
	w := godot.class(Wired, "Wired", "Node", wired_notification, godot.Options(Wired){
		init     = wired_init,
		destroy  = wired_destroy,
		groups   = {"wired"},
		connects = {{from = "Body", signal = "renamed", method = "on_body_renamed"}},
	})
	godot.fields(w)
	godot.method(w, "on_body_renamed", wired_on_body_renamed)
	godot.method(w, "found", wired_found)
	godot.method(w, "ping", wired_ping, {"n"}, rpc = {mode = .ANY_PEER, transfer = .UNRELIABLE_ORDERED, call_local = true, channel = 1})
	godot.method(w, "rpcs", wired_rpcs)
	godot.method(w, "made", wired_made)
	godot.method(w, "gone", wired_gone)
	// Bag methods that take or make Ghosts register after Ghost.
	godot.method(b, "typed_ghosts", bag_typed_ghosts, {"g", "n"})
	godot.method(b, "ghost_total", bag_ghost_total, {"xs"})
	godot.method(b, "key_count", bag_key_count, {"d"})
	godot.method(b, "zeros", bag_zeros, {"n"})
}

unload_extras :: proc() {
	gde.object_destroy(tally)
	unload_waits()
}

register_editor :: proc() {
	p := godot.class(ExamplePlugin, "ExamplePlugin", "EditorPlugin")
	godot.override_editor_plugin_get_plugin_name(p, plugin_name)
	godot.override_node_enter_tree(p, plugin_entered)
	godot.editor_plugin(p)
}

// Logs that the editor took the plugin, which example/build.sh checks for.
plugin_entered :: proc(self: ^ExamplePlugin) {
	godot.print("ExamplePlugin: in the %s", "editor")
}

plugin_name :: proc(self: ^ExamplePlugin) -> godot.String {
	return String.of("Example")
}

slot_of :: proc(name: godot.StringName) -> int {
	for i in 0 ..< SLOTS {
		if godot.same_name(name, slot_names[i]) { return i }
	}
	return -1
}

bag_get :: proc(self: ^Bag, name: godot.StringName) -> (godot.Variant, bool) {
	i := slot_of(name)
	if i < 0 { return {}, false }
	return godot.variant(self.slots[i]), true
}

bag_set :: proc(self: ^Bag, name: godot.StringName, value: ^godot.Variant) -> bool {
	i := slot_of(name)
	if i < 0 { return false }
	self.slots[i] = godot.variant_int(value)
	return true
}

bag_property_list :: proc(self: ^Bag, list: ^[dynamic]godot.Property) {
	for i in 0 ..< SLOTS {
		append(list, godot.Property{name = fmt.tprintf("slot_%d", i), type = .INT})
	}
}

// A slot reverts to 0.
bag_can_revert :: proc(self: ^Bag, name: godot.StringName) -> bool {
	i := slot_of(name)
	return i >= 0 && self.slots[i] != 0
}

bag_get_revert :: proc(self: ^Bag, name: godot.StringName) -> (godot.Variant, bool) {
	if slot_of(name) < 0 { return {}, false }
	return godot.variant(i64(0)), true
}

// Hides `note` from the inspector unless `show_note` is set, and gives it a hint text.
bag_validate :: proc(self: ^Bag, info: ^gde.PropertyInfo) {
	if !godot.same_name((^godot.StringName)(info.name)^, note_name) { return }
	if !self.show_note { info.usage &~= u32(godot.PropertyUsageFlags_PROPERTY_USAGE_EDITOR) }
	godot.set_hint_string(info, "a note")
}

bag_to_string :: proc(self: ^Bag) -> string {
	return fmt.tprintf("Bag(%d, %d, %d, %d)", self.slots[0], self.slots[1], self.slots[2], self.slots[3])
}

// The script's `_score(x)`, or -1 when the script has none.
bag_score :: proc(self: ^Bag, x: i64) -> i64 {
	ret, found := godot.call_script(self, score_virtual, godot.variant(x))
	defer gde.variant_destroy(&ret)
	if !found { return -1 }
	return godot.variant_int(&ret)
}

// The script's `_area()`, or -1 when the script has none.
shape_area :: proc(self: ^Abstract_Shape) -> f64 {
	ret, found := godot.call_script(self, area_virtual)
	defer gde.variant_destroy(&ret)
	if !found { return -1 }
	return godot.variant_float(&ret)
}

// Whether the bag carries every flag in `marks`.
bag_has_marks :: proc(self: ^Bag, marks: bit_set[Mark]) -> bool {
	return marks <= self.marks
}

// The sum of `xs`. An untyped call may pass an Array, which arrives converted.
bag_total :: proc(self: ^Bag, xs: godot.PackedInt64Array) -> i64 {
	xs := xs
	sum: i64
	for x in godot.packed_read(&xs) { sum += x }
	return sum
}

// A copy of `xs` with every element doubled. `xs` is borrowed, so the copy is written, not `xs`.
bag_doubled :: proc(self: ^Bag, xs: godot.PackedInt64Array) -> godot.PackedInt64Array {
	out := PackedInt64Array.new(xs)
	for &x in godot.packed_write(&out) { x *= 2 }
	return out
}

// The squares of 0 to `n - 1`, built in an Odin slice and handed over in one copy.
bag_squares :: proc(self: ^Bag, n: i64) -> godot.PackedInt64Array {
	xs := make([]i64, max(n, 0), context.temp_allocator)
	for &x, i in xs { x = i64(i * i) }
	return godot.packed_of(xs)
}

// The names of the bag's flags.
bag_colors :: proc(self: ^Bag) -> godot.PackedStringArray {
	names := [3]godot.String{String.of("red"), String.of("green"), String.of("blue")}
	defer for &n in names { godot.destroy[.STRING](&n) }
	return godot.packed_of(names[:])
}

// The vowels in `s`, read in place, counting accented ones.
bag_vowels :: proc(self: ^Bag, s: godot.String) -> i64 {
	s := s
	n: i64
	for c in String.read(&s) {
		switch c {
		case 'a', 'e', 'i', 'o', 'u', 'é', 'è', 'à': n += 1
		}
	}
	return n
}

// Element 1 of `xs`, or null when it has none.
bag_second :: proc(self: ^Bag, xs: godot.Array) -> godot.Variant {
	xs := xs
	out: godot.Variant
	if v := Array.at(&xs, 1); v != nil { gde.variant_new_copy(&out, v) }
	return out
}

// Sets the red of every pixel of `img`, an RGBA8 image, to full, written in place. Any other
// format is left alone.
bag_redden :: proc(self: ^Bag, img: godot.Image) {
	if Image.get_format(img) != .FORMAT_RGBA8 { return }
	px := godot.image_write(img)
	for i := 0; i < len(px); i += 4 { px[i] = 255 }
}

// The sum of the bytes of the file at `path`, read 64 at a time; -1 when it cannot be opened.
bag_file_sum :: proc(self: ^Bag, path: godot.String) -> i64 {
	f := FileAccess.open(path, .READ)
	if f == nil { return -1 }
	defer godot.release(f)
	buf: [64]u8
	sum: i64
	for {
		n := godot.file_read(f, buf[:])
		for x in buf[:n] { sum += i64(x) }
		if n < len(buf) { break }
	}
	return sum
}

// `s`, then "!¡", '?' and `s` again, appended in place to one new String.
bag_shout :: proc(self: ^Bag, s: godot.String) -> godot.String {
	out := String.new(s)
	String.append(&out, "!¡")
	String.append(&out, '?')
	String.append(&out, s)
	return out
}

SUM_CHUNK :: 1024

// A sum split into chunks, one per worker call; each call writes only its own part.
Sum_Job :: struct {
	n:     int,
	parts: []i64,
}

// The sum of 0 to `n - 1`, in chunks spread over the engine's worker threads.
bag_parallel_sum :: proc(self: ^Bag, n: i64) -> i64 {
	count := int(max(n, 0))
	job := Sum_Job{n = count, parts = make([]i64, (count + SUM_CHUNK - 1) / SUM_CHUNK, context.temp_allocator)}
	if len(job.parts) == 0 { return 0 }
	godot.wait_group(godot.run_group(sum_chunk, &job, len(job.parts), description = "Bag.parallel_sum"))
	sum: i64
	for p in job.parts { sum += p }
	return sum
}

sum_chunk :: proc(job: ^Sum_Job, i: int) {
	for k in i * SUM_CHUNK ..< min((i + 1) * SUM_CHUNK, job.n) { job.parts[i] += i64(k) }
}

// Each index's visit count, and whether every range came whole: `chunk`-aligned, at most `chunk`
// long. Each call writes only its own range of `seen`, and `bad` only when it finds a fault.
Visit_Job :: struct {
	seen:  []u8,
	chunk: int,
	bad:   bool,
}

// Whether `parallel_for` over `count` items in chunks of `chunk` visits each index once, in whole
// ranges.
bag_parallel_visits :: proc(self: ^Bag, count, chunk: i64) -> bool {
	job := Visit_Job{seen = make([]u8, int(count), context.temp_allocator), chunk = int(chunk)}
	godot.parallel_for(visit_range, &job, int(count), int(chunk), description = "Bag.parallel_visits")
	for v in job.seen { if v != 1 { return false } }
	return !intrinsics.atomic_load(&job.bad)
}

visit_range :: proc(job: ^Visit_Job, begin, end: int) {
	if begin % job.chunk != 0 || end <= begin || end - begin > job.chunk { intrinsics.atomic_store(&job.bad, true) }
	for i in begin ..< end { job.seen[i] += 1 }
}

NEST_MID :: 6
NEST_LEAF :: 8

// Three levels of worker calls: each outer call runs `parallel_for` over NEST_MID items, each of
// which runs it over NEST_LEAF, and every leaf counts its visit.
Nest_Job :: struct {
	seen: []u8,
	bad:  bool,
}

// One call's place in the levels: the leaves below it start at `first`.
Nest_Part :: struct {
	job:   ^Nest_Job,
	first: int,
}

// Whether `parallel_for` on worker threads returns and visits every leaf once, under more outer
// calls than the pool has threads: one group's calls, or, with `single`, tasks of both priorities in
// turn, more of the low ones than the pool gives threads to.
bag_nested_visits :: proc(self: ^Bag, outer: i64, single: bool) -> bool {
	job := Nest_Job{seen = make([]u8, int(outer) * NEST_MID * NEST_LEAF, context.temp_allocator)}
	if single {
		parts := make([]Nest_Part, int(outer), context.temp_allocator)
		ids := make([]i64, int(outer), context.temp_allocator)
		for &p, i in parts {
			p = {&job, i * NEST_MID * NEST_LEAF}
			ids[i] = godot.run_task(nest_outer, &p, i % 2 == 1, "Bag.nested_visits")
		}
		for id in ids { if !godot.wait_task(id) { return false } }
	} else {
		godot.wait_group(godot.run_group(nest_item, &job, int(outer), description = "Bag.nested_visits"))
	}
	for v in job.seen { if v != 1 { return false } }
	return !intrinsics.atomic_load(&job.bad)
}

nest_item :: proc(job: ^Nest_Job, i: int) {
	part := Nest_Part{job, i * NEST_MID * NEST_LEAF}
	nest_outer(&part)
}

nest_outer :: proc(part: ^Nest_Part) {
	// This call's temp memory must outlive the ranges `parallel_for` runs on this thread.
	kept := make([]int, 32, context.temp_allocator)
	for &k in kept { k = part.first }
	godot.parallel_for(nest_mid, part, NEST_MID, 1)
	for k in kept { if k != part.first { intrinsics.atomic_store(&part.job.bad, true) } }
}

nest_mid :: proc(part: ^Nest_Part, begin, end: int) {
	for j in begin ..< end {
		mid := Nest_Part{part.job, part.first + j * NEST_LEAF}
		godot.parallel_for(nest_leaf, &mid, NEST_LEAF, 1)
	}
}

nest_leaf :: proc(part: ^Nest_Part, begin, end: int) {
	scratch := make([]int, 64, context.temp_allocator)
	for &s in scratch { s = -1 }
	time.sleep(10 * time.Microsecond)
	for k in begin ..< end { intrinsics.atomic_add(&part.job.seen[part.first + k], 1) }
}

// The leaves that ran below `bag_nested_depth`'s tasks, and the most of its tasks one thread was in.
Deep_Job :: struct {
	leaves, deepest: int,
}

// How many tasks of `bag_nested_depth` this thread is in, each started by a wait of the one below.
@(thread_local, private = "file")
deep_level: int

// Queues `tasks` tasks that each call `parallel_for`, more than the pool has threads, and returns the
// most of them one thread was in at once: the wait of each may start another. -1 when a leaf is
// missing or ran twice.
bag_nested_depth :: proc(self: ^Bag, tasks: i64) -> i64 {
	job: Deep_Job
	ids := make([]i64, int(tasks), context.temp_allocator)
	for &id, i in ids { id = godot.run_task(deep_task, &job, i % 2 == 1, "Bag.nested_depth") }
	for id in ids { if !godot.wait_task(id) { return -1 } }
	return i64(job.deepest) if job.leaves == len(ids) * NEST_LEAF else -1
}

deep_task :: proc(job: ^Deep_Job) {
	deep_level += 1
	defer deep_level -= 1
	for {
		seen := intrinsics.atomic_load(&job.deepest)
		if deep_level <= seen { break }
		if _, ok := intrinsics.atomic_compare_exchange_strong(&job.deepest, seen, deep_level); ok { break }
	}
	godot.parallel_for(deep_leaf, job, NEST_LEAF, 1)
}

deep_leaf :: proc(job: ^Deep_Job, begin, end: int) {
	time.sleep(time.Microsecond)
	intrinsics.atomic_add(&job.leaves, end - begin)
}

// The counters `bag_nested_buried` steps its tasks by.
Buried_Job :: struct {
	threads, low: int,
	started:      int, // low tasks that run
	queued:       bool, // every high task is queued
	held:         int, // threads with a high task, on a low one or not
	late:         bool, // a step did not come within its time
}

// Whether this thread runs a low-priority task of `bag_nested_buried`, maybe under others.
@(thread_local, private = "file")
low_below: bool

// Whether `parallel_for` returns when no thread is left that would start a low-priority helper. The
// pool has `threads` threads and lets `low` of them run low tasks. That many low tasks each wait in a
// `parallel_for`, and the engine starts a high task on top of each. Once nothing else is queued,
// those high tasks call `parallel_for`. False also when the steps do not happen as described.
bag_nested_buried :: proc(self: ^Bag, threads, low: i64) -> bool {
	job := Buried_Job{threads = int(threads), low = int(low)}
	ids := make([]i64, job.low + job.threads, context.temp_allocator)
	for &id in ids[:job.low] { id = godot.run_task(buried_low, &job) }
	for &id in ids[job.low:] { id = godot.run_task(buried_high, &job, true) }
	intrinsics.atomic_store(&job.queued, true)
	for id in ids { godot.wait_task(id) }
	return !intrinsics.atomic_load(&job.late)
}

buried_low :: proc(job: ^Buried_Job) {
	low_below = true
	defer low_below = false
	intrinsics.atomic_add(&job.started, 1)
	buried_wait(job, &job.started, job.low)
	for !intrinsics.atomic_load(&job.queued) { time.sleep(100 * time.Microsecond) }
	godot.parallel_for(buried_nothing, job, 2, 1, tasks = 2)
}

buried_high :: proc(job: ^Buried_Job) {
	intrinsics.atomic_add(&job.held, 1)
	buried_wait(job, &job.held, job.threads)
	if !low_below { return }
	// The other threads now run what the low tasks wait for, which leaves nothing queued.
	time.sleep(50 * time.Millisecond)
	godot.parallel_for(buried_nothing, job, 2, 1, tasks = 2)
}

buried_nothing :: proc(job: ^Buried_Job, begin, end: int) {}

// Waits until `count` reaches `goal`, for ten seconds at most.
buried_wait :: proc(job: ^Buried_Job, count: ^int, goal: int) {
	for _ in 0 ..< 100_000 {
		if intrinsics.atomic_load(count) >= goal { return }
		time.sleep(100 * time.Microsecond)
	}
	intrinsics.atomic_store(&job.late, true)
}

// Two tasks, the newer of which waits for the older while that one still runs.
Older_Job :: struct {
	older:  i64,
	posted: bool,
	asked:  bool,
	answer: bool,
}

// What `wait_task` answers a task that waits for an older one, which the engine refuses: false,
// with an engine error. The older task runs until then.
bag_wait_older :: proc(self: ^Bag) -> bool {
	job := Older_Job{answer = true}
	job.older = godot.run_task(older_task, &job, true)
	intrinsics.atomic_store(&job.posted, true)
	newer := godot.run_task(newer_task, &job, true)
	godot.wait_task(newer)
	godot.wait_task(job.older)
	return job.answer
}

older_task :: proc(job: ^Older_Job) {
	for !intrinsics.atomic_load(&job.asked) { time.sleep(100 * time.Microsecond) }
}

newer_task :: proc(job: ^Older_Job) {
	for !intrinsics.atomic_load(&job.posted) { time.sleep(100 * time.Microsecond) }
	job.answer = godot.wait_task(job.older)
	intrinsics.atomic_store(&job.asked, true)
}

// Asks for a group on no threads at all, which would never finish.
bag_misuse_tasks :: proc(self: ^Bag) {
	job := Visit_Job{chunk = 1, seen = make([]u8, 4, context.temp_allocator)}
	godot.parallel_for(visit_range, &job, 4, 1, tasks = 0)
}

PHYSICS_BODIES :: 37

RAY_BODIES :: 19

INSTANCES :: 23

// How many instances the bulk instance procs left where the server does not find them, asked of
// the server's own `instances_cull_aabb` in `scenario`: each of INSTANCES instances of `mesh` (a
// unit box's RID), given its own id, is moved to its own spot, and a small box around each spot
// must cull to that instance alone; once all are hidden, no spot may cull to any. 0 when all match.
bag_instance_mismatches :: proc(self: ^Bag, mesh, scenario: godot.RID) -> (bad: i64) {
	rs := RenderingServer.singleton()
	rids: [INSTANCES]godot.RID
	godot.instances_make(mesh, scenario, rids[:])
	defer godot.instances_free(rids[:])
	ts: [INSTANCES]godot.Transform3D
	for &r, i in rids {
		if r == {} { bad += 1 }
		RenderingServer.instance_attach_object_instance_id(rs, r, i64(i + 1))
		// A headless run's mesh storage gives every mesh an empty AABB, which no cull finds.
		RenderingServer.instance_set_custom_aabb(rs, r, {position = {-0.5, -0.5, -0.5}, size = {1, 1, 1}})
		// Far from the origin, where every instance was made, and 10 apart, so no two boxes meet.
		ts[i] = {basis = godot.Basis_IDENTITY, origin = {1000 + 10 * f32(i), -500, 7}}
	}
	godot.instances_set_transforms(rids[:], ts[:])
	// Which ids a 2-unit box around each spot culls to: only that instance's while `shown`, none
	// after the hide.
	check :: proc(rs: godot.RenderingServer, scenario: godot.RID, ts: []godot.Transform3D, shown: bool) -> (bad: i64) {
		for t, i in ts {
			box := godot.AABB{position = t.origin - {1, 1, 1}, size = {2, 2, 2}}
			ids := RenderingServer.instances_cull_aabb(rs, box, scenario)
			defer PackedInt64Array.destroy(&ids)
			got := godot.packed_read(&ids)
			if shown && (len(got) != 1 || got[0] != i64(i + 1)) { bad += 1 }
			if !shown && len(got) != 0 { bad += 1 }
		}
		return
	}
	bad += check(rs, scenario, ts[:], true)
	godot.instances_set_visible(rids[:], false)
	bad += check(rs, scenario, ts[:], false)
	godot.instances_set_visible(rids[:], true)
	bad += check(rs, scenario, ts[:], true)
	return
}

// How many values the bulk physics procs got wrong, checked against the server's own
// `body_set_state`, `body_get_state` and `body_apply_central_impulse` on a twin of each body, in
// `space_3d` and `space_2d`, whichever physics engine the project uses. 0 when all match.
bag_physics_mismatches :: proc(self: ^Bag, space_3d, space_2d: godot.RID) -> i64 {
	return physics_mismatches_3d(space_3d) + physics_mismatches_2d(space_2d)
}

physics_mismatches_3d :: proc(space: godot.RID) -> (bad: i64) {
	N :: PHYSICS_BODIES
	ps := PhysicsServer3D.singleton()
	shape := PhysicsServer3D.sphere_shape_create(ps)
	defer PhysicsServer3D.free_rid(ps, shape)
	radius := godot.variant(f64(0.5))
	PhysicsServer3D.shape_set_data(ps, shape, radius)
	// Ours, then their twins. Each twin sits where its body does; all are freed before the space
	// steps, so the overlaps never reach a contact.
	// Each made where `physics_bodies_make_3d` is to put it, which the server must then say.
	bodies: [2 * N]godot.RID
	places: [2 * N]godot.Transform3D
	for &p, i in places { p = {Basis.from_euler({0, f32(i) * 0.1, 0}, 2), {f32(i), 3, -f32(i)}} }
	godot.physics_bodies_make_3d(space, shape, .BODY_MODE_RIGID, places[:], bodies[:])
	defer godot.physics_bodies_free_3d(bodies[:])
	states: [N]godot.PhysicsDirectBodyState3D
	godot.physics_body_states_3d(bodies[:N], states[:])
	get :: proc(ps: godot.PhysicsServer3D, b: godot.RID, state: godot.PhysicsServer3D_BodyState, $T: typeid) -> T {
		v := PhysicsServer3D.body_get_state(ps, b, state)
		defer gde.variant_destroy(&v)
		return godot.from_variant(T, &v)
	}
	set :: proc(ps: godot.PhysicsServer3D, b: godot.RID, state: godot.PhysicsServer3D_BodyState, x: $T) {
		v := godot.variant(x)
		defer gde.variant_destroy(&v)
		PhysicsServer3D.body_set_state(ps, b, state, v)
	}
	// The server orthonormalizes a rigid body's basis, so the transform comes back near, not equal.
	for b, i in bodies {
		t := get(ps, b, .BODY_STATE_TRANSFORM, godot.Transform3D)
		if !Transform3D.is_equal_approx(&t, places[i]) { bad += 1 }
	}
	ts, got: [N]godot.Transform3D
	vs, impulses, got_v: [N]godot.Vector3
	for i in 0 ..< N {
		f := f32(i)
		ts[i] = {Basis.from_euler({f * 0.3, f * 0.7, -f * 0.2}, 2), {f * 2, -f, f * 0.5}}
		vs[i] = {f * 0.25, -1, 3 - f}
		impulses[i] = {1, f * 0.5, -f}
	}
	godot.physics_set_transforms_3d(states[:], ts[:])
	for i in 0 ..< N { set(ps, bodies[N + i], .BODY_STATE_TRANSFORM, ts[i]) }
	godot.physics_get_transforms_3d(states[:], got[:])
	for i in 0 ..< N {
		theirs := get(ps, bodies[N + i], .BODY_STATE_TRANSFORM, godot.Transform3D)
		if got[i] != theirs || get(ps, bodies[i], .BODY_STATE_TRANSFORM, godot.Transform3D) != theirs { bad += 1 }
	}
	godot.physics_set_linear_velocities_3d(states[:], vs[:])
	for i in 0 ..< N { set(ps, bodies[N + i], .BODY_STATE_LINEAR_VELOCITY, vs[i]) }
	godot.physics_apply_central_impulses_3d(states[:], impulses[:])
	for i in 0 ..< N { PhysicsServer3D.body_apply_central_impulse(ps, bodies[N + i], impulses[i]) }
	godot.physics_get_linear_velocities_3d(states[:], got_v[:])
	for i in 0 ..< N {
		theirs := get(ps, bodies[N + i], .BODY_STATE_LINEAR_VELOCITY, godot.Vector3)
		// The impulse must have changed the velocity, or the check would pass with impulses ignored.
		if got_v[i] != theirs || theirs == vs[i] { bad += 1 }
	}
	spins: [N]godot.Vector3
	for &w, i in spins { w = {f32(i) * 0.5, -1, 0.25} }
	godot.physics_set_angular_velocities_3d(states[:], spins[:])
	for i in 0 ..< N { set(ps, bodies[N + i], .BODY_STATE_ANGULAR_VELOCITY, spins[i]) }
	godot.physics_get_angular_velocities_3d(states[:], got_v[:])
	for i in 0 ..< N {
		theirs := get(ps, bodies[N + i], .BODY_STATE_ANGULAR_VELOCITY, godot.Vector3)
		if got_v[i] != theirs || get(ps, bodies[i], .BODY_STATE_ANGULAR_VELOCITY, godot.Vector3) != theirs { bad += 1 }
	}
	return
}

// Casts two rays per static body, one down onto it and one beside it, through
// `physics_intersect_rays_3d` and `_2d`, and counts each answer that differs from what the engine's
// own Dictionary says through `variant_get_named`, or from where the bodies are.
bag_ray_mismatches :: proc(self: ^Bag, space_3d, space_2d: godot.RID) -> i64 {
	return ray_mismatches_3d(space_3d) + ray_mismatches_2d(space_2d)
}

// The engine's own reading of key `name` of `d`, through Variant's named getter.
@(private = "file")
engine_field :: proc(d: ^godot.Variant, name: cstring, $T: typeid) -> T {
	v, found := godot.variant_get_named(d, godot.static_name(name))
	defer gde.variant_destroy(&v)
	if !found { return {} }
	return godot.from_variant(T, &v)
}

ray_mismatches_3d :: proc(space: godot.RID) -> (bad: i64) {
	N :: RAY_BODIES
	ps := PhysicsServer3D.singleton()
	// A space that is not one, as the trace gives, has no state to cast through.
	state := PhysicsServer3D.space_get_direct_state(ps, space)
	if state == nil { return 1 }
	shape := sphere_shape_3d()
	defer PhysicsServer3D.free_rid(ps, shape)
	at := query_at_3d
	bodies: [N]godot.RID
	query_bodies_3d(space, shape, bodies[:])
	defer for b in bodies { PhysicsServer3D.free_rid(ps, b) }
	from, to: [2 * N]godot.Vector3
	for i in 0 ..< N {
		from[2 * i], to[2 * i] = at(i) + {0, 5, 0}, at(i) - {0, 5, 0}
		from[2 * i + 1], to[2 * i + 1] = at(i) + {2, 5, 0}, at(i) + {2, -5, 0}
	}
	query := godot.construct(godot.PhysicsRayQueryParameters3D)
	defer godot.release(query)
	out: [2 * N]godot.Ray_Hit_3D
	hits := godot.physics_intersect_rays_3d(state, query, from[:], to[:], out[:])
	if hits != N { bad += 1 }
	for h, r in out {
		i := r / 2
		if h.hit != (r % 2 == 0) || (h.hit && (h.collider != bodies[i] || h.collider_id != u64(i + 1))) { bad += 1 }
		PhysicsRayQueryParameters3D.set_from(query, from[r])
		PhysicsRayQueryParameters3D.set_to(query, to[r])
		d := PhysicsDirectSpaceState3D.intersect_ray(state, query)
		v := godot.variant(d)
		Dictionary.destroy(&d)
		defer gde.variant_destroy(&v)
		theirs := godot.Ray_Hit_3D{
			position    = engine_field(&v, "position", godot.Vector3),
			normal      = engine_field(&v, "normal", godot.Vector3),
			collider    = engine_field(&v, "rid", godot.RID),
			collider_id = engine_field(&v, "collider_id", u64),
			shape       = engine_field(&v, "shape", i32),
			face_index  = engine_field(&v, "face_index", i32) if h.hit else -1,
			hit         = h.hit,
		}
		if h != theirs { bad += 1 }
	}
	return
}

ray_mismatches_2d :: proc(space: godot.RID) -> (bad: i64) {
	N :: RAY_BODIES
	ps := PhysicsServer2D.singleton()
	// A space that is not one, as the trace gives, has no state to cast through.
	state := PhysicsServer2D.space_get_direct_state(ps, space)
	if state == nil { return 1 }
	shape := circle_shape_2d()
	defer PhysicsServer2D.free_rid(ps, shape)
	at := query_at_2d
	bodies: [N]godot.RID
	query_bodies_2d(space, shape, bodies[:])
	defer for b in bodies { PhysicsServer2D.free_rid(ps, b) }
	from, to: [2 * N]godot.Vector2
	for i in 0 ..< N {
		from[2 * i], to[2 * i] = at(i) + {0, -5}, at(i) + {0, 5}
		from[2 * i + 1], to[2 * i + 1] = at(i) + {2, -5}, at(i) + {2, 5}
	}
	query := godot.construct(godot.PhysicsRayQueryParameters2D)
	defer godot.release(query)
	out: [2 * N]godot.Ray_Hit_2D
	hits := godot.physics_intersect_rays_2d(state, query, from[:], to[:], out[:])
	if hits != N { bad += 1 }
	for h, r in out {
		i := r / 2
		if h.hit != (r % 2 == 0) || (h.hit && (h.collider != bodies[i] || h.collider_id != u64(i + 1))) { bad += 1 }
		PhysicsRayQueryParameters2D.set_from(query, from[r])
		PhysicsRayQueryParameters2D.set_to(query, to[r])
		d := PhysicsDirectSpaceState2D.intersect_ray(state, query)
		v := godot.variant(d)
		Dictionary.destroy(&d)
		defer gde.variant_destroy(&v)
		theirs := godot.Ray_Hit_2D{
			position    = engine_field(&v, "position", godot.Vector2),
			normal      = engine_field(&v, "normal", godot.Vector2),
			collider    = engine_field(&v, "rid", godot.RID),
			collider_id = engine_field(&v, "collider_id", u64),
			shape       = engine_field(&v, "shape", i32),
			hit         = h.hit,
		}
		if h != theirs { bad += 1 }
	}
	return
}

// A sphere shape of radius 0.5, and its 2D twin, a circle; free with the server's `free_rid`.
@(private = "file")
sphere_shape_3d :: proc() -> godot.RID {
	ps := PhysicsServer3D.singleton()
	shape := PhysicsServer3D.sphere_shape_create(ps)
	radius := godot.variant(f64(0.5))
	PhysicsServer3D.shape_set_data(ps, shape, radius)
	return shape
}

@(private = "file")
circle_shape_2d :: proc() -> godot.RID {
	ps := PhysicsServer2D.singleton()
	shape := PhysicsServer2D.circle_shape_create(ps)
	radius := godot.variant(f64(0.5))
	PhysicsServer2D.shape_set_data(ps, shape, radius)
	return shape
}

// Where static body `i` of the ray and shape query checks stands: far from the bodies of the other
// checks, 4 apart so a query beside one misses its neighbor.
@(private = "file")
query_at_3d :: proc(i: int) -> godot.Vector3 { return {3000 + 4 * f32(i), 700, -9} }

@(private = "file")
query_at_2d :: proc(i: int) -> godot.Vector2 { return {3000 + 4 * f32(i), 700} }

// Fills `bodies`, at most RAY_BODIES of them, with static bodies of `shape` in `space`, body `i` at
// `query_at_3d(i)` with object id `i + 1`. Free with `physics_bodies_free_3d` (or `_2d`).
@(private = "file")
query_bodies_3d :: proc(space, shape: godot.RID, bodies: []godot.RID) {
	ps := PhysicsServer3D.singleton()
	at: [RAY_BODIES]godot.Transform3D
	for &t, i in at[:len(bodies)] { t = {Basis.new(), query_at_3d(i)} }
	godot.physics_bodies_make_3d(space, shape, .BODY_MODE_STATIC, at[:len(bodies)], bodies)
	for b, i in bodies { PhysicsServer3D.body_attach_object_instance_id(ps, b, i64(i + 1)) }
}

@(private = "file")
query_bodies_2d :: proc(space, shape: godot.RID, bodies: []godot.RID) {
	ps := PhysicsServer2D.singleton()
	at: [RAY_BODIES]godot.Transform2D
	for &t, i in at[:len(bodies)] { t = {{1, 0}, {0, 1}, query_at_2d(i)} }
	godot.physics_bodies_make_2d(space, shape, .BODY_MODE_STATIC, at[:len(bodies)], bodies)
	for b, i in bodies { PhysicsServer2D.body_attach_object_instance_id(ps, b, i64(i + 1)) }
}

// Places a sphere (a circle in 2D) of the static bodies' size on each body and beside it, through
// `physics_intersect_shapes_3d` and `_2d`, and sweeps it down onto each and down beside it, through
// `physics_cast_motions_3d` and `_2d`. Counts each answer that differs from the engine's own, read
// through Array's and Variant's getters, or from where the bodies are.
bag_shape_mismatches :: proc(self: ^Bag, space_3d, space_2d: godot.RID) -> i64 {
	return shape_mismatches_3d(space_3d) + shape_mismatches_2d(space_2d)
}

shape_mismatches_3d :: proc(space: godot.RID) -> (bad: i64) {
	N :: RAY_BODIES
	ps := PhysicsServer3D.singleton()
	// A space that is not one, as the trace gives, has no state to query through.
	state := PhysicsServer3D.space_get_direct_state(ps, space)
	if state == nil { return 1 }
	shape := sphere_shape_3d()
	defer PhysicsServer3D.free_rid(ps, shape)
	bodies: [N]godot.RID
	query_bodies_3d(space, shape, bodies[:])
	defer for b in bodies { PhysicsServer3D.free_rid(ps, b) }
	query := godot.construct(godot.PhysicsShapeQueryParameters3D)
	defer godot.release(query)
	PhysicsShapeQueryParameters3D.set_shape_rid(query, shape)
	// Query 2i on body i, 2i + 1 beside it.
	at, from: [2 * N]godot.Transform3D
	motion: [2 * N]godot.Vector3
	for i in 0 ..< 2 * N {
		p := query_at_3d(i / 2) + {2 * f32(i % 2), 0, 0}
		at[i] = {Basis.new(), p}
		from[i] = {Basis.new(), p + {0, 5, 0}}
		motion[i] = {0, -10, 0}
	}
	// Room for two overlaps a query, where one is the most there can be.
	out: [2 * 2 * N]godot.Shape_Hit
	counts: [2 * N]i32
	if godot.physics_intersect_shapes_3d(state, query, at[:], out[:], counts[:]) != N { bad += 1 }
	for q in 0 ..< 2 * N {
		i := q / 2
		h := out[2 * q]
		if counts[q] != i32(1 - q % 2) || (counts[q] == 1 && (h.collider != bodies[i] || h.collider_id != u64(i + 1) || h.shape != 0)) { bad += 1 }
		PhysicsShapeQueryParameters3D.set_transform(query, at[q])
		a := PhysicsDirectSpaceState3D.intersect_shape(state, query, 2)
		defer Array.destroy(&a)
		if Array.size(&a) != i64(counts[q]) { bad += 1; continue }
		if counts[q] == 0 { continue }
		v := Array.get(&a, 0)
		defer gde.variant_destroy(&v)
		theirs := godot.Shape_Hit{
			collider    = engine_field(&v, "rid", godot.RID),
			collider_id = engine_field(&v, "collider_id", u64),
			shape       = engine_field(&v, "shape", i32),
		}
		if h != theirs { bad += 1 }
	}
	casts: [2 * N]godot.Shape_Cast
	godot.physics_cast_motions_3d(state, query, from[:], motion[:], casts[:])
	for c, q in casts {
		// On a body, contact is 4 of the 10 down; beside one, nothing is met.
		if (q % 2 == 0) == (c.safe == 1) || c.safe > c.unsafe { bad += 1 }
		PhysicsShapeQueryParameters3D.set_transform(query, from[q])
		PhysicsShapeQueryParameters3D.set_motion(query, motion[q])
		p := PhysicsDirectSpaceState3D.cast_motion(state, query)
		defer PackedFloat32Array.destroy(&p)
		if PackedFloat32Array.size(&p) != 2 || c != {f32(PackedFloat32Array.get(&p, 0)), f32(PackedFloat32Array.get(&p, 1))} { bad += 1 }
	}
	return
}

shape_mismatches_2d :: proc(space: godot.RID) -> (bad: i64) {
	N :: RAY_BODIES
	ps := PhysicsServer2D.singleton()
	// A space that is not one, as the trace gives, has no state to query through.
	state := PhysicsServer2D.space_get_direct_state(ps, space)
	if state == nil { return 1 }
	shape := circle_shape_2d()
	defer PhysicsServer2D.free_rid(ps, shape)
	bodies: [N]godot.RID
	query_bodies_2d(space, shape, bodies[:])
	defer for b in bodies { PhysicsServer2D.free_rid(ps, b) }
	query := godot.construct(godot.PhysicsShapeQueryParameters2D)
	defer godot.release(query)
	PhysicsShapeQueryParameters2D.set_shape_rid(query, shape)
	at, from: [2 * N]godot.Transform2D
	motion: [2 * N]godot.Vector2
	for i in 0 ..< 2 * N {
		p := query_at_2d(i / 2) + {2 * f32(i % 2), 0}
		at[i] = {{1, 0}, {0, 1}, p}
		from[i] = {{1, 0}, {0, 1}, p + {0, -5}}
		motion[i] = {0, 10}
	}
	out: [2 * 2 * N]godot.Shape_Hit
	counts: [2 * N]i32
	if godot.physics_intersect_shapes_2d(state, query, at[:], out[:], counts[:]) != N { bad += 1 }
	for q in 0 ..< 2 * N {
		i := q / 2
		h := out[2 * q]
		if counts[q] != i32(1 - q % 2) || (counts[q] == 1 && (h.collider != bodies[i] || h.collider_id != u64(i + 1) || h.shape != 0)) { bad += 1 }
		PhysicsShapeQueryParameters2D.set_transform(query, at[q])
		a := PhysicsDirectSpaceState2D.intersect_shape(state, query, 2)
		defer Array.destroy(&a)
		if Array.size(&a) != i64(counts[q]) { bad += 1; continue }
		if counts[q] == 0 { continue }
		v := Array.get(&a, 0)
		defer gde.variant_destroy(&v)
		theirs := godot.Shape_Hit{
			collider    = engine_field(&v, "rid", godot.RID),
			collider_id = engine_field(&v, "collider_id", u64),
			shape       = engine_field(&v, "shape", i32),
		}
		if h != theirs { bad += 1 }
	}
	casts: [2 * N]godot.Shape_Cast
	godot.physics_cast_motions_2d(state, query, from[:], motion[:], casts[:])
	for c, q in casts {
		if (q % 2 == 0) == (c.safe == 1) || c.safe > c.unsafe { bad += 1 }
		PhysicsShapeQueryParameters2D.set_transform(query, from[q])
		PhysicsShapeQueryParameters2D.set_motion(query, motion[q])
		p := PhysicsDirectSpaceState2D.cast_motion(state, query)
		defer PackedFloat32Array.destroy(&p)
		if PackedFloat32Array.size(&p) != 2 || c != {f32(PackedFloat32Array.get(&p, 0)), f32(PackedFloat32Array.get(&p, 1))} { bad += 1 }
	}
	return
}

physics_mismatches_2d :: proc(space: godot.RID) -> (bad: i64) {
	N :: PHYSICS_BODIES
	ps := PhysicsServer2D.singleton()
	shape := PhysicsServer2D.circle_shape_create(ps)
	defer PhysicsServer2D.free_rid(ps, shape)
	radius := godot.variant(f64(0.5))
	PhysicsServer2D.shape_set_data(ps, shape, radius)
	bodies: [2 * N]godot.RID
	places: [2 * N]godot.Transform2D
	for &p, i in places {
		c, s := math.cos(f32(i) * 0.1), math.sin(f32(i) * 0.1)
		p = {{c, s}, {-s, c}, {f32(i), 3}}
	}
	godot.physics_bodies_make_2d(space, shape, .BODY_MODE_RIGID, places[:], bodies[:])
	defer godot.physics_bodies_free_2d(bodies[:])
	states: [N]godot.PhysicsDirectBodyState2D
	godot.physics_body_states_2d(bodies[:N], states[:])
	get :: proc(ps: godot.PhysicsServer2D, b: godot.RID, state: godot.PhysicsServer2D_BodyState, $T: typeid) -> T {
		v := PhysicsServer2D.body_get_state(ps, b, state)
		defer gde.variant_destroy(&v)
		return godot.from_variant(T, &v)
	}
	set :: proc(ps: godot.PhysicsServer2D, b: godot.RID, state: godot.PhysicsServer2D_BodyState, x: $T) {
		v := godot.variant(x)
		defer gde.variant_destroy(&v)
		PhysicsServer2D.body_set_state(ps, b, state, v)
	}
	// The server orthonormalizes a rigid body's basis, so the transform comes back near, not equal.
	for b, i in bodies {
		t := get(ps, b, .BODY_STATE_TRANSFORM, godot.Transform2D)
		if !Transform2D.is_equal_approx(&t, places[i]) { bad += 1 }
	}
	ts, got: [N]godot.Transform2D
	vs, impulses, got_v: [N]godot.Vector2
	for i in 0 ..< N {
		f := f32(i)
		c, s := math.cos(f * 0.4), math.sin(f * 0.4)
		ts[i] = {{c, s}, {-s, c}, {f * 2, -f}}
		vs[i] = {f * 0.25, 3 - f}
		impulses[i] = {1, -f}
	}
	godot.physics_set_transforms_2d(states[:], ts[:])
	for i in 0 ..< N { set(ps, bodies[N + i], .BODY_STATE_TRANSFORM, ts[i]) }
	godot.physics_get_transforms_2d(states[:], got[:])
	for i in 0 ..< N {
		theirs := get(ps, bodies[N + i], .BODY_STATE_TRANSFORM, godot.Transform2D)
		if got[i] != theirs || get(ps, bodies[i], .BODY_STATE_TRANSFORM, godot.Transform2D) != theirs { bad += 1 }
	}
	godot.physics_set_linear_velocities_2d(states[:], vs[:])
	for i in 0 ..< N { set(ps, bodies[N + i], .BODY_STATE_LINEAR_VELOCITY, vs[i]) }
	godot.physics_apply_central_impulses_2d(states[:], impulses[:])
	for i in 0 ..< N { PhysicsServer2D.body_apply_central_impulse(ps, bodies[N + i], impulses[i]) }
	godot.physics_get_linear_velocities_2d(states[:], got_v[:])
	for i in 0 ..< N {
		theirs := get(ps, bodies[N + i], .BODY_STATE_LINEAR_VELOCITY, godot.Vector2)
		if got_v[i] != theirs || theirs == vs[i] { bad += 1 }
	}
	spins, got_w: [N]f32
	for &w, i in spins { w = f32(i) * 0.5 - 3 }
	godot.physics_set_angular_velocities_2d(states[:], spins[:])
	for i in 0 ..< N { set(ps, bodies[N + i], .BODY_STATE_ANGULAR_VELOCITY, f64(spins[i])) }
	godot.physics_get_angular_velocities_2d(states[:], got_w[:])
	for i in 0 ..< N {
		theirs := f32(get(ps, bodies[N + i], .BODY_STATE_ANGULAR_VELOCITY, f64))
		if got_w[i] != theirs || f32(get(ps, bodies[i], .BODY_STATE_ANGULAR_VELOCITY, f64)) != theirs { bad += 1 }
	}
	return
}

// The input and result of one worker task.
Text_Job :: struct {
	x:   i64,
	len: int,
}

// The length of "task <x>", formatted on a worker thread in that thread's temp memory.
bag_task_text :: proc(self: ^Bag, x: i64) -> i64 {
	job := Text_Job{x = x}
	godot.wait_task(godot.run_task(text_task, &job))
	return i64(job.len)
}

text_task :: proc(job: ^Text_Job) {
	job.len = len(fmt.tprintf("task %d", job.x))
}

// Whether worker threads give back the temp memory a task used: one group takes 8 MiB of temp per
// call, twice the default block, then a second group finds every worker's temp arena empty and
// no bigger than one default block.
bag_worker_temp_freed :: proc(self: ^Bag) -> bool {
	CALLS :: 64
	job := Temp_Job{kept = make([]uint, CALLS, context.temp_allocator)}
	godot.wait_group(godot.run_group(take_temp, &job, CALLS))
	godot.wait_group(godot.run_group(check_temp, &job, CALLS))
	for k in job.kept {
		if k > runtime.DEFAULT_ARENA_GROWING_MINIMUM_BLOCK_SIZE { return false }
	}
	return true
}

// Whether the calling thread's record is the main thread's: true only on the engine's main thread,
// which takes the record without the thread-local read, so a worker that got it would say true.
bag_on_main_thread :: proc() -> bool {
	return godot.on_main_thread()
}

// One sum over `parts` runs of `rounds` rounds each, the runs in a WorkerThreadPool group when
// `threaded`, else one after another on this thread: each round makes a Bag and a Tally, sets and
// reads the Bag's fields through the engine, formats its text in temp memory, calls `Tally.bump`,
// then frees both. A threaded sum that differs from the other is a race.
bag_threaded_sum :: proc(rounds, parts: i64, threaded: bool) -> i64 {
	job := Thread_Job{rounds = int(rounds), sums = make([]i64, int(parts), context.temp_allocator)}
	if threaded {
		godot.wait_group(godot.run_group(thread_round, &job, int(parts)))
	} else {
		for i in 0 ..< int(parts) { thread_round(&job, i) }
	}
	sum: i64
	for x in job.sums { sum += x }
	return sum
}

Thread_Job :: struct {
	rounds: int,
	// Per run of `thread_round`: its sum.
	sums:   []i64,
}

thread_round :: proc(job: ^Thread_Job, i: int) {
	sum: i64
	for r in 0 ..< job.rounds {
		b := godot.make_instance(Bag)
		o := godot.object_of(b)
		Object.set(o, godot.intern("level"), godot.variant(i64((i * 31 + r) % 256)))
		Object.set(o, godot.intern("note"), godot.variant(i64(i * 1000 + r)))
		Object.set(o, slot_names[1], godot.variant(i64(r)))
		for name in ([3]godot.StringName{godot.intern("level"), godot.intern("note"), slot_names[1]}) {
			v := Object.get(o, name)
			sum += godot.variant_int(&v)
			gde.variant_destroy(&v)
		}
		sum += i64(len(bag_to_string(b)))
		t := godot.make_instance(Tally)
		v := Object.call(godot.object_of(t), bump_name)
		sum += godot.variant_int(&v)
		gde.variant_destroy(&v)
		gde.object_destroy(gde.ObjectPtr(godot.object_of(t)))
		godot.release(o)
	}
	job.sums[i] = sum
}

Temp_Job :: struct {
	// Per call of `check_temp`: its thread's temp capacity, or max(uint) when bytes stayed in use.
	kept: []uint,
}

take_temp :: proc(job: ^Temp_Job, i: int) {
	buf := make([]u8, 8 << 20, context.temp_allocator)
	buf[len(buf) - 1] = u8(i)
}

check_temp :: proc(job: ^Temp_Job, i: int) {
	// The arena as the call found it: the trampoline's mark is the only one on it.
	a := &(^runtime.Default_Temp_Allocator)(context.temp_allocator.data).arena
	used := a.curr_block.used if a.curr_block != nil else 0
	job.kept[i] = max(uint) if used != 0 else a.total_capacity
}

// Adds 1 to every int element of `xs` in place, which the caller sees, as with `xs[i] += 1` in
// GDScript. False, with `xs` untouched, when it is typed or read-only.
bag_bump_all :: proc(self: ^Bag, xs: godot.Array) -> bool {
	xs := xs
	if Array.size(&xs) == 0 { return true }
	slots := Array.write(&xs)
	if slots == nil { return false }
	for &v in slots {
		if godot.variant_tag(&v) != .INT { continue }
		n := godot.variant_int(&v)
		// An int holds nothing to destroy, so it is overwritten as is.
		godot.variant_into(&v, n + 1)
	}
	return true
}

// The ints 0 to `n - 1` in a new Array, built in an Odin slice and copied over in one resize.
bag_range_of :: proc(self: ^Bag, n: i64) -> godot.Array {
	xs := make([]i64, max(n, 0), context.temp_allocator)
	for &x, i in xs { x = i64(i) }
	return Array.of(xs)
}

// The ints 0 to `n - 1` in a new Array[int].
bag_typed_range :: proc(self: ^Bag, n: i64) -> godot.Array {
	xs := make([]i32, max(n, 0), context.temp_allocator)
	for &x, i in xs { x = i32(i) }
	return Array.typed_of(xs)
}

// ["a", "bc"] as a new Array[String].
bag_typed_words :: proc(self: ^Bag) -> godot.Array {
	words := [2]godot.String{String.of("a"), String.of("bc")}
	defer for &w in words { godot.destroy[.STRING](&w) }
	return Array.typed_of(words[:])
}

// `n` nulls in a new Array[Node].
bag_typed_nodes :: proc(self: ^Bag, n: i64) -> godot.Array {
	xs := make([]godot.Node, max(n, 0), context.temp_allocator)
	return Array.typed_of(xs)
}

// `g`, `n` times, in a new Array[Ghost]: a typed Array of a registered class.
bag_typed_ghosts :: proc(self: ^Bag, g: ^Ghost, n: i64) -> godot.TypedArray(^Ghost) {
	xs := make([]^Ghost, max(n, 0), context.temp_allocator)
	for &x in xs { x = g }
	return Array.typed_of(xs)
}

// How many keys the Dictionary[StringName, int] `d` has.
bag_key_count :: proc(self: ^Bag, d: godot.TypedDictionary(godot.StringName, i64)) -> i64 {
	d := d
	return Dictionary.size(&d.untyped)
}

// `n` zeros as an Array[int].
bag_zeros :: proc(self: ^Bag, n: i64) -> godot.TypedArray(i64) {
	return Array.typed_of(make([]i64, max(n, 0), context.temp_allocator))
}

// The sum of `seen` over the Array[Ghost] `xs`; -1 for any other Array.
bag_ghost_total :: proc(self: ^Bag, xs: godot.Array) -> i64 {
	xs := xs
	if Array.size(&xs) == 0 { return 0 }
	slots := Array.write_typed(&xs, ^Ghost)
	if slots == nil { return -1 }
	total: i64
	for &v in slots {
		if g := godot.from_variant(^Ghost, &v); g != nil { total += g.seen }
	}
	return total
}

// Adds 1 to every element of the Array[int] `xs` in place. False, with `xs` untouched, for any
// other Array.
bag_typed_bump :: proc(self: ^Bag, xs: godot.Array) -> bool {
	xs := xs
	if Array.size(&xs) == 0 { return true }
	slots := Array.write_typed(&xs, i64)
	if slots == nil { return false }
	for &v in slots { godot.variant_into(&v, godot.variant_int(&v) + 1) }
	return true
}

// Appends "!" to every element of the Array[String] `xs` in place. False, with `xs` untouched,
// for any other Array.
bag_typed_shout :: proc(self: ^Bag, xs: godot.Array) -> bool {
	xs := xs
	if Array.size(&xs) == 0 { return true }
	slots := Array.write_typed(&xs, godot.String)
	if slots == nil { return false }
	for &v in slots {
		s: godot.String
		godot.to_type[.STRING](&s, &v)
		defer godot.destroy[.STRING](&s)
		String.append(&s, "!")
		gde.variant_destroy(&v)
		godot.variant_into(&v, s)
	}
	return true
}

// `s` made into a StringName from Odin text.
bag_named :: proc(self: ^Bag, s: string) -> godot.StringName {
	return godot.name_of(s)
}

// `s` made into a NodePath from Odin text.
bag_pathed :: proc(self: ^Bag, s: string) -> godot.NodePath {
	return godot.path_of(s)
}

// Whether `root` has a Node2D at `path`.
bag_find_2d :: proc(self: ^Bag, root: godot.Node, path: string) -> bool {
	return godot.get_node(root, path, godot.Node2D) != nil
}

// The `seen` of the Ghost at `path` from `root`, or -1 when there is none.
bag_find_ghost :: proc(self: ^Bag, root: godot.Node, path: string) -> i64 {
	g := godot.get_node(root, path, ghost_class)
	return g.seen if g != nil else -1
}

// The `seen` of the Ghost at the fixed path "Sprite/Ghost", or -1, through an interned NodePath;
// and whether "Sprite" is a Node2D the same way.
bag_ghost_seen :: proc(self: ^Bag, root: godot.Node) -> i64 {
	if godot.get_node(root, godot.intern_path("Sprite"), godot.Node2D) == nil { return -2 }
	g := godot.get_node(root, godot.intern_path("Sprite/Ghost"), ghost_class)
	return g.seen if g != nil else -1
}

// Checks the generated node paths of scenepaths/level.tscn on `level`, an instance of it, or of
// scenepaths/level_plus.tscn when `plus`: one bit per lookup that found its node, as its class.
bag_scene_paths :: proc(self: ^Bag, level: godot.Node, plus: bool) -> i64 {
	bits: i64
	if !plus {
		if godot.get_node(level, level_root) == godot.Node2D(level) { bits |= 1 }
		sprite := godot.get_node(level, level_sprite)
		panel := godot.get_node(level, level_hud_panel)
		// Two constants, two cached NodePaths: each finds its own node.
		if sprite != nil && panel != nil && rawptr(sprite) != rawptr(panel) { bits |= 2 }
		if godot.get_node(level, level_ghost) != nil { bits |= 4 }
		if godot.get_node(level, level_hud_panel_3d_view) != nil { bits |= 8 }
		// The instanced player, then its own constants from its root.
		if hero := godot.get_node(level, level_hero); hero != nil {
			if godot.get_node(hero, player_health) != nil { bits |= 16 }
		}
	} else {
		if godot.get_node(level, level_plus_ghost) != nil { bits |= 1 }
		if godot.get_node(level, level_plus_extra) != nil { bits |= 2 }
		if godot.get_node(level, level_plus_hud_panel_3d_view) != nil { bits |= 4 }
	}
	return bits
}

// The generated node paths of scenepaths/level.tscn on `level`, an instance whose Sprite is gone
// and whose "Hud Panel" is a plain Node, and on `hero`, which is no level: how many lookups came
// back nil, each with an engine error.
bag_scene_paths_broken :: proc(self: ^Bag, level: godot.Node, hero: godot.Node) -> i64 {
	missing: i64
	if godot.get_node(level, level_sprite) == nil { missing += 1 }
	if godot.get_node(level, level_hud_panel) == nil { missing += 1 }
	if godot.get_node(hero, level_ghost) == nil { missing += 1 }
	return missing
}

// `name` and `path` as Odin text, joined by "|".
bag_texts :: proc(self: ^Bag, name: godot.StringName, path: godot.NodePath) -> string {
	return fmt.tprintf("%s|%s", godot.utf8(name, context.temp_allocator), godot.utf8(path, context.temp_allocator))
}

// Sets `node`'s editor description from Odin text: a cached constant for `n` = 0, else text built
// at run time. Answers the live temp_text count, and for `n` != 0 first the count inside a nested
// engine-call scope times 10: 0, or 21 when the nested scope's own text ended with it.
bag_describe :: proc(self: ^Bag, target: godot.Node, n: i64) -> i64 {
	if n == 0 {
		Node.set_editor_description(target, godot.intern_text("fixed"))
		return i64(godot.temp_texts_live())
	}
	Node.set_editor_description(target, godot.temp_text(fmt.tprintf("item %d", n)))
	inner: int
	{
		godot.enter()
		_ = godot.temp_text("inner")
		inner = godot.temp_texts_live()
	}
	return i64(inner * 10 + godot.temp_texts_live())
}

// `s`'s length, or -1 when it is empty, through the generated `string_length` and `string_is_empty`.
bag_text_size :: proc(self: ^Bag, s: godot.String) -> i64 {
	s := s
	if String.is_empty(&s) { return -1 }
	return String.length(&s)
}

// Whether `a` and `b` are equal by `string_equal`, as bit 0, and `a` matches `b`'s text by
// `string_equal_text`, as bit 1.
bag_same_text :: proc(self: ^Bag, a: godot.String, b: godot.String) -> i64 {
	a, b := a, b
	text := godot.utf8(b)
	defer delete(text)
	return i64(String.equal(&a, &b)) | i64(String.equal_text(&a, text)) << 1
}

// Whether "é" matches the lone byte 0xE9, its code but invalid UTF-8; it must not. GDScript cannot
// pass invalid UTF-8, so the text is fixed here.
bag_lone_byte_matches :: proc(self: ^Bag) -> bool {
	s := String.of("é")
	defer godot.destroy[.STRING](&s)
	return String.equal_text(&s, "\xE9")
}

// Whether `s` begins with `part`'s text, as bit 0, and ends with it, as bit 1: by
// `string_begins_with_text` and `string_ends_with_text`. Bits 2 and 3 are the same ignoring case.
bag_text_ends :: proc(self: ^Bag, s: godot.String, part: godot.String) -> i64 {
	s, part := s, part
	text := godot.utf8(part)
	defer delete(text)
	r := i64(String.begins_with_text(&s, text)) | i64(String.ends_with_text(&s, text)) << 1
	r |= i64(String.begins_with_text_nocase(&s, text)) << 2 | i64(String.ends_with_text_nocase(&s, text)) << 3
	return r
}

// The index of `s` among a fixed set of names by `string_which`, or -1. "jump" and "jo-p" share a
// key, so the full compare picks between them; "rin", "jamp" and "jo本p" match a key and no name.
bag_which :: proc(self: ^Bag, s: godot.String) -> i64 {
	@(static) set: godot.Text_Set(7)
	@(static) built: bool
	if !built {
		set = godot.text_set([7]string{"jump", "run", "walk", "日本", "", "runs", "jo-p"})
		built = true
	}
	s := s
	return i64(String.which(&s, &set))
}

// The index of `name` among a fixed set of names by `name_which`, or -1.
bag_which_name :: proc(self: ^Bag, name: godot.StringName) -> i64 {
	set := godot.name_set([4]string{"jump", "run", "日本", ""})
	defer godot.name_set_destroy(&set)
	return i64(godot.name_which(name, &set))
}

// The String procs that replace engine methods, on `s` and `part`: find, rfind, findn and rfindn
// from `from`, then contains, containsn, count and countn from `from` to `to`, begins_with and
// ends_with, booleans as 0 or 1, then casecmp_to and nocasecmp_to. test.gd builds the same array from the engine's methods.
bag_replaced_ops :: proc(self: ^Bag, s: godot.String, part: godot.String, from: i64, to: i64) -> godot.PackedInt64Array {
	s := s
	r := [12]i64{
		String.find(&s, part, from),
		String.rfind(&s, part, from),
		String.findn(&s, part, from),
		String.rfindn(&s, part, from),
		i64(String.contains(&s, part)),
		i64(String.containsn(&s, part)),
		String.count(&s, part, from, to),
		String.countn(&s, part, from, to),
		i64(String.begins_with(&s, part)),
		i64(String.ends_with(&s, part)),
		String.casecmp_to(&s, part),
		String.nocasecmp_to(&s, part),
	}
	out := PackedInt64Array.new()
	for v in r { PackedInt64Array.append(&out, v) }
	return out
}

// The String procs that replace engine methods and make Strings: replace and replacen of `part` by
// `with` in `s`, then the parts of split on `part`. test.gd builds the same array from the engine's.
bag_replaced_strs :: proc(self: ^Bag, s: godot.String, part: godot.String, with: godot.String, allow_empty: bool, maxsplit: i64) -> godot.PackedStringArray {
	s := s
	out := PackedStringArray.new()
	r := String.replace(&s, part, with)
	PackedStringArray.append(&out, r)
	godot.destroy[.STRING](&r)
	r = String.replacen(&s, part, with)
	PackedStringArray.append(&out, r)
	godot.destroy[.STRING](&r)
	parts := String.split(&s, part, allow_empty, maxsplit)
	PackedStringArray.append_array(&out, parts)
	godot.destroy[.PACKED_STRING_ARRAY](&parts)
	return out
}

// `s` formatted with `values` and `placeholder` by `string_format`. test.gd checks it against the
// engine's `format`.
bag_formatted :: proc(self: ^Bag, s: godot.String, values: godot.Variant, placeholder: godot.String) -> godot.String {
	s := s
	return String.format(&s, values, placeholder)
}

// StringName.format of `n`, as bag_formatted formats a String.
bag_formatted_name :: proc(self: ^Bag, n: godot.StringName, values: godot.Variant, placeholder: godot.String) -> godot.String {
	n := n
	return StringName.format(&n, values, placeholder)
}

// The generated String and StringName constructors and destructors: the empty String, copies of
// `s`, the text of `n`, the empty StringName and a copy of `n`, in that order, each made by its
// constructor, then the text of `unique` and whether two StringNames made from `s` hold `n`'s data.
// A thousand copies of `s` and `n` are made and destroyed meanwhile, and a StringName made from
// `unique` loses its copy and its own reference in place, the name cache keeping the last, its text
// last, so a count these get wrong frees storage still in use. test.gd checks the texts against
// GDScript's.
bag_lifetimes :: proc(self: ^Bag, s: godot.String, n: godot.StringName, unique: godot.String) -> godot.Array {
	out := Array.new()
	put :: proc(out: ^godot.Array, v: godot.Variant) {
		v := v
		Array.append(out, v)
		gde.variant_destroy(&v)
	}
	texts: [3]godot.String = {String.new(), String.new(s), String.new(n)}
	for &t in texts {
		put(&out, godot.variant(t))
		String.destroy(&t)
	}
	names: [2]godot.StringName = {StringName.new(), StringName.new(n)}
	for &m in names {
		put(&out, godot.variant(m))
		StringName.destroy(&m)
	}
	string_copies: [1000]godot.String
	name_copies: [1000]godot.StringName
	for i in 0 ..< len(string_copies) {
		string_copies[i] = String.new(s)
		name_copies[i] = StringName.new(n)
	}
	for i in 0 ..< len(string_copies) {
		String.destroy(&string_copies[i])
		StringName.destroy(&name_copies[i])
	}
	fresh := StringName.new(unique)
	copy := StringName.new(fresh)
	text := String.new(fresh)
	StringName.destroy(&copy)
	StringName.destroy(&fresh)
	put(&out, godot.variant(text))
	String.destroy(&text)
	// Twice from the same text, a miss then a hit of the name cache for text it takes, and both
	// times the engine's own interned name: the data `n` holds.
	data :: proc(n: ^godot.StringName) -> rawptr { return (^rawptr)(n)^ }
	n := n
	first := StringName.new(s)
	again := StringName.new(s)
	put(&out, godot.variant(data(&first) == data(&n) && data(&again) == data(&n)))
	StringName.destroy(&first)
	StringName.destroy(&again)
	return out
}

// to_multibyte_char_buffer of `s` and `n` in `encoding`, then `bytes` read in it by
// get_string_from_multibyte_char. test.gd builds the same array from the engine's.
bag_multibyte :: proc(self: ^Bag, s: godot.String, n: godot.StringName, bytes: godot.PackedByteArray, encoding: godot.String) -> godot.Array {
	s, n, bytes := s, n, bytes
	out := Array.new()
	put :: proc(out: ^godot.Array, v: godot.Variant) {
		v := v
		Array.append(out, v)
		gde.variant_destroy(&v)
	}
	r := String.to_multibyte_char_buffer(&s, encoding)
	put(&out, godot.variant(r))
	godot.destroy[.PACKED_BYTE_ARRAY](&r)
	r = StringName.to_multibyte_char_buffer(&n, encoding)
	put(&out, godot.variant(r))
	godot.destroy[.PACKED_BYTE_ARRAY](&r)
	text := PackedByteArray.get_string_from_multibyte_char(&bytes, encoding)
	put(&out, godot.variant(text))
	godot.destroy[.STRING](&text)
	return out
}

// get_slice_count, match, matchn, is_subsequence_of and is_subsequence_ofn of `s` with `other`,
// then the same through the StringName methods on `n`. test.gd builds the same array from the
// engine's.
bag_replaced_matches :: proc(self: ^Bag, s: godot.String, n: godot.StringName, other: godot.String) -> godot.PackedInt64Array {
	s, n := s, n
	r := [10]i64{
		String.get_slice_count(&s, other),
		i64(String.match(&s, other)),
		i64(String.matchn(&s, other)),
		i64(String.is_subsequence_of(&s, other)),
		i64(String.is_subsequence_ofn(&s, other)),
		StringName.get_slice_count(&n, other),
		i64(StringName.match(&n, other)),
		i64(StringName.matchn(&n, other)),
		i64(StringName.is_subsequence_of(&n, other)),
		i64(StringName.is_subsequence_ofn(&n, other)),
	}
	out := PackedInt64Array.new()
	for v in r { PackedInt64Array.append(&out, v) }
	return out
}

// substr of `len` characters from `from`, then left and right of `len`, of `s`, then the same
// through the StringName methods on `n`. test.gd builds the same array from the engine's.
bag_replaced_slices :: proc(self: ^Bag, s: godot.String, n: godot.StringName, from: i64, len: i64) -> godot.PackedStringArray {
	s, n := s, n
	r := [6]godot.String{
		String.substr(&s, from, len),
		String.left(&s, len),
		String.right(&s, len),
		StringName.substr(&n, from, len),
		StringName.left(&n, len),
		StringName.right(&n, len),
	}
	out := PackedStringArray.new()
	for &v in r {
		PackedStringArray.append(&out, v)
		godot.destroy[.STRING](&v)
	}
	return out
}

// to_upper and to_lower of `s`, then the same through the StringName methods on `n`. test.gd
// builds the same array from the engine's.
bag_replaced_case :: proc(self: ^Bag, s: godot.String, n: godot.StringName) -> godot.PackedStringArray {
	s, n := s, n
	r := [4]godot.String{
		String.to_upper(&s),
		String.to_lower(&s),
		StringName.to_upper(&n),
		StringName.to_lower(&n),
	}
	out := PackedStringArray.new()
	for &v in r {
		PackedStringArray.append(&out, v)
		godot.destroy[.STRING](&v)
	}
	return out
}

// get_slice of part `slice` on `other`, trim_prefix and trim_suffix of `other`, and strip_edges
// at `left` and `right`, of `s`, then the same through the StringName methods on `n`. test.gd
// builds the same array from the engine's.
bag_replaced_trims :: proc(self: ^Bag, s: godot.String, n: godot.StringName, other: godot.String, slice: i64, left: bool, right: bool) -> godot.PackedStringArray {
	s, n := s, n
	r := [8]godot.String{
		String.get_slice(&s, other, slice),
		String.trim_prefix(&s, other),
		String.trim_suffix(&s, other),
		String.strip_edges(&s, left, right),
		StringName.get_slice(&n, other, slice),
		StringName.trim_prefix(&n, other),
		StringName.trim_suffix(&n, other),
		StringName.strip_edges(&n, left, right),
	}
	out := PackedStringArray.new()
	for &v in r {
		PackedStringArray.append(&out, v)
		godot.destroy[.STRING](&v)
	}
	return out
}

// capitalize, to_camel_case, to_pascal_case, to_snake_case and to_kebab_case of `s`, then the same
// through the StringName methods on `n`. test.gd builds the same array from the engine's.
bag_replaced_recase :: proc(self: ^Bag, s: godot.String, n: godot.StringName) -> godot.PackedStringArray {
	s, n := s, n
	r := [10]godot.String{
		String.capitalize(&s),
		String.to_camel_case(&s),
		String.to_pascal_case(&s),
		String.to_snake_case(&s),
		String.to_kebab_case(&s),
		StringName.capitalize(&n),
		StringName.to_camel_case(&n),
		StringName.to_pascal_case(&n),
		StringName.to_snake_case(&n),
		StringName.to_kebab_case(&n),
	}
	out := PackedStringArray.new()
	for &v in r {
		PackedStringArray.append(&out, v)
		godot.destroy[.STRING](&v)
	}
	return out
}

// naturalcasecmp_to, naturalnocasecmp_to, filecasecmp_to and filenocasecmp_to of `s` to `to`, then
// the same through the StringName methods on `n`. test.gd builds the same array from the engine's.
bag_replaced_naturals :: proc(self: ^Bag, s: godot.String, n: godot.StringName, to: godot.String) -> godot.PackedInt64Array {
	s, n := s, n
	r := [8]i64{
		String.naturalcasecmp_to(&s, to),
		String.naturalnocasecmp_to(&s, to),
		String.filecasecmp_to(&s, to),
		String.filenocasecmp_to(&s, to),
		StringName.naturalcasecmp_to(&n, to),
		StringName.naturalnocasecmp_to(&n, to),
		StringName.filecasecmp_to(&n, to),
		StringName.filenocasecmp_to(&n, to),
	}
	out := PackedInt64Array.new()
	for v in r { PackedInt64Array.append(&out, v) }
	return out
}

// path_join of `path` to `s`, then the same through the StringName method on `n`. test.gd builds
// the same array from the engine's.
bag_replaced_path_join :: proc(self: ^Bag, s: godot.String, n: godot.StringName, path: godot.String) -> godot.PackedStringArray {
	s, n := s, n
	r := [2]godot.String{String.path_join(&s, path), StringName.path_join(&n, path)}
	out := PackedStringArray.new()
	for &v in r {
		PackedStringArray.append(&out, v)
		godot.destroy[.STRING](&v)
	}
	return out
}

// indent, dedent, strip_escapes and get_slicec of `s`, the same through the StringName methods on
// `n`, then the bigrams of `s` and of `n`. test.gd builds the same array from the engine's.
bag_replaced_texts :: proc(self: ^Bag, s: godot.String, n: godot.StringName, prefix: godot.String, delimiter: i64, slice: i64) -> godot.PackedStringArray {
	s, n := s, n
	r := [8]godot.String {
		String.indent(&s, prefix),
		String.dedent(&s),
		String.strip_escapes(&s),
		String.get_slicec(&s, delimiter, slice),
		StringName.indent(&n, prefix),
		StringName.dedent(&n),
		StringName.strip_escapes(&n),
		StringName.get_slicec(&n, delimiter, slice),
	}
	out := PackedStringArray.new()
	for &v in r {
		PackedStringArray.append(&out, v)
		godot.destroy[.STRING](&v)
	}
	pairs := [2]godot.PackedStringArray{String.bigrams(&s), StringName.bigrams(&n)}
	for &p in pairs {
		PackedStringArray.append_array(&out, p)
		godot.destroy[.PACKED_STRING_ARRAY](&p)
	}
	return out
}

// similarity of `s` to `text`, then the same through the StringName method on `n`.
bag_replaced_similarity :: proc(self: ^Bag, s: godot.String, n: godot.StringName, text: godot.String) -> godot.PackedFloat64Array {
	s, n := s, n
	out := PackedFloat64Array.new()
	PackedFloat64Array.append(&out, String.similarity(&s, text))
	PackedFloat64Array.append(&out, StringName.similarity(&n, text))
	return out
}

// The rsplit of `s`, `parts` joined with `s`, then the same through the StringName methods on `n`.
// test.gd builds the same array from the engine's.
bag_replaced_splits :: proc(self: ^Bag, s: godot.String, n: godot.StringName, delimiter: godot.String, allow_empty: bool, maxsplit: i64, parts: godot.PackedStringArray) -> godot.PackedStringArray {
	s, n := s, n
	splits := [2]godot.PackedStringArray{String.rsplit(&s, delimiter, allow_empty, maxsplit), StringName.rsplit(&n, delimiter, allow_empty, maxsplit)}
	joins := [2]godot.String{String.join(&s, parts), StringName.join(&n, parts)}
	out := PackedStringArray.new()
	for i in 0 ..< 2 {
		PackedStringArray.append_array(&out, splits[i])
		PackedStringArray.append(&out, joins[i])
		godot.destroy[.PACKED_STRING_ARRAY](&splits[i])
		godot.destroy[.STRING](&joins[i])
	}
	return out
}

// The split_floats of `s` and of `n`, then how many parts the rsplit of each has, which tells
// test.gd where each array in Bag.replaced_splits ends.
bag_replaced_split_floats :: proc(self: ^Bag, s: godot.String, n: godot.StringName, delimiter: godot.String, allow_empty: bool, maxsplit: i64) -> godot.PackedFloat64Array {
	s, n := s, n
	floats := [2]godot.PackedFloat64Array{String.split_floats(&s, delimiter, allow_empty), StringName.split_floats(&n, delimiter, allow_empty)}
	splits := [2]godot.PackedStringArray{String.rsplit(&s, delimiter, allow_empty, maxsplit), StringName.rsplit(&n, delimiter, allow_empty, maxsplit)}
	out := PackedFloat64Array.new()
	for i in 0 ..< 2 {
		PackedFloat64Array.append_array(&out, floats[i])
		godot.destroy[.PACKED_FLOAT64_ARRAY](&floats[i])
	}
	for i in 0 ..< 2 {
		PackedFloat64Array.append(&out, f64(PackedStringArray.size(&splits[i])))
		godot.destroy[.PACKED_STRING_ARRAY](&splits[i])
	}
	return out
}

// lpad, rpad, pad_zeros and pad_decimals of `s`, then the same through the StringName methods on
// `n`. test.gd builds the same array from the engine's.
bag_replaced_pads :: proc(self: ^Bag, s: godot.String, n: godot.StringName, min_length: i64, character: godot.String, digits: i64) -> godot.PackedStringArray {
	s, n := s, n
	r := [8]godot.String {
		String.lpad(&s, min_length, character),
		String.rpad(&s, min_length, character),
		String.pad_zeros(&s, digits),
		String.pad_decimals(&s, digits),
		StringName.lpad(&n, min_length, character),
		StringName.rpad(&n, min_length, character),
		StringName.pad_zeros(&n, digits),
		StringName.pad_decimals(&n, digits),
	}
	out := PackedStringArray.new()
	for &v in r {
		PackedStringArray.append(&out, v)
		godot.destroy[.STRING](&v)
	}
	return out
}

// replace_chars and remove_chars of `s` with `keys`, then the same through the StringName methods
// on `n`. test.gd builds the same array from the engine's.
bag_replaced_char_sets :: proc(self: ^Bag, s: godot.String, n: godot.StringName, keys: godot.String, with: i64) -> godot.PackedStringArray {
	s, n := s, n
	r := [4]godot.String {
		String.replace_chars(&s, keys, with),
		String.remove_chars(&s, keys),
		StringName.replace_chars(&n, keys, with),
		StringName.remove_chars(&n, keys),
	}
	out := PackedStringArray.new()
	for &v in r {
		PackedStringArray.append(&out, v)
		godot.destroy[.STRING](&v)
	}
	return out
}

// repeat, reverse, insert, erase, replace_char and remove_char of `s`, then the same through the
// StringName methods on `n`. test.gd builds the same array from the engine's.
bag_replaced_edits :: proc(self: ^Bag, s: godot.String, n: godot.StringName, count, position: i64, what: godot.String, chars, key, with: i64) -> godot.PackedStringArray {
	s, n := s, n
	r := [12]godot.String {
		String.repeat(&s, count),
		String.reverse(&s),
		String.insert(&s, position, what),
		String.erase(&s, position, chars),
		String.replace_char(&s, key, with),
		String.remove_char(&s, key),
		StringName.repeat(&n, count),
		StringName.reverse(&n),
		StringName.insert(&n, position, what),
		StringName.erase(&n, position, chars),
		StringName.replace_char(&n, key, with),
		StringName.remove_char(&n, key),
	}
	out := PackedStringArray.new()
	for &v in r {
		PackedStringArray.append(&out, v)
		godot.destroy[.STRING](&v)
	}
	return out
}

// get_extension, get_basename, get_file, get_base_dir and simplify_path of `s`, then the same
// through the StringName methods on `n`. test.gd builds the same array from the engine's.
bag_replaced_file_paths :: proc(self: ^Bag, s: godot.String, n: godot.StringName) -> godot.PackedStringArray {
	s, n := s, n
	r := [10]godot.String{
		String.get_extension(&s),
		String.get_basename(&s),
		String.get_file(&s),
		String.get_base_dir(&s),
		String.simplify_path(&s),
		StringName.get_extension(&n),
		StringName.get_basename(&n),
		StringName.get_file(&n),
		StringName.get_base_dir(&n),
		StringName.simplify_path(&n),
	}
	out := PackedStringArray.new()
	for &v in r {
		PackedStringArray.append(&out, v)
		godot.destroy[.STRING](&v)
	}
	return out
}

// lstrip and rstrip of `chars` from `s`, then the same through the StringName methods on `n`.
// test.gd builds the same array from the engine's.
bag_replaced_strips :: proc(self: ^Bag, s: godot.String, n: godot.StringName, chars: godot.String) -> godot.PackedStringArray {
	s, n := s, n
	r := [4]godot.String{
		String.lstrip(&s, chars),
		String.rstrip(&s, chars),
		StringName.lstrip(&n, chars),
		StringName.rstrip(&n, chars),
	}
	out := PackedStringArray.new()
	for &v in r {
		PackedStringArray.append(&out, v)
		godot.destroy[.STRING](&v)
	}
	return out
}

// bag_replaced_ops through the StringName methods on `n`, then its length, is_empty as 0 or 1 and
// hash. test.gd builds the same array from the engine's StringName methods.
bag_replaced_name_ops :: proc(self: ^Bag, n: godot.StringName, part: godot.String, from: i64, to: i64) -> godot.PackedInt64Array {
	n := n
	r := [15]i64{
		StringName.find(&n, part, from),
		StringName.rfind(&n, part, from),
		StringName.findn(&n, part, from),
		StringName.rfindn(&n, part, from),
		i64(StringName.contains(&n, part)),
		i64(StringName.containsn(&n, part)),
		StringName.count(&n, part, from, to),
		StringName.countn(&n, part, from, to),
		i64(StringName.begins_with(&n, part)),
		i64(StringName.ends_with(&n, part)),
		StringName.casecmp_to(&n, part),
		StringName.nocasecmp_to(&n, part),
		StringName.length(&n),
		i64(StringName.is_empty(&n)),
		StringName.hash(&n),
	}
	out := PackedInt64Array.new()
	for v in r { PackedInt64Array.append(&out, v) }
	return out
}

// bag_replaced_strs through the StringName methods on `n`.
bag_replaced_name_strs :: proc(self: ^Bag, n: godot.StringName, part: godot.String, with: godot.String, allow_empty: bool, maxsplit: i64) -> godot.PackedStringArray {
	n := n
	out := PackedStringArray.new()
	r := StringName.replace(&n, part, with)
	PackedStringArray.append(&out, r)
	godot.destroy[.STRING](&r)
	r = StringName.replacen(&n, part, with)
	PackedStringArray.append(&out, r)
	godot.destroy[.STRING](&r)
	parts := StringName.split(&n, part, allow_empty, maxsplit)
	PackedStringArray.append_array(&out, parts)
	godot.destroy[.PACKED_STRING_ARRAY](&parts)
	return out
}

// Floats gathered for bag_replaced_vectors, in call order.
Vector_Results :: struct {
	v: [400]f32,
	n: int,
}

// Appends `v` to `o` as floats: a vector or Basis by component (a Basis row by row), a boolean
// or an index as its number.
put_result :: proc(o: ^Vector_Results, v: $T) {
	when T == godot.Basis {
		put_result(o, v.x)
		put_result(o, v.y)
		put_result(o, v.z)
	} else when intrinsics.type_is_array(T) {
		for e in v { put_result(o, f64(e)) }
	} else when T == bool {
		put_result(o, f64(1 if v else 0))
	} else {
		o.v[o.n] = f32(v)
		o.n += 1
	}
}

// The Vector2, Vector3 and Vector4 procs that replace engine methods (godot/vector.odin), each on
// the leading components of `a` to `d`, with `n2` and `n3` the normals and rotation axis, `w` the
// weight and `x`, `y` and `z` the other scalars. test.gd's _vector_results calls the engine's own
// methods in the same order.
bag_replaced_vectors :: proc(self: ^Bag, a, b, c, d: godot.Vector4, n2: godot.Vector2, n3: godot.Vector3, w, x, y, z: f64) -> godot.PackedFloat32Array {
	o: Vector_Results
	a2, b2, c2, d2 := Vector2.Vector2(a.xy), Vector2.Vector2(b.xy), Vector2.Vector2(c.xy), Vector2.Vector2(d.xy)
	put_result(&o, Vector2.angle(&a2))
	put_result(&o, Vector2.angle_to(&a2, b2))
	put_result(&o, Vector2.angle_to_point(&a2, b2))
	put_result(&o, Vector2.direction_to(&a2, b2))
	put_result(&o, Vector2.distance_to(&a2, b2))
	put_result(&o, Vector2.distance_squared_to(&a2, b2))
	put_result(&o, Vector2.length(&a2))
	put_result(&o, Vector2.length_squared(&a2))
	put_result(&o, Vector2.limit_length(&a2, x))
	put_result(&o, Vector2.normalized(&a2))
	put_result(&o, Vector2.is_normalized(&a2))
	put_result(&o, Vector2.is_equal_approx(&a2, b2))
	put_result(&o, Vector2.is_zero_approx(&a2))
	put_result(&o, Vector2.is_finite(&a2))
	put_result(&o, Vector2.inverse(&a2))
	put_result(&o, Vector2.posmod(&a2, x))
	put_result(&o, Vector2.posmodv(&a2, b2))
	put_result(&o, Vector2.project(&a2, b2))
	put_result(&o, Vector2.lerp(&a2, b2, w))
	put_result(&o, Vector2.slerp(&a2, b2, w))
	put_result(&o, Vector2.cubic_interpolate(&a2, b2, c2, d2, w))
	put_result(&o, Vector2.cubic_interpolate_in_time(&a2, b2, c2, d2, w, x, y, z))
	put_result(&o, Vector2.bezier_interpolate(&a2, b2, c2, d2, w))
	put_result(&o, Vector2.bezier_derivative(&a2, b2, c2, d2, w))
	put_result(&o, Vector2.max_axis_index(&a2))
	put_result(&o, Vector2.min_axis_index(&a2))
	put_result(&o, Vector2.move_toward(&a2, b2, x))
	put_result(&o, Vector2.rotated(&a2, x))
	put_result(&o, Vector2.orthogonal(&a2))
	put_result(&o, Vector2.floor(&a2))
	put_result(&o, Vector2.ceil(&a2))
	put_result(&o, Vector2.round(&a2))
	put_result(&o, Vector2.aspect(&a2))
	put_result(&o, Vector2.dot(&a2, b2))
	put_result(&o, Vector2.slide(&a2, n2))
	put_result(&o, Vector2.bounce(&a2, n2))
	put_result(&o, Vector2.reflect(&a2, n2))
	put_result(&o, Vector2.cross(&a2, b2))
	put_result(&o, Vector2.abs(&a2))
	put_result(&o, Vector2.sign(&a2))
	put_result(&o, Vector2.clamp(&a2, b2, c2))
	put_result(&o, Vector2.clampf(&a2, y, z))
	put_result(&o, Vector2.snapped(&a2, b2))
	put_result(&o, Vector2.snappedf(&a2, x))
	put_result(&o, Vector2.min(&a2, b2))
	put_result(&o, Vector2.minf(&a2, x))
	put_result(&o, Vector2.max(&a2, b2))
	put_result(&o, Vector2.maxf(&a2, x))
	put_result(&o, Vector2.from_angle(x))
	put_result(&o, Vector2.new(x, y))
	put_result(&o, Vector2.new(godot.Vector2i{i32(x), i32(y)}))

	a3, b3, c3, d3 := Vector3.Vector3(a.xyz), Vector3.Vector3(b.xyz), Vector3.Vector3(c.xyz), Vector3.Vector3(d.xyz)
	put_result(&o, Vector3.angle_to(&a3, b3))
	put_result(&o, Vector3.signed_angle_to(&a3, b3, n3))
	put_result(&o, Vector3.direction_to(&a3, b3))
	put_result(&o, Vector3.distance_to(&a3, b3))
	put_result(&o, Vector3.distance_squared_to(&a3, b3))
	put_result(&o, Vector3.length(&a3))
	put_result(&o, Vector3.length_squared(&a3))
	put_result(&o, Vector3.limit_length(&a3, x))
	put_result(&o, Vector3.normalized(&a3))
	put_result(&o, Vector3.is_normalized(&a3))
	put_result(&o, Vector3.is_equal_approx(&a3, b3))
	put_result(&o, Vector3.is_zero_approx(&a3))
	put_result(&o, Vector3.is_finite(&a3))
	put_result(&o, Vector3.inverse(&a3))
	put_result(&o, Vector3.clamp(&a3, b3, c3))
	put_result(&o, Vector3.clampf(&a3, y, z))
	put_result(&o, Vector3.snapped(&a3, b3))
	put_result(&o, Vector3.snappedf(&a3, x))
	put_result(&o, Vector3.rotated(&a3, n3, x))
	put_result(&o, Vector3.lerp(&a3, b3, w))
	put_result(&o, Vector3.slerp(&a3, b3, w))
	put_result(&o, Vector3.cubic_interpolate(&a3, b3, c3, d3, w))
	put_result(&o, Vector3.cubic_interpolate_in_time(&a3, b3, c3, d3, w, x, y, z))
	put_result(&o, Vector3.bezier_interpolate(&a3, b3, c3, d3, w))
	put_result(&o, Vector3.bezier_derivative(&a3, b3, c3, d3, w))
	put_result(&o, Vector3.move_toward(&a3, b3, x))
	put_result(&o, Vector3.dot(&a3, b3))
	put_result(&o, Vector3.cross(&a3, b3))
	put_result(&o, Vector3.outer(&a3, b3))
	put_result(&o, Vector3.abs(&a3))
	put_result(&o, Vector3.floor(&a3))
	put_result(&o, Vector3.ceil(&a3))
	put_result(&o, Vector3.round(&a3))
	put_result(&o, Vector3.posmod(&a3, x))
	put_result(&o, Vector3.posmodv(&a3, b3))
	put_result(&o, Vector3.project(&a3, b3))
	put_result(&o, Vector3.slide(&a3, n3))
	put_result(&o, Vector3.bounce(&a3, n3))
	put_result(&o, Vector3.reflect(&a3, n3))
	put_result(&o, Vector3.sign(&a3))
	put_result(&o, Vector3.octahedron_encode(&a3))
	put_result(&o, Vector3.min(&a3, b3))
	put_result(&o, Vector3.minf(&a3, x))
	put_result(&o, Vector3.max(&a3, b3))
	put_result(&o, Vector3.maxf(&a3, x))
	put_result(&o, Vector3.octahedron_decode(a2))
	put_result(&o, Vector3.min_axis_index(&a3))
	put_result(&o, Vector3.max_axis_index(&a3))
	put_result(&o, Vector3.new(x, y, z))
	put_result(&o, Vector3.new(godot.Vector3i{i32(x), i32(y), i32(z)}))

	a4 := a
	put_result(&o, Vector4.min_axis_index(&a4))
	put_result(&o, Vector4.max_axis_index(&a4))
	put_result(&o, Vector4.length(&a4))
	put_result(&o, Vector4.length_squared(&a4))
	put_result(&o, Vector4.abs(&a4))
	put_result(&o, Vector4.sign(&a4))
	put_result(&o, Vector4.floor(&a4))
	put_result(&o, Vector4.ceil(&a4))
	put_result(&o, Vector4.round(&a4))
	put_result(&o, Vector4.lerp(&a4, b, w))
	put_result(&o, Vector4.cubic_interpolate(&a4, b, c, d, w))
	put_result(&o, Vector4.cubic_interpolate_in_time(&a4, b, c, d, w, x, y, z))
	put_result(&o, Vector4.posmod(&a4, x))
	put_result(&o, Vector4.posmodv(&a4, b))
	put_result(&o, Vector4.snapped(&a4, b))
	put_result(&o, Vector4.snappedf(&a4, x))
	put_result(&o, Vector4.clamp(&a4, b, c))
	put_result(&o, Vector4.clampf(&a4, y, z))
	put_result(&o, Vector4.normalized(&a4))
	put_result(&o, Vector4.is_normalized(&a4))
	put_result(&o, Vector4.direction_to(&a4, b))
	put_result(&o, Vector4.distance_to(&a4, b))
	put_result(&o, Vector4.distance_squared_to(&a4, b))
	put_result(&o, Vector4.dot(&a4, b))
	put_result(&o, Vector4.inverse(&a4))
	put_result(&o, Vector4.is_equal_approx(&a4, b))
	put_result(&o, Vector4.is_zero_approx(&a4))
	put_result(&o, Vector4.is_finite(&a4))
	put_result(&o, Vector4.min(&a4, b))
	put_result(&o, Vector4.minf(&a4, x))
	put_result(&o, Vector4.max(&a4, b))
	put_result(&o, Vector4.maxf(&a4, x))
	put_result(&o, Vector4.new(w, x, y, z))
	put_result(&o, Vector4.new(godot.Vector4i{i32(w), i32(x), i32(y), i32(z)}))
	return godot.packed_of_float32(o.v[:o.n])
}

// Where `part`'s text first appears in `s` at or after `from`, by `string_find_text`.
bag_find_text :: proc(self: ^Bag, s: godot.String, part: godot.String, from: i64) -> i64 {
	s, part := s, part
	text := godot.utf8(part)
	defer delete(text)
	return String.find_text(&s, text, from)
}

// The case-insensitive compares of `part`'s text against `s`, packed for one call: bits 0 to 15
// hold `string_findn_text` + 1, bits 16 to 31 `string_rfindn_text` + 1, bit 32
// `string_containsn_text` and bit 33 `string_equal_text_nocase`.
bag_nocase :: proc(self: ^Bag, s: godot.String, part: godot.String, from: i64) -> i64 {
	s, part := s, part
	text := godot.utf8(part)
	defer delete(text)
	r := (String.findn_text(&s, text, from) + 1) & 0xFFFF
	r |= ((String.rfindn_text(&s, text, from) + 1) & 0xFFFF) << 16
	r |= i64(String.containsn_text(&s, text)) << 32
	r |= i64(String.equal_text_nocase(&s, text)) << 33
	return r
}

// `string_count_text` of `part`'s text in `s` between `from` and `to` in bits 0 to 31, and
// `string_countn_text` in bits 32 and up.
bag_count_text :: proc(self: ^Bag, s: godot.String, part: godot.String, from: i64, to: i64) -> i64 {
	s, part := s, part
	text := godot.utf8(part)
	defer delete(text)
	return String.count_text(&s, text, from, to) | String.countn_text(&s, text, from, to) << 32
}

// The length of each part of `s` split on `part`'s text, read through `string_split_parts`.
bag_split_lengths :: proc(self: ^Bag, s: godot.String, part: godot.String) -> godot.PackedInt64Array {
	s, part := s, part
	text := godot.utf8(part)
	defer delete(text)
	out := PackedInt64Array.new()
	parts := String.split_parts(&s, text)
	for p in godot.split_next(&parts) {
		PackedInt64Array.append(&out, i64(len(p)))
	}
	return out
}

// The parts of `s` split on `part`'s text, each trimmed by `runes_strip_edges` and made a String
// by `string_of_runes`.
bag_split_strip :: proc(self: ^Bag, s: godot.String, part: godot.String, left: bool, right: bool) -> godot.PackedStringArray {
	s, part := s, part
	text := godot.utf8(part)
	defer delete(text)
	out := PackedStringArray.new()
	parts := String.split_parts(&s, text)
	for p in godot.split_next(&parts) {
		t := String.of_runes(godot.runes_strip_edges(p, left, right))
		PackedStringArray.append(&out, t)
		godot.destroy[.STRING](&t)
	}
	return out
}

// `runes_to_int` of each part of `s` split on `part`'s text.
bag_part_ints :: proc(self: ^Bag, s: godot.String, part: godot.String) -> godot.PackedInt64Array {
	s, part := s, part
	text := godot.utf8(part)
	defer delete(text)
	out := PackedInt64Array.new()
	parts := String.split_parts(&s, text)
	for p in godot.split_next(&parts) {
		PackedInt64Array.append(&out, godot.runes_to_int(p))
	}
	return out
}

// The String number reads on each of `texts`, then the same through the StringName of it: to_int,
// the bits of to_float, is_valid_int and is_valid_float as 0 or 1, eight per text. test.gd builds
// the same array from the engine's methods.
bag_replaced_numbers :: proc(self: ^Bag, texts: godot.PackedStringArray) -> godot.PackedInt64Array {
	texts := texts
	out := PackedInt64Array.new()
	for &t in godot.packed_read_string(&texts) {
		n := StringName.new(t)
		defer godot.destroy[.STRING_NAME](&n)
		r := [8]i64{
			String.to_int(&t),
			transmute(i64)String.to_float(&t),
			i64(String.is_valid_int(&t)),
			i64(String.is_valid_float(&t)),
			StringName.to_int(&n),
			transmute(i64)StringName.to_float(&n),
			i64(StringName.is_valid_int(&n)),
			i64(StringName.is_valid_float(&n)),
		}
		for v in r { PackedInt64Array.append(&out, v) }
	}
	return out
}

// Which storage copy `c` of `v` shares with it, as bits: bit 0 when an Array or Dictionary `c` is
// the same container as `v`, and bit k + 1 when element k of an Array `c`, an Array or Dictionary,
// is the same container as element k of `v`, for the first 62 elements.
duplicate_shares :: proc(v, c: ^godot.Variant) -> (bits: u64) {
	t := godot.variant_tag(v)
	if t != .ARRAY && t != .DICTIONARY { return }
	if v._opaque[1] == c._opaque[1] { bits |= 1 }
	if t != .ARRAY || godot.variant_tag(c) != .ARRAY { return }
	va, ca := (^godot.Array)(&v._opaque[1]), (^godot.Array)(&c._opaque[1])
	for k in 0 ..< min(Array.size(va), Array.size(ca), 62) {
		x, y := Array.at(va, k), Array.at(ca, k)
		xt := godot.variant_tag(x)
		if (xt == .ARRAY || xt == .DICTIONARY) && xt == godot.variant_tag(y) && x._opaque[1] == y._opaque[1] {
			bits |= 1 << u64(k + 1)
		}
	}
	return
}

// The Variant-typed utility functions on each case of `cases`, an Array whose first element picks
// the function, in the order abs, sign, floor, ceil, round, snapped, lerp, wrap, max, min, clamp,
// typeof, type_string, error_string, rid_from_int64, is_same, is_instance_id_valid,
// is_instance_valid, instance_from_id, str, type_convert, var_to_str, and whose others are its arguments: one result per case. test.gd checks them against
// GDScript's, and the engine's answer through a ptrcall for an argument of a type it refuses.
bag_variant_utilities :: proc(self: ^Bag, cases: godot.Array) -> godot.Array {
	cases := cases
	out := Array.new()
	for k in 0 ..< Array.size(&cases) {
		c := Array.get(&cases, k)
		defer gde.variant_destroy(&c)
		r: godot.Variant
		if godot.variant_tag(&c) != .ARRAY {
			Array.append(&out, r)
			continue
		}
		xs := godot.from_variant(godot.Array, &c)
		// Argument `i`, or null past the end.
		at :: proc(xs: ^godot.Array, i: i64) -> godot.Variant {
			return Array.at(xs, i)^ if i < Array.size(xs) else {}
		}
		op := at(&xs, 0)
		switch godot.variant_int(&op) {
		case 0: r = godot.utility_abs(at(&xs, 1))
		case 1: r = godot.utility_sign(at(&xs, 1))
		case 2: r = godot.utility_floor(at(&xs, 1))
		case 3: r = godot.utility_ceil(at(&xs, 1))
		case 4: r = godot.utility_round(at(&xs, 1))
		case 5: r = godot.utility_snapped(at(&xs, 1), at(&xs, 2))
		case 6: r = godot.utility_lerp(at(&xs, 1), at(&xs, 2), at(&xs, 3))
		case 7: r = godot.utility_wrap(at(&xs, 1), at(&xs, 2), at(&xs, 3))
		case 8, 9:
			rest := make([]godot.Variant, max(Array.size(&xs) - 3, 0), context.temp_allocator)
			for &v, i in rest { v = at(&xs, i64(i) + 3) }
			if godot.variant_int(&op) == 8 {
				r = godot.utility_max(at(&xs, 1), at(&xs, 2), ..rest)
			} else {
				r = godot.utility_min(at(&xs, 1), at(&xs, 2), ..rest)
			}
		case 10: r = godot.utility_clamp(at(&xs, 1), at(&xs, 2), at(&xs, 3))
		case 11: r = godot.variant(godot.utility_typeof(at(&xs, 1)))
		case 12, 13:
			n := at(&xs, 1)
			t := godot.utility_type_string(godot.variant_int(&n)) if godot.variant_int(&op) == 12 else godot.utility_error_string(godot.variant_int(&n))
			r = godot.variant(t)
			godot.destroy[.STRING](&t)
		case 14:
			n := at(&xs, 1)
			r = godot.variant(godot.utility_rid_from_int64(godot.variant_int(&n)))
		case 15: r = godot.variant(godot.utility_is_same(at(&xs, 1), at(&xs, 2)))
		case 16:
			n := at(&xs, 1)
			r = godot.variant(godot.utility_is_instance_id_valid(godot.variant_int(&n)))
		case 17: r = godot.variant(godot.utility_is_instance_valid(at(&xs, 1)))
		case 18:
			n := at(&xs, 1)
			r = godot.variant(godot.utility_instance_from_id(godot.variant_int(&n)))
		case 19:
			rest := make([]godot.Variant, max(Array.size(&xs) - 2, 0), context.temp_allocator)
			for &v, i in rest { v = at(&xs, i64(i) + 2) }
			t := godot.utility_str(at(&xs, 1), ..rest)
			r = godot.variant(t)
			godot.destroy[.STRING](&t)
		case 20:
			n := at(&xs, 2)
			r = godot.utility_type_convert(at(&xs, 1), godot.variant_int(&n))
		case 21:
			t := godot.utility_var_to_str(at(&xs, 1))
			r = godot.variant(t)
			godot.destroy[.STRING](&t)
		case 22:
			t := at(&xs, 1)
			r = godot.utility_str_to_var(godot.from_variant(godot.String, &t))
		case 23:
			// With a third argument, the hash of a NodePath made fresh from the text, so that its
			// hash is not cached yet. The engine then hashes the same path from the cache the
			// in-house hash filled, and a different answer gives a String that fails the case.
			v := at(&xs, 1)
			if Array.size(&xs) < 3 {
				r = godot.variant(godot.utility_hash(v))
			} else {
				p := NodePath.new(godot.from_variant(godot.String, &v))
				pv := godot.variant(p)
				h := godot.utility_hash(pv)
				cached := i64(gde.variant_hash(&pv))
				r = godot.variant(h) if cached == h else godot.variant("node path hash cache mismatch")
				gde.variant_destroy(&pv)
				godot.destroy[.NODE_PATH](&p)
			}
		case 24:
			// With a third argument, var_to_bytes_with_objects.
			v := at(&xs, 1)
			b := godot.utility_var_to_bytes_with_objects(v) if Array.size(&xs) > 2 else godot.utility_var_to_bytes(v)
			r = godot.variant(b)
			godot.destroy[.PACKED_BYTE_ARRAY](&b)
		case 25:
			// With a third argument, bytes_to_var_with_objects. The bytes are borrowed.
			v := at(&xs, 1)
			b := godot.from_variant(godot.PackedByteArray, &v)
			r = godot.utility_bytes_to_var_with_objects(b) if Array.size(&xs) > 2 else godot.utility_bytes_to_var(b)
		case 26:
			// `v[i]` in house against the engine's get_indexed: true when the value and both flags
			// agree, else a String naming the difference.
			v, iv := at(&xs, 1), at(&xs, 2)
			i := godot.variant_int(&iv)
			got, valid, in_range := godot.variant_get_index(&v, int(i))
			want: godot.Variant
			ok, oob: gde.Bool
			gde.variant_get_indexed(&v, gde.Int(i), &want, &ok, &oob)
			r = godot.variant(true)
			if valid != (ok != 0) || in_range != (oob == 0) || godot.variant_tag(&got) != godot.variant_tag(&want) ||
			   gde.variant_hash_compare(&got, &want) == 0 {
				r = godot.variant("get_index differs")
			}
			gde.variant_destroy(&got)
			gde.variant_destroy(&want)
		case 27:
			// `v[i] = x` in house against the engine's set_indexed, each on its own copy of `v` made
			// through bytes, so that no storage is shared: true when the flags and the values after
			// agree, else a String naming the difference.
			v, iv, x := at(&xs, 1), at(&xs, 2), at(&xs, 3)
			i := godot.variant_int(&iv)
			house, engine: godot.Variant
			gde.variant_duplicate(&v, &house, 1)
			gde.variant_duplicate(&v, &engine, 1)
			valid, in_range := godot.variant_set_index(&house, int(i), &x)
			ok, oob: gde.Bool
			gde.variant_set_indexed(&engine, gde.Int(i), &x, &ok, &oob)
			r = godot.variant(true)
			if valid != (ok != 0) || in_range != (oob == 0) || godot.variant_tag(&house) != godot.variant_tag(&engine) ||
			   gde.variant_hash_compare(&house, &engine) == 0 {
				r = godot.variant("set_index differs")
			}
			gde.variant_destroy(&house)
			gde.variant_destroy(&engine)
		case 28:
			// bool(v) in house against the engine's booleanize.
			v := at(&xs, 1)
			r = godot.variant(godot.variant_booleanize(&v) == (gde.variant_booleanize(&v) != 0))
		case 29:
			// can_convert and can_convert_strict for every pair of types, and has_member of every
			// type for each member name, a near miss and the empty name, against the engine.
			r = godot.variant(true)
			for from in gde.VariantType.NIL ..< gde.VariantType.VARIANT_MAX {
				for to in gde.VariantType.NIL ..< gde.VariantType.VARIANT_MAX {
					if godot.variant_can_convert(from, to) != (gde.variant_can_convert(from, to) != 0) ||
					   godot.variant_can_convert(from, to, true) != (gde.variant_can_convert_strict(from, to) != 0) {
						r = godot.variant("can_convert differs")
					}
				}
			}
			names := [?]string{"x", "y", "z", "w", "d", "position", "size", "end", "origin", "normal", "basis",
				"r", "g", "b", "a", "r8", "g8", "b8", "a8", "h", "s", "v", "ok_hsl_h", "ok_hsl_s", "ok_hsl_l",
				"", "X", "xx", "ok_hsl_x", "é", "length"}
			for text in names {
				name := godot.name_of(text)
				for t in gde.VariantType.NIL ..< gde.VariantType.VARIANT_MAX {
					if godot.variant_has_member(t, name) != (gde.variant_has_member(t, &name) != 0) {
						r = godot.variant("has_member differs")
					}
				}
				godot.destroy[.STRING_NAME](&name)
			}
		case 30:
			// `v.name` in house against the engine's get_named: true when the value and the flag
			// agree, else a String naming the difference. The name is borrowed from the case.
			v, nv := at(&xs, 1), at(&xs, 2)
			name := godot.from_variant(godot.StringName, &nv)
			got, found := godot.variant_get_named(&v, name)
			want: godot.Variant
			ok: gde.Bool
			gde.variant_get_named(&v, &name, &want, &ok)
			r = godot.variant(true)
			if found != (ok != 0) || godot.variant_tag(&got) != godot.variant_tag(&want) ||
			   gde.variant_hash_compare(&got, &want) == 0 {
				r = godot.variant("get_named differs")
			}
			gde.variant_destroy(&got)
			gde.variant_destroy(&want)
		case 31:
			// `v.name = x` in house against the engine's set_named, each on its own deep copy of
			// `v`: true when the flags and the values after agree, else a String naming the
			// difference. The values are compared as bytes, since a Dictionary compares its values
			// with NaN unequal to itself.
			v, nv, x := at(&xs, 1), at(&xs, 2), at(&xs, 3)
			name := godot.from_variant(godot.StringName, &nv)
			house, engine: godot.Variant
			gde.variant_duplicate(&v, &house, 1)
			gde.variant_duplicate(&v, &engine, 1)
			valid := godot.variant_set_named(&house, name, &x)
			ok: gde.Bool
			gde.variant_set_named(&engine, &name, &x, &ok)
			hb, eb := godot.utility_var_to_bytes(house), godot.utility_var_to_bytes(engine)
			hv, ev := godot.variant(hb), godot.variant(eb)
			r = godot.variant(true)
			if valid != (ok != 0) || godot.variant_tag(&house) != godot.variant_tag(&engine) ||
			   gde.variant_hash_compare(&hv, &ev) == 0 {
				r = godot.variant("set_named differs")
			}
			gde.variant_destroy(&hv)
			gde.variant_destroy(&ev)
			godot.destroy[.PACKED_BYTE_ARRAY](&hb)
			godot.destroy[.PACKED_BYTE_ARRAY](&eb)
			gde.variant_destroy(&house)
			gde.variant_destroy(&engine)
		case 32:
			// `v.has(key)` as Variant::has_key, in house against the engine: true when both the
			// answer and the flag agree, else a String naming the difference.
			v, key := at(&xs, 1), at(&xs, 2)
			has, valid := godot.variant_has_key(&v, &key)
			ok: gde.Bool
			want := gde.variant_has_key(&v, &key, &ok) != 0
			r = godot.variant(true) if has == want && valid == (ok != 0) else godot.variant("has_key differs")
		case 33:
			// `v.duplicate(deep)` in house against the engine's: true when the copies agree as
			// bytes, and on whether the copy shares the storage of `v` and of each container
			// element of an Array, else a String naming the difference.
			v, dv := at(&xs, 1), at(&xs, 2)
			deep := godot.variant_bool(&dv)
			house := godot.variant_duplicate(&v, deep)
			engine: godot.Variant
			gde.variant_duplicate(&v, &engine, gde.Bool(deep))
			hb, eb := godot.utility_var_to_bytes(house), godot.utility_var_to_bytes(engine)
			hv, ev := godot.variant(hb), godot.variant(eb)
			r = godot.variant(true)
			if godot.variant_tag(&house) != godot.variant_tag(&engine) || gde.variant_hash_compare(&hv, &ev) == 0 ||
			   duplicate_shares(&v, &house) != duplicate_shares(&v, &engine) {
				r = godot.variant("duplicate differs")
			}
			gde.variant_destroy(&hv)
			gde.variant_destroy(&ev)
			godot.destroy[.PACKED_BYTE_ARRAY](&hb)
			godot.destroy[.PACKED_BYTE_ARRAY](&eb)
			gde.variant_destroy(&house)
			gde.variant_destroy(&engine)
		case 34:
			// `a op b` for every operator, in house against the engine's Variant::evaluate: true
			// when each answer agrees on the flag, the type and the bytes, else a String naming the
			// first operator that differs. The minimum int divided by -1 traps in 4.7's engine, so
			// that pair checks against the answers 4.8's gives: the minimum, and 0 for the modulo,
			// and so does a Vector2i holding the minimum i32 divided by -1.
			a, b := at(&xs, 1), at(&xs, 2)
			traps := godot.variant_tag(&a) == .INT && godot.variant_tag(&b) == .INT &&
				godot.variant_int(&a) == min(i64) && godot.variant_int(&b) == -1
			wide := godot.Vector2i{max(i32), min(i32)}
			vtraps := godot.variant_tag(&a) == .VECTOR2I && godot.variant_tag(&b) == .INT &&
				godot.from_variant(godot.Vector2i, &a) == wide && godot.variant_int(&b) == -1
			r = godot.variant(true)
			for op in gde.VariantOperator.EQUAL ..< gde.VariantOperator.MAX {
				house, ok := godot.variant_eval(op, &a, &b)
				engine: godot.Variant
				valid: gde.Bool
				if traps && (op == .DIVIDE || op == .MODULE) {
					engine, valid = godot.variant(min(i64) if op == .DIVIDE else 0), 1
				} else if vtraps && (op == .DIVIDE || op == .MODULE) {
					engine, valid = godot.variant(godot.Vector2i{-max(i32), min(i32)} if op == .DIVIDE else {}), 1
				} else {
					gde.variant_evaluate(op, &a, &b, &engine, &valid)
				}
				hb, eb := godot.utility_var_to_bytes(house), godot.utility_var_to_bytes(engine)
				hv, ev := godot.variant(hb), godot.variant(eb)
				same := ok == (valid != 0) && godot.variant_tag(&house) == godot.variant_tag(&engine) &&
					gde.variant_hash_compare(&hv, &ev) != 0
				gde.variant_destroy(&hv)
				gde.variant_destroy(&ev)
				godot.destroy[.PACKED_BYTE_ARRAY](&hb)
				godot.destroy[.PACKED_BYTE_ARRAY](&eb)
				gde.variant_destroy(&house)
				gde.variant_destroy(&engine)
				if !same {
					gde.variant_destroy(&r)
					r = godot.variant(fmt.tprintf("eval differs at %v", op))
					break
				}
			}
		}
		Array.append(&out, r)
		gde.variant_destroy(&r)
	}
	return out
}

// The String scalar reads on each of `texts`, then the same through the StringName of it:
// unicode_at of the first and last character, hash, is_absolute_path, is_relative_path,
// is_valid_ascii_identifier, is_valid_identifier, is_valid_hex_number without and with the prefix,
// is_valid_filename, hex_to_int and bin_to_int, twelve per text. test.gd builds the same array from
// the engine's methods.
bag_replaced_scalars :: proc(self: ^Bag, texts: godot.PackedStringArray) -> godot.PackedInt64Array {
	texts := texts
	out := PackedInt64Array.new()
	for &t in godot.packed_read_string(&texts) {
		n := StringName.new(t)
		defer godot.destroy[.STRING_NAME](&n)
		last := String.length(&t) - 1
		r := [24]i64{
			String.unicode_at(&t, 0),
			String.unicode_at(&t, last),
			String.hash(&t),
			i64(String.is_absolute_path(&t)),
			i64(String.is_relative_path(&t)),
			i64(String.is_valid_ascii_identifier(&t)),
			i64(String.is_valid_identifier(&t)),
			i64(String.is_valid_hex_number(&t, false)),
			i64(String.is_valid_hex_number(&t, true)),
			i64(String.is_valid_filename(&t)),
			String.hex_to_int(&t),
			String.bin_to_int(&t),
			StringName.unicode_at(&n, 0),
			StringName.unicode_at(&n, last),
			StringName.hash(&n),
			i64(StringName.is_absolute_path(&n)),
			i64(StringName.is_relative_path(&n)),
			i64(StringName.is_valid_ascii_identifier(&n)),
			i64(StringName.is_valid_identifier(&n)),
			i64(StringName.is_valid_hex_number(&n, false)),
			i64(StringName.is_valid_hex_number(&n, true)),
			i64(StringName.is_valid_filename(&n)),
			StringName.hex_to_int(&n),
			StringName.bin_to_int(&n),
		}
		for v in r { PackedInt64Array.append(&out, v) }
	}
	return out
}

// The scalar @GlobalScope math functions over `xs` and `ns`, each index i taking a to h from xs
// and p to r from ns, from i on and wrapping: 49 float results as their bits, any NaN as one quiet
// NaN, then 16 to 18 int and bool results. posmod skips a zero divisor, and posmod and wrapi skip the
// lowest int64 by -1, where the engine traps. test.gd builds the same array from the engine's
// functions.
bag_replaced_utilities :: proc(self: ^Bag, xs: godot.PackedFloat64Array, ns: godot.PackedInt64Array) -> godot.PackedInt64Array {
	xs, ns := xs, ns
	f := godot.packed_read_float64(&xs)
	n := godot.packed_read_int64(&ns)
	out := PackedInt64Array.new()
	bits :: proc(v: f64) -> i64 { return 0x7FF8_0000_0000_0000 if v != v else transmute(i64)v }
	for i in 0 ..< len(f) {
		a, b, c, d := f[i], f[(i + 1) % len(f)], f[(i + 2) % len(f)], f[(i + 3) % len(f)]
		e, g, h, k := f[(i + 4) % len(f)], f[(i + 5) % len(f)], f[(i + 6) % len(f)], f[(i + 7) % len(f)]
		r := [49]f64{
			godot.utility_sin(a), godot.utility_cos(a), godot.utility_tan(a),
			godot.utility_sinh(a), godot.utility_cosh(a), godot.utility_tanh(a),
			godot.utility_asin(a), godot.utility_acos(a), godot.utility_atan(a), godot.utility_atan2(a, b),
			godot.utility_asinh(a), godot.utility_acosh(a), godot.utility_atanh(a), godot.utility_sqrt(a),
			godot.utility_fmod(a, b), godot.utility_fposmod(a, b),
			godot.utility_floorf(a), godot.utility_ceilf(a), godot.utility_roundf(a),
			godot.utility_absf(a), godot.utility_signf(a), godot.utility_snappedf(a, b),
			godot.utility_pow(a, b), godot.utility_log(a), godot.utility_exp(a), godot.utility_ease(a, b),
			godot.utility_lerpf(a, b, c),
			godot.utility_cubic_interpolate(a, b, c, d, e),
			godot.utility_cubic_interpolate_angle(a, b, c, d, e),
			godot.utility_cubic_interpolate_in_time(a, b, c, d, e, g, h, k),
			godot.utility_cubic_interpolate_angle_in_time(a, b, c, d, e, g, h, k),
			godot.utility_bezier_interpolate(a, b, c, d, e), godot.utility_bezier_derivative(a, b, c, d, e),
			godot.utility_angle_difference(a, b), godot.utility_lerp_angle(a, b, c),
			godot.utility_inverse_lerp(a, b, c), godot.utility_remap(a, b, c, d, e),
			godot.utility_smoothstep(a, b, c), godot.utility_move_toward(a, b, c),
			godot.utility_rotate_toward(a, b, c),
			godot.utility_deg_to_rad(a), godot.utility_rad_to_deg(a),
			godot.utility_linear_to_db(a), godot.utility_db_to_linear(a),
			godot.utility_wrapf(a, b, c), godot.utility_maxf(a, b), godot.utility_minf(a, b),
			godot.utility_clampf(a, b, c), godot.utility_pingpong(a, b),
		}
		for v in r { PackedInt64Array.append(&out, bits(v)) }
		p, q, s := n[i % len(n)], n[(i + 1) % len(n)], n[(i + 2) % len(n)]
		m := [15]i64{
			godot.utility_floori(a), godot.utility_ceili(a), godot.utility_roundi(a),
			godot.utility_snappedi(a, p), godot.utility_step_decimals(a),
			i64(godot.utility_is_nan(a)), i64(godot.utility_is_inf(a)), i64(godot.utility_is_equal_approx(a, b)),
			i64(godot.utility_is_zero_approx(a)), i64(godot.utility_is_finite(a)),
			godot.utility_absi(p), godot.utility_signi(p),
			godot.utility_maxi(p, q), godot.utility_mini(p, q), godot.utility_clampi(p, q, s),
		}
		for v in m { PackedInt64Array.append(&out, v) }
		PackedInt64Array.append(&out, godot.utility_nearest_po2(p))
		if q != 0 && !(q == -1 && p == min(i64)) { PackedInt64Array.append(&out, godot.utility_posmod(p, q)) }
		if !(s - q == -1 && p - q == min(i64)) { PackedInt64Array.append(&out, godot.utility_wrapi(p, q, s)) }
	}
	return out
}

// c_escape, json_escape, xml_escape without and with quotes, c_unescape, xml_unescape and
// uri_encode of each text, then the same of its StringName, fourteen per text. test.gd builds the
// same array from the engine's methods.
bag_replaced_escapes :: proc(self: ^Bag, texts: godot.PackedStringArray) -> godot.PackedStringArray {
	texts := texts
	out := PackedStringArray.new()
	for &t in godot.packed_read_string(&texts) {
		n := StringName.new(t)
		defer godot.destroy[.STRING_NAME](&n)
		r := [14]godot.String {
			String.c_escape(&t),
			String.json_escape(&t),
			String.xml_escape(&t, false),
			String.xml_escape(&t, true),
			String.c_unescape(&t),
			String.xml_unescape(&t),
			String.uri_encode(&t),
			StringName.c_escape(&n),
			StringName.json_escape(&n),
			StringName.xml_escape(&n, false),
			StringName.xml_escape(&n, true),
			StringName.c_unescape(&n),
			StringName.xml_unescape(&n),
			StringName.uri_encode(&n),
		}
		for &v in r {
			PackedStringArray.append(&out, v)
			godot.destroy[.STRING](&v)
		}
	}
	return out
}

// The six texts of the bytes each of `digits` spells in hexadecimal: get_string_from_ascii,
// get_string_from_utf8, get_string_from_utf16, get_string_from_utf32, get_string_from_wchar and
// hex_encode. test.gd builds the same array from the engine's methods.
bag_replaced_byte_texts :: proc(self: ^Bag, digits: godot.PackedStringArray) -> godot.PackedStringArray {
	digits := digits
	out := PackedStringArray.new()
	for &d in godot.packed_read_string(&digits) {
		bytes := String.hex_decode(&d)
		defer godot.destroy[.PACKED_BYTE_ARRAY](&bytes)
		r := [6]godot.String {
			PackedByteArray.get_string_from_ascii(&bytes),
			PackedByteArray.get_string_from_utf8(&bytes),
			PackedByteArray.get_string_from_utf16(&bytes),
			PackedByteArray.get_string_from_utf32(&bytes),
			PackedByteArray.get_string_from_wchar(&bytes),
			PackedByteArray.hex_encode(&bytes),
		}
		for &v in r {
			PackedStringArray.append(&out, v)
			godot.destroy[.STRING](&v)
		}
	}
	return out
}

// Appends to `out` the bytes, in hexadecimal, of the packed array `r`, of a duplicate that was
// reversed and of its slice from `begin` to `end`, then destroys the three. The reversal must
// leave `r` as it was, since the two share storage until one is written. The slice is grown and
// shrunk again first, so the engine reallocates storage the bindings made.
packed_copies :: proc(
	out: ^godot.PackedStringArray,
	r: ^$A,
	free: gde.PtrDestructor,
	begin, end: i64,
	to_bytes: proc "contextless" (_: ^A) -> godot.PackedByteArray,
	duplicate: proc "contextless" (_: ^A) -> A,
	slice: proc "contextless" (_: ^A, _: i64, _: i64) -> A,
	reverse: proc "contextless" (_: ^A),
	resize: proc "contextless" (_: ^A, _: i64) -> i64,
) {
	d := duplicate(r)
	reverse(&d)
	s := slice(r, begin, end)
	size := godot.packed_stored_size(&s)
	resize(&s, size + 1)
	resize(&s, size)
	for v in ([3]^A{r, &d, &s}) {
		bytes := to_bytes(v)
		text := PackedByteArray.hex_encode(&bytes)
		PackedStringArray.append(out, text)
		godot.destroy[.STRING](&text)
		godot.destroy[.PACKED_BYTE_ARRAY](&bytes)
		free(v)
	}
}

// For the bytes each of `digits` spells in hexadecimal and the pair of `ranges` at the same
// place, what `packed_copies` appends for the bytes themselves and for their to_int32_array,
// to_int64_array, to_float32_array, to_float64_array, to_vector2_array, to_vector3_array,
// to_vector4_array and to_color_array: 27 texts each. Then the first text of `digits` and of a
// reversed duplicate of it, when there is one. test.gd builds the same from the engine's methods.
bag_replaced_packed_copies :: proc(self: ^Bag, digits: godot.PackedStringArray, ranges: godot.PackedInt64Array) -> godot.PackedStringArray {
	digits, ranges := digits, ranges
	out := PackedStringArray.new()
	pairs := godot.packed_read_int64(&ranges)
	for &d, i in godot.packed_read_string(&digits) {
		if 2 * i + 1 >= len(pairs) { break }
		begin, end := pairs[2 * i], pairs[2 * i + 1]
		bytes := String.hex_decode(&d)
		{
			r := PackedByteArray.to_int32_array(&bytes)
			packed_copies(&out, &r, godot.destroy[.PACKED_INT32_ARRAY], begin, end, godot.packed_int32_array_to_byte_array,
				godot.packed_int32_array_duplicate, godot.packed_int32_array_slice, godot.packed_int32_array_reverse,
				godot.packed_int32_array_resize)
		}
		{
			r := PackedByteArray.to_int64_array(&bytes)
			packed_copies(&out, &r, godot.destroy[.PACKED_INT64_ARRAY], begin, end, godot.packed_int64_array_to_byte_array,
				godot.packed_int64_array_duplicate, godot.packed_int64_array_slice, godot.packed_int64_array_reverse,
				godot.packed_int64_array_resize)
		}
		{
			r := PackedByteArray.to_float32_array(&bytes)
			packed_copies(&out, &r, godot.destroy[.PACKED_FLOAT32_ARRAY], begin, end, godot.packed_float32_array_to_byte_array,
				godot.packed_float32_array_duplicate, godot.packed_float32_array_slice, godot.packed_float32_array_reverse,
				godot.packed_float32_array_resize)
		}
		{
			r := PackedByteArray.to_float64_array(&bytes)
			packed_copies(&out, &r, godot.destroy[.PACKED_FLOAT64_ARRAY], begin, end, godot.packed_float64_array_to_byte_array,
				godot.packed_float64_array_duplicate, godot.packed_float64_array_slice, godot.packed_float64_array_reverse,
				godot.packed_float64_array_resize)
		}
		{
			r := PackedByteArray.to_vector2_array(&bytes)
			packed_copies(&out, &r, godot.destroy[.PACKED_VECTOR2_ARRAY], begin, end, godot.packed_vector2_array_to_byte_array,
				godot.packed_vector2_array_duplicate, godot.packed_vector2_array_slice, godot.packed_vector2_array_reverse,
				godot.packed_vector2_array_resize)
		}
		{
			r := PackedByteArray.to_vector3_array(&bytes)
			packed_copies(&out, &r, godot.destroy[.PACKED_VECTOR3_ARRAY], begin, end, godot.packed_vector3_array_to_byte_array,
				godot.packed_vector3_array_duplicate, godot.packed_vector3_array_slice, godot.packed_vector3_array_reverse,
				godot.packed_vector3_array_resize)
		}
		{
			r := PackedByteArray.to_vector4_array(&bytes)
			packed_copies(&out, &r, godot.destroy[.PACKED_VECTOR4_ARRAY], begin, end, godot.packed_vector4_array_to_byte_array,
				godot.packed_vector4_array_duplicate, godot.packed_vector4_array_slice, godot.packed_vector4_array_reverse,
				godot.packed_vector4_array_resize)
		}
		{
			r := PackedByteArray.to_color_array(&bytes)
			packed_copies(&out, &r, godot.destroy[.PACKED_COLOR_ARRAY], begin, end, godot.packed_color_array_to_byte_array,
				godot.packed_color_array_duplicate, godot.packed_color_array_slice, godot.packed_color_array_reverse,
				godot.packed_color_array_resize)
		}
		// A byte array is its own bytes, and a duplicate gives them as `to_byte_array` would.
		packed_copies(&out, &bytes, godot.destroy[.PACKED_BYTE_ARRAY], begin, end, godot.packed_byte_array_duplicate,
			godot.packed_byte_array_duplicate, godot.packed_byte_array_slice, godot.packed_byte_array_reverse,
			godot.packed_byte_array_resize)
	}
	if godot.packed_stored_size(&digits) > 0 {
		copied := PackedStringArray.duplicate(&digits)
		PackedStringArray.reverse(&copied)
		PackedStringArray.append(&out, godot.packed_read_string(&digits)[0])
		PackedStringArray.append(&out, godot.packed_read_string(&copied)[0])
		godot.destroy[.PACKED_STRING_ARRAY](&copied)
	}
	return out
}

// Appends to `out` the bytes, in hexadecimal, of the packed array `r` sorted and of a duplicate
// sorted while it still shared storage with `r`; of `r` again after a second duplicate was
// cleared, which must leave `r` alone; of that cleared duplicate grown to two elements; and of `r`
// cleared twice and grown to one. Then destroys the three.
packed_sorts :: proc(
	out: ^godot.PackedStringArray,
	r: ^$A,
	free: gde.PtrDestructor,
	to_bytes: proc "contextless" (_: ^A) -> godot.PackedByteArray,
	duplicate: proc "contextless" (_: ^A) -> A,
	sort: proc "contextless" (_: ^A),
	clear: proc "contextless" (_: ^A),
	resize: proc "contextless" (_: ^A, _: i64) -> i64,
) {
	d := duplicate(r)
	sort(&d)
	sort(r)
	packed_hex(out, r, to_bytes)
	packed_hex(out, &d, to_bytes)
	c := duplicate(r)
	clear(&c)
	packed_hex(out, r, to_bytes)
	resize(&c, 2)
	packed_hex(out, &c, to_bytes)
	clear(r)
	clear(r)
	resize(r, 1)
	packed_hex(out, r, to_bytes)
	for v in ([3]^A{r, &d, &c}) { free(v) }
}

// packed_string_array_sort of `texts` twice: a duplicate sorted while it shares the storage, then
// `texts` itself once the storage is its own. Returns the duplicate's Strings, then those of
// `texts`.
bag_replaced_string_sorts :: proc(self: ^Bag, texts: godot.PackedStringArray) -> godot.PackedStringArray {
	texts := texts
	r := PackedStringArray.duplicate(&texts)
	d := PackedStringArray.duplicate(&r)
	PackedStringArray.sort(&d)
	PackedStringArray.sort(&r)
	PackedStringArray.append_array(&d, r)
	godot.destroy[.PACKED_STRING_ARRAY](&r)
	return d
}

// For the bytes each of `digits` spells in hexadecimal, what `packed_sorts` appends for their
// to_int32_array, to_int64_array, to_float32_array, to_float64_array, to_vector2_array,
// to_vector3_array, to_vector4_array and to_color_array and then for the bytes themselves: 45
// texts each. test.gd builds the same from the engine's methods.
bag_replaced_packed_sorts :: proc(self: ^Bag, digits: godot.PackedStringArray) -> godot.PackedStringArray {
	digits := digits
	out := PackedStringArray.new()
	for &d in godot.packed_read_string(&digits) {
		bytes := String.hex_decode(&d)
		{
			r := PackedByteArray.to_int32_array(&bytes)
			packed_sorts(&out, &r, godot.destroy[.PACKED_INT32_ARRAY], godot.packed_int32_array_to_byte_array,
				godot.packed_int32_array_duplicate, godot.packed_int32_array_sort, godot.packed_int32_array_clear,
				godot.packed_int32_array_resize)
		}
		{
			r := PackedByteArray.to_int64_array(&bytes)
			packed_sorts(&out, &r, godot.destroy[.PACKED_INT64_ARRAY], godot.packed_int64_array_to_byte_array,
				godot.packed_int64_array_duplicate, godot.packed_int64_array_sort, godot.packed_int64_array_clear,
				godot.packed_int64_array_resize)
		}
		{
			r := PackedByteArray.to_float32_array(&bytes)
			packed_sorts(&out, &r, godot.destroy[.PACKED_FLOAT32_ARRAY], godot.packed_float32_array_to_byte_array,
				godot.packed_float32_array_duplicate, godot.packed_float32_array_sort, godot.packed_float32_array_clear,
				godot.packed_float32_array_resize)
		}
		{
			r := PackedByteArray.to_float64_array(&bytes)
			packed_sorts(&out, &r, godot.destroy[.PACKED_FLOAT64_ARRAY], godot.packed_float64_array_to_byte_array,
				godot.packed_float64_array_duplicate, godot.packed_float64_array_sort, godot.packed_float64_array_clear,
				godot.packed_float64_array_resize)
		}
		{
			r := PackedByteArray.to_vector2_array(&bytes)
			packed_sorts(&out, &r, godot.destroy[.PACKED_VECTOR2_ARRAY], godot.packed_vector2_array_to_byte_array,
				godot.packed_vector2_array_duplicate, godot.packed_vector2_array_sort, godot.packed_vector2_array_clear,
				godot.packed_vector2_array_resize)
		}
		{
			r := PackedByteArray.to_vector3_array(&bytes)
			packed_sorts(&out, &r, godot.destroy[.PACKED_VECTOR3_ARRAY], godot.packed_vector3_array_to_byte_array,
				godot.packed_vector3_array_duplicate, godot.packed_vector3_array_sort, godot.packed_vector3_array_clear,
				godot.packed_vector3_array_resize)
		}
		{
			r := PackedByteArray.to_vector4_array(&bytes)
			packed_sorts(&out, &r, godot.destroy[.PACKED_VECTOR4_ARRAY], godot.packed_vector4_array_to_byte_array,
				godot.packed_vector4_array_duplicate, godot.packed_vector4_array_sort, godot.packed_vector4_array_clear,
				godot.packed_vector4_array_resize)
		}
		{
			r := PackedByteArray.to_color_array(&bytes)
			packed_sorts(&out, &r, godot.destroy[.PACKED_COLOR_ARRAY], godot.packed_color_array_to_byte_array,
				godot.packed_color_array_duplicate, godot.packed_color_array_sort, godot.packed_color_array_clear,
				godot.packed_color_array_resize)
		}
		packed_sorts(&out, &bytes, godot.destroy[.PACKED_BYTE_ARRAY], godot.packed_byte_array_duplicate,
			godot.packed_byte_array_duplicate, godot.packed_byte_array_sort, godot.packed_byte_array_clear,
			godot.packed_byte_array_resize)
	}
	return out
}

// Appends to `out` the bytes of packed array `v` in hexadecimal.
packed_hex :: proc(out: ^godot.PackedStringArray, v: ^$A, to_bytes: proc "contextless" (_: ^A) -> godot.PackedByteArray) {
	bytes := to_bytes(v)
	text := PackedByteArray.hex_encode(&bytes)
	PackedStringArray.append(out, text)
	godot.destroy[.STRING](&text)
	godot.destroy[.PACKED_BYTE_ARRAY](&bytes)
}

// Runs the writes that change a packed array's size on `r`, with its middle element as the value
// and `begin` and `end` as indices, and appends seven texts to `out`: a duplicate pushed onto
// while it shares storage, `r` untouched by that, `r` after resize, push_back and append, after
// insert, remove_at and erase, after append_array of itself, of a duplicate and of a short array
// that fits its capacity, after a last resize, and the values the calls returned. Then destroys
// `r`. An empty `r` is first resized to one element. For a String element the last capacity is
// followed by the number of references to the value once every copy is gone: 1, its own, when
// every write gave back what it took.
packed_edits :: proc(
	out: ^godot.PackedStringArray,
	r: ^$A,
	free: gde.PtrDestructor,
	begin, end: i64,
	to_bytes: proc "contextless" (_: ^A) -> godot.PackedByteArray,
	duplicate: proc "contextless" (_: ^A) -> A,
	get: proc "contextless" (_: ^A, _: i64) -> $V,
	push_back, append: proc "contextless" (_: ^A, _: V) -> bool,
	insert: proc "contextless" (_: ^A, _: i64, _: V) -> i64,
	remove_at: proc "contextless" (_: ^A, _: i64),
	erase: proc "contextless" (_: ^A, _: V) -> bool,
	resize: proc "contextless" (_: ^A, _: i64) -> i64,
	append_array: proc "contextless" (_: ^A, _: A),
) {
	if godot.packed_stored_size(r) == 0 { resize(r, 1) }
	size := godot.packed_stored_size(r)
	v := get(r, size >> 1)
	codes := PackedByteArray.new()
	caps := PackedInt64Array.new()
	shared := duplicate(r)
	PackedByteArray.append(&codes, i64(push_back(&shared, v)))
	packed_hex(out, &shared, to_bytes)
	packed_hex(out, r, to_bytes)
	PackedInt64Array.append(&caps, godot.packed_stored_capacity(r))
	PackedInt64Array.append(&caps, godot.packed_stored_capacity(&shared))
	free(&shared)
	// Shared storage forked by a removal and by a shrink, the last element's removal and a size of
	// 0 giving it up: each capacity.
	cut := duplicate(r)
	remove_at(&cut, size >> 1)
	PackedInt64Array.append(&caps, godot.packed_stored_capacity(&cut))
	free(&cut)
	cut = duplicate(r)
	PackedByteArray.append(&codes, resize(&cut, size >> 3))
	PackedInt64Array.append(&caps, godot.packed_stored_capacity(&cut))
	free(&cut)
	PackedByteArray.append(&codes, resize(r, size + 5))
	PackedByteArray.append(&codes, resize(r, size + 2))
	PackedByteArray.append(&codes, i64(push_back(r, v)))
	PackedByteArray.append(&codes, i64(append(r, v)))
	packed_hex(out, r, to_bytes)
	PackedInt64Array.append(&caps, godot.packed_stored_capacity(r))
	PackedByteArray.append(&codes, insert(r, begin, v))
	PackedByteArray.append(&codes, insert(r, 1, v))
	remove_at(r, end)
	remove_at(r, 0)
	PackedByteArray.append(&codes, i64(erase(r, v)))
	packed_hex(out, r, to_bytes)
	PackedInt64Array.append(&caps, godot.packed_stored_capacity(r))
	append_array(r, r^)
	held := duplicate(r)
	append_array(r, held)
	free(&held)
	tail := duplicate(r)
	resize(&tail, 2)
	resize(r, godot.packed_stored_size(r) + 4)
	resize(r, godot.packed_stored_size(r) - 3)
	append_array(r, tail)
	free(&tail)
	packed_hex(out, r, to_bytes)
	PackedInt64Array.append(&caps, godot.packed_stored_capacity(r))
	PackedByteArray.append(&codes, resize(r, begin % 50))
	packed_hex(out, r, to_bytes)
	PackedInt64Array.append(&caps, godot.packed_stored_capacity(r))
	text := PackedByteArray.hex_encode(&codes)
	PackedStringArray.append(out, text)
	godot.destroy[.STRING](&text)
	// Grown past its capacity from what is left, then emptied one element at a time: each capacity.
	// From the middle while small and from 8 before the end once larger, as test.gd does: the
	// capacities depend on the size only, and the middle of a large array is O(n^2).
	for _ in 0 ..< 40 { push_back(r, v) }
	PackedInt64Array.append(&caps, godot.packed_stored_capacity(r))
	filled := godot.packed_stored_size(r)
	for _ in 0 ..< filled {
		left := godot.packed_stored_size(r)
		remove_at(r, max(left >> 1, left - 8))
		PackedInt64Array.append(&caps, godot.packed_stored_capacity(r))
	}
	when V == godot.String {
		// The reference count sits in the header STRING_DATA_OFFSET (32) bytes before the characters.
		p := (^rawptr)(&v)^
		PackedInt64Array.append(&caps, 1 if p == nil else (^i64)(uintptr(p) - 32)^)
		godot.destroy[.STRING](&v)
	}
	cap_bytes := PackedInt64Array.to_byte_array(&caps)
	cap_text := PackedByteArray.hex_encode(&cap_bytes)
	PackedStringArray.append(out, cap_text)
	godot.destroy[.STRING](&cap_text)
	godot.destroy[.PACKED_BYTE_ARRAY](&cap_bytes)
	godot.destroy[.PACKED_INT64_ARRAY](&caps)
	godot.destroy[.PACKED_BYTE_ARRAY](&codes)
	free(r)
}

// For the bytes each of `digits` spells in hexadecimal and the pair of `ranges` at the same
// place, what `packed_edits` appends for their to_int32_array, to_int64_array, to_float32_array,
// to_float64_array, to_vector2_array, to_vector3_array, to_vector4_array and to_color_array, for
// the bytes themselves, and then for an array of each byte's decimal text: 80 texts each. test.gd
// builds the same from the engine's methods.
bag_replaced_packed_edits :: proc(self: ^Bag, digits: godot.PackedStringArray, ranges: godot.PackedInt64Array) -> godot.PackedStringArray {
	digits, ranges := digits, ranges
	out := PackedStringArray.new()
	pairs := godot.packed_read_int64(&ranges)
	for &d, i in godot.packed_read_string(&digits) {
		if 2 * i + 1 >= len(pairs) { break }
		begin, end := pairs[2 * i], pairs[2 * i + 1]
		bytes := String.hex_decode(&d)
		{
			r := PackedByteArray.to_int32_array(&bytes)
			packed_edits(&out, &r, godot.destroy[.PACKED_INT32_ARRAY], begin, end, godot.packed_int32_array_to_byte_array,
				godot.packed_int32_array_duplicate, godot.packed_int32_array_get, godot.packed_int32_array_push_back, godot.packed_int32_array_append,
				godot.packed_int32_array_insert, godot.packed_int32_array_remove_at, godot.packed_int32_array_erase, godot.packed_int32_array_resize,
				godot.packed_int32_array_append_array)
		}
		{
			r := PackedByteArray.to_int64_array(&bytes)
			packed_edits(&out, &r, godot.destroy[.PACKED_INT64_ARRAY], begin, end, godot.packed_int64_array_to_byte_array,
				godot.packed_int64_array_duplicate, godot.packed_int64_array_get, godot.packed_int64_array_push_back, godot.packed_int64_array_append,
				godot.packed_int64_array_insert, godot.packed_int64_array_remove_at, godot.packed_int64_array_erase, godot.packed_int64_array_resize,
				godot.packed_int64_array_append_array)
		}
		{
			r := PackedByteArray.to_float32_array(&bytes)
			packed_edits(&out, &r, godot.destroy[.PACKED_FLOAT32_ARRAY], begin, end, godot.packed_float32_array_to_byte_array,
				godot.packed_float32_array_duplicate, godot.packed_float32_array_get, godot.packed_float32_array_push_back, godot.packed_float32_array_append,
				godot.packed_float32_array_insert, godot.packed_float32_array_remove_at, godot.packed_float32_array_erase, godot.packed_float32_array_resize,
				godot.packed_float32_array_append_array)
		}
		{
			r := PackedByteArray.to_float64_array(&bytes)
			packed_edits(&out, &r, godot.destroy[.PACKED_FLOAT64_ARRAY], begin, end, godot.packed_float64_array_to_byte_array,
				godot.packed_float64_array_duplicate, godot.packed_float64_array_get, godot.packed_float64_array_push_back, godot.packed_float64_array_append,
				godot.packed_float64_array_insert, godot.packed_float64_array_remove_at, godot.packed_float64_array_erase, godot.packed_float64_array_resize,
				godot.packed_float64_array_append_array)
		}
		{
			r := PackedByteArray.to_vector2_array(&bytes)
			packed_edits(&out, &r, godot.destroy[.PACKED_VECTOR2_ARRAY], begin, end, godot.packed_vector2_array_to_byte_array,
				godot.packed_vector2_array_duplicate, godot.packed_vector2_array_get, godot.packed_vector2_array_push_back, godot.packed_vector2_array_append,
				godot.packed_vector2_array_insert, godot.packed_vector2_array_remove_at, godot.packed_vector2_array_erase, godot.packed_vector2_array_resize,
				godot.packed_vector2_array_append_array)
		}
		{
			r := PackedByteArray.to_vector3_array(&bytes)
			packed_edits(&out, &r, godot.destroy[.PACKED_VECTOR3_ARRAY], begin, end, godot.packed_vector3_array_to_byte_array,
				godot.packed_vector3_array_duplicate, godot.packed_vector3_array_get, godot.packed_vector3_array_push_back, godot.packed_vector3_array_append,
				godot.packed_vector3_array_insert, godot.packed_vector3_array_remove_at, godot.packed_vector3_array_erase, godot.packed_vector3_array_resize,
				godot.packed_vector3_array_append_array)
		}
		{
			r := PackedByteArray.to_vector4_array(&bytes)
			packed_edits(&out, &r, godot.destroy[.PACKED_VECTOR4_ARRAY], begin, end, godot.packed_vector4_array_to_byte_array,
				godot.packed_vector4_array_duplicate, godot.packed_vector4_array_get, godot.packed_vector4_array_push_back, godot.packed_vector4_array_append,
				godot.packed_vector4_array_insert, godot.packed_vector4_array_remove_at, godot.packed_vector4_array_erase, godot.packed_vector4_array_resize,
				godot.packed_vector4_array_append_array)
		}
		{
			r := PackedByteArray.to_color_array(&bytes)
			packed_edits(&out, &r, godot.destroy[.PACKED_COLOR_ARRAY], begin, end, godot.packed_color_array_to_byte_array,
				godot.packed_color_array_duplicate, godot.packed_color_array_get, godot.packed_color_array_push_back, godot.packed_color_array_append,
				godot.packed_color_array_insert, godot.packed_color_array_remove_at, godot.packed_color_array_erase, godot.packed_color_array_resize,
				godot.packed_color_array_append_array)
		}
		// Built before `bytes` goes to its own edits, which destroy it.
		texts := PackedStringArray.new()
		for b in godot.packed_read_byte(&bytes) {
			t := String.of_int(i64(b))
			PackedStringArray.push_back(&texts, t)
			godot.destroy[.STRING](&t)
		}
		// A byte array is its own bytes, and a duplicate gives them as `to_byte_array` would.
		packed_edits(&out, &bytes, godot.destroy[.PACKED_BYTE_ARRAY], begin, end, godot.packed_byte_array_duplicate,
			godot.packed_byte_array_duplicate, godot.packed_byte_array_get, godot.packed_byte_array_push_back, godot.packed_byte_array_append,
			godot.packed_byte_array_insert, godot.packed_byte_array_remove_at, godot.packed_byte_array_erase, godot.packed_byte_array_resize,
			godot.packed_byte_array_append_array)
		{
			packed_edits(&out, &texts, godot.destroy[.PACKED_STRING_ARRAY], begin, end, godot.packed_string_array_to_byte_array,
				godot.packed_string_array_duplicate, godot.packed_string_array_get, godot.packed_string_array_push_back, godot.packed_string_array_append,
				godot.packed_string_array_insert, godot.packed_string_array_remove_at, godot.packed_string_array_erase, godot.packed_string_array_resize,
				godot.packed_string_array_append_array)
		}
	}
	return out
}

// hex_decode and the ascii, utf8, utf16, utf32 and wchar buffers of each text, then the same of
// its StringName, each as the hexadecimal text of its bytes, twelve per text. test.gd builds the
// same array from the engine's methods.
bag_replaced_buffers :: proc(self: ^Bag, texts: godot.PackedStringArray) -> godot.PackedStringArray {
	texts := texts
	out := PackedStringArray.new()
	for &t in godot.packed_read_string(&texts) {
		n := StringName.new(t)
		defer godot.destroy[.STRING_NAME](&n)
		r := [12]godot.PackedByteArray {
			String.hex_decode(&t),
			String.to_ascii_buffer(&t),
			String.to_utf8_buffer(&t),
			String.to_utf16_buffer(&t),
			String.to_utf32_buffer(&t),
			String.to_wchar_buffer(&t),
			StringName.hex_decode(&n),
			StringName.to_ascii_buffer(&n),
			StringName.to_utf8_buffer(&n),
			StringName.to_utf16_buffer(&n),
			StringName.to_utf32_buffer(&n),
			StringName.to_wchar_buffer(&n),
		}
		for &v in r {
			// The engine grows and frees the storage the bindings made, as it would its own.
			PackedByteArray.append(&v, 0x5a)
			text := PackedByteArray.hex_encode(&v)
			PackedStringArray.append(&out, text)
			godot.destroy[.STRING](&text)
			godot.destroy[.PACKED_BYTE_ARRAY](&v)
		}
	}
	return out
}

// md5_text, sha1_text and sha256_text of each text, then its md5, sha1 and sha256 buffers as the
// hexadecimal text of their bytes, then the same six of its StringName, twelve per text. test.gd
// builds the same array from the engine's methods.
bag_replaced_digests :: proc(self: ^Bag, texts: godot.PackedStringArray) -> godot.PackedStringArray {
	texts := texts
	out := PackedStringArray.new()
	for &t in godot.packed_read_string(&texts) {
		n := StringName.new(t)
		defer godot.destroy[.STRING_NAME](&n)
		hex := [6]godot.String {
			String.md5_text(&t),
			String.sha1_text(&t),
			String.sha256_text(&t),
			StringName.md5_text(&n),
			StringName.sha1_text(&n),
			StringName.sha256_text(&n),
		}
		bytes := [6]godot.PackedByteArray {
			String.md5_buffer(&t),
			String.sha1_buffer(&t),
			String.sha256_buffer(&t),
			StringName.md5_buffer(&n),
			StringName.sha1_buffer(&n),
			StringName.sha256_buffer(&n),
		}
		for k in 0 ..< 12 {
			i := k % 3 + (k / 6) * 3
			if k % 6 < 3 {
				PackedStringArray.append(&out, hex[i])
				godot.destroy[.STRING](&hex[i])
				continue
			}
			// The engine grows and frees the storage the bindings made, as it would its own.
			PackedByteArray.append(&bytes[i], 0x5a)
			text := PackedByteArray.hex_encode(&bytes[i])
			PackedStringArray.append(&out, text)
			godot.destroy[.STRING](&text)
			godot.destroy[.PACKED_BYTE_ARRAY](&bytes[i])
		}
	}
	return out
}

// humanize_size of each size. test.gd builds the same array from the engine's method.
bag_replaced_sizes :: proc(self: ^Bag, sizes: godot.PackedInt64Array) -> godot.PackedStringArray {
	sizes := sizes
	out := PackedStringArray.new()
	for size in godot.packed_read_int64(&sizes) {
		text := String.humanize_size(size)
		PackedStringArray.append(&out, text)
		godot.destroy[.STRING](&text)
	}
	return out
}

// uri_decode and uri_file_decode of each text, then the same of its StringName, four per text.
// test.gd builds the same array from the engine's methods.
bag_replaced_uri_decodes :: proc(self: ^Bag, texts: godot.PackedStringArray) -> godot.PackedStringArray {
	texts := texts
	out := PackedStringArray.new()
	for &t in godot.packed_read_string(&texts) {
		n := StringName.new(t)
		defer godot.destroy[.STRING_NAME](&n)
		r := [4]godot.String {
			String.uri_decode(&t),
			String.uri_file_decode(&t),
			StringName.uri_decode(&n),
			StringName.uri_file_decode(&n),
		}
		for &v in r {
			PackedStringArray.append(&out, v)
			godot.destroy[.STRING](&v)
		}
	}
	return out
}

// validate_node_name and validate_filename of each text, "1" or "0" for its
// is_valid_unicode_identifier, then the same of its StringName, six per text. test.gd builds the
// same array from the engine's methods.
bag_replaced_validates :: proc(self: ^Bag, texts: godot.PackedStringArray) -> godot.PackedStringArray {
	texts := texts
	out := PackedStringArray.new()
	for &t in godot.packed_read_string(&texts) {
		n := StringName.new(t)
		defer godot.destroy[.STRING_NAME](&n)
		r := [6]godot.String {
			String.validate_node_name(&t),
			String.validate_filename(&t),
			String.of("1" if String.is_valid_unicode_identifier(&t) else "0"),
			StringName.validate_node_name(&n),
			StringName.validate_filename(&n),
			String.of("1" if StringName.is_valid_unicode_identifier(&n) else "0"),
		}
		for &v in r {
			PackedStringArray.append(&out, v)
			godot.destroy[.STRING](&v)
		}
	}
	return out
}

// is_valid_html_color and is_valid_ip_address of each text, then of its StringName, four per text.
// test.gd builds the same array from the engine's methods.
bag_replaced_validity :: proc(self: ^Bag, texts: godot.PackedStringArray) -> godot.PackedInt64Array {
	texts := texts
	out := PackedInt64Array.new()
	for &t in godot.packed_read_string(&texts) {
		n := StringName.new(t)
		defer godot.destroy[.STRING_NAME](&n)
		r := [4]i64{
			i64(String.is_valid_html_color(&t)),
			i64(String.is_valid_ip_address(&t)),
			i64(StringName.is_valid_html_color(&n)),
			i64(StringName.is_valid_ip_address(&n)),
		}
		for v in r { PackedInt64Array.append(&out, v) }
	}
	return out
}

// Every PackedByteArray decode at each offset of `bytes` from one before the first to one past the
// last: u8, s8, u16, s16, u32, s32, u64, s64, then the bits of half, float and double, eleven per
// offset. test.gd builds the same array from the engine's methods.
bag_replaced_decodes :: proc(self: ^Bag, bytes: godot.PackedByteArray) -> godot.PackedInt64Array {
	bytes := bytes
	out := PackedInt64Array.new()
	for at in -1 ..= PackedByteArray.size(&bytes) {
		r := [11]i64{
			PackedByteArray.decode_u8(&bytes, at),
			PackedByteArray.decode_s8(&bytes, at),
			PackedByteArray.decode_u16(&bytes, at),
			PackedByteArray.decode_s16(&bytes, at),
			PackedByteArray.decode_u32(&bytes, at),
			PackedByteArray.decode_s32(&bytes, at),
			PackedByteArray.decode_u64(&bytes, at),
			PackedByteArray.decode_s64(&bytes, at),
			transmute(i64)PackedByteArray.decode_half(&bytes, at),
			transmute(i64)PackedByteArray.decode_float(&bytes, at),
			transmute(i64)PackedByteArray.decode_double(&bytes, at),
		}
		for v in r { PackedInt64Array.append(&out, v) }
	}
	return out
}

// The bytes a copy of `bytes` holds after each generated PackedByteArray encode in turn, one copy
// after another: encode_u8, s8, u16, s16, u32, s32, u64 and s64 of each of `ints`, then encode_half,
// float and double of each of `floats`. Each copy is encoded at `at` and then at `other`: the first
// encode finds the copy sharing its storage with `bytes`, the second finds it alone when the first
// was in range.
bag_replaced_encodes :: proc(self: ^Bag, bytes: godot.PackedByteArray, ints: godot.PackedInt64Array, floats: godot.PackedFloat64Array, at, other: i64) -> godot.PackedByteArray {
	ints, floats := ints, floats
	out := PackedByteArray.new()
	int_encodes := [8]proc "contextless" (_: ^godot.PackedByteArray, _: i64, _: i64) {
		godot.packed_byte_array_encode_u8, godot.packed_byte_array_encode_s8,
		godot.packed_byte_array_encode_u16, godot.packed_byte_array_encode_s16,
		godot.packed_byte_array_encode_u32, godot.packed_byte_array_encode_s32,
		godot.packed_byte_array_encode_u64, godot.packed_byte_array_encode_s64,
	}
	float_encodes := [3]proc "contextless" (_: ^godot.PackedByteArray, _: i64, _: f64) {
		godot.packed_byte_array_encode_half, godot.packed_byte_array_encode_float, godot.packed_byte_array_encode_double,
	}
	for i in 0 ..< PackedInt64Array.size(&ints) {
		for encode in int_encodes { put_encoded(&out, bytes, at, other, PackedInt64Array.get(&ints, i), encode) }
	}
	for i in 0 ..< PackedFloat64Array.size(&floats) {
		for encode in float_encodes { put_encoded(&out, bytes, at, other, PackedFloat64Array.get(&floats, i), encode) }
	}
	return out
}

// The generated PackedByteArray decode_var, decode_var_size and has_encoded_var of `bytes` at each
// of `offsets`, objects not allowed, each result in turn as the engine's var_to_bytes writes it.
// test.gd builds the same bytes from the engine's methods.
bag_replaced_var_decodes :: proc(self: ^Bag, bytes: godot.PackedByteArray, offsets: godot.PackedInt64Array) -> godot.PackedByteArray {
	bytes, offsets := bytes, offsets
	out := PackedByteArray.new()
	for i in 0 ..< PackedInt64Array.size(&offsets) {
		at := PackedInt64Array.get(&offsets, i)
		r := [3]godot.Variant{
			PackedByteArray.decode_var(&bytes, at, false),
			godot.variant(PackedByteArray.decode_var_size(&bytes, at, false)),
			godot.variant(PackedByteArray.has_encoded_var(&bytes, at, false)),
		}
		for &v in r {
			x := godot.utility_var_to_bytes(v)
			PackedByteArray.append_array(&out, x)
			PackedByteArray.destroy(&x)
			gde.variant_destroy(&v)
		}
	}
	return out
}

// For each of `values`, the bytes a copy of `bytes` holds after the generated PackedByteArray
// encode_var of the value at `at` and then at `other`, objects not allowed, followed by the two
// answers as the engine's var_to_bytes writes them. The first encode finds the copy sharing its
// storage with `bytes`, the second finds it alone when the first was in range.
bag_replaced_var_encodes :: proc(self: ^Bag, bytes: godot.PackedByteArray, values: godot.Array, at, other: i64) -> godot.PackedByteArray {
	values := values
	out := PackedByteArray.new()
	for v in Array.read(&values) {
		x := PackedByteArray.new(bytes)
		r := [2]i64{PackedByteArray.encode_var(&x, at, v, false), PackedByteArray.encode_var(&x, other, v, false)}
		PackedByteArray.append_array(&out, x)
		PackedByteArray.destroy(&x)
		for n in r {
			y := godot.utility_var_to_bytes(godot.variant(n))
			PackedByteArray.append_array(&out, y)
			PackedByteArray.destroy(&y)
		}
	}
	return out
}

// The generated PackedByteArray to_int32_array, to_int64_array, to_float32_array,
// to_float64_array, to_vector2_array, to_vector3_array, to_vector4_array and to_color_array of
// `bytes`, each as the engine's var_to_bytes writes it. test.gd builds the same bytes from the
// engine's methods.
bag_replaced_recasts :: proc(self: ^Bag, bytes: godot.PackedByteArray) -> godot.PackedByteArray {
	bytes := bytes
	r := [8]godot.Variant{
		godot.variant(PackedByteArray.to_int32_array(&bytes)),
		godot.variant(PackedByteArray.to_int64_array(&bytes)),
		godot.variant(PackedByteArray.to_float32_array(&bytes)),
		godot.variant(PackedByteArray.to_float64_array(&bytes)),
		godot.variant(PackedByteArray.to_vector2_array(&bytes)),
		godot.variant(PackedByteArray.to_vector3_array(&bytes)),
		godot.variant(PackedByteArray.to_vector4_array(&bytes)),
		godot.variant(PackedByteArray.to_color_array(&bytes)),
	}
	out := PackedByteArray.new()
	for &v in r {
		x := godot.utility_var_to_bytes(v)
		PackedByteArray.append_array(&out, x)
		PackedByteArray.destroy(&x)
		gde.variant_destroy(&v)
	}
	return out
}

// The generated to_byte_array of each argument in turn, each byte array preceded by its size as
// four bytes, so test.gd can tell where one ends.
bag_replaced_byte_arrays :: proc(self: ^Bag, i32s: godot.PackedInt32Array, i64s: godot.PackedInt64Array, f32s: godot.PackedFloat32Array, f64s: godot.PackedFloat64Array, v2s: godot.PackedVector2Array, v3s: godot.PackedVector3Array, colors: godot.PackedColorArray, v4s: godot.PackedVector4Array, strs: godot.PackedStringArray) -> godot.PackedByteArray {
	i32s, i64s, f32s, f64s, v2s, v3s, colors, v4s, strs := i32s, i64s, f32s, f64s, v2s, v3s, colors, v4s, strs
	r := [9]godot.PackedByteArray{
		PackedInt32Array.to_byte_array(&i32s),
		PackedInt64Array.to_byte_array(&i64s),
		PackedFloat32Array.to_byte_array(&f32s),
		PackedFloat64Array.to_byte_array(&f64s),
		PackedVector2Array.to_byte_array(&v2s),
		PackedVector3Array.to_byte_array(&v3s),
		PackedColorArray.to_byte_array(&colors),
		PackedVector4Array.to_byte_array(&v4s),
		PackedStringArray.to_byte_array(&strs),
	}
	out := PackedByteArray.new()
	for &x in r {
		n := PackedByteArray.size(&x)
		at := PackedByteArray.size(&out)
		PackedByteArray.resize(&out, at + 4)
		PackedByteArray.encode_u32(&out, at, n)
		PackedByteArray.append_array(&out, x)
		PackedByteArray.destroy(&x)
	}
	return out
}

// The generated insert, remove_at and erase run on each argument in turn: `ops` holds triples of a
// kind, 0 insert, 1 remove_at and 2 erase, an index, taken modulo the sizes it may be, and a value,
// which `move_value` makes an element. Each runs on a copy sharing its storage with test.gd's
// array, so the first write finds it shared. The result is var_to_bytes of each array after its
// ops, then of what each op returned.
bag_replaced_moves :: proc(self: ^Bag, ops: godot.PackedInt64Array, bytes: godot.PackedByteArray, i32s: godot.PackedInt32Array, i64s: godot.PackedInt64Array, f32s: godot.PackedFloat32Array, f64s: godot.PackedFloat64Array, v2s: godot.PackedVector2Array, v3s: godot.PackedVector3Array, colors: godot.PackedColorArray, v4s: godot.PackedVector4Array) -> godot.PackedByteArray {
	ops := ops
	steps := godot.packed_read(&ops)
	out := PackedByteArray.new()
	// Copies, which share the storage and own a reference: the arguments are borrowed.
	our_bytes := PackedByteArray.new(bytes)
	our_i32s := PackedInt32Array.new(i32s)
	our_i64s := PackedInt64Array.new(i64s)
	our_f32s := PackedFloat32Array.new(f32s)
	our_f64s := PackedFloat64Array.new(f64s)
	our_v2s := PackedVector2Array.new(v2s)
	our_v3s := PackedVector3Array.new(v3s)
	our_colors := PackedColorArray.new(colors)
	our_v4s := PackedVector4Array.new(v4s)
	moves(&out, steps, &our_bytes, godot.packed_byte_array_insert, godot.packed_byte_array_remove_at, godot.packed_byte_array_erase, godot.packed_byte_array_destroy, proc(v: i64) -> i64 { return v })
	moves(&out, steps, &our_i32s, godot.packed_int32_array_insert, godot.packed_int32_array_remove_at, godot.packed_int32_array_erase, godot.packed_int32_array_destroy, proc(v: i64) -> i64 { return v })
	moves(&out, steps, &our_i64s, godot.packed_int64_array_insert, godot.packed_int64_array_remove_at, godot.packed_int64_array_erase, godot.packed_int64_array_destroy, proc(v: i64) -> i64 { return v })
	moves(&out, steps, &our_f32s, godot.packed_float32_array_insert, godot.packed_float32_array_remove_at, godot.packed_float32_array_erase, godot.packed_float32_array_destroy, move_value)
	moves(&out, steps, &our_f64s, godot.packed_float64_array_insert, godot.packed_float64_array_remove_at, godot.packed_float64_array_erase, godot.packed_float64_array_destroy, move_value)
	moves(&out, steps, &our_v2s, godot.packed_vector2_array_insert, godot.packed_vector2_array_remove_at, godot.packed_vector2_array_erase, godot.packed_vector2_array_destroy, proc(v: i64) -> godot.Vector2 { return {f32(move_value(v)), 1} })
	moves(&out, steps, &our_v3s, godot.packed_vector3_array_insert, godot.packed_vector3_array_remove_at, godot.packed_vector3_array_erase, godot.packed_vector3_array_destroy, proc(v: i64) -> godot.Vector3 { return {1, f32(move_value(v)), 2} })
	moves(&out, steps, &our_colors, godot.packed_color_array_insert, godot.packed_color_array_remove_at, godot.packed_color_array_erase, godot.packed_color_array_destroy, proc(v: i64) -> godot.Color { return {0, 0, 0, f32(move_value(v))} })
	moves(&out, steps, &our_v4s, godot.packed_vector4_array_insert, godot.packed_vector4_array_remove_at, godot.packed_vector4_array_erase, godot.packed_vector4_array_destroy, proc(v: i64) -> godot.Vector4 { return {f32(move_value(v)), 0, f32(move_value(v)), 0} })
	return out
}

// The float test.gd's `_move_elem` gives for `v`: GDScript's NAN for 99, -0 for 98, `v` itself
// otherwise.
move_value :: proc(v: i64) -> f64 {
	return transmute(f64)u64(0x7ff8000000000000) if v == 99 else -0.0 if v == 98 else f64(v)
}

// `ops` run on `a`, then var_to_bytes of `a` and of what each op returned, an insert's Error and an
// erase's bool as 0 or 1, -1 for a remove_at and -2 for one skipped on an empty `a`, appended to `out`; `a` is destroyed.
moves :: proc(out: ^godot.PackedByteArray, ops: []i64, a: ^$A, insert: proc "contextless" (_: ^A, _: i64, _: $V) -> i64, remove_at: proc "contextless" (_: ^A, _: i64), erase: proc "contextless" (_: ^A, _: V) -> bool, destroy: proc "contextless" (_: ^A), value: proc(_: i64) -> V) {
	got := PackedInt64Array.new()
	for i := 0; i + 2 < len(ops); i += 3 {
		r: i64 = -1
		n := i64(len(godot.packed_read(a)))
		switch {
		case ops[i] == 0: r = insert(a, ops[i + 1] % (n + 1), value(ops[i + 2]))
		case ops[i] == 1 && n > 0: remove_at(a, ops[i + 1] % n)
		case ops[i] == 1: r = -2
		case: r = 1 if erase(a, value(ops[i + 2])) else 0
		}
		PackedInt64Array.push_back(&got, r)
	}
	for v in ([2]godot.Variant{godot.variant(a^), godot.variant(got)}) {
		v := v
		x := godot.utility_var_to_bytes(v)
		PackedByteArray.append_array(out, x)
		PackedByteArray.destroy(&x)
		gde.variant_destroy(&v)
	}
	PackedInt64Array.destroy(&got)
	destroy(a)
}

// The bytes a copy of `bytes` holds after the generated PackedByteArray bswap16, then of another
// copy after bswap32, then of a third after bswap64. Each copy is swapped at `offset` for `count`
// values and then at `other` for `other_count`: the first swap finds the copy sharing its storage
// with `bytes`, the second finds it alone when the first changed it.
bag_replaced_bswaps :: proc(self: ^Bag, bytes: godot.PackedByteArray, offset, count, other, other_count: i64) -> godot.PackedByteArray {
	out := PackedByteArray.new()
	swaps := [3]proc "contextless" (_: ^godot.PackedByteArray, _: i64, _: i64) {
		godot.packed_byte_array_bswap16, godot.packed_byte_array_bswap32, godot.packed_byte_array_bswap64,
	}
	for swap in swaps {
		x := PackedByteArray.new(bytes)
		swap(&x, offset, count)
		swap(&x, other, other_count)
		PackedByteArray.append_array(&out, x)
		PackedByteArray.destroy(&x)
	}
	return out
}

// Appends to `out` the bytes of a copy of `bytes` after `encode` of `v` at `at` and then at `other`.
put_encoded :: proc(out: ^godot.PackedByteArray, bytes: godot.PackedByteArray, at, other: i64, v: $V,
	encode: proc "contextless" (_: ^godot.PackedByteArray, _: i64, _: V)) {
	x := PackedByteArray.new(bytes)
	encode(&x, at, v)
	encode(&x, other, v)
	PackedByteArray.append_array(out, x)
	PackedByteArray.destroy(&x)
}

// What `a` and `d` say of themselves: Array is_typed, get_typed_builtin and is_read_only, then
// Dictionary is_typed, is_typed_key, is_typed_value, get_typed_key_builtin,
// get_typed_value_builtin and is_read_only. test.gd builds the same array from the engine's methods.
bag_replaced_container_flags :: proc(self: ^Bag, a: godot.Array, d: godot.Dictionary) -> godot.PackedInt64Array {
	a, d := a, d
	out := PackedInt64Array.new()
	r := [9]i64{
		i64(Array.is_typed(&a)),
		Array.get_typed_builtin(&a),
		i64(Array.is_read_only(&a)),
		i64(Dictionary.is_typed(&d)),
		i64(Dictionary.is_typed_key(&d)),
		i64(Dictionary.is_typed_value(&d)),
		Dictionary.get_typed_key_builtin(&d),
		Dictionary.get_typed_value_builtin(&d),
		i64(Dictionary.is_read_only(&d)),
	}
	for v in r { PackedInt64Array.append(&out, v) }
	return out
}

// Whether `a` and `b`, then `d` and `e`, are typed alike: Array is_same_typed, then Dictionary
// is_same_typed, is_same_typed_key and is_same_typed_value. test.gd builds the same array from the
// engine's methods.
bag_replaced_same_typed :: proc(self: ^Bag, a, b: godot.Array, d, e: godot.Dictionary) -> godot.PackedInt64Array {
	a, d := a, d
	out := PackedInt64Array.new()
	r := [4]i64{
		i64(Array.is_same_typed(&a, b)),
		i64(Dictionary.is_same_typed(&d, e)),
		i64(Dictionary.is_same_typed_key(&d, e)),
		i64(Dictionary.is_same_typed_value(&d, e)),
	}
	for v in r { PackedInt64Array.append(&out, v) }
	return out
}

// What `c` and `s` say of themselves: Callable is_null, is_custom, is_standard, get_object_id, hash,
// get_bound_arguments_count, get_unbound_arguments_count and the hash of get_method, then Signal
// is_null, get_object_id and the hash of get_name. test.gd builds the same array from the engine's
// methods.
bag_replaced_callables :: proc(self: ^Bag, c: godot.Callable, s: godot.Signal) -> godot.PackedInt64Array {
	c, s := c, s
	out := PackedInt64Array.new()
	method := Callable.get_method(&c)
	name := Signal.get_name(&s)
	r := [11]i64{
		i64(Callable.is_null(&c)),
		i64(Callable.is_custom(&c)),
		i64(Callable.is_standard(&c)),
		Callable.get_object_id(&c),
		Callable.hash(&c),
		Callable.get_bound_arguments_count(&c),
		Callable.get_unbound_arguments_count(&c),
		StringName.hash(&method),
		i64(Signal.is_null(&s)),
		Signal.get_object_id(&s),
		StringName.hash(&name),
	}
	StringName.destroy(&method)
	StringName.destroy(&name)
	for v in r { PackedInt64Array.append(&out, v) }
	return out
}

// Callable.create of `variant` and `method`. test.gd compares it with the engine's.
bag_replaced_callable_create :: proc(self: ^Bag, variant: godot.Variant, method: godot.StringName) -> godot.Callable {
	return Callable.create(variant, method)
}

// PackedByteArray.decompress of `bytes` into at most `size` bytes in compression mode `mode`, or
// decompress_dynamic with `size` as its limit when `grow`. test.gd compares it with the engine's.
// `godot.decompressed_in_house`, a static method: how many decompress calls decoded in house, in
// a debug build.
bag_decompressed_in_house :: proc() -> i64 {
	return godot.decompressed_in_house
}

bag_replaced_decompress :: proc(self: ^Bag, bytes: godot.PackedByteArray, size, mode: i64, grow: bool) -> godot.PackedByteArray {
	bytes := bytes
	if grow { return PackedByteArray.decompress_dynamic(&bytes, size, mode) }
	return PackedByteArray.decompress(&bytes, size, mode)
}

// get_as_property_path of each text's NodePath, then for each three ints of `jobs`, a text's index,
// a begin and an end, slice of that text's NodePath. test.gd builds the same array from the
// engine's methods.
// The one Multimesh_Batch the multimesh test procs share between calls.
multimesh_test_batch: godot.Multimesh_Batch

// Writes every instance of `multimesh` through a new Multimesh_Batch and sends it: instance i's
// transform from the columns axes[4i], axes[4i+1], axes[4i+2] and origin axes[4i+3] (their x and y
// alone for a 2D batch), its color tints[2i] and custom data tints[2i+1] when used, written by the
// slice puts. `interpolated` as `multimesh_batch_make` takes it; an interpolated fill is sent with
// `teleport`. `visible` as `multimesh_batch_send` takes it.
bag_multimesh_fill :: proc(self: ^Bag, multimesh: godot.RID, is_2d, colors, custom, allocate, interpolated: bool, axes: godot.PackedVector3Array, tints: godot.PackedColorArray, visible: i64) {
	axes, tints := axes, tints
	godot.multimesh_batch_destroy(&multimesh_test_batch)
	vs := godot.packed_read_vector3(&axes)
	cs := godot.packed_read_color(&tints)
	n := len(vs) / 4
	b := godot.multimesh_batch_make(multimesh, n, is_2d, colors, custom, allocate, interpolated)
	multimesh_test_batch = b
	b2 := &multimesh_test_batch
	if is_2d {
		ts := make([]godot.Transform2D, n, context.temp_allocator)
		for &t, i in ts { t = Transform2D.new(vs[4 * i].xy, vs[4 * i + 1].xy, vs[4 * i + 3].xy) }
		godot.multimesh_put_transforms_2d(b2, 0, ts)
	} else {
		ts := make([]godot.Transform3D, n, context.temp_allocator)
		for &t, i in ts { t = Transform3D.new(vs[4 * i], vs[4 * i + 1], vs[4 * i + 2], vs[4 * i + 3]) }
		godot.multimesh_put_transforms(b2, 0, ts)
	}
	split := make([]godot.Color, 2 * n, context.temp_allocator)
	for i in 0 ..< n { split[i], split[n + i] = cs[2 * i], cs[2 * i + 1] }
	if colors { godot.multimesh_put_colors(b2, 0, split[:n]) }
	if custom { godot.multimesh_put_customs(b2, 0, split[n:]) }
	godot.multimesh_batch_send(b2, int(visible), teleport = interpolated)
}

// Moves the instances `bag_multimesh_fill` last wrote to `origins` (their x and y alone for a 2D
// batch), bases kept, and sends the batch again. `teleport` of -1 blends every instance from the
// tick before, -2 teleports them all through the send, and 0 or more teleports that instance alone
// through `multimesh_batch_teleport`.
bag_multimesh_move :: proc(self: ^Bag, origins: godot.PackedVector3Array, visible, teleport: i64) {
	origins := origins
	b := &multimesh_test_batch
	os := godot.packed_read_vector3(&origins)
	if b.is_2d {
		for o, i in os { godot.multimesh_put_origin_2d(b, i, o.xy) }
	} else {
		godot.multimesh_put_origins(b, 0, os)
	}
	godot.multimesh_batch_send(b, int(visible), teleport = teleport == -2)
	if teleport >= 0 { godot.multimesh_batch_teleport(b, int(teleport)) }
}

// Frees the shared batch.
bag_multimesh_done :: proc(self: ^Bag) { godot.multimesh_batch_destroy(&multimesh_test_batch) }

// The canvas items `canvas_place` made for canvas_render_test.gd, which reads back where they drew.
CANVAS_ITEMS :: 29
canvas_test_items: [CANVAS_ITEMS]godot.RID

// Where item `i` of `canvas_place` draws its 4-pixel square, and the color it draws it in.
canvas_test_at :: proc(i: int) -> godot.Vector2 { return {20 + 10 * f32(i % 10), 20 + 10 * f32(i / 10)} }
canvas_test_tint :: proc(i: int) -> godot.Color { return {f32(i + 1) / 32, 0.5, 1 - f32(i) / 32, 1} }

// Makes CANVAS_ITEMS canvas items under `canvas`, each drawing a white square, through
// `canvas_items_make`, then moves them twice with `canvas_items_set_transforms` (first all to one
// far spot), tints them with `canvas_items_set_modulates`, hides items 17 on and shows 23 on again
// with `canvas_items_set_visible`. Free with `canvas_done`.
bag_canvas_place :: proc(self: ^Bag, canvas: godot.RID) {
	rs := RenderingServer.singleton()
	items := canvas_test_items[:]
	godot.canvas_items_make(canvas, items)
	for r in items { RenderingServer.canvas_item_add_rect(rs, r, {{-2, -2}, {4, 4}}, {1, 1, 1, 1}, false) }
	ts: [CANVAS_ITEMS]godot.Transform2D
	tints: [CANVAS_ITEMS]godot.Color
	for &t in ts { t = {{1, 0}, {0, 1}, {500, 400}} }
	godot.canvas_items_set_transforms(items, ts[:])
	for i in 0 ..< CANVAS_ITEMS {
		ts[i].origin = canvas_test_at(i)
		tints[i] = canvas_test_tint(i)
	}
	godot.canvas_items_set_transforms(items, ts[:])
	godot.canvas_items_set_modulates(items, tints[:])
	godot.canvas_items_set_visible(items[17:], false)
	godot.canvas_items_set_visible(items[23:], true)
}

bag_canvas_done :: proc(self: ^Bag) { godot.canvas_items_free(canvas_test_items[:]) }

// The omni lights `light_place` made for light_render_test.gd, which reads back what they lit.
LIGHTS :: 5
light_test_lights, light_test_instances: [LIGHTS]godot.RID

// Makes LIGHTS omni lights in `scenario` through `lights_make`, moves them all to one far spot and
// then each to its own, half a unit above x = -8, -4, 0, 4 and 8 on the plane z = 0, with
// `instances_set_transforms`, colors them red, green, blue, white and white with
// `lights_set_colors`, gives them range 1.5 and energy 2 with `lights_set_params`, then through
// sub-slices puts out light 3 (energy 0) and moves light 4 back to the far spot. Free with
// `light_done`.
bag_light_place :: proc(self: ^Bag, scenario: godot.RID) {
	lights, instances := light_test_lights[:], light_test_instances[:]
	godot.lights_make(.LIGHT_OMNI, scenario, lights, instances)
	far := godot.Transform3D{basis = godot.Basis_IDENTITY, origin = {100, 0.5, 0}}
	ts := [LIGHTS]godot.Transform3D{far, far, far, far, far}
	godot.instances_set_transforms(instances, ts[:])
	for &t, i in ts { t.origin = {-8 + 4 * f32(i), 0.5, 0} }
	godot.instances_set_transforms(instances, ts[:])
	colors := [LIGHTS]godot.Color{{1, 0, 0, 1}, {0, 1, 0, 1}, {0, 0, 1, 1}, {1, 1, 1, 1}, {1, 1, 1, 1}}
	godot.lights_set_colors(lights, colors[:])
	ranges := [LIGHTS]f32{1.5, 1.5, 1.5, 1.5, 1.5}
	energies := [LIGHTS]f32{2, 2, 2, 2, 2}
	godot.lights_set_params(lights, .LIGHT_PARAM_RANGE, ranges[:])
	godot.lights_set_params(lights, .LIGHT_PARAM_ENERGY, energies[:])
	out := [1]f32{0}
	godot.lights_set_params(lights[3:4], .LIGHT_PARAM_ENERGY, out[:])
	godot.instances_set_transforms(instances[4:], {far})
}

bag_light_done :: proc(self: ^Bag) { godot.lights_free(light_test_lights[:], light_test_instances[:]) }

// The spot, directional and directional canvas lights `light_kinds_place` made for
// light_kinds_render_test.gd, which reads back what they lit, two of each kind.
kinds_spots, kinds_spot_instances: [2]godot.RID
kinds_suns, kinds_sun_instances: [2]godot.RID
kinds_canvas_suns: [2]godot.RID

// Light pointing down, its -Z along world -Y, and light pointing up.
KINDS_DOWN :: godot.Basis{{1, 0, 0}, {0, 0, 1}, {0, -1, 0}}
KINDS_UP :: godot.Basis{{1, 0, 0}, {0, 0, -1}, {0, 1, 0}}

// Makes two spot lights in `spot_scenario` through `lights_make`, 3 units above x = -6 and x = 4
// on the plane z = 0, the red one pointing down and the green one up, with range 6, a 20 degree
// cone and energy 4 through `lights_set_params`. Makes two directional lights in `sun_scenario`,
// the blue one shining down and the red one up. Makes two directional canvas lights on `canvas`
// through `canvas_lights_make`, red and green, and turns the green one off. Free with
// `light_kinds_done`.
bag_light_kinds_place :: proc(self: ^Bag, spot_scenario, sun_scenario, canvas: godot.RID) {
	spots, spot_instances := kinds_spots[:], kinds_spot_instances[:]
	godot.lights_make(.LIGHT_SPOT, spot_scenario, spots, spot_instances)
	spot_ts := [2]godot.Transform3D{{basis = KINDS_DOWN, origin = {-6, 3, 0}}, {basis = KINDS_UP, origin = {4, 3, 0}}}
	godot.instances_set_transforms(spot_instances, spot_ts[:])
	spot_colors := [2]godot.Color{{1, 0, 0, 1}, {0, 1, 0, 1}}
	godot.lights_set_colors(spots, spot_colors[:])
	ranges := [2]f32{6, 6}
	angles := [2]f32{20, 20}
	energies := [2]f32{4, 4}
	godot.lights_set_params(spots, .LIGHT_PARAM_RANGE, ranges[:])
	godot.lights_set_params(spots, .LIGHT_PARAM_SPOT_ANGLE, angles[:])
	godot.lights_set_params(spots, .LIGHT_PARAM_ENERGY, energies[:])

	suns, sun_instances := kinds_suns[:], kinds_sun_instances[:]
	godot.lights_make(.LIGHT_DIRECTIONAL, sun_scenario, suns, sun_instances)
	sun_ts := [2]godot.Transform3D{{basis = KINDS_DOWN}, {basis = KINDS_UP}}
	godot.instances_set_transforms(sun_instances, sun_ts[:])
	sun_colors := [2]godot.Color{{0, 0, 1, 1}, {1, 0, 0, 1}}
	godot.lights_set_colors(suns, sun_colors[:])

	canvas_suns := kinds_canvas_suns[:]
	godot.canvas_lights_make(.CANVAS_LIGHT_MODE_DIRECTIONAL, canvas, {}, canvas_suns)
	canvas_colors := [2]godot.Color{{1, 0, 0, 1}, {0, 1, 0, 1}}
	godot.canvas_lights_set_colors(canvas_suns, canvas_colors[:])
	off := [1]bool{false}
	godot.canvas_lights_set_enabled(canvas_suns[1:], off[:])
}

bag_light_kinds_done :: proc(self: ^Bag) {
	godot.lights_free(kinds_spots[:], kinds_spot_instances[:])
	godot.lights_free(kinds_suns[:], kinds_sun_instances[:])
	godot.canvas_lights_free(kinds_canvas_suns[:])
}

// The area lights `area_light_place` made for area_light_render_test.gd, which reads back what
// they lit.
area_test_lights, area_test_instances: [3]godot.RID

// Makes three area lights in `scenario` through `lights_make`, pointing down 1 unit above x = -3,
// 3 and 9 on the plane z = 0, each with range 5 through `lights_set_params` and lighting only
// render layer 2, 3 or 4 through `lights_set_cull_masks`, so each lights only the floor under it.
// The first keeps the server's area defaults; the others are 4 by 4 through
// `lights_set_area_sizes`, the second not normalized through `lights_set_area_normalize_energies`.
// Free with `area_light_done`.
bag_area_light_place :: proc(self: ^Bag, scenario: godot.RID) {
	lights, instances := area_test_lights[:], area_test_instances[:]
	godot.lights_make(.LIGHT_AREA, scenario, lights, instances)
	ts := [3]godot.Transform3D{{basis = KINDS_DOWN, origin = {-3, 1, 0}}, {basis = KINDS_DOWN, origin = {3, 1, 0}}, {basis = KINDS_DOWN, origin = {9, 1, 0}}}
	godot.instances_set_transforms(instances, ts[:])
	ranges := [3]f32{5, 5, 5}
	godot.lights_set_params(lights, .LIGHT_PARAM_RANGE, ranges[:])
	masks := [3]u32{1 << 1, 1 << 2, 1 << 3}
	godot.lights_set_cull_masks(lights, masks[:])
	sizes := [2]godot.Vector2{{4, 4}, {4, 4}}
	godot.lights_set_area_sizes(lights[1:], sizes[:])
	normalize := [1]bool{false}
	godot.lights_set_area_normalize_energies(lights[1:2], normalize[:])
}

bag_area_light_done :: proc(self: ^Bag) { godot.lights_free(area_test_lights[:], area_test_instances[:]) }

// The omni and directional lights `light_looks_place` made for light_looks_render_test.gd,
// which reads back what they lit.
looks_omnis, looks_omni_instances: [4]godot.RID
looks_suns, looks_sun_instances: [1]godot.RID

// Makes four omni lights in `scenario` through `lights_make`, all range 1.5 and energy 2 through
// `lights_set_params`, half a unit above the plane:
// - a white one and a green one together at (x, z) = (-6, -4), the green one negative;
// - a red one at (0, -4) on no render layer;
// - a red one at (6, -4) fading from 2 units off the camera over 1 more.
// Makes a blue directional light shining down in `sun_scenario` that lights the sky only. Free with `light_looks_done`.
bag_light_looks_place :: proc(self: ^Bag, scenario, sun_scenario: godot.RID) {
	omnis := looks_omnis[:]
	godot.lights_make(.LIGHT_OMNI, scenario, omnis, looks_omni_instances[:])
	omni_ts := [4]godot.Transform3D{{basis = KINDS_DOWN, origin = {-6, 0.5, -4}}, {basis = KINDS_DOWN, origin = {-6, 0.5, -4}}, {basis = KINDS_DOWN, origin = {0, 0.5, -4}}, {basis = KINDS_DOWN, origin = {6, 0.5, -4}}}
	godot.instances_set_transforms(looks_omni_instances[:], omni_ts[:])
	colors := [4]godot.Color{{1, 1, 1, 1}, {0, 1, 0, 1}, {1, 0, 0, 1}, {1, 0, 0, 1}}
	godot.lights_set_colors(omnis, colors[:])
	ranges := [4]f32{1.5, 1.5, 1.5, 1.5}
	energies := [4]f32{2, 2, 2, 2}
	godot.lights_set_params(omnis, .LIGHT_PARAM_RANGE, ranges[:])
	godot.lights_set_params(omnis, .LIGHT_PARAM_ENERGY, energies[:])
	negative := [1]bool{true}
	godot.lights_set_negatives(omnis[1:2], negative[:])
	masks := [1]u32{0}
	godot.lights_set_cull_masks(omnis[2:3], masks[:])
	fading := [1]bool{true}
	begins := [1]f32{2}
	shadows := [1]f32{2}
	lengths := [1]f32{1}
	godot.lights_set_distance_fades(omnis[3:4], fading[:], begins[:], shadows[:], lengths[:])

	suns := looks_suns[:]
	godot.lights_make(.LIGHT_DIRECTIONAL, sun_scenario, suns, looks_sun_instances[:])
	sun_ts := [1]godot.Transform3D{{basis = KINDS_DOWN}}
	godot.instances_set_transforms(looks_sun_instances[:], sun_ts[:])
	sun_colors := [1]godot.Color{{0, 0, 1, 1}}
	godot.lights_set_colors(suns, sun_colors[:])
	sky := [1]godot.RenderingServer_LightDirectionalSkyMode{.LIGHT_DIRECTIONAL_SKY_MODE_SKY_ONLY}
	godot.lights_set_directional_sky_modes(suns, sky[:])
}

bag_light_looks_done :: proc(self: ^Bag) {
	godot.lights_free(looks_suns[:], looks_sun_instances[:])
	godot.lights_free(looks_omnis[:], looks_omni_instances[:])
}

// The omni and directional lights `light_shadows_place` made for light_shadows_render_test.gd,
// which reads back the shadows they cast.
shadows_omnis, shadows_omni_instances: [5]godot.RID
shadows_suns, shadows_sun_instances: [2]godot.RID
// A directional light's basis turned 60 degrees down from the horizon, shining toward -z.
SHADOWS_SLANT :: godot.Basis{{1, 0, 0}, {0, 0.5, 0.8660254}, {0, -0.8660254, 0.5}}

// Makes four white omni lights in `scenario` through `lights_make`, 1.5 units above the plane at
// (x, z) = (-6, -4), (0, -4), (6, -4) and (6, 4), range 3 and energy 4, and a fifth in
// `omni_scenario` 1 unit above the origin, its Z axis along the world's, range 12 and energy 8.
// All cast shadows in cube mode, through `lights_set_shadows` and `lights_set_omni_shadow_modes`:
// - the second casts only from layer 2, through `lights_set_shadow_caster_masks`;
// - the third casts from faces turned away from it, through `lights_set_reverse_cull_faces`;
// - the fourth projects `projector`, through `lights_set_projectors`.
// Makes a white directional light, energy 4, slanting down toward -z and casting shadows out to
// 1000 units, its first split ending 20 units out, in each of `split2_scenario` and
// `split4_scenario`, in 2 and 4 splits through `lights_set_directional_shadow_modes`, the second
// blending them through `lights_set_directional_blend_splits`. Free with `light_shadows_done`.
bag_light_shadows_place :: proc(self: ^Bag, scenario, omni_scenario, split2_scenario, split4_scenario, projector: godot.RID) {
	omnis := shadows_omnis[:]
	godot.lights_make(.LIGHT_OMNI, scenario, omnis[:4], shadows_omni_instances[:4])
	godot.lights_make(.LIGHT_OMNI, omni_scenario, omnis[4:], shadows_omni_instances[4:])
	ident := godot.Basis_IDENTITY
	omni_ts := [5]godot.Transform3D{{ident, {-6, 1.5, -4}}, {ident, {0, 1.5, -4}}, {ident, {6, 1.5, -4}}, {ident, {6, 1.5, 4}}, {ident, {0, 1, 0}}}
	godot.instances_set_transforms(shadows_omni_instances[:], omni_ts[:])
	ranges := [5]f32{3, 3, 3, 3, 12}
	energies := [5]f32{4, 4, 4, 4, 8}
	godot.lights_set_params(omnis, .LIGHT_PARAM_RANGE, ranges[:])
	godot.lights_set_params(omnis, .LIGHT_PARAM_ENERGY, energies[:])
	on := [5]bool{true, true, true, true, true}
	godot.lights_set_shadows(omnis, on[:])
	cube := [5]godot.RenderingServer_LightOmniShadowMode{.LIGHT_OMNI_SHADOW_CUBE, .LIGHT_OMNI_SHADOW_CUBE, .LIGHT_OMNI_SHADOW_CUBE, .LIGHT_OMNI_SHADOW_CUBE, .LIGHT_OMNI_SHADOW_CUBE}
	godot.lights_set_omni_shadow_modes(omnis, cube[:])
	masks := [1]u32{2}
	godot.lights_set_shadow_caster_masks(omnis[1:2], masks[:])
	godot.lights_set_reverse_cull_faces(omnis[2:3], on[:1])
	projectors := [1]godot.RID{projector}
	godot.lights_set_projectors(omnis[3:4], projectors[:])

	suns := shadows_suns[:]
	godot.lights_make(.LIGHT_DIRECTIONAL, split2_scenario, suns[:1], shadows_sun_instances[:1])
	godot.lights_make(.LIGHT_DIRECTIONAL, split4_scenario, suns[1:], shadows_sun_instances[1:])
	sun_ts := [2]godot.Transform3D{{basis = SHADOWS_SLANT}, {basis = SHADOWS_SLANT}}
	godot.instances_set_transforms(shadows_sun_instances[:], sun_ts[:])
	sun_energies := [2]f32{4, 4}
	distances := [2]f32{1000, 1000}
	first_splits := [2]f32{0.02, 0.02}
	godot.lights_set_params(suns, .LIGHT_PARAM_ENERGY, sun_energies[:])
	godot.lights_set_params(suns, .LIGHT_PARAM_SHADOW_MAX_DISTANCE, distances[:])
	godot.lights_set_params(suns, .LIGHT_PARAM_SHADOW_SPLIT_1_OFFSET, first_splits[:])
	godot.lights_set_shadows(suns, on[:2])
	modes := [2]godot.RenderingServer_LightDirectionalShadowMode{.LIGHT_DIRECTIONAL_SHADOW_PARALLEL_2_SPLITS, .LIGHT_DIRECTIONAL_SHADOW_PARALLEL_4_SPLITS}
	godot.lights_set_directional_shadow_modes(suns, modes[:])
	godot.lights_set_directional_blend_splits(suns[1:], on[:1])
}

bag_light_shadows_done :: proc(self: ^Bag) {
	godot.lights_free(shadows_suns[:], shadows_sun_instances[:])
	godot.lights_free(shadows_omnis[:], shadows_omni_instances[:])
}

// The spot lights `light_gi_place` made for light_gi_render_test.gd, which reads back what they
// bounce through SDFGI.
gi_spots, gi_spot_instances: [3]godot.RID

// Makes a white spot light in each of `disabled_scenario`, `static_scenario` and
// `cascade_scenario` through `lights_make`, 2.5 units above the origin pointing down, range 4,
// angle 30 and energy 8. The first takes no global illumination and the second only static
// global illumination, through `lights_set_bake_modes`; the third bounces into SDFGI's cascade 0
// only, through `lights_set_max_sdfgi_cascades`. `light_gi_dim` turns the second off. Free with
// `light_gi_done`.
bag_light_gi_place :: proc(self: ^Bag, disabled_scenario, static_scenario, cascade_scenario: godot.RID) {
	spots := gi_spots[:]
	godot.lights_make(.LIGHT_SPOT, disabled_scenario, spots[0:1], gi_spot_instances[0:1])
	godot.lights_make(.LIGHT_SPOT, static_scenario, spots[1:2], gi_spot_instances[1:2])
	godot.lights_make(.LIGHT_SPOT, cascade_scenario, spots[2:3], gi_spot_instances[2:3])
	ts := [3]godot.Transform3D{{KINDS_DOWN, {0, 2.5, 0}}, {KINDS_DOWN, {0, 2.5, 0}}, {KINDS_DOWN, {0, 2.5, 0}}}
	godot.instances_set_transforms(gi_spot_instances[:], ts[:])
	ranges := [3]f32{4, 4, 4}
	angles := [3]f32{30, 30, 30}
	energies := [3]f32{8, 8, 8}
	godot.lights_set_params(spots, .LIGHT_PARAM_RANGE, ranges[:])
	godot.lights_set_params(spots, .LIGHT_PARAM_SPOT_ANGLE, angles[:])
	godot.lights_set_params(spots, .LIGHT_PARAM_ENERGY, energies[:])
	modes := [2]godot.RenderingServer_LightBakeMode{.LIGHT_BAKE_DISABLED, .LIGHT_BAKE_STATIC}
	godot.lights_set_bake_modes(spots[:2], modes[:])
	cascades := [1]u32{0}
	godot.lights_set_max_sdfgi_cascades(spots[2:], cascades[:])
}

// Turns the static spot light `light_gi_place` made down to energy 0 through `lights_set_params`.
bag_light_gi_dim :: proc(self: ^Bag) {
	off := [1]f32{0}
	godot.lights_set_params(gi_spots[1:2], .LIGHT_PARAM_ENERGY, off[:])
}

bag_light_gi_done :: proc(self: ^Bag) {
	godot.lights_free(gi_spots[:], gi_spot_instances[:])
}

// The lightmaps `lightmap_place` made for lightmap_render_test.gd, which reads back what they lit.
lightmap_test_maps, lightmap_test_instances: [2]godot.RID

// Makes a lightmap in each of `scenario` and `exposure_scenario` through `lightmaps_make`, both
// holding `texture`, a plain-color Texture2DArray, through `lightmaps_set_textures`; the second
// says it was baked at exposure 2 through `lightmaps_set_baked_exposure_normalizations`. Then,
// through `instances_set_lightmaps`, the geometry instances `full`, `half` and `layer` read the
// first lightmap: `full` all of layer 0, `half` the left half of layer 0, `layer` all of layer 1;
// and `exposed` reads all of layer 0 of the second. Free with `lightmap_done`.
bag_lightmap_place :: proc(self: ^Bag, scenario, exposure_scenario, texture, full, half, layer, exposed: godot.RID) {
	maps := lightmap_test_maps[:]
	godot.lightmaps_make(scenario, maps[0:1], lightmap_test_instances[0:1])
	godot.lightmaps_make(exposure_scenario, maps[1:2], lightmap_test_instances[1:2])
	textures := [2]godot.RID{texture, texture}
	uses_sh := [2]bool{false, false}
	godot.lightmaps_set_textures(maps, textures[:], uses_sh[:])
	exposures := [1]f32{2}
	godot.lightmaps_set_baked_exposure_normalizations(maps[1:2], exposures[:])
	geometry := [4]godot.RID{full, half, layer, exposed}
	first, second := lightmap_test_instances[0], lightmap_test_instances[1]
	readers := [4]godot.RID{first, first, first, second}
	uv_scales := [4]godot.Rect2{{{0, 0}, {1, 1}}, {{0, 0}, {0.5, 1}}, {{0, 0}, {1, 1}}, {{0, 0}, {1, 1}}}
	slices := [4]u32{0, 0, 1, 0}
	godot.instances_set_lightmaps(geometry[:], readers[:], uv_scales[:], slices[:])
}

bag_lightmap_done :: proc(self: ^Bag) {
	godot.lightmaps_free(lightmap_test_maps[:], lightmap_test_instances[:])
}

// The decals `decal_place` made for decal_render_test.gd, which reads back what they drew.
DECALS :: 11
decal_test_decals, decal_test_instances: [DECALS]godot.RID

// Makes DECALS decals through `decals_make`, the first 9 in `scenario` and the last 2 in
// `dark_scenario`, each a 3 by 2 by 3 box through `decals_set_sizes`, and stands them through
// `instances_set_transforms`: decals 0 to 4 at x = -8, -4, 0, 4 and 8 of row z = -4, decals 5
// and 6 at x = -8 and -4 of row z = 4 but 0.9 and 0.5 up, decals 7 and 8 at x = 4 and 8 of row
// z = 4 tilted 60 degrees about X, decals 9 and 10 at x = -4 and 4 of row z = 0. Through
// `decals_set_textures` decal 1 takes `white` for albedo, decals 9 and 10 `blue` for emission and
// the rest `red` for albedo. Then, through sub-slices: decal 1 is tinted green with
// `decals_set_modulates`; decal 2 mixes in no albedo with `decals_set_albedo_mixes`; decal 3 lands
// on no layer with `decals_set_cull_masks`; decal 4 fades out from 2 units off with
// `decals_set_distance_fades`; decals 5 and 6 fade 0 above, and 0 and 1 below, with
// `decals_set_fades`; decal 8 fades on surfaces not facing it head on with
// `decals_set_normal_fades`; decal 10 shines at energy 0.25 with `decals_set_emission_energies`.
// Free with `decal_done`.
bag_decal_place :: proc(self: ^Bag, scenario, dark_scenario, red, white, blue: godot.RID) {
	decals := decal_test_decals[:]
	godot.decals_make(scenario, decals[:9], decal_test_instances[:9])
	godot.decals_make(dark_scenario, decals[9:], decal_test_instances[9:])
	sizes: [DECALS]godot.Vector3
	for &s in sizes { s = {3, 2, 3} }
	godot.decals_set_sizes(decals, sizes[:])
	flat := godot.Basis_IDENTITY
	tilted := godot.Basis{{1, 0, 0}, {0, 0.5, -0.8660254}, {0, 0.8660254, 0.5}}
	ts := [DECALS]godot.Transform3D{
		{flat, {-8, 0, -4}}, {flat, {-4, 0, -4}}, {flat, {0, 0, -4}}, {flat, {4, 0, -4}}, {flat, {8, 0, -4}},
		{flat, {-8, 0.9, 4}}, {flat, {-4, 0.5, 4}}, {tilted, {4, 0, 4}}, {tilted, {8, 0, 4}},
		{flat, {-4, 0, 0}}, {flat, {4, 0, 0}},
	}
	godot.instances_set_transforms(decal_test_instances[:], ts[:])
	albedos := [9]godot.RID{red, white, red, red, red, red, red, red, red}
	godot.decals_set_textures(.DECAL_TEXTURE_ALBEDO, decals[:9], albedos[:])
	emissions := [2]godot.RID{blue, blue}
	godot.decals_set_textures(.DECAL_TEXTURE_EMISSION, decals[9:], emissions[:])
	green := [1]godot.Color{{0, 1, 0, 1}}
	godot.decals_set_modulates(decals[1:2], green[:])
	none := [1]f32{0}
	godot.decals_set_albedo_mixes(decals[2:3], none[:])
	no_layers := [1]u32{0}
	godot.decals_set_cull_masks(decals[3:4], no_layers[:])
	fading := [1]bool{true}
	begins, lengths := [1]f32{2}, [1]f32{1}
	godot.decals_set_distance_fades(decals[4:5], fading[:], begins[:], lengths[:])
	aboves, belows := [2]f32{0, 0}, [2]f32{0, 1}
	godot.decals_set_fades(decals[5:7], aboves[:], belows[:])
	head_on := [1]f32{0.999}
	godot.decals_set_normal_fades(decals[8:9], head_on[:])
	quarter := [1]f32{0.25}
	godot.decals_set_emission_energies(decals[10:], quarter[:])
}

bag_decal_done :: proc(self: ^Bag) {
	godot.decals_free(decal_test_decals[:], decal_test_instances[:])
}

// The reflection probes `reflection_probe_place` made for reflection_probe_render_test.gd, which
// reads back what they reflected.
PROBES :: 21
probe_test_probes, probe_test_instances: [PROBES]godot.RID

// Makes PROBES reflection probes through `reflection_probes_make`, the first 15 in `scenario`, the
// next 4 in `green_scenario` and the last 2 in `lit_scenario`. Through `reflection_probes_set_sizes`
// each is a 3.8 by 10 by 3.8 box but probe 6, a 1 by 1 by 1 box, and probes 8 and 9, 3.8 by 4 by
// 3.8 boxes; `instances_set_transforms` stands each 2 up, probe 6 3 up and probes 8 and 9 at 0, over
// the middle of its cell: probes 0 to 5 at x = -10, -6, -2, 2, 6 and 10 of row z = -6, probes 6 to
// 10 at x = -10 to 6 of row z = -2, probes 11 to 14 at x = -2, 2, -6 and -10 of row z = 2, probes
// 15 to 18 at x = -6, -2, 2 and 6 of row z = 0, and probes 19 and 20 at x = -4 and 4 of row z = 0.
// Through `reflection_probes_set_update_modes` every probe updates always but probe 13, which updates
// once. Then, through sub-slices: probe 1 shows at intensity 0.25; probe 2 captures layer 1 only;
// probe 3 lends its reflection to no layer; probes 4 and 5 give blue ambient light, probe 5 at
// energy 0.25; probe 7 captures from 2.5 above its origin; probe 9 captures out to 10; probe 10
// blends over 3; probe 12 projects onto its box; probe 16 is an interior; probe 17 draws meshes at
// LOD threshold 1e6; probe 20 captures shadows. Free with `reflection_probe_done`.
bag_reflection_probe_place :: proc(self: ^Bag, scenario, green_scenario, lit_scenario: godot.RID) {
	probes := probe_test_probes[:]
	godot.reflection_probes_make(scenario, probes[:15], probe_test_instances[:15])
	godot.reflection_probes_make(green_scenario, probes[15:19], probe_test_instances[15:19])
	godot.reflection_probes_make(lit_scenario, probes[19:], probe_test_instances[19:])
	sizes: [PROBES]godot.Vector3
	for &s in sizes { s = {3.8, 10, 3.8} }
	sizes[6] = {1, 1, 1}
	sizes[8], sizes[9] = {3.8, 4, 3.8}, {3.8, 4, 3.8}
	godot.reflection_probes_set_sizes(probes, sizes[:])
	origins := [PROBES]godot.Vector3{
		{-10, 2, -6}, {-6, 2, -6}, {-2, 2, -6}, {2, 2, -6}, {6, 2, -6}, {10, 2, -6},
		{-10, 3, -2}, {-6, 2, -2}, {-2, 0, -2}, {2, 0, -2}, {6, 2, -2},
		{-2, 2, 2}, {2, 2, 2}, {-6, 2, 2}, {-10, 2, 2},
		{-6, 2, 0}, {-2, 2, 0}, {2, 2, 0}, {6, 2, 0},
		{-4, 2, 0}, {4, 2, 0},
	}
	ts: [PROBES]godot.Transform3D
	for &t, i in ts { t = {godot.Basis_IDENTITY, origins[i]} }
	godot.instances_set_transforms(probe_test_instances[:], ts[:])
	modes: [PROBES]godot.RenderingServer_ReflectionProbeUpdateMode
	for &m in modes { m = .REFLECTION_PROBE_UPDATE_ALWAYS }
	modes[13] = .REFLECTION_PROBE_UPDATE_ONCE
	godot.reflection_probes_set_update_modes(probes, modes[:])
	quarter := [1]f32{0.25}
	godot.reflection_probes_set_intensities(probes[1:2], quarter[:])
	layer_1, no_layers := [1]u32{1}, [1]u32{0}
	godot.reflection_probes_set_cull_masks(probes[2:3], layer_1[:])
	godot.reflection_probes_set_reflection_masks(probes[3:4], no_layers[:])
	colored := [2]godot.RenderingServer_ReflectionProbeAmbientMode{.REFLECTION_PROBE_AMBIENT_COLOR, .REFLECTION_PROBE_AMBIENT_COLOR}
	godot.reflection_probes_set_ambient_modes(probes[4:6], colored[:])
	blue := [2]godot.Color{{0, 0, 1, 1}, {0, 0, 1, 1}}
	godot.reflection_probes_set_ambient_colors(probes[4:6], blue[:])
	godot.reflection_probes_set_ambient_energies(probes[5:6], quarter[:])
	up := [1]godot.Vector3{{0, 2.5, 0}}
	godot.reflection_probes_set_origin_offsets(probes[7:8], up[:])
	far := [1]f32{10}
	godot.reflection_probes_set_max_distances(probes[9:10], far[:])
	wide := [1]f32{3}
	godot.reflection_probes_set_blend_distances(probes[10:11], wide[:])
	yes := [1]bool{true}
	godot.reflection_probes_set_box_projections(probes[12:13], yes[:])
	godot.reflection_probes_set_as_interiors(probes[16:17], yes[:])
	coarse := [1]f32{1e6}
	godot.reflection_probes_set_mesh_lod_thresholds(probes[17:18], coarse[:])
	godot.reflection_probes_set_shadows(probes[20:], yes[:])
}

bag_reflection_probe_done :: proc(self: ^Bag) {
	godot.reflection_probes_free(probe_test_probes[:], probe_test_instances[:])
}

// The fog volumes `fog_volume_place` made for fog_volume_render_test.gd, which reads back what they
// drew.
FOG_VOLUMES :: 3
fog_test_volumes, fog_test_instances: [FOG_VOLUMES]godot.RID

// Makes FOG_VOLUMES fog volumes in `scenario` through `fog_volumes_make` and stands them through
// `instances_set_transforms` at x = -7, 0 and 7 of row z = 0. Through sub-slices: volumes 0 and 1
// are 5 by 2 by 5 boxes with `fog_volumes_set_sizes`, volume 2 keeps the server's 2 by 2 by 2;
// volume 0 is a box and volume 1 an ellipsoid with `fog_volumes_set_shapes`; volumes 0 and 1 take
// `red` and volume 2 `blue` with `fog_volumes_set_materials`. Free with `fog_volume_done`.
bag_fog_volume_place :: proc(self: ^Bag, scenario, red, blue: godot.RID) {
	volumes := fog_test_volumes[:]
	godot.fog_volumes_make(scenario, volumes, fog_test_instances[:])
	flat := godot.Basis_IDENTITY
	ts := [FOG_VOLUMES]godot.Transform3D{{flat, {-7, 0, 0}}, {flat, {0, 0, 0}}, {flat, {7, 0, 0}}}
	godot.instances_set_transforms(fog_test_instances[:], ts[:])
	sizes := [2]godot.Vector3{{5, 2, 5}, {5, 2, 5}}
	godot.fog_volumes_set_sizes(volumes[:2], sizes[:])
	shapes := [2]godot.RenderingServer_FogVolumeShape{.FOG_VOLUME_SHAPE_BOX, .FOG_VOLUME_SHAPE_ELLIPSOID}
	godot.fog_volumes_set_shapes(volumes[:2], shapes[:])
	materials := [FOG_VOLUMES]godot.RID{red, red, blue}
	godot.fog_volumes_set_materials(volumes, materials[:])
}

bag_fog_volume_done :: proc(self: ^Bag) {
	godot.fog_volumes_free(fog_test_volumes[:], fog_test_instances[:])
}

// The occluders `occluder_place` made for occluder_render_test.gd, which reads back what they hid.
OCCLUDERS_3D :: 3
occluder_test_occluders, occluder_test_instances: [OCCLUDERS_3D]godot.RID

// Makes OCCLUDERS_3D occluders in `scenario` through `occluders_make` and stands them 2 up through
// `instances_set_transforms`, at x = -6, 0 and 6 of row z = 0. Through `occluders_set_mesh` all
// three take a flat 4 by 4 square, then, through sub-slices, occluder 1 a 1 by 1 square and
// occluder 2 no mesh. Free with `occluder_done`.
bag_occluder_place :: proc(self: ^Bag, scenario: godot.RID) {
	occluders := occluder_test_occluders[:]
	godot.occluders_make(scenario, occluders, occluder_test_instances[:])
	flat := godot.Basis_IDENTITY
	ts := [OCCLUDERS_3D]godot.Transform3D{{flat, {-6, 2, 0}}, {flat, {0, 2, 0}}, {flat, {6, 2, 0}}}
	godot.instances_set_transforms(occluder_test_instances[:], ts[:])
	square := [6]i32{0, 1, 2, 0, 2, 3}
	big := [4]godot.Vector3{{-2, 0, -2}, {2, 0, -2}, {2, 0, 2}, {-2, 0, 2}}
	godot.occluders_set_mesh(occluders, big[:], square[:])
	small := [4]godot.Vector3{{-0.5, 0, -0.5}, {0.5, 0, -0.5}, {0.5, 0, 0.5}, {-0.5, 0, 0.5}}
	godot.occluders_set_mesh(occluders[1:2], small[:], square[:])
	godot.occluders_set_mesh(occluders[2:], nil, nil)
}

bag_occluder_done :: proc(self: ^Bag) {
	godot.occluders_free(occluder_test_occluders[:], occluder_test_instances[:])
}

// The voxel GIs `voxel_gi_place` made for voxel_gi_render_test.gd, which reads back what they lit.
VOXEL_GIS :: 9
voxel_gi_test_gis, voxel_gi_test_instances: [VOXEL_GIS]godot.RID

// Makes VOXEL_GIS voxel GIs through `voxel_gis_make`, 0 to 4 in `scenario` and 5 to 8 in
// `second_scenario`, since Forward+ draws at most 8 in a view, and stands them through
// `instances_set_transforms` 1.5 up in the cells of voxel_gi_render_test.gd, voxel GI `i` in cell
// `i`: x = -4 for even `i` and 4 for odd, z = -12 + 6 * (i / 2). Through `voxel_gis_allocate_data`
// all of them take a copy of the data `source`, a VoxelGIData's RID, holds, read through the
// server's getters; its box is the test's 5 by 4 by 5 VoxelGI's. Every setter then sets each one,
// all at the VoxelGI node's defaults (bias 1.5) except, in turn, voxel GI 1 energy 0.25, 2 dynamic
// range 0.2, 3 propagation 0, 4 bias 6, 5 normal bias 6, 6 one bounce, 7 interior and 8 baked
// exposure 0.5. Free with `voxel_gi_done`.
bag_voxel_gi_place :: proc(self: ^Bag, scenario, second_scenario, source: godot.RID) {
	gis := voxel_gi_test_gis[:]
	godot.voxel_gis_make(scenario, gis[:5], voxel_gi_test_instances[:5])
	godot.voxel_gis_make(second_scenario, gis[5:], voxel_gi_test_instances[5:])
	ts: [VOXEL_GIS]godot.Transform3D
	for &t, i in ts {
		t.basis = godot.Basis_IDENTITY
		t.origin = {i % 2 == 0 ? -4 : 4, 1.5, -12 + 6 * f32(i / 2)}
	}
	godot.instances_set_transforms(voxel_gi_test_instances[:], ts[:])
	rs := RenderingServer.singleton()
	octree := RenderingServer.voxel_gi_get_octree_cells(rs, source)
	data := RenderingServer.voxel_gi_get_data_cells(rs, source)
	field := RenderingServer.voxel_gi_get_distance_field(rs, source)
	levels := RenderingServer.voxel_gi_get_level_counts(rs, source)
	to_cell := RenderingServer.voxel_gi_get_to_cell_xform(rs, source)
	size := RenderingServer.voxel_gi_get_octree_size(rs, source)
	bounds := godot.AABB{{-2.5, -2, -2.5}, {5, 4, 5}}
	godot.voxel_gis_allocate_data(gis, to_cell, bounds, size, godot.packed_read(&octree), godot.packed_read(&data), godot.packed_read(&field), godot.packed_read(&levels))
	PackedInt32Array.destroy(&levels)
	PackedByteArray.destroy(&field)
	PackedByteArray.destroy(&data)
	PackedByteArray.destroy(&octree)
	godot.voxel_gis_set_energies(gis, {1, 0.25, 1, 1, 1, 1, 1, 1, 1})
	godot.voxel_gis_set_dynamic_ranges(gis, {2, 2, 0.2, 2, 2, 2, 2, 2, 2})
	godot.voxel_gis_set_propagations(gis, {0.5, 0.5, 0.5, 0, 0.5, 0.5, 0.5, 0.5, 0.5})
	godot.voxel_gis_set_biases(gis, {1.5, 1.5, 1.5, 1.5, 6, 1.5, 1.5, 1.5, 1.5})
	godot.voxel_gis_set_normal_biases(gis, {0, 0, 0, 0, 0, 6, 0, 0, 0})
	godot.voxel_gis_set_use_two_bounces(gis, {true, true, true, true, true, true, false, true, true})
	godot.voxel_gis_set_interiors(gis, {false, false, false, false, false, false, false, true, false})
	godot.voxel_gis_set_baked_exposure_normalizations(gis, {1, 1, 1, 1, 1, 1, 1, 1, 0.5})
}

bag_voxel_gi_done :: proc(self: ^Bag) {
	godot.voxel_gis_free(voxel_gi_test_gis[:], voxel_gi_test_instances[:])
}

// The lightmaps `lightmap_probe_place` made for lightmap_probe_render_test.gd, which reads back
// what their probes lit.
LIGHTMAP_PROBES :: 5
lightmap_probe_test_maps, lightmap_probe_test_instances: [LIGHTMAP_PROBES]godot.RID

// Makes five lightmaps in `scenario` through `lightmaps_make`, each with probes but no textures,
// over the four 2 by 2 by 2 boxes lightmap_probe_render_test.gd stands at x = -6, -2, 2 and 6.
// Through `lightmaps_set_probe_capture_data` they all hold one tetrahedron of probes reaching far
// past the boxes, red in lightmaps 0, 1 and 3 and blue in 2 and 4. Through
// `lightmaps_set_probe_bounds`, lightmap 0's probes cover the box at -6, lightmaps 1 and 2's the box
// at 2, and lightmaps 3 and 4's the box at 6; none covers the box at -2. Through
// `lightmaps_set_probe_interiors`, lightmap 2 is interior. Free with `lightmap_probe_done`.
bag_lightmap_probe_place :: proc(self: ^Bag, scenario: godot.RID) {
	maps := lightmap_probe_test_maps[:]
	godot.lightmaps_make(scenario, maps, lightmap_probe_test_instances[:])
	points := [4]godot.Vector3{{0, 50, 0}, {-60, -30, -40}, {60, -30, -40}, {0, -30, 60}}
	tetrahedra := [4]i32{0, 1, 2, 3}
	// One node, every point over its plane, all in tetrahedron 0.
	tree := [1]godot.LightmapProbeBSPNode{{plane = {0, 1, 0, -1000}, over = -1, under = -1}}
	red, blue: [36]godot.Color
	for p in 0 ..< 4 {
		red[p * 9] = {1, 0, 0, 1}
		blue[p * 9] = {0, 0, 1, 1}
	}
	godot.lightmaps_set_probe_capture_data(maps, points[:], red[:], tetrahedra[:], tree[:])
	godot.lightmaps_set_probe_capture_data(maps[2:3], points[:], blue[:], tetrahedra[:], tree[:])
	godot.lightmaps_set_probe_capture_data(maps[4:5], points[:], blue[:], tetrahedra[:], tree[:])
	box :: proc(x: f32) -> godot.AABB { return {{x - 1.5, -1.5, -1.5}, {3, 3, 3}} }
	bounds := [LIGHTMAP_PROBES]godot.AABB{box(-6), box(2), box(2), box(6), box(6)}
	godot.lightmaps_set_probe_bounds(maps, bounds[:])
	interiors := [LIGHTMAP_PROBES]bool{2 = true}
	godot.lightmaps_set_probe_interiors(maps, interiors[:])
}

bag_lightmap_probe_done :: proc(self: ^Bag) {
	godot.lightmaps_free(lightmap_probe_test_maps[:], lightmap_probe_test_instances[:])
}

// The visibility notifiers `visibility_notifier_place` made for visibility_notifier_render_test.gd, and
// how often each called back: its enters in slot `i`, its exits in slot `NOTIFIERS + i`. The
// canvas items `canvas_notifier_place` gives notifiers count in the same slots.
NOTIFIERS :: 4
notifier_test_notifiers, notifier_test_instances: [NOTIFIERS]godot.RID
notifier_test_calls: [2 * NOTIFIERS]i64

// Adds 1 to `notifier_test_calls[slot]`: what each notifier's callbacks call.
bag_notifier_called :: proc(self: ^Bag, slot: i64) {
	notifier_test_calls[slot] += 1
}

// Makes four visibility notifiers in `scenario` through `visibility_notifiers_make`, each a 2 by 2
// by 2 box through `visibility_notifiers_set_aabbs`: notifiers 0, 2 and 3 around x = -5, 0 and 5,
// in visibility_notifier_render_test.gd's view, and notifier 1 around x = 50, out of it. Through
// `visibility_notifiers_set_callbacks`, each counts its enters and exits in
// `notifier_test_calls`. Free with `visibility_notifier_done`.
bag_visibility_notifier_place :: proc(self: ^Bag, scenario: godot.RID) {
	notifier_test_calls = {}
	notifiers := notifier_test_notifiers[:]
	godot.visibility_notifiers_make(scenario, notifiers, notifier_test_instances[:])
	box :: proc(x: f32) -> godot.AABB { return {{x - 1, -1, -1}, {2, 2, 2}} }
	aabbs := [NOTIFIERS]godot.AABB{box(-5), box(50), box(0), box(5)}
	godot.visibility_notifiers_set_aabbs(notifiers, aabbs[:])
	enters, exits: [NOTIFIERS]godot.Callable
	for i in 0 ..< NOTIFIERS {
		enters[i] = godot.callable(self, bag_notifier_called, godot.variant(i64(i)))
		exits[i] = godot.callable(self, bag_notifier_called, godot.variant(i64(NOTIFIERS + i)))
	}
	godot.visibility_notifiers_set_callbacks(notifiers, enters[:], exits[:])
	for i in 0 ..< NOTIFIERS {
		godot.destroy[.CALLABLE](&exits[i])
		godot.destroy[.CALLABLE](&enters[i])
	}
}

// Moves notifier 3's box out of the view, around x = 50, through `visibility_notifiers_set_aabbs`.
bag_visibility_notifier_hide :: proc(self: ^Bag) {
	aabbs := [1]godot.AABB{{{49, -1, -1}, {2, 2, 2}}}
	godot.visibility_notifiers_set_aabbs(notifier_test_notifiers[3:4], aabbs[:])
}

// How often each notifier has called back: its enters, then its exits.
bag_visibility_notifier_counts :: proc(self: ^Bag) -> godot.PackedInt64Array {
	return godot.packed_of_int64(notifier_test_calls[:])
}

bag_visibility_notifier_done :: proc(self: ^Bag) {
	godot.visibility_notifiers_free(notifier_test_notifiers[:], notifier_test_instances[:])
}

// The canvas items `canvas_notifier_place` made for canvas_notifier_render_test.gd.
canvas_notifier_test_items: [NOTIFIERS]godot.RID

// Where `canvas_notifier_place` puts each item: 0, 2 and 3 in canvas_notifier_render_test.gd's
// 640 by 480 view, 1 out of it.
canvas_notifier_at :: proc(x, y: f32) -> godot.Transform2D { return {{1, 0}, {0, 1}, {x, y}} }

// Makes four canvas items on `canvas` through `canvas_items_make`, drawing nothing, at (100, 100),
// (1000, 100), (300, 200) and (500, 300) through `canvas_items_set_transforms`, and gives each a
// 20 by 20 notifier area around its origin through `canvas_items_set_visibility_notifiers`, each
// counting its enters and exits in `notifier_test_calls`. Free with `canvas_notifier_done`.
bag_canvas_notifier_place :: proc(self: ^Bag, canvas: godot.RID) {
	notifier_test_calls = {}
	items := canvas_notifier_test_items[:]
	godot.canvas_items_make(canvas, items)
	ts := [NOTIFIERS]godot.Transform2D{canvas_notifier_at(100, 100), canvas_notifier_at(1000, 100), canvas_notifier_at(300, 200), canvas_notifier_at(500, 300)}
	godot.canvas_items_set_transforms(items, ts[:])
	areas: [NOTIFIERS]godot.Rect2
	enters, exits: [NOTIFIERS]godot.Callable
	for i in 0 ..< NOTIFIERS {
		areas[i] = {{-10, -10}, {20, 20}}
		enters[i] = godot.callable(self, bag_notifier_called, godot.variant(i64(i)))
		exits[i] = godot.callable(self, bag_notifier_called, godot.variant(i64(NOTIFIERS + i)))
	}
	godot.canvas_items_set_visibility_notifiers(items, areas[:], enters[:], exits[:])
	for i in 0 ..< NOTIFIERS {
		godot.destroy[.CALLABLE](&exits[i])
		godot.destroy[.CALLABLE](&enters[i])
	}
}

// Takes item 2's notifier away through `canvas_items_clear_visibility_notifiers`, then moves items
// 2 and 3 out of the view through `canvas_items_set_transforms`: only item 3 may call its exit.
bag_canvas_notifier_hide :: proc(self: ^Bag) {
	items := canvas_notifier_test_items[:]
	godot.canvas_items_clear_visibility_notifiers(items[2:3])
	ts := [2]godot.Transform2D{canvas_notifier_at(1000, 200), canvas_notifier_at(1000, 300)}
	godot.canvas_items_set_transforms(items[2:4], ts[:])
}

bag_canvas_notifier_done :: proc(self: ^Bag) { godot.canvas_items_free(canvas_notifier_test_items[:]) }

// The bare cameras `camera_place` made for camera_render_test.gd, which reads back what each drew
// against what a Camera3D node set up the same way drew, and the viewports they draw into.
CAMERAS :: 7
camera_test_cameras, camera_test_viewports: [CAMERAS]godot.RID

// Makes CAMERAS bare cameras through `cameras_make`, each standing at (1, 0.5, 10) looking down -Z,
// and attaches camera `i` to the viewport RID at `i` of `viewports`. Camera `i` is set up as:
// - 0: perspective, 40 degrees tall, from 0.1 to 50 units out;
// - 1: orthogonal, 6 units tall, from 0.1 to 50;
// - 2: frustum, 2 units tall, offset (1, 0), from 2 to 50;
// - 3: as 0, seeing layer 2 alone;
// - 4: as 0, drawing with `env`;
// - 5: as 0, holding its field of view along the view's width;
// - 6: as 0, drawing with the camera attributes `attributes`.
// False, making nothing, unless `viewports` holds CAMERAS RIDs. Free with `camera_done`.
bag_camera_place :: proc(self: ^Bag, viewports: godot.Array, env, attributes: godot.RID) -> bool {
	viewports := viewports
	if Array.size(&viewports) != CAMERAS { return false }
	for &v, i in Array.read(&viewports) {
		if godot.variant_tag(&v) != .RID { return false }
		camera_test_viewports[i] = godot.from_variant(godot.RID, &v)
	}
	cams := camera_test_cameras[:]
	godot.cameras_make(cams)
	ts: [CAMERAS]godot.Transform3D
	for &t in ts { t = {basis = godot.Basis_IDENTITY, origin = {1, 0.5, 10}} }
	godot.cameras_set_transforms(cams, ts[:])
	persp := [5]int{0, 3, 4, 5, 6}
	for c in persp {
		fov, near, far := [1]f32{40}, [1]f32{0.1}, [1]f32{50}
		godot.cameras_set_perspectives(cams[c:c + 1], fov[:], near[:], far[:])
	}
	size, near, far := [1]f32{6}, [1]f32{0.1}, [1]f32{50}
	godot.cameras_set_orthogonals(cams[1:2], size[:], near[:], far[:])
	fsize, offset, fnear := [1]f32{2}, [1]godot.Vector2{{1, 0}}, [1]f32{2}
	godot.cameras_set_frustums(cams[2:3], fsize[:], offset[:], fnear[:], far[:])
	mask := [1]u32{1 << 1}
	godot.cameras_set_cull_masks(cams[3:4], mask[:])
	envs := [1]godot.RID{env}
	godot.cameras_set_environments(cams[4:5], envs[:])
	vertical := [1]bool{true}
	godot.cameras_set_use_vertical_aspects(cams[5:6], vertical[:])
	attrs := [1]godot.RID{attributes}
	godot.cameras_set_attributes(cams[6:7], attrs[:])
	godot.viewports_attach_cameras(camera_test_viewports[:], cams)
	return true
}

// Detaches the viewports `camera_place` attached, then frees its cameras.
bag_camera_done :: proc(self: ^Bag) {
	none: [CAMERAS]godot.RID
	godot.viewports_attach_cameras(camera_test_viewports[:], none[:])
	godot.cameras_free(camera_test_cameras[:])
}

// The canvas lights `canvas_light_place` made for canvas_light_render_test.gd, which reads back what
// they lit.
canvas_light_test_lights: [LIGHTS]godot.RID

// Makes LIGHTS point lights on `canvas` through `canvas_lights_make`, each lighting the square
// `texture` covers, moves them to pixels x = 80, 200, 320, 440 and 560 of row 240 with
// `canvas_lights_set_transforms`, colors them red, green, blue, white and white with
// `canvas_lights_set_colors`, doubles their reach with `canvas_lights_set_texture_scales`, gives
// them energy 1.5 with `canvas_lights_set_energies`, then through sub-slices puts out light 3
// (energy 0) and turns light 4 off. Free with `canvas_light_done`.
bag_canvas_light_place :: proc(self: ^Bag, canvas, texture: godot.RID) {
	lights := canvas_light_test_lights[:]
	godot.canvas_lights_make(.CANVAS_LIGHT_MODE_POINT, canvas, texture, lights)
	ts: [LIGHTS]godot.Transform2D
	for &t, i in ts { t = {x = {1, 0}, y = {0, 1}, origin = {80 + 120 * f32(i), 240}} }
	godot.canvas_lights_set_transforms(lights, ts[:])
	colors := [LIGHTS]godot.Color{{1, 0, 0, 1}, {0, 1, 0, 1}, {0, 0, 1, 1}, {1, 1, 1, 1}, {1, 1, 1, 1}}
	godot.canvas_lights_set_colors(lights, colors[:])
	scales := [LIGHTS]f32{2, 2, 2, 2, 2}
	godot.canvas_lights_set_texture_scales(lights, scales[:])
	energies := [LIGHTS]f32{1.5, 1.5, 1.5, 1.5, 1.5}
	godot.canvas_lights_set_energies(lights, energies[:])
	out := [1]f32{0}
	godot.canvas_lights_set_energies(lights[3:4], out[:])
	off := [1]bool{false}
	godot.canvas_lights_set_enabled(lights[4:], off[:])
}

bag_canvas_light_done :: proc(self: ^Bag) { godot.canvas_lights_free(canvas_light_test_lights[:]) }

OCCLUDERS :: 3

// The lights, occluders and occluder polygons `canvas_occluder_place` made for
// canvas_occluder_render_test.gd, which reads back the shadows they cast.
canvas_occluder_test_lights: [OCCLUDERS]godot.RID
canvas_occluder_test_occluders: [OCCLUDERS]godot.RID
canvas_occluder_test_polygons: [2]godot.RID

// Makes OCCLUDERS red point lights on `canvas`, at pixels x = 120, 320 and 520 of row 240, each
// lighting the square `texture` covers at four times its size, and turns on shadows for lights 0
// and 1 with `canvas_lights_set_shadows_enabled`. Then makes one occluder 20 pixels right of each
// light through `canvas_occluders_make`, all casting a 3-point dot polygon 50 pixels above it, which
// `canvas_occluders_set_polygons` swaps for a closed 10 by 60 bar, and turns occluder 1 off with
// `canvas_occluders_set_enabled`. Only light 0 is left shadowed. Free with `canvas_occluder_done`.
bag_canvas_occluder_place :: proc(self: ^Bag, canvas, texture: godot.RID) {
	lights := canvas_occluder_test_lights[:]
	godot.canvas_lights_make(.CANVAS_LIGHT_MODE_POINT, canvas, texture, lights)
	ts: [OCCLUDERS]godot.Transform2D
	for &t, i in ts { t = {x = {1, 0}, y = {0, 1}, origin = {120 + 200 * f32(i), 240}} }
	godot.canvas_lights_set_transforms(lights, ts[:])
	colors := [OCCLUDERS]godot.Color{{1, 0, 0, 1}, {1, 0, 0, 1}, {1, 0, 0, 1}}
	godot.canvas_lights_set_colors(lights, colors[:])
	scales := [OCCLUDERS]f32{4, 4, 4}
	godot.canvas_lights_set_texture_scales(lights, scales[:])
	shadows := [2]bool{true, true}
	godot.canvas_lights_set_shadows_enabled(lights[:2], shadows[:])

	dot := [3]godot.Vector2{{0, -50}, {1, -50}, {0, -49}}
	bar := [4]godot.Vector2{{-5, -30}, {5, -30}, {5, 30}, {-5, 30}}
	polygons := canvas_occluder_test_polygons[:]
	polygons[0] = godot.canvas_occluder_polygon_make(dot[:], true, .CANVAS_OCCLUDER_POLYGON_CULL_DISABLED)
	polygons[1] = godot.canvas_occluder_polygon_make(bar[:], true, .CANVAS_OCCLUDER_POLYGON_CULL_DISABLED)
	occluders := canvas_occluder_test_occluders[:]
	godot.canvas_occluders_make(canvas, polygons[0], occluders)
	for &t in ts { t.origin.x += 20 }
	godot.canvas_occluders_set_transforms(occluders, ts[:])
	bars := [OCCLUDERS]godot.RID{polygons[1], polygons[1], polygons[1]}
	godot.canvas_occluders_set_polygons(occluders, bars[:])
	off := [1]bool{false}
	godot.canvas_occluders_set_enabled(occluders[1:2], off[:])
}

bag_canvas_occluder_done :: proc(self: ^Bag) {
	godot.canvas_occluders_free(canvas_occluder_test_occluders[:])
	godot.canvas_lights_free(canvas_occluder_test_lights[:])
	rs := RenderingServer.singleton()
	for p in canvas_occluder_test_polygons { RenderingServer.free_rid(rs, p) }
}

// The NodePath of each text through the generated NodePath(String) constructor, twice each: the
// second parse finds its names in the StringName cache the first filled. test.gd compares them with
// the engine's.
bag_parsed_paths :: proc(self: ^Bag, texts: godot.PackedStringArray) -> godot.Array {
	texts := texts
	out := Array.new()
	for &t in godot.packed_read_string(&texts) {
		for _ in 0 ..< 2 {
			p := NodePath.new(t)
			v := godot.variant(p)
			Array.push_back(&out, v)
			gde.variant_destroy(&v)
			godot.destroy[.NODE_PATH](&p)
		}
	}
	return out
}

// Whether every NodePath copy the bindings make holds one reference of its own on the
// NodePath::Data, as the engine's copy constructor does, for each of `texts` as a NodePath: the
// generated copy constructor and destructor, a Variant, an Array holding it and the copy Array get
// returns. The 32-bit count at the start of the data rises by one per live copy and falls back when
// it is destroyed; each copy must also hold the same data. The empty path has no data, so its copies
// must have none either, and neither has the generated default constructor's. When the last
// reference goes, each name and both caches, filled by `hash`, must lose the reference it held.
bag_path_copies_counted :: proc(self: ^Bag, texts: godot.PackedStringArray) -> bool {
	texts := texts
	data_of :: proc(p: ^godot.NodePath) -> rawptr { return (^rawptr)(p)^ }
	count_of :: proc(data: rawptr) -> u32 { return 0 if data == nil else (^u32)(data)^ }
	e := NodePath.new()
	if data_of(&e) != nil { return false }
	godot.destroy[.NODE_PATH](&e)
	for &t in godot.packed_read_string(&texts) {
		p := NodePath.new(t)
		data := data_of(&p)
		held := count_of(data)
		c := NodePath.new(p)
		v := godot.variant(p)
		a := Array.new()
		Array.push_back(&a, v)
		g := Array.get(&a, 0)
		got := (^rawptr)(&g._opaque[1])^
		ok := data_of(&c) == data && gde.variant_get_type(&g) == .NODE_PATH && got == data &&
			(data == nil || count_of(data) == held + 4)
		gde.variant_destroy(&g)
		godot.destroy[.ARRAY](&a)
		gde.variant_destroy(&v)
		godot.destroy[.NODE_PATH](&c)
		ok = ok && count_of(data) == held
		// The names the data holds, each copied once, and their counts with the path still alive.
		_ = NodePath.hash(&p)
		names: [dynamic]godot.StringName
		defer { for &n in names { godot.destroy[.STRING_NAME](&n) }; delete(names) }
		for k in 0 ..< NodePath.get_name_count(&p) { append(&names, NodePath.get_name(&p, k)) }
		for k in 0 ..< NodePath.get_subname_count(&p) { append(&names, NodePath.get_subname(&p, k)) }
		if data != nil {
			append(&names, NodePath.get_concatenated_names(&p))
			append(&names, NodePath.get_concatenated_subnames(&p))
		}
		before := make([]u32, len(names))
		defer delete(before)
		for &n, k in names { before[k] = count_of((^rawptr)(&n)^) }
		godot.destroy[.NODE_PATH](&p)
		// A repeated name counts once per place the data held it.
		for &n, k in names {
			lost: u32 = 0
			for &m in names { if (^rawptr)(&m)^ == (^rawptr)(&n)^ { lost += 1 } }
			if (^rawptr)(&n)^ != nil && count_of((^rawptr)(&n)^) != before[k] - lost { ok = false }
		}
		if !ok { return false }
	}
	return true
}

// The String of each text's NodePath, of its property path, and of each slice of it from every
// begin to every end of its names and subnames taken together, the begin not after the end, all
// through the generated String(NodePath) constructor. test.gd builds the same from the engine's.
bag_replaced_path_texts :: proc(self: ^Bag, texts: godot.PackedStringArray) -> godot.PackedStringArray {
	texts := texts
	out := PackedStringArray.new()
	put :: proc(out: ^godot.PackedStringArray, p: ^godot.NodePath) {
		s := String.new(p^)
		PackedStringArray.append(out, s)
		godot.destroy[.STRING](&s)
		godot.destroy[.NODE_PATH](p)
	}
	for t in godot.packed_read_string(&texts) {
		p := NodePath.new(t)
		defer godot.destroy[.NODE_PATH](&p)
		c := NodePath.new(p)
		put(&out, &c)
		q := NodePath.get_as_property_path(&p)
		put(&out, &q)
		total := NodePath.get_name_count(&p) + NodePath.get_subname_count(&p)
		for begin in 0 ..= total {
			for end in begin ..= total {
				sl := NodePath.slice(&p, begin, end)
				put(&out, &sl)
			}
		}
	}
	return out
}

bag_replaced_path_slices :: proc(self: ^Bag, texts: godot.PackedStringArray, jobs: godot.PackedInt64Array) -> godot.Array {
	texts, jobs := texts, jobs
	out := Array.new()
	paths := make([]godot.NodePath, PackedStringArray.size(&texts), context.temp_allocator)
	for &t, i in godot.packed_read_string(&texts) { paths[i] = NodePath.new(t) }
	defer for &p in paths { godot.destroy[.NODE_PATH](&p) }
	put :: proc(out: ^godot.Array, p: godot.NodePath) {
		p := p
		v := godot.variant(p)
		Array.push_back(out, v)
		gde.variant_destroy(&v)
		godot.destroy[.NODE_PATH](&p)
	}
	for &p in paths { put(&out, NodePath.get_as_property_path(&p)) }
	js := godot.packed_read_int64(&jobs)
	for k := 0; k + 2 < len(js); k += 3 {
		put(&out, NodePath.slice(&paths[js[k]], js[k + 1], js[k + 2]))
	}
	return out
}

// The NodePath reads of each text's NodePath, in the order `_check_replaced_paths` repeats them:
// `is_empty`, `is_absolute`, both counts, each name, the name past the last, each subname, the
// subname before the first, the concatenated names and subnames twice each (the second read from
// the cache the first fills), then `hash` twice (likewise), then the concatenated names and
// subnames again, both caches now filled, and whether `path_copies_counted` holds.
// Whether each name, subname and filled concatenation `p` returns holds one reference of its own on
// the interned data, as the engine's copy does: the 32-bit count at the start of that data rises by
// one per live copy and falls back when it is destroyed. The count is read from the engine's
// StringName::_Data, so only the counting is checked, not the layout.
path_copies_counted :: proc(p: ^godot.NodePath, names, subnames: i64) -> bool {
	counted :: proc(read: proc(p: ^godot.NodePath) -> godot.StringName, p: ^godot.NodePath) -> bool {
		a := read(p)
		defer godot.destroy[.STRING_NAME](&a)
		if (^rawptr)(&a)^ == nil { return true }
		count := (^u32)((^rawptr)(&a)^)
		held := count^
		b := read(p)
		with_b := count^
		godot.destroy[.STRING_NAME](&b)
		return with_b == held + 1 && count^ == held
	}
	ok := counted(proc(p: ^godot.NodePath) -> godot.StringName { return NodePath.get_concatenated_names(p) }, p) &&
		counted(proc(p: ^godot.NodePath) -> godot.StringName { return NodePath.get_concatenated_subnames(p) }, p)
	if names > 0 { ok = ok && counted(proc(p: ^godot.NodePath) -> godot.StringName { return NodePath.get_name(p, 0) }, p) }
	if subnames > 0 { ok = ok && counted(proc(p: ^godot.NodePath) -> godot.StringName { return NodePath.get_subname(p, 0) }, p) }
	return ok
}

// Whether every StringName copy the bindings make holds one reference of its own on the interned
// data, as the engine's copy constructor does, for each of `texts` as a StringName: `name_copy`,
// the generated copy constructor and destructor, a `hold_name` write, and the copies Array get,
// front and back and Dictionary get, find_key, keys and values return. The 32-bit count at the
// start of the data rises by one per live copy and falls back when it is destroyed; each copy must
// also hold the same data. The empty StringName has no data, so its copies must have none either.
bag_name_copies_counted :: proc(self: ^Bag, texts: godot.PackedStringArray) -> bool {
	texts := texts
	data_of :: proc(n: ^godot.StringName) -> rawptr { return (^rawptr)(n)^ }
	count_of :: proc(data: rawptr) -> u32 { return 0 if data == nil else (^u32)(data)^ }
	// The copy in `v` holds `data`, with `live` copies holding a reference each besides `held`.
	variant_holds :: proc(v: ^godot.Variant, data: rawptr, held, live: u32) -> bool {
		return gde.variant_get_type(v) == .STRING_NAME && (^rawptr)(&v._opaque[1])^ == data &&
			(data == nil || count_of(data) == held + live)
	}
	array_holds :: proc(a: ^godot.Array, data: rawptr, held: u32) -> bool {
		if Array.size(a) != 1 { return false }
		v := Array.get(a, 0)
		defer gde.variant_destroy(&v)
		return gde.variant_get_type(&v) == .STRING_NAME && (^rawptr)(&v._opaque[1])^ == data &&
			(data == nil || count_of(data) == held + 2)
	}
	ok := true
	for &text in godot.packed_read_string(&texts) {
		n := StringName.new(text)
		// The generated destructor, which gives a last reference to the engine.
		defer StringName.destroy(&n)
		data := data_of(&n)
		nv := godot.variant(n)
		a := Array.new()
		Array.push_back(&a, nv)
		d := Dictionary.new()
		Dictionary.set(&d, nv, nv)
		// `nv`, the Array and the Dictionary key and value hold four references besides `n`'s.
		held := count_of(data)
		c := godot.name_copy(&n)
		ok = ok && data_of(&c) == data && (data == nil || count_of(data) == held + 1)
		godot.destroy[.STRING_NAME](&c)
		// The generated copy constructor, and the generated destructor while other references remain.
		g := StringName.new(n)
		ok = ok && data_of(&g) == data && (data == nil || count_of(data) == held + 1)
		StringName.destroy(&g)
		ok = ok && (data == nil || count_of(data) == held)
		slot: godot.StringName
		godot.hold_name(&slot, n)
		ok = ok && data_of(&slot) == data && (data == nil || count_of(data) == held + 1)
		godot.hold_name(&slot, n)
		ok = ok && data_of(&slot) == data && (data == nil || count_of(data) == held + 1)
		godot.destroy[.STRING_NAME](&slot)
		reads := [?]godot.Variant{
			Array.get(&a, 0), Array.front(&a), Array.back(&a),
			Dictionary.get(&d, nv, godot.Variant{}),
			Dictionary.find_key(&d, nv),
		}
		for &v, k in reads {
			ok = ok && variant_holds(&v, data, held, u32(len(reads) - k))
			gde.variant_destroy(&v)
		}
		keys := Dictionary.keys(&d)
		ok = ok && array_holds(&keys, data, held)
		godot.destroy[.ARRAY](&keys)
		values := Dictionary.values(&d)
		ok = ok && array_holds(&values, data, held)
		godot.destroy[.ARRAY](&values)
		ok = ok && count_of(data) == held
		gde.variant_destroy(&nv)
		godot.destroy[.DICTIONARY](&d)
		godot.destroy[.ARRAY](&a)
	}
	return ok
}

// Whether `variant` builds the Variant the engine's constructor does, for each of `texts` as a
// String, a StringName and an Odin string: the same type and the same data, one reference more than
// before for a String or StringName, which the engine's destroy takes away again, and a String made
// from an Odin string holding its only reference, or no storage for "". Each is also compared
// with the engine's Variant of the same value.
bag_variants_counted :: proc(self: ^Bag, texts: godot.PackedStringArray) -> bool {
	texts := texts
	data_of :: proc(v: ^godot.Variant) -> rawptr { return (^rawptr)(&v._opaque[1])^ }
	string_count :: proc(data: rawptr) -> u64 { return 0 if data == nil else (^u64)(uintptr(data) - 32)^ }
	name_count :: proc(data: rawptr) -> u64 { return 0 if data == nil else u64((^u32)(data)^) }
	// `v` holds the engine's Variant `e`'s type and data and equals it.
	same :: proc(v, e: ^godot.Variant, type: gde.VariantType) -> bool {
		return gde.variant_get_type(v) == type && data_of(v) == data_of(e) && gde.variant_hash_compare(v, e) != 0
	}
	ok := true
	for &text in godot.packed_read_string(&texts) {
		s := String.new(text)
		defer godot.destroy[.STRING](&s)
		e: godot.Variant
		godot.from_type[.STRING](&e, &s)
		held := string_count((^rawptr)(&s)^)
		v := godot.variant(s)
		ok = ok && same(&v, &e, .STRING) && (data_of(&v) == nil || string_count(data_of(&v)) == held + 1)
		gde.variant_destroy(&v)
		ok = ok && string_count((^rawptr)(&s)^) == held
		gde.variant_destroy(&e)

		n := StringName.new(s)
		defer godot.destroy[.STRING_NAME](&n)
		godot.from_type[.STRING_NAME](&e, &n)
		held = name_count((^rawptr)(&n)^)
		v = godot.variant(n)
		ok = ok && same(&v, &e, .STRING_NAME) && (data_of(&v) == nil || name_count(data_of(&v)) == held + 1)
		gde.variant_destroy(&v)
		ok = ok && name_count((^rawptr)(&n)^) == held
		gde.variant_destroy(&e)

		godot.from_type[.STRING](&e, &s)
		odin_text := godot.utf8(text, context.temp_allocator)
		v = godot.variant(odin_text)
		// Only ours is checked for storage: an engine String for "" may share one empty buffer,
		// as a 4.7 release build's does.
		ok = ok && gde.variant_get_type(&v) == .STRING && gde.variant_hash_compare(&v, &e) != 0 &&
			(data_of(&v) == nil) == (odin_text == "") && (data_of(&v) == nil || string_count(data_of(&v)) == 1)
		gde.variant_destroy(&v)
		gde.variant_destroy(&e)
	}
	return ok
}

// Whether every String copy the bindings make holds one reference of its own on the copy-on-write
// storage, as the engine's copy constructor does, for each of `texts`: `string_copy`, the generated
// copy constructor and destructor, a `string_replace` that replaces nothing,
// `packed_string_array_get`, `packed_of_string`, and the copies Array get, front and back and
// Dictionary get, find_key, keys and values return. The 64-bit count at the start of the storage
// rises by one per live copy and falls back when it is destroyed; each copy must also hold the same
// storage. The empty String has no storage, so its copies must have none either.
bag_string_copies_counted :: proc(self: ^Bag, texts: godot.PackedStringArray) -> bool {
	texts := texts
	data_of :: proc(s: ^godot.String) -> rawptr { return (^rawptr)(s)^ }
	count_of :: proc(data: rawptr) -> u64 { return 0 if data == nil else (^u64)(uintptr(data) - 32)^ }
	// `data` with `live` references besides `held`; the empty String's copies hold no storage.
	counted :: proc(got, data: rawptr, held, live: u64) -> bool {
		return got == data && (data == nil || count_of(data) == held + live)
	}
	variant_holds :: proc(v: ^godot.Variant, data: rawptr, held, live: u64) -> bool {
		return gde.variant_get_type(v) == .STRING && counted((^rawptr)(&v._opaque[1])^, data, held, live)
	}
	array_holds :: proc(a: ^godot.Array, data: rawptr, held: u64) -> bool {
		if Array.size(a) != 1 { return false }
		v := Array.get(a, 0)
		defer gde.variant_destroy(&v)
		return variant_holds(&v, data, held, 2)
	}
	ok := true
	for &text in godot.packed_read_string(&texts) {
		// A String of its own, apart from the one `texts` holds.
		s := String.new(text)
		defer godot.destroy[.STRING](&s)
		data := data_of(&s)
		sv := godot.variant(s)
		a := Array.new()
		Array.push_back(&a, sv)
		d := Dictionary.new()
		Dictionary.set(&d, sv, sv)
		// `sv`, the Array and the Dictionary key and value hold references besides `s`'s.
		held := count_of(data)
		c := String.copy(&s)
		ok = ok && counted(data_of(&c), data, held, 1)
		godot.destroy[.STRING](&c)
		// The generated copy constructor and destructor.
		gc := String.new(s)
		ok = ok && counted(data_of(&gc), data, held, 1)
		String.destroy(&gc)
		ok = ok && counted(data, data, held, 0)
		none := String.of("\u0001 not in any text")
		r := String.replace(&s, none, none)
		ok = ok && counted(data_of(&r), data, held, 1)
		godot.destroy[.STRING](&r)
		godot.destroy[.STRING](&none)
		p := godot.packed_of_string({s})
		ok = ok && counted(data_of(&godot.packed_read_string(&p)[0]), data, held, 1)
		g := PackedStringArray.get(&p, 0)
		ok = ok && counted(data_of(&g), data, held, 2)
		godot.destroy[.STRING](&g)
		godot.destroy[.PACKED_STRING_ARRAY](&p)
		reads := [?]godot.Variant{
			Array.get(&a, 0), Array.front(&a), Array.back(&a),
			Dictionary.get(&d, sv, godot.Variant{}),
			Dictionary.find_key(&d, sv),
		}
		for &v, k in reads {
			ok = ok && variant_holds(&v, data, held, u64(len(reads) - k))
			gde.variant_destroy(&v)
		}
		keys := Dictionary.keys(&d)
		ok = ok && array_holds(&keys, data, held)
		godot.destroy[.ARRAY](&keys)
		values := Dictionary.values(&d)
		ok = ok && array_holds(&values, data, held)
		godot.destroy[.ARRAY](&values)
		ok = ok && count_of(data) == held
		gde.variant_destroy(&sv)
		godot.destroy[.DICTIONARY](&d)
		godot.destroy[.ARRAY](&a)
	}
	return ok
}

bag_replaced_paths :: proc(self: ^Bag, texts: godot.PackedStringArray) -> godot.Array {
	texts := texts
	out := Array.new()
	push :: proc(out: ^godot.Array, v: godot.Variant) {
		v := v
		Array.push_back(out, v)
		gde.variant_destroy(&v)
	}
	name :: proc(out: ^godot.Array, n: godot.StringName) {
		n := n
		push(out, godot.variant(n))
		godot.destroy[.STRING_NAME](&n)
	}
	for &t in godot.packed_read_string(&texts) {
		p := NodePath.new(t)
		defer godot.destroy[.NODE_PATH](&p)
		names := NodePath.get_name_count(&p)
		subnames := NodePath.get_subname_count(&p)
		push(&out, godot.variant(NodePath.is_empty(&p)))
		push(&out, godot.variant(NodePath.is_absolute(&p)))
		push(&out, godot.variant(names))
		push(&out, godot.variant(subnames))
		for k in 0 ..= names { name(&out, NodePath.get_name(&p, k)) }
		for k in -1 ..< subnames { name(&out, NodePath.get_subname(&p, k)) }
		for _ in 0 ..< 2 { name(&out, NodePath.get_concatenated_names(&p)) }
		for _ in 0 ..< 2 { name(&out, NodePath.get_concatenated_subnames(&p)) }
		for _ in 0 ..< 2 { push(&out, godot.variant(NodePath.hash(&p))) }
		name(&out, NodePath.get_concatenated_names(&p))
		name(&out, NodePath.get_concatenated_subnames(&p))
		push(&out, godot.variant(path_copies_counted(&p, names, subnames)))
	}
	return out
}

// The generated `string_num_int64` and `string_num_uint64` of each number, two Strings a number.
bag_replaced_int_texts :: proc(self: ^Bag, numbers: godot.PackedInt64Array, base: i64, capitalize_hex: bool) -> godot.PackedStringArray {
	numbers := numbers
	values := godot.packed_read_int64(&numbers)
	out := PackedStringArray.new()
	PackedStringArray.resize(&out, i64(len(values)) * 2)
	slots := godot.packed_write_string(&out)
	for v, k in values {
		slots[k * 2] = String.num_int64(v, base, capitalize_hex)
		slots[k * 2 + 1] = String.num_uint64(v, base, capitalize_hex)
	}
	return out
}

// The generated `string_chr` of each code.
bag_replaced_chrs :: proc(self: ^Bag, codes: godot.PackedInt64Array) -> godot.PackedStringArray {
	codes := codes
	values := godot.packed_read_int64(&codes)
	out := PackedStringArray.new()
	PackedStringArray.resize(&out, i64(len(values)))
	for &slot, k in godot.packed_write_string(&out) { slot = String.chr(values[k]) }
	return out
}

// `string_num_scientific` of each number.
bag_replaced_scientifics :: proc(self: ^Bag, numbers: godot.PackedFloat64Array) -> godot.PackedStringArray {
	numbers := numbers
	values := godot.packed_read_float64(&numbers)
	out := PackedStringArray.new()
	PackedStringArray.resize(&out, i64(len(values)))
	for &slot, k in godot.packed_write_string(&out) { slot = String.num_scientific(values[k]) }
	return out
}

// The generated `string_num` of each number.
bag_replaced_float_texts :: proc(self: ^Bag, numbers: godot.PackedFloat64Array, decimals: i64) -> godot.PackedStringArray {
	numbers := numbers
	values := godot.packed_read_float64(&numbers)
	out := PackedStringArray.new()
	PackedStringArray.resize(&out, i64(len(values)))
	for &slot, k in godot.packed_write_string(&out) { slot = String.num(values[k], decimals) }
	return out
}

// `string_of_int` of each number.
bag_int_texts :: proc(self: ^Bag, numbers: godot.PackedInt64Array, base: i64, capitalize_hex: bool) -> godot.PackedStringArray {
	numbers := numbers
	values := godot.packed_read_int64(&numbers)
	out := PackedStringArray.new()
	PackedStringArray.resize(&out, i64(len(values)))
	for &slot, k in godot.packed_write_string(&out) { slot = String.of_int(values[k], base, capitalize_hex) }
	return out
}

// `string_of_float` of each number.
bag_float_texts :: proc(self: ^Bag, numbers: godot.PackedFloat64Array, decimals: i64) -> godot.PackedStringArray {
	numbers := numbers
	values := godot.packed_read_float64(&numbers)
	out := PackedStringArray.new()
	PackedStringArray.resize(&out, i64(len(values)))
	for &slot, k in godot.packed_write_string(&out) { slot = String.of_float(values[k], decimals) }
	return out
}

// `string_of_real` of each number.
bag_real_texts :: proc(self: ^Bag, numbers: godot.PackedFloat64Array, trailing: bool) -> godot.PackedStringArray {
	numbers := numbers
	values := godot.packed_read_float64(&numbers)
	out := PackedStringArray.new()
	PackedStringArray.resize(&out, i64(len(values)))
	for &slot, k in godot.packed_write_string(&out) { slot = String.of_real(values[k], trailing) }
	return out
}

// `runes_to_float` of each part of `s` split on `part`'s text.
bag_part_floats :: proc(self: ^Bag, s: godot.String, part: godot.String) -> godot.PackedFloat64Array {
	s, part := s, part
	text := godot.utf8(part)
	defer delete(text)
	out := PackedFloat64Array.new()
	parts := String.split_parts(&s, text)
	for p in godot.split_next(&parts) {
		PackedFloat64Array.append(&out, godot.runes_to_float(p))
	}
	return out
}

// For each part of `s` split on `part`'s text, whether it is `word`'s text by `runes_equal_text` in
// bit 0 and by `runes_equal_text_nocase` in bit 1.
bag_part_is :: proc(self: ^Bag, s: godot.String, part: godot.String, word: godot.String) -> godot.PackedInt64Array {
	s, part, word := s, part, word
	text, w := godot.utf8(part), godot.utf8(word)
	defer delete(text)
	defer delete(w)
	out := PackedInt64Array.new()
	parts := String.split_parts(&s, text)
	for p in godot.split_next(&parts) {
		PackedInt64Array.append(&out, i64(godot.runes_equal_text(p, w)) | i64(godot.runes_equal_text_nocase(p, w)) << 1)
	}
	return out
}

// `s` split on `part`'s text by `string_split_text`.
bag_split_text :: proc(self: ^Bag, s: godot.String, part: godot.String, allow_empty: bool, maxsplit: i64) -> godot.PackedStringArray {
	s, part := s, part
	text := godot.utf8(part)
	defer delete(text)
	return String.split_text(&s, text, allow_empty, maxsplit)
}

// `s` with `part`'s text replaced by `with`'s, by `string_replacen_text` when `nocase`, else
// `string_replace_text`.
bag_replace_text :: proc(self: ^Bag, s: godot.String, part: godot.String, with: godot.String, nocase: bool) -> godot.String {
	s, part, with := s, part, with
	what, forwhat := godot.utf8(part), godot.utf8(with)
	defer delete(what)
	defer delete(forwhat)
	return String.replacen_text(&s, what, forwhat) if nocase else String.replace_text(&s, what, forwhat)
}

// Where `part`'s text last appears in `s` at or before `from`, by `string_rfind_text`.
bag_rfind_text :: proc(self: ^Bag, s: godot.String, part: godot.String, from: i64) -> i64 {
	s, part := s, part
	text := godot.utf8(part)
	defer delete(text)
	return String.rfind_text(&s, text, from)
}

// Whether `part`'s text appears in `s`, by `string_contains_text`.
bag_has_text :: proc(self: ^Bag, s: godot.String, part: godot.String) -> bool {
	s, part := s, part
	text := godot.utf8(part)
	defer delete(text)
	return String.contains_text(&s, text)
}

// One channel of the tint, 0 to 2; 0 for any other index.
bag_get_tint :: proc(self: ^Bag, index: i64) -> f64 {
	if index < 0 || index >= len(self.tint) { return 0 }
	return self.tint[index]
}

// Sets one channel of the tint; ignores any other index.
bag_set_tint :: proc(self: ^Bag, index: i64, value: f64) {
	if index < 0 || index >= len(self.tint) { return }
	self.tint[index] = value
}

// The tint's mean channel.
bag_get_brightness :: proc(self: ^Bag) -> f64 {
	return (self.tint[0] + self.tint[1] + self.tint[2]) / 3
}

// Sets every channel of the tint to `value`.
bag_set_brightness :: proc(self: ^Bag, value: f64) {
	self.tint = value
}

// `d[key]`, or "missing" when `d` has no such key.
bag_lookup :: proc(self: ^Bag, d: godot.Dictionary, key: godot.Variant) -> godot.Variant {
	d := d
	value, found := godot.dict_get(&d, key)
	if !found { return godot.variant("missing") }
	return value
}

// Counts `word` in `d`, a Dictionary of words to counts, through an Odin string key. False when `d`
// does not take it.
bag_tally :: proc(self: ^Bag, d: godot.Dictionary, word: string) -> bool {
	d := d
	n: i64
	if v, found := godot.dict_get(&d, word); found {
		n = godot.variant_int(&v)
		gde.variant_destroy(&v)
	}
	return godot.dict_set(&d, word, n + 1)
}

// `d[key] = value`, or false when `d` does not take them.
bag_put :: proc(self: ^Bag, d: godot.Dictionary, key, value: godot.Variant) -> bool {
	d := d
	return godot.dict_set(&d, key, value)
}

// `v[key]` for any Variant, or "missing".
bag_member :: proc(self: ^Bag, v: godot.Variant, key: string) -> godot.Variant {
	v := v
	value, found := godot.variant_get(&v, key)
	if !found { return godot.variant("missing") }
	return value
}

// This library's path, as the engine reports it.
bag_lib_path :: proc() -> godot.String {
	return godot.library_path()
}

// Logs one report of each kind: 0 an error, 1 a warning, 2 a script error, each with a cause,
// and 3 a plain error. test.gd catches them with a Logger.
bag_report :: proc(kind: i64) {
	switch kind {
	case 0: godot.error("bag %d", 0, cause = "kind == 0")
	case 1: godot.warn("bag %d", 1, cause = "kind == 1")
	case 2: godot.script_error("res://bag.gd", 7, "jump", "bag %d", 2, cause = "kind == 2")
	case 3: godot.error("bag %d", 3)
	}
}

// Each dynamic Variant op of the godot package run on fixed values, in the order test.gd lists
// what GDScript gives for the same.
bag_variant_ops :: proc() -> godot.Array {
	out: [dynamic]godot.Variant
	defer {
		for &v in out { gde.variant_destroy(&v) }
		delete(out)
	}
	three, four := godot.variant(i64(3)), godot.variant(i64(4))
	defer { gde.variant_destroy(&three); gde.variant_destroy(&four) }
	sum, sum_ok := godot.variant_eval(.ADD, &three, &four)
	append(&out, sum, godot.variant(sum_ok))

	list := Array.of([]i64{10, 20, 30})
	lv := godot.variant(list)
	godot.destroy[.ARRAY](&list)
	defer gde.variant_destroy(&lv)
	total: i64
	it, walks := godot.variant_iter(&lv)
	for x in godot.variant_next(&it) {
		x := x
		total += godot.variant_int(&x)
		gde.variant_destroy(&x)
	}
	godot.variant_iter_end(&it)
	append(&out, godot.variant(total), godot.variant(walks))
	_, three_walks := godot.variant_iter(&three)
	text := godot.variant("ab")
	defer gde.variant_destroy(&text)
	_, bad_ok := godot.variant_eval(.SUBTRACT, &three, &text)
	inject_at(&out, 2, godot.variant(bad_ok))
	chars: i64
	it2, _ := godot.variant_iter(&text)
	for x in godot.variant_next(&it2) {
		chars += 1
		x := x
		gde.variant_destroy(&x)
	}
	godot.variant_iter_end(&it2)
	append(&out, godot.variant(chars))
	none := Array.of([]i64{})
	nothing := godot.variant(none)
	godot.destroy[.ARRAY](&none)
	defer gde.variant_destroy(&nothing)
	empty_steps: i64
	it3, _ := godot.variant_iter(&nothing)
	for x in godot.variant_next(&it3) {
		empty_steps += 1
		x := x
		gde.variant_destroy(&x)
	}
	godot.variant_iter_end(&it3)
	append(&out, godot.variant(empty_steps))
	append(&out, godot.variant(three_walks))

	upper, up_err := godot.variant_call(&text, godot.intern("to_upper"))
	append(&out, upper, godot.variant(up_err.error == .OK))
	_, no_err := godot.variant_call(&text, godot.intern("no_such"))
	append(&out, godot.variant(no_err.error == .OK))
	hex := godot.variant("#ff0000")
	defer gde.variant_destroy(&hex)
	red, _ := godot.variant_call_static(.COLOR, godot.intern("html"), hex)
	append(&out, red)
	append(&out, godot.variant(godot.variant_has_method(&text, godot.intern("to_upper"))))
	append(&out, godot.variant(godot.variant_has_method(&text, godot.intern("no_such"))))
	append(&out, godot.variant(godot.variant_has_member(.VECTOR2, godot.intern("x"))))
	append(&out, godot.variant(godot.variant_has_member(.VECTOR2, godot.intern("w"))))
	d := godot.dict_of([]string{"a"}, []i64{1})
	dv := godot.variant(d)
	godot.destroy[.DICTIONARY](&d)
	defer gde.variant_destroy(&dv)
	key := godot.variant("a")
	defer gde.variant_destroy(&key)
	has, has_valid := godot.variant_has_key(&dv, &key)
	append(&out, godot.variant(has), godot.variant(has_valid))
	_, int_keys := godot.variant_has_key(&three, &key)
	append(&out, godot.variant(int_keys))

	vec := godot.variant(godot.Vector2{1, 2})
	y, y_found := godot.variant_get_named(&vec, godot.intern("y"))
	append(&out, y, godot.variant(y_found))
	_, w_found := godot.variant_get_named(&vec, godot.intern("w"))
	append(&out, godot.variant(w_found))
	five := godot.variant(f64(5))
	defer gde.variant_destroy(&five)
	set_x := godot.variant_set_named(&vec, godot.intern("x"), &five)
	append(&out, vec, godot.variant(set_x))
	second, i_valid, i_in := godot.variant_get_index(&lv, 1)
	append(&out, second, godot.variant(i_valid), godot.variant(i_in))
	_, o_valid, o_in := godot.variant_get_index(&lv, 9)
	append(&out, godot.variant(o_valid), godot.variant(o_in))
	s_valid, s_in := godot.variant_set_index(&lv, 2, &five)
	append(&out, godot.variant(s_valid), godot.variant(s_in))
	elem, _, _ := godot.variant_get_index(&lv, 2)
	append(&out, elem)

	inner := Array.of([]i64{1})
	outer := Array.of([]godot.Array{inner})
	godot.destroy[.ARRAY](&inner)
	ov := godot.variant(outer)
	godot.destroy[.ARRAY](&outer)
	defer gde.variant_destroy(&ov)
	deep := godot.variant_duplicate(&ov, deep = true)
	shallow := godot.variant_duplicate(&ov)
	defer { gde.variant_destroy(&deep); gde.variant_destroy(&shallow) }
	first, _, _ := godot.variant_get_index(&ov, 0)
	defer gde.variant_destroy(&first)
	godot.variant_set_index(&first, 0, &five)
	deep_first, _, _ := godot.variant_get_index(&deep, 0)
	shallow_first, _, _ := godot.variant_get_index(&shallow, 0)
	append(&out, deep_first, shallow_first)

	empty := godot.variant("")
	defer gde.variant_destroy(&empty)
	append(&out, godot.variant(godot.variant_booleanize(&empty)), godot.variant(godot.variant_booleanize(&text)))
	shown := godot.variant_stringify(&vec)
	append(&out, godot.variant(shown))
	godot.destroy[.STRING](&shown)
	append(&out, godot.variant(godot.variant_hash(&text)), godot.variant(godot.variant_hash(&text, nested = 1)))
	append(&out, godot.variant(godot.variant_can_convert(.STRING, .INT)), godot.variant(godot.variant_can_convert(.STRING, .INT, strict = true)))
	append(&out, godot.variant(godot.variant_can_convert(.FLOAT, .INT, strict = true)))
	return Array.of(out[:])
}

// The String encodings of the godot package on fixed text, in the order test.gd lists what
// GDScript gives for the same.
bag_encodings :: proc() -> godot.Array {
	out: [dynamic]godot.Variant
	defer {
		for &v in out { gde.variant_destroy(&v) }
		delete(out)
	}
	text := String.of("h\u00e9\u20ac\U0001d11e")
	defer godot.destroy[.STRING](&text)
	units := godot.utf16(text)
	defer delete(units)
	back, back_ok := String.of_utf16(units)
	append(&out, godot.variant(i64(len(units))), godot.variant(back), godot.variant(back_ok))
	godot.destroy[.STRING](&back)
	swapped, _ := String.of_utf16([]u16{0xfffe, 0x4100})
	big, _ := String.of_utf16([]u16{0x4100}, big_endian = true)
	// A failed decode still makes a String, which is destroyed with the rest.
	lone, lone_ok := String.of_utf16([]u16{0x41, 0xd800})
	append(&out, godot.variant(swapped), godot.variant(big), godot.variant(lone_ok))
	godot.destroy[.STRING](&swapped)
	godot.destroy[.STRING](&big)
	godot.destroy[.STRING](&lone)
	chars := godot.utf32(text)
	defer delete(chars)
	again := String.of_utf32(chars)
	cut := String.of_utf32([]rune{'a', 0, 'b'})
	append(&out, godot.variant(i64(len(chars))), godot.variant(again), godot.variant(cut))
	godot.destroy[.STRING](&again)
	godot.destroy[.STRING](&cut)
	he := String.of_latin1([]u8{'h', 0xe9})
	bytes := godot.latin1(text)
	defer delete(bytes)
	byte_list := Array.of(bytes)
	append(&out, godot.variant(he), godot.variant(byte_list))
	godot.destroy[.STRING](&he)
	godot.destroy[.ARRAY](&byte_list)
	plain := godot.callable(proc() {})
	_, plain_ok := Callable.odin_self(&plain)
	godot.destroy[.CALLABLE](&plain)
	append(&out, godot.variant(plain_ok))
	return Array.of(out[:])
}

// Whether `c` came from this library's `godot.callable`.
bag_odin_callable :: proc(c: godot.Callable) -> bool {
	c := c
	_, ok := Callable.odin_self(&c)
	return ok
}

// The live temp_text count between calls: 0.
bag_temp_live :: proc() -> i64 {
	return i64(godot.temp_texts_live())
}

// `label`, then the Variant type of each extra argument: a vararg method.
bag_kinds :: proc(self: ^Bag, label: string, rest: []godot.Variant) -> string {
	out := fmt.tprintf("%s:", label)
	for &v, i in rest {
		out = fmt.tprintf("%s%s%d", out, "," if i > 0 else "", int(godot.variant_tag(&v)))
	}
	return out
}

// How many arguments it got: a static vararg method with no other parameters.
bag_count :: proc(rest: []godot.Variant) -> i64 {
	return i64(len(rest))
}

// Whether `name` is "jump", compared against an interned name; and the interned name itself, the
// same one on every call.
bag_is_jump :: proc(self: ^Bag, name: godot.StringName) -> bool {
	return godot.same_name(name, godot.intern("jump")) && godot.same_name(godot.intern("jump"), godot.intern("jump"))
}

// Prints "Bag says `n`" to the engine's output.
bag_say :: proc(self: ^Bag, n: i64) {
	godot.print("Bag says %d", n)
}

// What `add_scaled` has added up, for the plain-proc Callables to show they ran.
proc_total: i64

// Adds `x * n` to `proc_total`: a plain proc with no instance, for `callable(f, binds..)`.
add_scaled :: proc(x, n: i64) {
	proc_total += x * n
}

// Adds `x` to slot `slot`, ignoring a slot out of range.
bag_add_to_slot :: proc(self: ^Bag, x, slot: i64) {
	if slot < 0 || slot >= SLOTS { return }
	self.slots[slot] += x
}

// A Callable `c` whose `c.call(x)` adds `x * n` to `proc_total`.
bag_adder :: proc(self: ^Bag, n: i64) -> godot.Callable {
	return godot.callable(add_scaled, godot.variant(n))
}

// A Callable `c` whose `c.call(x)` adds `x` to this bag's slot `slot`.
bag_slot_adder :: proc(self: ^Bag, slot: i64) -> godot.Callable {
	return godot.callable(self, bag_add_to_slot, godot.variant(slot))
}

// Adds 1 to `proc_total`: a plain proc with no parameters, for `callable(f)`.
tick_total :: proc() {
	proc_total += 1
}

// Connects `walker`'s typed signals `arrived` and `moved` to this bag, which keeps what they carry in
// slots 1 to 3. Answers whether both connected.
bag_follow :: proc(self: ^Bag, walker: ^Walker) -> bool {
	if walker == nil { return false }
	a := godot.connect(walker, arrived, self, bag_on_arrived)
	m := godot.connect(walker, moved, self, bag_on_moved)
	return a == .OK && m == .OK
}

// How many of the two connections `bag_follow` makes stand.
bag_following :: proc(self: ^Bag, walker: ^Walker) -> i64 {
	if walker == nil { return 0 }
	return i64(godot.is_connected(walker, arrived, self, bag_on_arrived)) + i64(godot.is_connected(walker, moved, self, bag_on_moved))
}

// Ends the connection to `walker`'s `arrived` that `bag_follow` made, if it stands, and leaves the
// one to `moved`.
bag_unfollow :: proc(self: ^Bag, walker: ^Walker) {
	if walker == nil || !godot.is_connected(walker, arrived, self, bag_on_arrived) { return }
	godot.disconnect(walker, arrived, self, bag_on_arrived)
}

// Connects the signal `spoken(n: int)` that `speaker`'s script declares to this bag, which adds `n`
// to slot 0, and emits it once from Odin with 5. Answers whether it connected.
bag_hear :: proc(self: ^Bag, speaker: godot.Object) -> bool {
	if speaker == nil { return false }
	spoken := godot.script_signal("spoken", proc(n: i64))
	if godot.connect(speaker, spoken, self, bag_on_spoken) != .OK { return false }
	godot.emit(speaker, spoken, 5)
	return true
}

bag_on_spoken :: proc(self: ^Bag, n: i64) {
	self.slots[0] += n
}

// Connects engine signals of `button` to this bag: BaseButton's `pressed`, which carries nothing and
// adds 1 to slot 0; `toggled`, whose `toggled_on` sets slot 1 to 1 or -1; and Node's
// `child_entered_tree`, whose node's instance id goes in slot 2. Answers whether all three connected.
bag_watch_button :: proc(self: ^Bag, button: godot.Button) -> bool {
	if button == nil { return false }
	p := godot.connect(button, BaseButton.signal_pressed(), self, bag_on_pressed)
	t := godot.connect(button, BaseButton.signal_toggled(), self, bag_on_toggled)
	c := godot.connect(button, Node.signal_child_entered_tree(), self, bag_on_child_entered)
	return p == .OK && t == .OK && c == .OK
}

// Emits `button`'s engine signals `pressed` and then `toggled` with `on`, from Odin.
bag_press_button :: proc(self: ^Bag, button: godot.Button, on: bool) {
	if button == nil { return }
	godot.emit(button, BaseButton.signal_pressed())
	godot.emit(button, BaseButton.signal_toggled(), on)
}

// Adds 1 to slot 0, for BaseButton's `pressed`.
bag_on_pressed :: proc(self: ^Bag) {
	self.slots[0] += 1
}

// Sets slot 1 to 1 when `toggled_on`, else to -1, for BaseButton's `toggled`.
bag_on_toggled :: proc(self: ^Bag, toggled_on: bool) {
	self.slots[1] = 1 if toggled_on else -1
}

// Keeps the instance id of the node that entered the tree in slot 2, for Node's `child_entered_tree`.
bag_on_child_entered :: proc(self: ^Bag, entered: godot.Node) {
	self.slots[2] = i64(Object.get_instance_id(godot.Object(entered)))
}

// Keeps the step count `arrived` carries in slot 1.
bag_on_arrived :: proc(self: ^Bag, steps: i64) {
	self.slots[1] = steps
}

// Keeps the step count and the x and z `moved` carries in slots 2 and 3, as steps * 100 + x and z.
bag_on_moved :: proc(self: ^Bag, steps: i64, to: godot.Vector3) {
	self.slots[2] = steps * 100 + i64(to.x)
	self.slots[3] = i64(to.z)
}

// Adds 1 to slot 0.
bag_bump :: proc(self: ^Bag) {
	self.slots[0] += 1
}

// A Callable `c` whose `c.call()` adds 1 to this bag's slot 0: an instance proc with no parameters
// past `self`.
bag_bumper :: proc(self: ^Bag) -> godot.Callable {
	return godot.callable(self, bag_bump)
}

// A Callable `c` whose `c.call()` adds 1 to `proc_total`: a plain proc with no parameters.
bag_ticker :: proc(self: ^Bag) -> godot.Callable {
	return godot.callable(tick_total)
}

// A Callable with a result: 0 for whether `a > b`, 1 for "no. " and its argument, 2 for this bag's
// slot, 3 for a new Resource only the caller holds, any other for null.
bag_answers :: proc(self: ^Bag, which: i64) -> godot.Callable {
	switch which {
	case 0: return godot.callable(proc(a, b: i64) -> bool { return a > b })
	case 1: return godot.callable(proc(x: i64, prefix: string) -> string { return fmt.tprintf("%s%d", prefix, x) }, godot.variant("no. "))
	case 2: return godot.callable(self, proc(self: ^Bag, i: i64) -> i64 { return self.slots[i] if i >= 0 && i < SLOTS else -1 })
	case 3: return godot.callable(proc() -> godot.Resource { return godot.construct(godot.Resource) })
	}
	return godot.callable(proc() -> godot.Variant { return {} })
}

// At the end of the frame, adds `n` to `proc_total` and to slot 2.
bag_defer :: proc(self: ^Bag, n: i64) {
	godot.call_deferred(add_scaled, godot.variant(n), godot.variant(i64(1)))
	godot.call_deferred(self, bag_add_to_slot, godot.variant(n), godot.variant(i64(2)))
}

// `godot.variant_calls`, a static method: how many calls took the Variant path, in a debug build.
bag_variant_calls :: proc() -> i64 {
	return godot.variant_calls
}

// What `godot.main_loop` has run: startups, and frames since the first.
loop_startups, loop_frames: i64

loop_startup :: proc() { loop_startups += 1 }

loop_frame :: proc() { loop_frames += 1 }

// example/build.sh looks for this line: the engine ran `shutdown` once, after one startup and
// some frames.
loop_shutdown :: proc() {
	ok := loop_startups == 1 && loop_frames > 0
	godot.print("main loop: %s (%d startups, %d frames)", "PASS" if ok else "FAIL", loop_startups, loop_frames)
}

// `loop_startups`, a static method.
bag_loop_startups :: proc() -> i64 {
	return loop_startups
}

// `loop_frames`, a static method.
bag_loop_frames :: proc() -> i64 {
	return loop_frames
}

// The engine classes the editor's build profile would keep for this library, a static method.
bag_classes_used :: proc() -> godot.PackedStringArray {
	out := PackedStringArray.new()
	godot.classes_used_into(&out)
	return out
}

// `proc_total`, a static method.
bag_proc_total :: proc() -> i64 {
	return proc_total
}

// What a `counter` Callable carries: a running total of its own, which the Callable owns.
Counter :: struct {
	total: i64,
}

// The total the last `counter` call reached, and how many counters their Callables released.
counter_last: i64
counters_released: i64

// A Callable `c` whose `c.call(x)` adds `x` to a total of its own, which starts at `start`. The
// Callable owns the total and frees it when its last copy goes.
bag_counter :: proc(self: ^Bag, start: i64) -> godot.Callable {
	data := new(Counter)
	data.total = start
	return Callable.data(data, counter_add, counter_release)
}

// Adds `x` to the counter's total: a proc whose first parameter is the data, for `Callable.data`.
counter_add :: proc(data: ^Counter, x: i64) {
	data.total += x
	counter_last = data.total
}

// Frees a counter once its Callable is gone.
counter_release :: proc(data: ^Counter) {
	counters_released += 1
	free(data)
}

// `counter_last`, a static method.
bag_counter_last :: proc() -> i64 {
	return counter_last
}

// `counters_released`, a static method.
bag_counters_released :: proc() -> i64 {
	return counters_released
}

// {0: 0, 1: 1, 2: 4...} up to `n - 1`, untyped.
bag_dict_squares :: proc(self: ^Bag, n: i64) -> godot.Dictionary {
	keys := make([]i64, max(n, 0), context.temp_allocator)
	values := make([]f64, max(n, 0), context.temp_allocator)
	for i in 0 ..< len(keys) {
		keys[i] = i64(i)
		values[i] = f64(i * i)
	}
	return godot.dict_of(keys, values)
}

// {"a": 3, "bc": 2} as a Dictionary[String, int], from a key list that repeats "a".
bag_dict_words :: proc(self: ^Bag) -> godot.Dictionary {
	keys := [3]godot.String{String.of("a"), String.of("bc"), String.of("a")}
	defer for &k in keys { godot.destroy[.STRING](&k) }
	values := [3]i32{1, 2, 3}
	return godot.dict_typed_of(keys[:], values[:])
}

// {1: "x", 2: null} as a Dictionary[int, Variant].
bag_dict_loose :: proc(self: ^Bag) -> godot.Dictionary {
	x := String.of("x")
	defer godot.destroy[.STRING](&x)
	keys := [2]i64{1, 2}
	values := [2]godot.Variant{godot.variant(x), {}}
	defer for &v in values { gde.variant_destroy(&v) }
	return godot.dict_typed_of(keys[:], values[:])
}

// Which of Resource, Texture2D and Walker `load` finds at `path`, as the bits 1, 2 and 4.
bag_load_kinds :: proc(self: ^Bag, path: string) -> i64 {
	kinds: i64
	if r := godot.load(path, godot.Resource); r != nil {
		kinds |= 1
		godot.release(r)
	}
	if t := godot.load(path, godot.Texture2D); t != nil {
		kinds |= 2
		godot.release(t)
	}
	if w := godot.load(path, walker_class); w != nil {
		kinds |= 4
		godot.release(godot.object_of(w))
	}
	return kinds
}

// The speed of the Walker resource at `path`, or -1 when there is none.
bag_load_speed :: proc(self: ^Bag, path: string) -> f64 {
	w := godot.load(path, walker_class)
	if w == nil { return -1 }
	defer godot.release(godot.object_of(w))
	return w.speed
}

// The Walker the project keeps in brisk_walker.tres, preloaded as its struct and as its class: both
// are one resource, whichever call asks for it.
bag_preloaded :: proc(self: ^Bag) -> godot.Resource {
	w := godot.preload("res://brisk_walker.tres", walker_class)
	r := godot.preload("res://brisk_walker.tres", godot.Resource)
	if w == nil || godot.object_of(w) != godot.Object(r) { return nil }
	return godot.share_object(r)
}

// Whether preloading a Walker as a Texture2D, and a file that is no resource, both give nil. Each logs
// an error.
bag_preload_wrong :: proc(self: ^Bag) -> bool {
	t := godot.preload("res://brisk_walker.tres", godot.Texture2D)
	r := godot.preload("res://project.godot", walker_class)
	return t == nil && r == nil
}

// "hi, `name`" with its byte count: Odin strings in and out, copied at the call boundary.
bag_greet :: proc(self: ^Bag, name: string) -> string {
	return fmt.tprintf("hi, %s (%d bytes)", name, len(name))
}

// The sum of key times value over the int entries of `d`.
bag_weighted :: proc(self: ^Bag, d: godot.Dictionary) -> i64 {
	d := d
	keys, values := godot.dict_items(&d)
	defer Array.destroy(&keys)
	defer Array.destroy(&values)
	sum: i64
	vs := Array.read(&values)
	for &k, i in Array.read(&keys) {
		if godot.variant_tag(&k) != .INT || godot.variant_tag(&vs[i]) != .INT { continue }
		sum += godot.variant_int(&k) * godot.variant_int(&vs[i])
	}
	return sum
}

// Starts a coroutine from a worker task, which only the main thread may do. Every build stops the
// process there, as example/build.sh checks; it does not return.
bag_misuse_task :: proc(self: ^Bag) {
	godot.wait_task(godot.run_task(start_from_task, &tally))
}

start_from_task :: proc(t: ^gde.ObjectPtr) {
	run :: proc(data: rawptr) {}
	godot.coroutine_start(run, t)
}

// Element `i` of a three-element array, past whose end a bounds check stops the debug build, as
// example/build.sh checks with bounds_test.gd. The check runs with a context, so the library's
// assertion proc logs it as an engine error.
bag_misuse_bounds :: proc(self: ^Bag, i: i64) -> i64 {
	xs := [3]i64{1, 2, 3}
	n := int(i)
	return xs[n]
}

// As misuse_bounds, with the check in a "contextless" proc, which writes the index and range to
// stderr only and traps in `runtime.bounds_trap`, as example/build.sh checks with bounds_test.gd.
bag_misuse_bounds_contextless :: proc(self: ^Bag, i: i64) -> i64 {
	return element_contextless(int(i))
}

element_contextless :: proc "contextless" (n: int) -> i64 {
	xs := [3]i64{1, 2, 3}
	return xs[n]
}

// Panics with `what` when it is not empty, as example/build.sh checks with crash_test.gd: the
// library's assertion proc logs the panic as an engine error, then the trap reaches the
// fatal-signal report. An empty `what` returns.
// Registers `child` extending `parent`, as parent_test.gd checks. An extension parent, Bag of this
// library or a class of another library, is refused with one engine error naming both; a parent the
// engine does not know is refused by the engine. Either way the class never reaches the engine.
// The names stay for the process: a class keeps the name it was given.
Odin_Child :: struct {
	n: i64,
}

bag_misuse_odin_parent :: proc(self: ^Bag, child, parent: string) {
	godot.class(Odin_Child, strings.clone_to_cstring(child), strings.clone_to_cstring(parent))
}

bag_misuse_panic :: proc(self: ^Bag, what: string) {
	if what != "" {
		panic(what)
	}
}

// Writes through a null pointer when `at` is 0, as example/build.sh checks with crash_test.gd: the
// SIGSEGV reaches the fatal-signal report. Any other `at` returns.
bag_misuse_null :: proc(self: ^Bag, at: i64) {
	p := (^i64)(uintptr(at))
	if p == nil {
		p^ = 1
	}
}

// Writes past the end of a heap block, as example/build.sh checks with crash_test.gd: glibc finds the
// next block's size gone when this one is freed and calls `abort`, whose SIGABRT reaches the
// fatal-signal report. The block is too big for the thread's cache, which checks less. A block freed
// twice ends the same way, but not each time: the allocator then reads a pointer glibc wrote over.
bag_misuse_overrun :: proc(self: ^Bag) {
	block := make([]u8, 5000)
	past := ([^]u8)(raw_data(block))
	for i in len(block) ..< len(block) + 64 { intrinsics.volatile_store(&past[i], 0xff) }
	delete(block)
}

// Writes over the links of a freed block, as example/build.sh checks with crash_test.gd: the next
// allocation faults inside `malloc`, with the heap's lock held, and the report must not need it.
bag_misuse_heap :: proc(self: ^Bag) {
	freed := make([]u8, 5000)
	guard := make([]u8, 5000)
	links := ([^]u64)(raw_data(freed))
	delete(freed)
	intrinsics.volatile_store(&links[0], 0x4141414141414141)
	intrinsics.volatile_store(&links[1], 0x4141414141414141)
	next := make([]u8, 9000)
	delete(next)
	delete(guard)
}

// Recurses `depth` times, 4 KiB of stack each, which overflows the main thread's stack for a depth
// past about 2000, as example/build.sh checks with crash_test.gd: the SIGSEGV reaches the
// fatal-signal report, which runs on its own stack.
bag_misuse_overflow :: proc(self: ^Bag, depth: i64) -> i64 {
	return overflow_frame(depth)
}

// The same recursion in a coroutine, whose stack has a guard below it: the fault on the guard
// reaches the same report.
bag_misuse_co_overflow :: proc(self: ^Bag, depth: i64) -> i64 {
	run :: proc(data: rawptr) { (^i64)(data)^ = overflow_frame((^i64)(data)^) }
	depth := depth
	godot.coroutine_start(run, &depth)
	return depth
}

// A recursion in a coroutine that touches one word in each 200 KiB of its stack: it must fault on the
// guard, not step over it into the memory below.
bag_misuse_co_stride :: proc(self: ^Bag, depth: i64) -> i64 {
	run :: proc(data: rawptr) { (^i64)(data)^ = stride_frame((^i64)(data)^) }
	depth := depth
	godot.coroutine_start(run, &depth)
	return depth
}

@(private = "file")
stride_frame :: proc(depth: i64) -> i64 {
	frame: [200 * 128]i64 = ---
	if depth <= 0 { return 0 }
	at := &frame[len(frame) - 1 - int(depth % 8)]
	intrinsics.volatile_store(at, depth)
	return stride_frame(depth - 1) + intrinsics.volatile_load(at)
}

@(private = "file")
overflow_frame :: proc(depth: i64) -> i64 {
	frame: [512]i64
	if depth <= 0 {
		return 0
	}
	frame[depth % len(frame)] = depth
	return overflow_frame(depth - 1) + frame[(depth * 7) % len(frame)]
}

bump_from_task :: proc(t: ^gde.ObjectPtr) {
	v := Object.call(godot.Object(t^), bump_name)
	gde.variant_destroy(&v)
}

// Calls so far, counting this one.
tally_bump :: proc(self: ^Tally) -> i64 {
	self.calls += 1
	return self.calls
}

// Integers gathered for bag_replaced_vectorsi, in call order.
Vectori_Results :: struct {
	v: [200]i64,
	n: int,
}

// Appends `v` to `o` as integers: a vector by component, a double as its bits, an int as itself.
put_int_result :: proc(o: ^Vectori_Results, v: $T) {
	when intrinsics.type_is_array(T) {
		for e in v { put_int_result(o, i64(e)) }
	} else when T == f64 {
		put_int_result(o, transmute(i64)v)
	} else {
		o.v[o.n] = i64(v)
		o.n += 1
	}
}

// Every Vector2i, Vector3i and Vector4i proc on `a` and the other arguments, in the order
// _vectori_results in test.gd calls the engine's methods.
bag_replaced_vectorsi :: proc(self: ^Bag, a, b, c: godot.Vector4i, x, y: i64, f: godot.Vector4) -> godot.PackedInt64Array {
	o: Vectori_Results
	a2, b2, c2 := Vector2i.Vector2i(a.xy), Vector2i.Vector2i(b.xy), Vector2i.Vector2i(c.xy)
	put_int_result(&o, Vector2i.new())
	put_int_result(&o, Vector2i.new(a2))
	put_int_result(&o, Vector2i.new(Vector2.Vector2(f.xy)))
	put_int_result(&o, Vector2i.new(x, y))
	put_int_result(&o, Vector2i.aspect(&a2))
	put_int_result(&o, Vector2i.max_axis_index(&a2))
	put_int_result(&o, Vector2i.min_axis_index(&a2))
	put_int_result(&o, Vector2i.distance_to(&a2, b2))
	put_int_result(&o, Vector2i.distance_squared_to(&a2, b2))
	put_int_result(&o, Vector2i.length(&a2))
	put_int_result(&o, Vector2i.length_squared(&a2))
	put_int_result(&o, Vector2i.sign(&a2))
	put_int_result(&o, Vector2i.abs(&a2))
	put_int_result(&o, Vector2i.clamp(&a2, b2, c2))
	put_int_result(&o, Vector2i.clampi(&a2, x, y))
	put_int_result(&o, Vector2i.snapped(&a2, b2))
	put_int_result(&o, Vector2i.snappedi(&a2, x))
	put_int_result(&o, Vector2i.min(&a2, b2))
	put_int_result(&o, Vector2i.mini(&a2, x))
	put_int_result(&o, Vector2i.max(&a2, b2))
	put_int_result(&o, Vector2i.maxi(&a2, x))
	a3, b3, c3 := Vector3i.Vector3i(a.xyz), Vector3i.Vector3i(b.xyz), Vector3i.Vector3i(c.xyz)
	put_int_result(&o, Vector3i.new())
	put_int_result(&o, Vector3i.new(a3))
	put_int_result(&o, Vector3i.new(Vector3.Vector3(f.xyz)))
	put_int_result(&o, Vector3i.new(x, y, x))
	put_int_result(&o, Vector3i.max_axis_index(&a3))
	put_int_result(&o, Vector3i.min_axis_index(&a3))
	put_int_result(&o, Vector3i.distance_to(&a3, b3))
	put_int_result(&o, Vector3i.distance_squared_to(&a3, b3))
	put_int_result(&o, Vector3i.length(&a3))
	put_int_result(&o, Vector3i.length_squared(&a3))
	put_int_result(&o, Vector3i.sign(&a3))
	put_int_result(&o, Vector3i.abs(&a3))
	put_int_result(&o, Vector3i.clamp(&a3, b3, c3))
	put_int_result(&o, Vector3i.clampi(&a3, x, y))
	put_int_result(&o, Vector3i.snapped(&a3, b3))
	put_int_result(&o, Vector3i.snappedi(&a3, x))
	put_int_result(&o, Vector3i.min(&a3, b3))
	put_int_result(&o, Vector3i.mini(&a3, x))
	put_int_result(&o, Vector3i.max(&a3, b3))
	put_int_result(&o, Vector3i.maxi(&a3, x))
	a4 := a
	put_int_result(&o, Vector4i.new())
	put_int_result(&o, Vector4i.new(a))
	put_int_result(&o, Vector4i.new(f))
	put_int_result(&o, Vector4i.new(x, y, y, x))
	put_int_result(&o, Vector4i.max_axis_index(&a4))
	put_int_result(&o, Vector4i.min_axis_index(&a4))
	put_int_result(&o, Vector4i.distance_to(&a4, b))
	put_int_result(&o, Vector4i.distance_squared_to(&a4, b))
	put_int_result(&o, Vector4i.length(&a4))
	put_int_result(&o, Vector4i.length_squared(&a4))
	put_int_result(&o, Vector4i.sign(&a4))
	put_int_result(&o, Vector4i.abs(&a4))
	put_int_result(&o, Vector4i.clamp(&a4, b, c))
	put_int_result(&o, Vector4i.clampi(&a4, x, y))
	put_int_result(&o, Vector4i.snapped(&a4, b))
	put_int_result(&o, Vector4i.snappedi(&a4, x))
	put_int_result(&o, Vector4i.min(&a4, b))
	put_int_result(&o, Vector4i.mini(&a4, x))
	put_int_result(&o, Vector4i.max(&a4, b))
	put_int_result(&o, Vector4i.maxi(&a4, x))
	return godot.packed_of_int64(o.v[:o.n])
}

// Integers gathered for bag_replaced_colors, in call order.
Color_Results :: struct {
	v: [128]i64,
	n: int,
}

// Appends `v` to `o` as integers: a Color by the bits of each component, a float as its bits, a
// bool or int as itself. Every NaN becomes one value, since which NaN an operation keeps depends
// on operand order in the compiled code.
put_color_result :: proc(o: ^Color_Results, v: $T) {
	when T == godot.Color {
		for e in v { put_color_result(o, i64(0x7fc00000) if e != e else i64(transmute(u32)e)) }
	} else when T == f64 {
		put_color_result(o, i64(0x7ff8000000000000) if v != v else transmute(i64)v)
	} else {
		o.v[o.n] = i64(v)
		o.n += 1
	}
}

// Every replaced Color proc on `a` and the other arguments, in the order _color_results in
// test.gd calls the engine's methods.
bag_replaced_colors :: proc(self: ^Bag, a, b, c: godot.Color, x: f64, n: i64) -> godot.PackedInt64Array {
	o: Color_Results
	a := a
	put_color_result(&o, Color.new())
	put_color_result(&o, Color.new(a))
	put_color_result(&o, Color.new(a, x))
	put_color_result(&o, Color.new(x, f64(b.g), f64(b.b)))
	put_color_result(&o, Color.new(x, f64(b.g), f64(b.b), f64(c.a)))
	put_color_result(&o, Color.to_argb32(&a))
	put_color_result(&o, Color.to_abgr32(&a))
	put_color_result(&o, Color.to_rgba32(&a))
	put_color_result(&o, Color.to_argb64(&a))
	put_color_result(&o, Color.to_abgr64(&a))
	put_color_result(&o, Color.to_rgba64(&a))
	put_color_result(&o, Color.clamp(&a, b, c))
	put_color_result(&o, Color.inverted(&a))
	put_color_result(&o, Color.lerp(&a, b, x))
	put_color_result(&o, Color.lightened(&a, x))
	put_color_result(&o, Color.darkened(&a, x))
	put_color_result(&o, Color.blend(&a, b))
	put_color_result(&o, Color.get_luminance(&a))
	put_color_result(&o, Color.srgb_to_linear(&a))
	put_color_result(&o, Color.linear_to_srgb(&a))
	put_color_result(&o, Color.is_equal_approx(&a, b))
	put_color_result(&o, Color.hex(n))
	put_color_result(&o, Color.hex64(n))
	put_color_result(&o, Color.from_hsv(x, f64(a.g), f64(a.b), f64(a.a)))
	put_color_result(&o, Color.from_hsv(f64(a.r), f64(b.g), f64(a.b), x))
	put_color_result(&o, Color.from_rgbe9995(n))
	put_color_result(&o, Color.from_rgba8(n, n >> 40, n % 300, -n))
	return godot.packed_of_int64(o.v[:o.n])
}

// The packed array reads of godot/packed.odin on `arrays`, one array of each packed type in the
// order of their Variant types, each with the value at the same place in `values`: size, is_empty,
// get at `index`, has, find and rfind from `from`, count and bsearch with `before`, as integers.
bag_replaced_packed :: proc(self: ^Bag, arrays: godot.Array, values: godot.Array, index, from: i64, before: bool) -> godot.PackedInt64Array {
	o: Basis_Results
	arrays, values := arrays, values
	as, vs := Array.read(&arrays), Array.read(&values)
	if len(as) != 10 || len(vs) != 10 { return {} }
	put_packed_reads(&o, godot.PackedByteArray, i64, &as[0], &vs[0], index, from, before, godot.packed_byte_array_size, godot.packed_byte_array_is_empty, godot.packed_byte_array_get, godot.packed_byte_array_has, godot.packed_byte_array_find, godot.packed_byte_array_rfind, godot.packed_byte_array_count, godot.packed_byte_array_bsearch)
	put_packed_reads(&o, godot.PackedInt32Array, i64, &as[1], &vs[1], index, from, before, godot.packed_int32_array_size, godot.packed_int32_array_is_empty, godot.packed_int32_array_get, godot.packed_int32_array_has, godot.packed_int32_array_find, godot.packed_int32_array_rfind, godot.packed_int32_array_count, godot.packed_int32_array_bsearch)
	put_packed_reads(&o, godot.PackedInt64Array, i64, &as[2], &vs[2], index, from, before, godot.packed_int64_array_size, godot.packed_int64_array_is_empty, godot.packed_int64_array_get, godot.packed_int64_array_has, godot.packed_int64_array_find, godot.packed_int64_array_rfind, godot.packed_int64_array_count, godot.packed_int64_array_bsearch)
	put_packed_reads(&o, godot.PackedFloat32Array, f64, &as[3], &vs[3], index, from, before, godot.packed_float32_array_size, godot.packed_float32_array_is_empty, godot.packed_float32_array_get, godot.packed_float32_array_has, godot.packed_float32_array_find, godot.packed_float32_array_rfind, godot.packed_float32_array_count, godot.packed_float32_array_bsearch)
	put_packed_reads(&o, godot.PackedFloat64Array, f64, &as[4], &vs[4], index, from, before, godot.packed_float64_array_size, godot.packed_float64_array_is_empty, godot.packed_float64_array_get, godot.packed_float64_array_has, godot.packed_float64_array_find, godot.packed_float64_array_rfind, godot.packed_float64_array_count, godot.packed_float64_array_bsearch)
	put_packed_reads(&o, godot.PackedStringArray, godot.String, &as[5], &vs[5], index, from, before, godot.packed_string_array_size, godot.packed_string_array_is_empty, godot.packed_string_array_get, godot.packed_string_array_has, godot.packed_string_array_find, godot.packed_string_array_rfind, godot.packed_string_array_count, godot.packed_string_array_bsearch)
	put_packed_reads(&o, godot.PackedVector2Array, godot.Vector2, &as[6], &vs[6], index, from, before, godot.packed_vector2_array_size, godot.packed_vector2_array_is_empty, godot.packed_vector2_array_get, godot.packed_vector2_array_has, godot.packed_vector2_array_find, godot.packed_vector2_array_rfind, godot.packed_vector2_array_count, godot.packed_vector2_array_bsearch)
	put_packed_reads(&o, godot.PackedVector3Array, godot.Vector3, &as[7], &vs[7], index, from, before, godot.packed_vector3_array_size, godot.packed_vector3_array_is_empty, godot.packed_vector3_array_get, godot.packed_vector3_array_has, godot.packed_vector3_array_find, godot.packed_vector3_array_rfind, godot.packed_vector3_array_count, godot.packed_vector3_array_bsearch)
	put_packed_reads(&o, godot.PackedColorArray, godot.Color, &as[8], &vs[8], index, from, before, godot.packed_color_array_size, godot.packed_color_array_is_empty, godot.packed_color_array_get, godot.packed_color_array_has, godot.packed_color_array_find, godot.packed_color_array_rfind, godot.packed_color_array_count, godot.packed_color_array_bsearch)
	put_packed_reads(&o, godot.PackedVector4Array, godot.Vector4, &as[9], &vs[9], index, from, before, godot.packed_vector4_array_size, godot.packed_vector4_array_is_empty, godot.packed_vector4_array_get, godot.packed_vector4_array_has, godot.packed_vector4_array_find, godot.packed_vector4_array_rfind, godot.packed_vector4_array_count, godot.packed_vector4_array_bsearch)
	return godot.packed_of(o.v[:o.n])
}

// The Array reads of godot/array.odin through the generated procs that try them first, in the order
// _array_read_results in test.gd calls the engine's: per array, size, is_empty, get(index), front
// and back, then per value find(value, from), rfind(value, from), count and has.
bag_replaced_array :: proc(self: ^Bag, arrays: godot.Array, values: godot.Array, index, from: i64) -> godot.Array {
	arrays, values := arrays, values
	out := Array.new()
	for &e in Array.read(&arrays) {
		// from_variant reads an Array's payload as given: an element of another type is skipped.
		if godot.variant_tag(&e) != .ARRAY { continue }
		a := godot.from_variant(godot.Array, &e)
		Array.push_back(&out, godot.variant(Array.size(&a)))
		Array.push_back(&out, godot.variant(Array.is_empty(&a)))
		got := [3]godot.Variant{Array.get(&a, index), Array.front(&a), Array.back(&a)}
		for &g in got {
			Array.push_back(&out, g)
			gde.variant_destroy(&g)
		}
		for &v in Array.read(&values) {
			Array.push_back(&out, godot.variant(Array.find(&a, v, from)))
			Array.push_back(&out, godot.variant(Array.rfind(&a, v, from)))
			Array.push_back(&out, godot.variant(Array.count(&a, v)))
			Array.push_back(&out, godot.variant(Array.has(&a, v)))
		}
	}
	return out
}

// `n` picks of godot/array.odin's Array.pick_random from `a`, in order, through the generated proc
// that tries it first. test.gd seeds the global generator the same before it and before the
// engine's picks.
bag_replaced_array_picks :: proc(self: ^Bag, a: godot.Array, n: i64) -> godot.Array {
	a := a
	out := Array.new()
	for _ in 0 ..< n {
		v := Array.pick_random(&a)
		Array.push_back(&out, v)
		gde.variant_destroy(&v)
	}
	return out
}

// Whether the layout checks at load all passed, so the in-place reads are on.
bag_layouts_proven :: proc(self: ^Bag) -> bool {
	return godot.layouts_proven()
}

// The Dictionary reads of godot/dictionary.odin on each Dictionary of `dicts`, in the order
// test.gd's `_dict_read_results` makes them: size, is_empty, has_all of each Array of `key_sets`,
// keys and values, then has, get with `default`, the found flag and value of dict_get, and
// find_key of each of `keys`.
bag_replaced_dict :: proc(self: ^Bag, dicts: godot.Array, keys: godot.Array, key_sets: godot.Array, default: godot.Variant) -> godot.Array {
	dicts, keys, key_sets := dicts, keys, key_sets
	out := Array.new()
	for &e in Array.read(&dicts) {
		// from_variant reads a Dictionary's payload as given: an element of another type is skipped.
		if godot.variant_tag(&e) != .DICTIONARY { continue }
		d := godot.from_variant(godot.Dictionary, &e)
		Array.push_back(&out, godot.variant(Dictionary.size(&d)))
		Array.push_back(&out, godot.variant(Dictionary.is_empty(&d)))
		for &ks in Array.read(&key_sets) {
			if godot.variant_tag(&ks) != .ARRAY { continue }
			Array.push_back(&out, godot.variant(Dictionary.has_all(&d, godot.from_variant(godot.Array, &ks))))
		}
		ks, vs := Dictionary.keys(&d), Dictionary.values(&d)
		kv, vv := godot.variant(ks), godot.variant(vs)
		Array.push_back(&out, kv)
		Array.push_back(&out, vv)
		gde.variant_destroy(&kv)
		gde.variant_destroy(&vv)
		godot.destroy[.ARRAY](&ks)
		godot.destroy[.ARRAY](&vs)
		for &k in Array.read(&keys) {
			Array.push_back(&out, godot.variant(Dictionary.has(&d, k)))
			got := Dictionary.get(&d, k, default)
			Array.push_back(&out, got)
			gde.variant_destroy(&got)
			value, found := godot.dict_get(&d, k)
			Array.push_back(&out, godot.variant(found))
			Array.push_back(&out, value)
			gde.variant_destroy(&value)
			key := Dictionary.find_key(&d, k)
			Array.push_back(&out, key)
			gde.variant_destroy(&key)
		}
	}
	return out
}

// What dictionary_set of `value` returns at each of `keys` of `d` in turn, or with `add` what
// dictionary_get_or_add of it returns; test.gd compares them, and `d` after, with the engine's.
bag_replaced_dict_store :: proc(self: ^Bag, d: godot.Dictionary, keys: godot.Array, value: godot.Variant, add: bool) -> godot.Array {
	d, keys := d, keys
	out := Array.new()
	for &k in Array.read(&keys) {
		if !add {
			Array.push_back(&out, godot.variant(Dictionary.set(&d, k, value)))
			continue
		}
		got := Dictionary.get_or_add(&d, k, value)
		Array.push_back(&out, got)
		gde.variant_destroy(&got)
	}
	return out
}

// What dictionary_set, dictionary_get_or_add, dictionary_erase and dictionary_clear return run on
// `d` in turn, one per element of `ops`: 0 sets element `i` of `values` at element `i` of `keys`, 1
// gets or adds it, 2 erases the key and 3 clears `d`, which returns nothing. test.gd compares them,
// and `d` after, with the engine's.
bag_replaced_dict_ops :: proc(self: ^Bag, d: godot.Dictionary, ops: godot.PackedInt32Array, keys: godot.Array, values: godot.Array) -> godot.Array {
	d, ops, keys, values := d, ops, keys, values
	ks, vs := Array.read(&keys), Array.read(&values)
	out := Array.new()
	for op, i in godot.packed_read(&ops) {
		switch op {
		case 0: Array.push_back(&out, godot.variant(Dictionary.set(&d, ks[i], vs[i])))
		case 1:
			got := Dictionary.get_or_add(&d, ks[i], vs[i])
			Array.push_back(&out, got)
			gde.variant_destroy(&got)
		case 2: Array.push_back(&out, godot.variant(Dictionary.erase(&d, ks[i])))
		case 3: Dictionary.clear(&d)
		}
	}
	return out
}

// dictionary_duplicate of `d`, shallow and deep, dictionary_duplicate_deep of it with `deep_mode`,
// and dictionary_merged of `other` into it, in that order; then `other` merged into `d` itself by
// dictionary_merge. test.gd compares them, and `d` after, with the engine's.
bag_replaced_dict_copies :: proc(self: ^Bag, d: godot.Dictionary, other: godot.Dictionary, overwrite: bool, deep_mode: i64) -> godot.Array {
	d := d
	out := Array.new()
	copies := [4]godot.Dictionary{
		Dictionary.duplicate(&d, false),
		Dictionary.duplicate(&d, true),
		Dictionary.duplicate_deep(&d, deep_mode),
		Dictionary.merged(&d, other, overwrite),
	}
	for &c in copies {
		v := godot.variant(c)
		Array.push_back(&out, v)
		gde.variant_destroy(&v)
		godot.destroy[.DICTIONARY](&c)
	}
	Dictionary.merge(&d, other, overwrite)
	return out
}

// dictionary_recursive_equal of `d` and `other`, then dictionary_sort of `s` and dictionary_assign
// of `other` to `d`. test.gd compares the answer, `s` and `d` with the engine's.
bag_replaced_dict_rest :: proc(self: ^Bag, d: godot.Dictionary, s: godot.Dictionary, other: godot.Dictionary) -> bool {
	d, s := d, s
	equal := Dictionary.recursive_equal(&d, other, 0)
	Dictionary.sort(&s)
	Dictionary.assign(&d, other)
	return equal
}

// array_set of `value` at `index` of `a`, which test.gd then compares with an Array the engine's
// set wrote to.
bag_replaced_array_set :: proc(self: ^Bag, a: godot.Array, index: i64, value: godot.Variant) {
	a := a
	Array.set(&a, index, value)
}

// A copy of each of `arrays`, one array of each packed type in the order of their Variant types,
// after the generated `set` of the value at the same place in `values`, at `index` and then at
// `other`. The first set finds the copy sharing its storage with the original, the second finds it
// alone when the first was in range.
bag_replaced_packed_set :: proc(self: ^Bag, arrays: godot.Array, values: godot.Array, index, other: i64) -> godot.Array {
	arrays, values := arrays, values
	out := Array.new()
	as, vs := Array.read(&arrays), Array.read(&values)
	if len(as) != 10 || len(vs) != 10 { return out }
	put_packed_set(&out, godot.PackedByteArray, i64, &as[0], &vs[0], index, other, godot.packed_byte_array_new_from_packed_byte_array, godot.packed_byte_array_set, godot.packed_byte_array_destroy)
	put_packed_set(&out, godot.PackedInt32Array, i64, &as[1], &vs[1], index, other, godot.packed_int32_array_new_from_packed_int32_array, godot.packed_int32_array_set, godot.packed_int32_array_destroy)
	put_packed_set(&out, godot.PackedInt64Array, i64, &as[2], &vs[2], index, other, godot.packed_int64_array_new_from_packed_int64_array, godot.packed_int64_array_set, godot.packed_int64_array_destroy)
	put_packed_set(&out, godot.PackedFloat32Array, f64, &as[3], &vs[3], index, other, godot.packed_float32_array_new_from_packed_float32_array, godot.packed_float32_array_set, godot.packed_float32_array_destroy)
	put_packed_set(&out, godot.PackedFloat64Array, f64, &as[4], &vs[4], index, other, godot.packed_float64_array_new_from_packed_float64_array, godot.packed_float64_array_set, godot.packed_float64_array_destroy)
	put_packed_set(&out, godot.PackedStringArray, godot.String, &as[5], &vs[5], index, other, godot.packed_string_array_new_from_packed_string_array, godot.packed_string_array_set, godot.packed_string_array_destroy)
	put_packed_set(&out, godot.PackedVector2Array, godot.Vector2, &as[6], &vs[6], index, other, godot.packed_vector2_array_new_from_packed_vector2_array, godot.packed_vector2_array_set, godot.packed_vector2_array_destroy)
	put_packed_set(&out, godot.PackedVector3Array, godot.Vector3, &as[7], &vs[7], index, other, godot.packed_vector3_array_new_from_packed_vector3_array, godot.packed_vector3_array_set, godot.packed_vector3_array_destroy)
	put_packed_set(&out, godot.PackedColorArray, godot.Color, &as[8], &vs[8], index, other, godot.packed_color_array_new_from_packed_color_array, godot.packed_color_array_set, godot.packed_color_array_destroy)
	put_packed_set(&out, godot.PackedVector4Array, godot.Vector4, &as[9], &vs[9], index, other, godot.packed_vector4_array_new_from_packed_vector4_array, godot.packed_vector4_array_set, godot.packed_vector4_array_destroy)
	return out
}

// Three copies of each of `arrays`, one array of each packed type in the order of their Variant
// types, after the generated `reverse` and `fill` of the value at the same place in `values`:
// reversed twice, reversed and then filled, and filled. The first call on a copy finds it sharing
// its storage with the original, the second finds it alone.
bag_replaced_packed_fill :: proc(self: ^Bag, arrays: godot.Array, values: godot.Array) -> godot.Array {
	arrays, values := arrays, values
	out := Array.new()
	as, vs := Array.read(&arrays), Array.read(&values)
	if len(as) != 10 || len(vs) != 10 { return out }
	put_packed_fill(&out, godot.PackedByteArray, i64, &as[0], &vs[0], godot.packed_byte_array_new_from_packed_byte_array, godot.packed_byte_array_fill, godot.packed_byte_array_reverse, godot.packed_byte_array_destroy)
	put_packed_fill(&out, godot.PackedInt32Array, i64, &as[1], &vs[1], godot.packed_int32_array_new_from_packed_int32_array, godot.packed_int32_array_fill, godot.packed_int32_array_reverse, godot.packed_int32_array_destroy)
	put_packed_fill(&out, godot.PackedInt64Array, i64, &as[2], &vs[2], godot.packed_int64_array_new_from_packed_int64_array, godot.packed_int64_array_fill, godot.packed_int64_array_reverse, godot.packed_int64_array_destroy)
	put_packed_fill(&out, godot.PackedFloat32Array, f64, &as[3], &vs[3], godot.packed_float32_array_new_from_packed_float32_array, godot.packed_float32_array_fill, godot.packed_float32_array_reverse, godot.packed_float32_array_destroy)
	put_packed_fill(&out, godot.PackedFloat64Array, f64, &as[4], &vs[4], godot.packed_float64_array_new_from_packed_float64_array, godot.packed_float64_array_fill, godot.packed_float64_array_reverse, godot.packed_float64_array_destroy)
	put_packed_fill(&out, godot.PackedStringArray, godot.String, &as[5], &vs[5], godot.packed_string_array_new_from_packed_string_array, godot.packed_string_array_fill, godot.packed_string_array_reverse, godot.packed_string_array_destroy)
	put_packed_fill(&out, godot.PackedVector2Array, godot.Vector2, &as[6], &vs[6], godot.packed_vector2_array_new_from_packed_vector2_array, godot.packed_vector2_array_fill, godot.packed_vector2_array_reverse, godot.packed_vector2_array_destroy)
	put_packed_fill(&out, godot.PackedVector3Array, godot.Vector3, &as[7], &vs[7], godot.packed_vector3_array_new_from_packed_vector3_array, godot.packed_vector3_array_fill, godot.packed_vector3_array_reverse, godot.packed_vector3_array_destroy)
	put_packed_fill(&out, godot.PackedColorArray, godot.Color, &as[8], &vs[8], godot.packed_color_array_new_from_packed_color_array, godot.packed_color_array_fill, godot.packed_color_array_reverse, godot.packed_color_array_destroy)
	put_packed_fill(&out, godot.PackedVector4Array, godot.Vector4, &as[9], &vs[9], godot.packed_vector4_array_new_from_packed_vector4_array, godot.packed_vector4_array_fill, godot.packed_vector4_array_reverse, godot.packed_vector4_array_destroy)
	return out
}

// Appends to `out` three copies of the array `a` holds: after `reverse` twice, after `reverse` and
// `fill` of the value `v` holds, and after `fill` alone.
put_packed_fill :: proc(out: ^godot.Array, $A, $V: typeid, a, v: ^godot.Variant, dup: proc "contextless" (A) -> A,
	fill: proc "contextless" (^A, V), reverse: proc "contextless" (^A), free: proc "contextless" (^A)) {
	// from_variant reads the payloads as given: a Variant of another type is skipped.
	if !godot.converts(godot.variant_tag(a), godot.variant_type(A)) || !godot.converts(godot.variant_tag(v), godot.variant_type(V)) { return }
	y := godot.from_variant(V, v)
	for round in 0 ..< 3 {
		x := dup(godot.from_variant(A, a))
		if round < 2 { reverse(&x) }
		if round == 0 { reverse(&x) } else { fill(&x, y) }
		held := godot.variant(x)
		Array.push_back(out, held)
		gde.variant_destroy(&held)
		free(&x)
	}
}

// array_reverse of `a` when `reverse`, else array_fill of it with `value`; test.gd then compares
// `a` with an Array the engine's call wrote to.
bag_replaced_array_fill :: proc(self: ^Bag, a: godot.Array, value: godot.Variant, reverse: bool) {
	a := a
	if reverse {
		Array.reverse(&a)
	} else {
		Array.fill(&a, value)
	}
}

// Runs on `a` the generated Array edits that `ops` lists, each a pair of numbers: the edit (0
// insert, 1 push_back, 2 push_front, 3 append, 4 remove_at, 5 erase, 6 pop_at, 7 pop_back, 8
// pop_front) and its index, the value for the edits that take one being the next of `values` in
// turn. Returns what the edits return, in order: insert's error code and each popped value.
bag_replaced_array_moves :: proc(self: ^Bag, a: godot.Array, ops: godot.PackedInt64Array, values: godot.Array) -> godot.Array {
	a, ops, values := a, ops, values
	out := Array.new()
	vs := Array.read(&values)
	os := godot.packed_read(&ops)
	next := 0
	for k := 0; k + 1 < len(os); k += 2 {
		op, at := os[k], os[k + 1]
		takes := op <= 3 || op == 5
		if takes && next >= len(vs) { break }
		v: godot.Variant
		if takes { v = vs[next]; next += 1 }
		popped: godot.Variant
		switch op {
		case 0:
			r := godot.variant(Array.insert(&a, at, v))
			Array.append(&out, r)
		case 1: Array.push_back(&a, v)
		case 2: Array.push_front(&a, v)
		case 3: Array.append(&a, v)
		case 4: Array.remove_at(&a, at)
		case 5: Array.erase(&a, v)
		case 6: popped = Array.pop_at(&a, at)
		case 7: popped = Array.pop_back(&a)
		case 8: popped = Array.pop_front(&a)
		}
		if op >= 6 && op <= 8 {
			Array.append(&out, popped)
			gde.variant_destroy(&popped)
		}
	}
	return out
}

// Runs on `a` the Array edits of `ops`, five numbers each, an op and four arguments: 0 clear, 1
// resize to the first, 2 duplicate, deep if the first is not 0, and 3 slice from the first to the
// second by the third, deep if the fourth is not 0. Returns the copies, in order, which test.gd
// compares with the engine's, with their capacities and typing.
bag_replaced_array_sizes :: proc(self: ^Bag, a: godot.Array, ops: godot.PackedInt64Array) -> godot.Array {
	a, ops := a, ops
	out := Array.new()
	os := godot.packed_read(&ops)
	for k := 0; k + 4 < len(os); k += 5 {
		x, y, z, w := os[k + 1], os[k + 2], os[k + 3], os[k + 4]
		copy: godot.Array
		switch os[k] {
		case 0: Array.clear(&a)
		case 1: Array.resize(&a, x)
		case 2: copy = Array.duplicate(&a, x != 0)
		case 3: copy = Array.slice(&a, x, y, z, w != 0)
		}
		if os[k] < 2 { continue }
		v := godot.variant(copy)
		Array.append(&out, v)
		gde.variant_destroy(&v)
		Array.destroy(&copy)
	}
	return out
}

// Runs on `a` the Array joins of `ops`, two numbers each, an op and an index into `others`: 0
// append_array of that Array, 1 assign of it, 2 append_array of `a` itself and 3 assign of `a`
// itself. test.gd compares `a` with the engine's, with its capacity and typing, and checks that
// `others` are left as they were.
bag_replaced_array_joins :: proc(self: ^Bag, a: godot.Array, others: godot.Array, ops: godot.PackedInt64Array) {
	a, others, ops := a, others, ops
	os := godot.packed_read(&ops)
	for k := 0; k + 1 < len(os); k += 2 {
		v := Array.get(&others, os[k + 1])
		defer gde.variant_destroy(&v)
		// from_variant reads the payload as given: `v` keeps the reference, and an element of
		// another type is skipped.
		if godot.variant_tag(&v) != .ARRAY { continue }
		other := godot.from_variant(godot.Array, &v)
		switch os[k] {
		case 0: Array.append_array(&a, other)
		case 1: Array.assign(&a, other)
		case 2: Array.append_array(&a, a)
		case 3: Array.assign(&a, a)
		}
	}
}

// Array.min, Array.max and Array.bsearch of each of `values` on `a`, then the same bsearches after
// Array.sort, which sorts `a` in place, all from the bindings: [min, max, the bsearch indices before
// the sort, those after]. test.gd runs the same through the engine.
bag_replaced_array_orders :: proc(self: ^Bag, a: godot.Array, values: godot.Array, before: bool) -> godot.Array {
	a, values := a, values
	out := Array.new()
	ends := [2]godot.Variant{Array.min(&a), Array.max(&a)}
	for &v in ends {
		Array.push_back(&out, v)
		gde.variant_destroy(&v)
	}
	vs := Array.read(&values)
	for &v in vs { Array.push_back(&out, godot.variant(Array.bsearch(&a, v, before))) }
	Array.sort(&a)
	for &v in vs { Array.push_back(&out, godot.variant(Array.bsearch(&a, v, before))) }
	return out
}

// Array.hash, get_typed_class_name, get_typed_script, duplicate_deep with mode 0 and `deep_mode`, and then
// make_read_only of `a` and its is_read_only, all from the bindings, in that order. test.gd runs
// the same through the engine.
bag_replaced_array_traits :: proc(self: ^Bag, a: godot.Array, deep_mode: i64) -> godot.Array {
	a := a
	out := Array.new()
	Array.push_back(&out, godot.variant(Array.hash(&a)))
	name := Array.get_typed_class_name(&a)
	v := godot.variant(name)
	Array.push_back(&out, v)
	gde.variant_destroy(&v)
	godot.destroy[.STRING_NAME](&name)
	script := Array.get_typed_script(&a)
	Array.push_back(&out, script)
	gde.variant_destroy(&script)
	for mode in ([2]i64{0, deep_mode}) {
		d := Array.duplicate_deep(&a, mode)
		dv := godot.variant(d)
		Array.push_back(&out, dv)
		gde.variant_destroy(&dv)
		godot.destroy[.ARRAY](&d)
	}
	Array.make_read_only(&a)
	Array.push_back(&out, godot.variant(Array.is_read_only(&a)))
	return out
}

// Dictionary.hash, get_typed_key_class_name, get_typed_value_class_name, get_typed_key_script and
// get_typed_value_script of `d`, then make_read_only and is_read_only, through the bindings, which
// answer each in place where godot/dictionary.odin can. test.gd compares them with the engine's.
bag_replaced_dict_traits :: proc(self: ^Bag, d: godot.Dictionary) -> godot.Array {
	d := d
	out := Array.new()
	Array.push_back(&out, godot.variant(Dictionary.hash(&d)))
	names := [2]godot.StringName{Dictionary.get_typed_key_class_name(&d), Dictionary.get_typed_value_class_name(&d)}
	for &name in names {
		v := godot.variant(name)
		Array.push_back(&out, v)
		gde.variant_destroy(&v)
		godot.destroy[.STRING_NAME](&name)
	}
	scripts := [2]godot.Variant{Dictionary.get_typed_key_script(&d), Dictionary.get_typed_value_script(&d)}
	for &script in scripts {
		Array.push_back(&out, script)
		gde.variant_destroy(&script)
	}
	Dictionary.make_read_only(&d)
	Array.push_back(&out, godot.variant(Dictionary.is_read_only(&d)))
	return out
}

// The capacity of the storage of the Array or packed array `v` holds, in elements, as CowData
// keeps it in the storage's header, or of the HashMap of the Dictionary it holds, in slots: 0 for
// none, -1 for a Variant of another type. test.gd compares
// it after the same edits from the engine and from the bindings, which must grow and shrink the
// storage as CowData does.
bag_storage_capacity :: proc(self: ^Bag, v: godot.Variant) -> i64 {
	v := v
	#partial switch godot.variant_tag(&v) {
	case .ARRAY:
		a := godot.from_variant(godot.Array, &v)
		return Array.stored_capacity(&a)
	case .DICTIONARY:
		d := godot.from_variant(godot.Dictionary, &v)
		return Dictionary.stored_capacity(&d)
	case .PACKED_BYTE_ARRAY: return held_capacity(godot.PackedByteArray, &v)
	case .PACKED_INT32_ARRAY: return held_capacity(godot.PackedInt32Array, &v)
	case .PACKED_INT64_ARRAY: return held_capacity(godot.PackedInt64Array, &v)
	case .PACKED_FLOAT32_ARRAY: return held_capacity(godot.PackedFloat32Array, &v)
	case .PACKED_FLOAT64_ARRAY: return held_capacity(godot.PackedFloat64Array, &v)
	case .PACKED_STRING_ARRAY: return held_capacity(godot.PackedStringArray, &v)
	case .PACKED_VECTOR2_ARRAY: return held_capacity(godot.PackedVector2Array, &v)
	case .PACKED_VECTOR3_ARRAY: return held_capacity(godot.PackedVector3Array, &v)
	case .PACKED_COLOR_ARRAY: return held_capacity(godot.PackedColorArray, &v)
	case .PACKED_VECTOR4_ARRAY: return held_capacity(godot.PackedVector4Array, &v)
	}
	return -1
}

// Whether every copy the bindings make of the packed array `v` holds holds one reference of its
// own on the storage, as Vector's copy constructor does: the generated default constructor makes no
// storage, and the generated copy constructor and the `copy_from` table each add one reference to
// the 64-bit count at the start of the storage, hold the same storage with an empty write proxy, and
// give the reference back when destroyed, by the generated destructor and the `destroy` table. An
// empty array's copies hold no storage. For a String array, storage of its own that the generated
// destructor frees gives up the reference it held on each String. False for a Variant of another
// type.
bag_packed_copies_counted :: proc(self: ^Bag, v: godot.Variant) -> bool {
	v := v
	#partial switch godot.variant_tag(&v) {
	case .PACKED_BYTE_ARRAY: return held_copies_counted(godot.PackedByteArray, &v, godot.packed_byte_array_new, godot.packed_byte_array_new_from_packed_byte_array, godot.packed_byte_array_destroy)
	case .PACKED_INT32_ARRAY: return held_copies_counted(godot.PackedInt32Array, &v, godot.packed_int32_array_new, godot.packed_int32_array_new_from_packed_int32_array, godot.packed_int32_array_destroy)
	case .PACKED_INT64_ARRAY: return held_copies_counted(godot.PackedInt64Array, &v, godot.packed_int64_array_new, godot.packed_int64_array_new_from_packed_int64_array, godot.packed_int64_array_destroy)
	case .PACKED_FLOAT32_ARRAY: return held_copies_counted(godot.PackedFloat32Array, &v, godot.packed_float32_array_new, godot.packed_float32_array_new_from_packed_float32_array, godot.packed_float32_array_destroy)
	case .PACKED_FLOAT64_ARRAY: return held_copies_counted(godot.PackedFloat64Array, &v, godot.packed_float64_array_new, godot.packed_float64_array_new_from_packed_float64_array, godot.packed_float64_array_destroy)
	case .PACKED_STRING_ARRAY:
		x := godot.from_variant(godot.PackedStringArray, &v)
		return held_copies_counted(godot.PackedStringArray, &v, godot.packed_string_array_new, godot.packed_string_array_new_from_packed_string_array, godot.packed_string_array_destroy) &&
			strings_released(&x)
	case .PACKED_VECTOR2_ARRAY: return held_copies_counted(godot.PackedVector2Array, &v, godot.packed_vector2_array_new, godot.packed_vector2_array_new_from_packed_vector2_array, godot.packed_vector2_array_destroy)
	case .PACKED_VECTOR3_ARRAY: return held_copies_counted(godot.PackedVector3Array, &v, godot.packed_vector3_array_new, godot.packed_vector3_array_new_from_packed_vector3_array, godot.packed_vector3_array_destroy)
	case .PACKED_COLOR_ARRAY: return held_copies_counted(godot.PackedColorArray, &v, godot.packed_color_array_new, godot.packed_color_array_new_from_packed_color_array, godot.packed_color_array_destroy)
	case .PACKED_VECTOR4_ARRAY: return held_copies_counted(godot.PackedVector4Array, &v, godot.packed_vector4_array_new, godot.packed_vector4_array_new_from_packed_vector4_array, godot.packed_vector4_array_destroy)
	}
	return false
}

// The generated constructor of the packed array of Variant type `type` from the Array `a`, which
// godot/packed.odin answers when it converts each element itself; nil for another type. test.gd
// checks it against the engine's.
bag_replaced_packed_from_array :: proc(self: ^Bag, type: i64, a: godot.Array) -> godot.Variant {
	#partial switch gde.VariantType(type) {
	case .PACKED_BYTE_ARRAY: return held_from_array(godot.PackedByteArray, a, godot.packed_byte_array_new_from_array, godot.packed_byte_array_destroy)
	case .PACKED_INT32_ARRAY: return held_from_array(godot.PackedInt32Array, a, godot.packed_int32_array_new_from_array, godot.packed_int32_array_destroy)
	case .PACKED_INT64_ARRAY: return held_from_array(godot.PackedInt64Array, a, godot.packed_int64_array_new_from_array, godot.packed_int64_array_destroy)
	case .PACKED_FLOAT32_ARRAY: return held_from_array(godot.PackedFloat32Array, a, godot.packed_float32_array_new_from_array, godot.packed_float32_array_destroy)
	case .PACKED_FLOAT64_ARRAY: return held_from_array(godot.PackedFloat64Array, a, godot.packed_float64_array_new_from_array, godot.packed_float64_array_destroy)
	case .PACKED_STRING_ARRAY: return held_from_array(godot.PackedStringArray, a, godot.packed_string_array_new_from_array, godot.packed_string_array_destroy)
	case .PACKED_VECTOR2_ARRAY: return held_from_array(godot.PackedVector2Array, a, godot.packed_vector2_array_new_from_array, godot.packed_vector2_array_destroy)
	case .PACKED_VECTOR3_ARRAY: return held_from_array(godot.PackedVector3Array, a, godot.packed_vector3_array_new_from_array, godot.packed_vector3_array_destroy)
	case .PACKED_COLOR_ARRAY: return held_from_array(godot.PackedColorArray, a, godot.packed_color_array_new_from_array, godot.packed_color_array_destroy)
	case .PACKED_VECTOR4_ARRAY: return held_from_array(godot.PackedVector4Array, a, godot.packed_vector4_array_new_from_array, godot.packed_vector4_array_destroy)
	}
	return {}
}

// `bag_replaced_packed_from_array` for the packed array of type `A`.
held_from_array :: proc($A: typeid, a: godot.Array, from: proc "contextless" (godot.Array) -> A, free: proc "contextless" (^A)) -> godot.Variant {
	x := from(a)
	out := godot.variant(x)
	free(&x)
	return out
}

// Whether the copies of Array `a` that the generated copy constructor and the `copy_from` table
// make share its ArrayPrivate with one more reference each, and give it back when destroyed, by the
// generated destructor and the `destroy` table. Then whether a deep duplicate the Bag alone holds,
// one plain and one made read-only, each destroyed by both destructors in turn, gives back the
// reference it held on the class name of a typed `a`; test.gd checks the one each held on the
// elements.
bag_array_copies_counted :: proc(self: ^Bag, a: godot.Array) -> bool {
	a := a
	private :: proc(a: ^godot.Array) -> uintptr { return uintptr((^rawptr)(a)^) }
	count :: proc(a: ^godot.Array) -> u32 { return (^u32)(private(a))^ }
	// The class name's reference count, 0 for an Array typed to no class.
	name_count :: proc(a: ^godot.Array) -> u32 {
		// The class name sits 8 bytes into the ContainerTypeValidate, at byte 32 of the ArrayPrivate.
		n := (^rawptr)(private(a) + 40)^
		return 0 if n == nil else (^u32)(n)^
	}
	n := count(&a)
	b := Array.new(a)
	c: godot.Array
	args := [1]gde.ConstTypePtr{&a}
	godot.copy_from[.ARRAY](&c, &args[0])
	ok := private(&b) == private(&a) && private(&c) == private(&a) && count(&a) == n + 2
	Array.destroy(&b)
	ok = ok && private(&b) == 0 && count(&a) == n + 1
	godot.destroy[.ARRAY](&c)
	ok = ok && count(&a) == n
	names := name_count(&a)
	for k in 0 ..< 4 {
		d := Array.duplicate(&a, true)
		if k >= 2 { Array.make_read_only(&d) }
		ok = ok && count(&d) == 1 && (names == 0 || name_count(&a) == names + 1)
		if k % 2 == 0 { Array.destroy(&d) } else { godot.destroy[.ARRAY](&d) }
		ok = ok && name_count(&a) == names
	}
	return ok
}

// Whether the copies of Dictionary `d` that the generated copy constructor and the `copy_from`
// table make share its DictionaryPrivate with one more reference each, and give it back when
// destroyed, by the generated destructor and the `destroy` table. Then whether a deep duplicate the
// Bag alone holds, two plain and two made read-only, each destroyed by one destructor or the other,
// gives back the reference it held on the class names of a typed `d`; test.gd checks the ones each
// held on the entries.
bag_dict_copies_counted :: proc(self: ^Bag, d: godot.Dictionary) -> bool {
	d := d
	private :: proc(d: ^godot.Dictionary) -> uintptr { return uintptr((^rawptr)(d)^) }
	count :: proc(d: ^godot.Dictionary) -> u32 { return (^u32)(private(d))^ }
	// The reference count of the class name `at` bytes into the DictionaryPrivate, 0 for no class.
	name_count :: proc(d: ^godot.Dictionary, at: uintptr) -> u32 {
		n := (^rawptr)(private(d) + at)^
		return 0 if n == nil else (^u32)(n)^
	}
	// The key type's class name sits 8 bytes into its ContainerTypeValidate, at byte 56 of the
	// DictionaryPrivate, and the value type's 8 bytes into the next. A ContainerTypeValidate is 32
	// bytes before Godot 4.9, which dropped its `where`, and 24 bytes from 4.9 on.
	KEY_NAME :: 64
	v: gde.GodotVersion2
	gde.get_godot_version2(&v)
	VALUE_NAME := KEY_NAME + (uintptr(32) if v.major == 4 && v.minor < 9 else 24)
	n := count(&d)
	b := Dictionary.new(d)
	c: godot.Dictionary
	args := [1]gde.ConstTypePtr{&d}
	godot.copy_from[.DICTIONARY](&c, &args[0])
	ok := private(&b) == private(&d) && private(&c) == private(&d) && count(&d) == n + 2
	Dictionary.destroy(&b)
	ok = ok && private(&b) == 0 && count(&d) == n + 1
	godot.destroy[.DICTIONARY](&c)
	ok = ok && count(&d) == n
	keys, values := name_count(&d, KEY_NAME), name_count(&d, VALUE_NAME)
	// Key and value typed to one class share one StringName, which a duplicate holds twice.
	shared := u32(2) if (^rawptr)(private(&d) + KEY_NAME)^ == (^rawptr)(private(&d) + VALUE_NAME)^ else 1
	for k in 0 ..< 4 {
		e := Dictionary.duplicate(&d, true)
		if k >= 2 { Dictionary.make_read_only(&e) }
		ok = ok && count(&e) == 1 && (keys == 0 || name_count(&d, KEY_NAME) == keys + shared) && (values == 0 || name_count(&d, VALUE_NAME) == values + shared)
		if k % 2 == 0 { Dictionary.destroy(&e) } else { godot.destroy[.DICTIONARY](&e) }
		ok = ok && name_count(&d, KEY_NAME) == keys && name_count(&d, VALUE_NAME) == values
	}
	return ok
}

// A new empty Dictionary from the generated default constructor, or from the `make_empty` table
// when `via_table`, as a Variant.
bag_replaced_dict_new :: proc(self: ^Bag, via_table: bool) -> godot.Variant {
	d: godot.Dictionary
	if via_table {
		godot.make_empty[.DICTIONARY](&d, nil)
	} else {
		d = Dictionary.new()
	}
	out := godot.variant(d)
	Dictionary.destroy(&d)
	return out
}

// The generated Array constructor from the packed array `p` holds, which godot/array.odin
// answers in place; nil for another type. test.gd checks it against the engine's.
bag_replaced_array_from_packed :: proc(self: ^Bag, p: godot.Variant) -> godot.Variant {
	p := p
	#partial switch godot.variant_tag(&p) {
	case .PACKED_BYTE_ARRAY: return held_array_from(godot.PackedByteArray, &p, godot.array_new_from_packed_byte_array)
	case .PACKED_INT32_ARRAY: return held_array_from(godot.PackedInt32Array, &p, godot.array_new_from_packed_int32_array)
	case .PACKED_INT64_ARRAY: return held_array_from(godot.PackedInt64Array, &p, godot.array_new_from_packed_int64_array)
	case .PACKED_FLOAT32_ARRAY: return held_array_from(godot.PackedFloat32Array, &p, godot.array_new_from_packed_float32_array)
	case .PACKED_FLOAT64_ARRAY: return held_array_from(godot.PackedFloat64Array, &p, godot.array_new_from_packed_float64_array)
	case .PACKED_STRING_ARRAY: return held_array_from(godot.PackedStringArray, &p, godot.array_new_from_packed_string_array)
	case .PACKED_VECTOR2_ARRAY: return held_array_from(godot.PackedVector2Array, &p, godot.array_new_from_packed_vector2_array)
	case .PACKED_VECTOR3_ARRAY: return held_array_from(godot.PackedVector3Array, &p, godot.array_new_from_packed_vector3_array)
	case .PACKED_COLOR_ARRAY: return held_array_from(godot.PackedColorArray, &p, godot.array_new_from_packed_color_array)
	case .PACKED_VECTOR4_ARRAY: return held_array_from(godot.PackedVector4Array, &p, godot.array_new_from_packed_vector4_array)
	}
	return {}
}

// A new empty Array from the generated default constructor, or from the `make_empty` table when
// `via_table`, as a Variant.
// The generated typed Array constructor of `base`, which godot/array.odin answers in place for a
// builtin type with no class name or script. test.gd checks it against the engine's.
bag_replaced_array_typed :: proc(self: ^Bag, base: godot.Array, type: i64, class_name: godot.StringName, script: godot.Variant) -> godot.Variant {
	a := Array.new(base, type, class_name, script)
	out := godot.variant(a)
	Array.destroy(&a)
	return out
}

// The generated typed Dictionary constructor of `base`, which godot/dictionary.odin answers in
// place for builtin key and value types with no class names or scripts. test.gd checks it against
// the engine's.
bag_replaced_dict_typed :: proc(self: ^Bag, base: godot.Dictionary, key_type: i64, key_class_name: godot.StringName, key_script: godot.Variant, value_type: i64, value_class_name: godot.StringName, value_script: godot.Variant) -> godot.Variant {
	d := Dictionary.new(base, key_type, key_class_name, key_script, value_type, value_class_name, value_script)
	out := godot.variant(d)
	Dictionary.destroy(&d)
	return out
}

bag_replaced_array_new :: proc(self: ^Bag, via_table: bool) -> godot.Variant {
	a: godot.Array
	if via_table {
		godot.make_empty[.ARRAY](&a, nil)
	} else {
		a = Array.new()
	}
	out := godot.variant(a)
	Array.destroy(&a)
	return out
}

// `bag_replaced_array_from_packed` for the packed array of type `A` that `v` holds, which
// `from_variant` aliases with no new reference.
held_array_from :: proc($A: typeid, v: ^godot.Variant, from: proc "contextless" (A) -> godot.Array) -> godot.Variant {
	a := from(godot.from_variant(A, v))
	out := godot.variant(a)
	Array.destroy(&a)
	return out
}

// `bag_packed_copies_counted` for the packed array of type `A` that `v` holds, which `from_variant`
// aliases with no new reference.
held_copies_counted :: proc($A: typeid, v: ^godot.Variant, make: proc "contextless" () -> A, copy: proc "contextless" (A) -> A, free: proc "contextless" (^A)) -> bool {
	words :: proc(a: ^A) -> ^[2]rawptr { return (^[2]rawptr)(a) }
	count_of :: proc(data: rawptr) -> i64 { return 0 if data == nil else (^i64)(uintptr(data) - 32)^ }
	type := godot.variant_type(A)
	e := make()
	ok := words(&e)^ == {}
	free(&e)
	x := godot.from_variant(A, v)
	data := words(&x)[1]
	held := count_of(data)
	c := copy(x)
	t: A
	args := [1]gde.ConstTypePtr{&x}
	godot.copy_from[type](&t, &args[0])
	ok = ok && words(&c)^ == {nil, data} && words(&t)^ == {nil, data} && (data == nil || count_of(data) == held + 2)
	free(&c)
	ok = ok && words(&c)[1] == nil && (data == nil || count_of(data) == held + 1)
	godot.destroy[type](&t)
	return ok && (data == nil || count_of(data) == held)
}

// Whether a String array of storage its own, holding each of the Strings in `x`, gives up one
// reference on each when the generated destructor frees it.
strings_released :: proc(x: ^godot.PackedStringArray) -> bool {
	count_of :: proc(s: ^godot.String) -> i64 { p := (^rawptr)(s)^; return 0 if p == nil else (^i64)(uintptr(p) - 32)^ }
	texts := godot.packed_read_string(x)
	held := make([]i64, len(texts))
	defer delete(held)
	for &t, k in texts { held[k] = count_of(&t) }
	own := PackedStringArray.new()
	for &t in texts { PackedStringArray.push_back(&own, t) }
	ok := true
	for &t, k in texts { ok = ok && (count_of(&t) == held[k] + 1 || held[k] == 0) }
	PackedStringArray.destroy(&own)
	for &t, k in texts { ok = ok && count_of(&t) == held[k] }
	return ok
}

// The generated `duplicate` of the packed array `v` holds, which godot/packed.odin answers by
// sharing its storage; nil for a Variant of another type. test.gd checks it against the engine's.
bag_replaced_packed_duplicate :: proc(self: ^Bag, v: godot.Variant) -> godot.Variant {
	v := v
	#partial switch godot.variant_tag(&v) {
	case .PACKED_BYTE_ARRAY: return held_duplicate(godot.PackedByteArray, &v, godot.packed_byte_array_duplicate, godot.packed_byte_array_destroy)
	case .PACKED_INT32_ARRAY: return held_duplicate(godot.PackedInt32Array, &v, godot.packed_int32_array_duplicate, godot.packed_int32_array_destroy)
	case .PACKED_INT64_ARRAY: return held_duplicate(godot.PackedInt64Array, &v, godot.packed_int64_array_duplicate, godot.packed_int64_array_destroy)
	case .PACKED_FLOAT32_ARRAY: return held_duplicate(godot.PackedFloat32Array, &v, godot.packed_float32_array_duplicate, godot.packed_float32_array_destroy)
	case .PACKED_FLOAT64_ARRAY: return held_duplicate(godot.PackedFloat64Array, &v, godot.packed_float64_array_duplicate, godot.packed_float64_array_destroy)
	case .PACKED_STRING_ARRAY: return held_duplicate(godot.PackedStringArray, &v, godot.packed_string_array_duplicate, godot.packed_string_array_destroy)
	case .PACKED_VECTOR2_ARRAY: return held_duplicate(godot.PackedVector2Array, &v, godot.packed_vector2_array_duplicate, godot.packed_vector2_array_destroy)
	case .PACKED_VECTOR3_ARRAY: return held_duplicate(godot.PackedVector3Array, &v, godot.packed_vector3_array_duplicate, godot.packed_vector3_array_destroy)
	case .PACKED_COLOR_ARRAY: return held_duplicate(godot.PackedColorArray, &v, godot.packed_color_array_duplicate, godot.packed_color_array_destroy)
	case .PACKED_VECTOR4_ARRAY: return held_duplicate(godot.PackedVector4Array, &v, godot.packed_vector4_array_duplicate, godot.packed_vector4_array_destroy)
	}
	return {}
}

// `dup` of the packed array of type `A` that `v` holds, as a new Variant.
held_duplicate :: proc($A: typeid, v: ^godot.Variant, dup: proc "contextless" (^A) -> A, free: proc "contextless" (^A)) -> godot.Variant {
	x := godot.from_variant(A, v)
	d := dup(&x)
	out := godot.variant(d)
	free(&d)
	return out
}

// The capacity of the packed array of type `A` that `v` holds. `from_variant`
// aliases the storage with no new reference, so nothing is destroyed.
held_capacity :: proc($A: typeid, v: ^godot.Variant) -> i64 {
	x := godot.from_variant(A, v)
	return godot.packed_stored_capacity(&x)
}

// Appends to `out` a copy of the array `a` holds after `set` of the value `v` holds at `index` and
// then at `other`.
put_packed_set :: proc(out: ^godot.Array, $A, $V: typeid, a, v: ^godot.Variant, index, other: i64,
	dup: proc "contextless" (A) -> A, set: proc "contextless" (^A, i64, V), free: proc "contextless" (^A)) {
	// from_variant reads the payloads as given: a Variant of another type is skipped.
	if !godot.converts(godot.variant_tag(a), godot.variant_type(A)) || !godot.converts(godot.variant_tag(v), godot.variant_type(V)) { return }
	x := dup(godot.from_variant(A, a))
	y := godot.from_variant(V, v)
	set(&x, index, y)
	set(&x, other, y)
	held := godot.variant(x)
	Array.push_back(out, held)
	gde.variant_destroy(&held)
	free(&x)
}

// Appends the eight reads of `bag_replaced_packed` on the array `a` holds, with the value `v` holds.
// A String from `get` goes in by its hash, a Color by its components.
put_packed_reads :: proc(o: ^Basis_Results, $A, $V: typeid, a, v: ^godot.Variant, index, from: i64, before: bool,
	size: proc "contextless" (^A) -> i64, empty: proc "contextless" (^A) -> bool, get: proc "contextless" (^A, i64) -> $G,
	has: proc "contextless" (^A, V) -> bool, find, rfind: proc "contextless" (^A, V, i64) -> i64,
	count: proc "contextless" (^A, V) -> i64, bsearch: proc "contextless" (^A, V, bool) -> i64) {
	// from_variant reads the payloads as given: a Variant of another type is skipped.
	if !godot.converts(godot.variant_tag(a), godot.variant_type(A)) || !godot.converts(godot.variant_tag(v), godot.variant_type(V)) { return }
	x, y := godot.from_variant(A, a), godot.from_variant(V, v)
	put_basis_result(o, size(&x))
	put_basis_result(o, empty(&x))
	g := get(&x, index)
	when G == godot.String {
		put_basis_result(o, String.hash(&g))
		godot.destroy[.STRING](&g)
	} else when G == godot.Color {
		put_basis_result(o, Vector4.Vector4(g))
	} else {
		put_basis_result(o, g)
	}
	put_basis_result(o, has(&x, y))
	put_basis_result(o, find(&x, y, from))
	put_basis_result(o, rfind(&x, y, from))
	put_basis_result(o, count(&x, y))
	put_basis_result(o, bsearch(&x, y, before))
}

// The Color String procs and from_ok_hsl, then the RID procs, in the order _color_text_results
// in test.gd calls the engine's: a String by its length and then its characters.
bag_replaced_color_texts :: proc(self: ^Bag, a: godot.Color, s: godot.String, d: godot.Color, x, h, sat, l: f64, r: godot.RID) -> godot.PackedInt64Array {
	o: Color_Results
	a, r := a, r
	for alpha in ([2]bool{false, true}) {
		t := Color.to_html(&a, alpha)
		defer godot.destroy[.STRING](&t)
		chars := String.read(&t)
		put_color_result(&o, len(chars))
		for c in chars { put_color_result(&o, c) }
	}
	put_color_result(&o, Color.html(s))
	put_color_result(&o, Color.html_is_valid(s))
	put_color_result(&o, Color.from_string(s, d))
	put_color_result(&o, Color.new(s))
	put_color_result(&o, Color.new(s, x))
	put_color_result(&o, Color.from_ok_hsl(h, sat, l, x))
	put_color_result(&o, RID.is_valid(&r))
	put_color_result(&o, RID.get_id(&r))
	empty, copied := RID.new(), RID.new(r)
	put_color_result(&o, RID.is_valid(&empty))
	put_color_result(&o, RID.get_id(&empty))
	put_color_result(&o, RID.get_id(&copied))
	return godot.packed_of_int64(o.v[:o.n])
}

// Integers gathered for bag_replaced_bases and the transform bags, in call order.
Basis_Results :: struct {
	v: [512]i64,
	n: int,
}

// Appends `v` to `o` as integers: floats by their bits with NaNs made one quiet NaN, a Basis by
// its columns (the axes GDScript indexes), a transform by its basis columns and then its origin,
// a Projection by its columns, a vector or quaternion by component, an AABB or Rect2 or Rect2i by position and then size, a Plane by its normal and then its distance as a double.
put_basis_result :: proc(o: ^Basis_Results, v: $T) {
	when T == godot.Basis {
		for c in 0 ..< 3 { put_basis_result(o, godot.Vector3{v.x[c], v.y[c], v.z[c]}) }
	} else when T == godot.Transform3D {
		put_basis_result(o, v.basis)
		put_basis_result(o, v.origin)
	} else when T == godot.Transform2D {
		for e in ([3]godot.Vector2{v.x, v.y, v.origin}) { put_basis_result(o, e) }
	} else when T == godot.AABB || T == godot.Rect2 || T == godot.Rect2i {
		put_basis_result(o, v.position)
		put_basis_result(o, v.size)
	} else when T == godot.Plane {
		put_basis_result(o, v.normal)
		put_basis_result(o, f64(v.d))
	} else when T == godot.Variant {
		// An intersection result: its type tag, then the Vector3 it holds, if any.
		v := v
		put_basis_result(o, i64(godot.variant_tag(&v)))
		if godot.variant_tag(&v) == .VECTOR3 { put_basis_result(o, (^godot.Vector3)(&v._opaque[1])^) }
	} else when T == godot.Projection {
		for e in ([4]godot.Vector4{v.x, v.y, v.z, v.w}) { put_basis_result(o, e) }
	} else when T == godot.Vector2 || T == godot.Vector3 || T == godot.Vector4 || T == godot.Vector2i {
		for e in v { put_basis_result(o, e) }
	} else when T == godot.Quaternion {
		for e in ([4]f32{v.x, v.y, v.z, v.w}) { put_basis_result(o, e) }
	} else when T == f32 {
		put_basis_result(o, i64(0x7fc00000) if v != v else i64(transmute(u32)v))
	} else when T == f64 {
		put_basis_result(o, i64(0x7ff8000000000000) if v != v else transmute(i64)v)
	} else when T == i32 {
		put_basis_result(o, i64(v))
	} else when T == bool {
		put_basis_result(o, i64(1 if v else 0))
	} else {
		o.v[o.n] = v
		o.n += 1
	}
}

// The Basis procs that replace engine methods (godot/basis.odin) on `a` and `b`, with `v` and `w`
// the vector arguments, `x` the angle or weight and `n` the Euler order. test.gd's
// _basis_results calls the engine's own methods in the same order.
bag_replaced_bases :: proc(self: ^Bag, a, b: godot.Basis, v, w: godot.Vector3, x: f64, n: i64) -> godot.PackedInt64Array {
	o: Basis_Results
	a := a
	put_basis_result(&o, Basis.new())
	put_basis_result(&o, Basis.new(a))
	put_basis_result(&o, Basis.new(godot.Quaternion{v.x, v.y, v.z, f32(x)}))
	put_basis_result(&o, Basis.new(v, x))
	put_basis_result(&o, Basis.new(w, v, w))
	put_basis_result(&o, Basis.inverse(&a))
	put_basis_result(&o, Basis.transposed(&a))
	put_basis_result(&o, Basis.orthonormalized(&a))
	put_basis_result(&o, Basis.determinant(&a))
	put_basis_result(&o, Basis.rotated(&a, v, x))
	put_basis_result(&o, Basis.scaled(&a, v))
	put_basis_result(&o, Basis.scaled_local(&a, v))
	put_basis_result(&o, Basis.get_scale(&a))
	put_basis_result(&o, Basis.get_euler(&a, n))
	for k in i64(0) ..< 6 { put_basis_result(&o, Basis.get_euler(&a, k)) }
	put_basis_result(&o, Basis.tdotx(&a, v))
	put_basis_result(&o, Basis.tdoty(&a, v))
	put_basis_result(&o, Basis.tdotz(&a, v))
	put_basis_result(&o, Basis.slerp(&a, b, x))
	put_basis_result(&o, Basis.is_conformal(&a))
	put_basis_result(&o, Basis.is_equal_approx(&a, b))
	put_basis_result(&o, Basis.is_finite(&a))
	put_basis_result(&o, Basis.is_orthonormal(&a))
	put_basis_result(&o, Basis.get_rotation_quaternion(&a))
	put_basis_result(&o, Basis.looking_at(v, w, false))
	put_basis_result(&o, Basis.looking_at(v, w, true))
	put_basis_result(&o, Basis.from_scale(v))
	put_basis_result(&o, Basis.from_euler(v, n))
	for k in i64(0) ..< 6 { put_basis_result(&o, Basis.from_euler(v, k)) }
	return godot.packed_of_int64(o.v[:o.n])
}

// The Transform2D procs that replace engine methods (godot/transform.odin) on `a` and `b`, with
// `p` and `q` the vector arguments, `x` the angle or weight and `y` the skew. test.gd's
// _transform2d_results calls the engine's own methods in the same order.
bag_replaced_transforms2d :: proc(self: ^Bag, a, b: godot.Transform2D, p, q: godot.Vector2, x, y: f64) -> godot.PackedInt64Array {
	o: Basis_Results
	a := a
	put_basis_result(&o, Transform2D.new())
	put_basis_result(&o, Transform2D.new(a))
	put_basis_result(&o, Transform2D.new(x, p))
	put_basis_result(&o, Transform2D.new(x, p, y, q))
	put_basis_result(&o, Transform2D.new(p, q, p))
	put_basis_result(&o, Transform2D.inverse(&a))
	put_basis_result(&o, Transform2D.affine_inverse(&a))
	put_basis_result(&o, Transform2D.get_rotation(&a))
	put_basis_result(&o, Transform2D.get_origin(&a))
	put_basis_result(&o, Transform2D.get_scale(&a))
	put_basis_result(&o, Transform2D.get_skew(&a))
	put_basis_result(&o, Transform2D.orthonormalized(&a))
	put_basis_result(&o, Transform2D.rotated(&a, x))
	put_basis_result(&o, Transform2D.rotated_local(&a, x))
	put_basis_result(&o, Transform2D.scaled(&a, p))
	put_basis_result(&o, Transform2D.scaled_local(&a, p))
	put_basis_result(&o, Transform2D.translated(&a, p))
	put_basis_result(&o, Transform2D.translated_local(&a, p))
	put_basis_result(&o, Transform2D.determinant(&a))
	put_basis_result(&o, Transform2D.basis_xform(&a, p))
	put_basis_result(&o, Transform2D.basis_xform_inv(&a, p))
	put_basis_result(&o, Transform2D.interpolate_with(&a, b, x))
	put_basis_result(&o, Transform2D.is_conformal(&a))
	put_basis_result(&o, Transform2D.is_equal_approx(&a, b))
	put_basis_result(&o, Transform2D.is_finite(&a))
	put_basis_result(&o, Transform2D.looking_at(&a, p))
	return godot.packed_of_int64(o.v[:o.n])
}

// The Transform3D procs that replace engine methods (godot/transform.odin) on `a` and `b`, with
// `v` and `w` the vector arguments, `m` the projection and `x` the angle or weight. test.gd's
// _transform3d_results calls the engine's own methods in the same order.
bag_replaced_transforms3d :: proc(self: ^Bag, a, b: godot.Transform3D, v, w: godot.Vector3, m: godot.Projection, x: f64) -> godot.PackedInt64Array {
	o: Basis_Results
	a := a
	put_basis_result(&o, Transform3D.new())
	put_basis_result(&o, Transform3D.new(a))
	put_basis_result(&o, Transform3D.new(b.basis, v))
	put_basis_result(&o, Transform3D.new(v, w, a.origin, b.origin))
	put_basis_result(&o, Transform3D.new(m))
	put_basis_result(&o, Transform3D.inverse(&a))
	put_basis_result(&o, Transform3D.affine_inverse(&a))
	put_basis_result(&o, Transform3D.orthonormalized(&a))
	put_basis_result(&o, Transform3D.rotated(&a, v, x))
	put_basis_result(&o, Transform3D.rotated_local(&a, v, x))
	put_basis_result(&o, Transform3D.scaled(&a, v))
	put_basis_result(&o, Transform3D.scaled_local(&a, v))
	put_basis_result(&o, Transform3D.translated(&a, v))
	put_basis_result(&o, Transform3D.translated_local(&a, v))
	put_basis_result(&o, Transform3D.looking_at(&a, v, w, false))
	put_basis_result(&o, Transform3D.looking_at(&a, v, w, true))
	put_basis_result(&o, Transform3D.interpolate_with(&a, b, x))
	put_basis_result(&o, Transform3D.is_equal_approx(&a, b))
	put_basis_result(&o, Transform3D.is_finite(&a))
	return godot.packed_of_int64(o.v[:o.n])
}

// The Quaternion procs that replace engine methods (godot/quaternion.odin) on `a` and `b`, with
// `c` and `d` the cubic's pre and post quaternions, `m` the basis to convert, `v` and `w` the
// vector arguments (`w` also the cubic's three times), `x` the angle or weight and `n` the Euler
// order. test.gd's _quaternion_results calls the engine's own methods in the same order.
bag_replaced_quaternions :: proc(self: ^Bag, a, b, c, d: godot.Quaternion, m: godot.Basis, v, w: godot.Vector3, x: f64, n: i64) -> godot.PackedInt64Array {
	o: Basis_Results
	a := a
	put_basis_result(&o, Quaternion.new())
	put_basis_result(&o, Quaternion.new(a))
	put_basis_result(&o, Quaternion.new(m))
	put_basis_result(&o, Quaternion.new(v, x))
	put_basis_result(&o, Quaternion.new(v, w))
	put_basis_result(&o, Quaternion.new(x, f64(v.x), f64(v.y), f64(v.z)))
	put_basis_result(&o, Quaternion.length(&a))
	put_basis_result(&o, Quaternion.length_squared(&a))
	put_basis_result(&o, Quaternion.normalized(&a))
	put_basis_result(&o, Quaternion.is_normalized(&a))
	put_basis_result(&o, Quaternion.is_equal_approx(&a, b))
	put_basis_result(&o, Quaternion.is_finite(&a))
	put_basis_result(&o, Quaternion.inverse(&a))
	put_basis_result(&o, Quaternion.log(&a))
	put_basis_result(&o, Quaternion.exp(&a))
	put_basis_result(&o, Quaternion.angle_to(&a, b))
	put_basis_result(&o, Quaternion.dot(&a, b))
	put_basis_result(&o, Quaternion.slerp(&a, b, x))
	put_basis_result(&o, Quaternion.slerpni(&a, b, x))
	put_basis_result(&o, Quaternion.spherical_cubic_interpolate(&a, b, c, d, x))
	put_basis_result(&o, Quaternion.spherical_cubic_interpolate_in_time(&a, b, c, d, x, f64(w.x), f64(w.y), f64(w.z)))
	put_basis_result(&o, Quaternion.get_euler(&a, n))
	for k in i64(0) ..< 6 { put_basis_result(&o, Quaternion.get_euler(&a, k)) }
	put_basis_result(&o, Quaternion.from_euler(v))
	put_basis_result(&o, Quaternion.get_axis(&a))
	put_basis_result(&o, Quaternion.get_angle(&a))
	return godot.packed_of_int64(o.v[:o.n])
}

// `godot.mul` for every pair with a Transform2D, in the order of test.gd's _products_2d.
bag_products_2d :: proc(self: ^Bag, a, b: godot.Transform2D, v: godot.Vector2, r: godot.Rect2, ps: godot.PackedVector2Array, x: f64) -> godot.PackedInt64Array {
	o: Basis_Results
	put_basis_result(&o, godot.mul(a, b))
	put_basis_result(&o, godot.mul(a, v))
	put_basis_result(&o, godot.mul(a, r))
	put_basis_result(&o, godot.mul(a, x))
	put_basis_result(&o, godot.mul(v, a))
	put_basis_result(&o, godot.mul(r, a))
	for turned in ([2]godot.PackedVector2Array{godot.mul(a, ps), godot.mul(ps, a)}) {
		turned := turned
		defer godot.packed_vector2_array_destroy(&turned)
		for e in godot.packed_read(&turned) { put_basis_result(&o, e) }
	}
	return godot.packed_of_int64(o.v[:o.n])
}

// `godot.mul` for every pair with a Transform3D, in the order of test.gd's _products_3d.
bag_products_3d :: proc(self: ^Bag, a, b: godot.Transform3D, v: godot.Vector3, box: godot.AABB, plane: godot.Plane, ps: godot.PackedVector3Array, x: f64) -> godot.PackedInt64Array {
	o: Basis_Results
	put_basis_result(&o, godot.mul(a, b))
	put_basis_result(&o, godot.mul(a, v))
	put_basis_result(&o, godot.mul(a, box))
	put_basis_result(&o, godot.mul(a, plane))
	put_basis_result(&o, godot.mul(a, x))
	put_basis_result(&o, godot.mul(v, a))
	put_basis_result(&o, godot.mul(box, a))
	put_basis_result(&o, godot.mul(plane, a))
	for turned in ([2]godot.PackedVector3Array{godot.mul(a, ps), godot.mul(ps, a)}) {
		turned := turned
		defer godot.packed_vector3_array_destroy(&turned)
		for e in godot.packed_read(&turned) { put_basis_result(&o, e) }
	}
	return godot.packed_of_int64(o.v[:o.n])
}

// `godot.mul` for every pair with a Basis, Quaternion or Projection, in the order of test.gd's
// _products_turns.
bag_products_turns :: proc(self: ^Bag, a, b: godot.Basis, p, q: godot.Quaternion, m, n: godot.Projection, v: godot.Vector3, w: godot.Vector4, x: f64) -> godot.PackedInt64Array {
	o: Basis_Results
	put_basis_result(&o, godot.mul(a, b))
	put_basis_result(&o, godot.mul(a, v))
	put_basis_result(&o, godot.mul(a, x))
	put_basis_result(&o, godot.mul(v, a))
	put_basis_result(&o, godot.mul(p, q))
	put_basis_result(&o, godot.mul(p, v))
	put_basis_result(&o, godot.mul(p, x))
	put_basis_result(&o, godot.mul(x, p))
	put_basis_result(&o, godot.mul(v, p))
	put_basis_result(&o, godot.mul(m, n))
	put_basis_result(&o, godot.mul(m, w))
	put_basis_result(&o, godot.mul(w, m))
	return godot.packed_of_int64(o.v[:o.n])
}

// The Plane procs that replace engine methods (godot/plane.odin) on `a`, with `b` and `c` the
// other planes, `v`, `w` and `u` the vector arguments and `x` the distance or tolerance. test.gd's
// _plane_results calls the engine's own methods in the same order.
bag_replaced_planes :: proc(self: ^Bag, a, b, c: godot.Plane, v, w, u: godot.Vector3, x: f64) -> godot.PackedInt64Array {
	o: Basis_Results
	a := a
	put_basis_result(&o, Plane.new())
	put_basis_result(&o, Plane.new(a))
	put_basis_result(&o, Plane.new(v))
	put_basis_result(&o, Plane.new(v, x))
	put_basis_result(&o, Plane.new(v, w))
	put_basis_result(&o, Plane.new(v, w, u))
	put_basis_result(&o, Plane.new(x, f64(v.x), f64(v.y), f64(v.z)))
	put_basis_result(&o, Plane.normalized(&a))
	put_basis_result(&o, Plane.get_center(&a))
	put_basis_result(&o, Plane.is_equal_approx(&a, b))
	put_basis_result(&o, Plane.is_finite(&a))
	put_basis_result(&o, Plane.is_point_over(&a, v))
	put_basis_result(&o, Plane.distance_to(&a, v))
	put_basis_result(&o, Plane.has_point(&a, v, x))
	put_basis_result(&o, Plane.has_point(&a, v, 1e-05))
	put_basis_result(&o, Plane.project(&a, v))
	put_basis_result(&o, Plane.intersect_3(&a, b, c))
	put_basis_result(&o, Plane.intersects_ray(&a, v, w))
	put_basis_result(&o, Plane.intersects_segment(&a, v, w))
	return godot.packed_of_int64(o.v[:o.n])
}

// The AABB procs that replace engine methods (godot/aabb.odin) on `a` and `b`, with `p` the plane,
// `v` and `w` the vector arguments, `x` the growth and `n` the endpoint index. test.gd's
// _aabb_results calls the engine's own methods in the same order.
bag_replaced_aabbs :: proc(self: ^Bag, a, b: godot.AABB, p: godot.Plane, v, w: godot.Vector3, x: f64, n: i64) -> godot.PackedInt64Array {
	o: Basis_Results
	a := a
	put_basis_result(&o, AABB.new())
	put_basis_result(&o, AABB.new(a))
	put_basis_result(&o, AABB.new(v, w))
	put_basis_result(&o, AABB.abs(&a))
	put_basis_result(&o, AABB.get_center(&a))
	put_basis_result(&o, AABB.get_volume(&a))
	put_basis_result(&o, AABB.has_volume(&a))
	put_basis_result(&o, AABB.has_surface(&a))
	put_basis_result(&o, AABB.has_point(&a, v))
	put_basis_result(&o, AABB.is_equal_approx(&a, b))
	put_basis_result(&o, AABB.is_finite(&a))
	put_basis_result(&o, AABB.intersects(&a, b))
	put_basis_result(&o, AABB.encloses(&a, b))
	put_basis_result(&o, AABB.intersects_plane(&a, p))
	put_basis_result(&o, AABB.intersection(&a, b))
	put_basis_result(&o, AABB.merge(&a, b))
	put_basis_result(&o, AABB.expand(&a, v))
	put_basis_result(&o, AABB.grow(&a, x))
	put_basis_result(&o, AABB.get_support(&a, w))
	put_basis_result(&o, AABB.get_longest_axis(&a))
	put_basis_result(&o, AABB.get_longest_axis_index(&a))
	put_basis_result(&o, AABB.get_longest_axis_size(&a))
	put_basis_result(&o, AABB.get_shortest_axis(&a))
	put_basis_result(&o, AABB.get_shortest_axis_index(&a))
	put_basis_result(&o, AABB.get_shortest_axis_size(&a))
	put_basis_result(&o, AABB.get_endpoint(&a, n))
	put_basis_result(&o, AABB.intersects_segment(&a, v, w))
	put_basis_result(&o, AABB.intersects_ray(&a, v, w))
	return godot.packed_of_int64(o.v[:o.n])
}

// The Rect2 procs that replace engine methods (godot/rect2.odin) on `a` and `b`, with `c` the
// Rect2i to convert, `v` and `w` the vector arguments, `x` the growth and `n` the side. test.gd's
// _rect2_results calls the engine's own methods in the same order.
bag_replaced_rect2s :: proc(self: ^Bag, a, b: godot.Rect2, c: godot.Rect2i, v, w: godot.Vector2, x: f64, n: i64) -> godot.PackedInt64Array {
	o: Basis_Results
	a := a
	put_basis_result(&o, Rect2.new())
	put_basis_result(&o, Rect2.new(a))
	put_basis_result(&o, Rect2.new(c))
	put_basis_result(&o, Rect2.new(v, w))
	put_basis_result(&o, Rect2.new(x, f64(v.x), f64(w.y), -x))
	put_basis_result(&o, Rect2.get_center(&a))
	put_basis_result(&o, Rect2.get_area(&a))
	put_basis_result(&o, Rect2.has_area(&a))
	put_basis_result(&o, Rect2.has_point(&a, v))
	put_basis_result(&o, Rect2.is_equal_approx(&a, b))
	put_basis_result(&o, Rect2.is_finite(&a))
	put_basis_result(&o, Rect2.intersects(&a, b, false))
	put_basis_result(&o, Rect2.intersects(&a, b, true))
	put_basis_result(&o, Rect2.encloses(&a, b))
	put_basis_result(&o, Rect2.intersection(&a, b))
	put_basis_result(&o, Rect2.merge(&a, b))
	put_basis_result(&o, Rect2.expand(&a, v))
	put_basis_result(&o, Rect2.get_support(&a, w))
	put_basis_result(&o, Rect2.grow(&a, x))
	put_basis_result(&o, Rect2.grow_side(&a, n, x))
	put_basis_result(&o, Rect2.grow_individual(&a, x, f64(v.x), f64(w.y), -x))
	put_basis_result(&o, Rect2.abs(&a))
	put_basis_result(&o, Rect2i.new(a))
	return godot.packed_of_int64(o.v[:o.n])
}

// The Rect2i procs that replace engine methods (godot/rect2.odin) on `a` and `b`, with `v` and `w`
// the vector arguments, `n` the side and `m` the growth. test.gd's _rect2i_results calls the
// engine's own methods in the same order.
bag_replaced_rect2is :: proc(self: ^Bag, a, b: godot.Rect2i, v, w: godot.Vector2i, n, m: i64) -> godot.PackedInt64Array {
	o: Basis_Results
	a := a
	put_basis_result(&o, Rect2i.new())
	put_basis_result(&o, Rect2i.new(a))
	put_basis_result(&o, Rect2i.new(v, w))
	put_basis_result(&o, Rect2i.new(m, i64(v.x), i64(w.y), -m))
	put_basis_result(&o, Rect2i.get_center(&a))
	put_basis_result(&o, Rect2i.get_area(&a))
	put_basis_result(&o, Rect2i.has_area(&a))
	put_basis_result(&o, Rect2i.has_point(&a, v))
	put_basis_result(&o, Rect2i.intersects(&a, b))
	put_basis_result(&o, Rect2i.encloses(&a, b))
	put_basis_result(&o, Rect2i.intersection(&a, b))
	put_basis_result(&o, Rect2i.merge(&a, b))
	put_basis_result(&o, Rect2i.expand(&a, v))
	put_basis_result(&o, Rect2i.grow(&a, m))
	put_basis_result(&o, Rect2i.grow_side(&a, n, m))
	put_basis_result(&o, Rect2i.grow_individual(&a, m, i64(v.x), i64(w.y), -m))
	put_basis_result(&o, Rect2i.abs(&a))
	return godot.packed_of_int64(o.v[:o.n])
}

// Each Projection proc that replaces an engine method, in the order test.gd calls the engine's.
bag_replaced_projections :: proc(self: ^Bag, a: godot.Projection, t: godot.Transform3D, r: godot.Rect2, box: godot.AABB, w, q: godot.Vector2, x, y, z, u: f64, n, m: i64, flip: bool) -> godot.PackedInt64Array {
	o: Basis_Results
	a := a
	wx, wy, qx, qy := f64(w.x), f64(w.y), f64(q.x), f64(q.y)
	put_basis_result(&o, Projection.new())
	put_basis_result(&o, Projection.new(a))
	put_basis_result(&o, Projection.new(t))
	put_basis_result(&o, Projection.new(a.w, a.z, a.y, a.x))
	put_basis_result(&o, Projection.create_depth_correction(flip))
	put_basis_result(&o, Projection.create_light_atlas_rect(r))
	put_basis_result(&o, Projection.create_perspective(x, y, z, u, flip))
	put_basis_result(&o, Projection.create_perspective_hmd(x, y, z, u, flip, n, wx, wy))
	put_basis_result(&o, Projection.create_for_hmd(n, y, wx, qx, qy, x, z, u))
	put_basis_result(&o, Projection.create_orthogonal(wx, qx, wy, qy, z, u))
	put_basis_result(&o, Projection.create_orthogonal_aspect(x, y, z, u, flip))
	put_basis_result(&o, Projection.create_frustum(wx, qx, wy, qy, z, u))
	put_basis_result(&o, Projection.create_frustum_aspect(x, y, w, z, u, flip))
	put_basis_result(&o, Projection.create_fit_aabb(box))
	put_basis_result(&o, Projection.get_fovy(x, y))
	put_basis_result(&o, Projection.determinant(&a))
	put_basis_result(&o, Projection.perspective_znear_adjusted(&a, z))
	put_basis_result(&o, Projection.get_projection_plane(&a, n))
	put_basis_result(&o, Projection.flipped_y(&a))
	put_basis_result(&o, Projection.jitter_offseted(&a, w))
	put_basis_result(&o, Projection.get_z_far(&a))
	put_basis_result(&o, Projection.get_z_near(&a))
	put_basis_result(&o, Projection.get_aspect(&a))
	put_basis_result(&o, Projection.get_fov(&a))
	put_basis_result(&o, Projection.is_orthogonal(&a))
	put_basis_result(&o, Projection.get_viewport_half_extents(&a))
	put_basis_result(&o, Projection.get_far_plane_half_extents(&a))
	put_basis_result(&o, Projection.inverse(&a))
	put_basis_result(&o, Projection.get_pixels_per_meter(&a, m))
	put_basis_result(&o, Projection.get_lod_multiplier(&a))
	return godot.packed_of_int64(o.v[:o.n])
}

// The areas and bodies `areas_place` makes for test.gd, which lets physics step between it,
// `areas_move` and `areas_done`. Area `i` stands at `area_at(i)`; body `k` in area `2k`, with object
// id `k + 1`; areas 1 and 3 overlap each other and no body. Each area has object id `100 + i`.
AREAS :: 9
AREA_BODIES :: 5
AREA_EVENTS :: AREA_BODIES + 2

Area_Fixture :: struct {
	areas_3d, areas_2d:   [AREAS]godot.RID,
	bodies_3d, bodies_2d: [AREA_BODIES]godot.RID,
	shape_3d, shape_2d:   godot.RID,
	events_3d, events_2d: [2 * AREA_EVENTS]godot.Area_Event,
	log_3d, log_2d:       godot.Area_Log,
}

area_test: Area_Fixture

@(private = "file")
area_at :: proc(i: int, lift: f32) -> godot.Vector3 {
	x := -3000 + 10 * f32(i)
	if i == 3 { x = -3000 + 10 + 0.8 }
	return {x, -3000 + lift, 0}
}

// Makes the areas through `physics_areas_make_3d` and `_2d`, and the kinematic bodies they hold,
// in `space_3d` and `space_2d`. Free with `areas_done`.
bag_areas_place :: proc(space_3d, space_2d: godot.RID) {
	f := &area_test
	ps3 := PhysicsServer3D.singleton()
	ps2 := PhysicsServer2D.singleton()
	f.shape_3d, f.shape_2d = sphere_shape_3d(), circle_shape_2d()
	f.log_3d, f.log_2d = {events = f.events_3d[:]}, {events = f.events_2d[:]}
	at3: [AREAS]godot.Transform3D
	at2: [AREAS]godot.Transform2D
	for i in 0 ..< AREAS {
		p := area_at(i, 0)
		at3[i] = {Basis.new(), p}
		at2[i] = {{1, 0}, {0, 1}, p.xy}
	}
	godot.physics_areas_make_3d(space_3d, f.shape_3d, at3[:], &f.log_3d, f.areas_3d[:])
	godot.physics_areas_make_2d(space_2d, f.shape_2d, at2[:], &f.log_2d, f.areas_2d[:])
	for i in 0 ..< AREAS {
		PhysicsServer3D.area_attach_object_instance_id(ps3, f.areas_3d[i], i64(100 + i))
		PhysicsServer2D.area_attach_object_instance_id(ps2, f.areas_2d[i], i64(100 + i))
	}
	bt3: [AREA_BODIES]godot.Transform3D
	bt2: [AREA_BODIES]godot.Transform2D
	for k in 0 ..< AREA_BODIES { bt3[k], bt2[k] = at3[2 * k], at2[2 * k] }
	godot.physics_bodies_make_3d(space_3d, f.shape_3d, .BODY_MODE_KINEMATIC, bt3[:], f.bodies_3d[:])
	godot.physics_bodies_make_2d(space_2d, f.shape_2d, .BODY_MODE_KINEMATIC, bt2[:], f.bodies_2d[:])
	for k in 0 ..< AREA_BODIES {
		PhysicsServer3D.body_attach_object_instance_id(ps3, f.bodies_3d[k], i64(k + 1))
		PhysicsServer2D.body_attach_object_instance_id(ps2, f.bodies_2d[k], i64(k + 1))
	}
}

// How many of the overlap changes `log` holds differ from the ones the fixture's layout makes, each
// `entered` or not: each body in its area, and areas 1 and 3 in each other.
@(private = "file")
area_log_mismatches :: proc(log: ^godot.Area_Log, areas: []godot.RID, bodies: []godot.RID, entered: bool) -> (bad: i64) {
	want: [AREA_EVENTS]godot.Area_Event
	for k in 0 ..< AREA_BODIES {
		want[k] = {other = bodies[k], other_id = u64(k + 1), area = i32(2 * k), entered = entered}
	}
	want[AREA_BODIES] = {other = areas[3], other_id = 103, area = 1, entered = entered, by_area = true}
	want[AREA_BODIES + 1] = {other = areas[1], other_id = 101, area = 3, entered = entered, by_area = true}
	got := godot.area_log_events(log)
	if len(got) != AREA_EVENTS || log.dropped != 0 { bad += 1 }
	for w in want {
		seen := 0
		for g in got { if g == w { seen += 1 } }
		if seen != 1 { bad += 1 }
	}
	return
}

// Counts the entries that differ from the layout's, empties the logs, and moves every area away
// from its body and its partner through `physics_areas_set_transforms_3d` and `_2d`.
bag_areas_move :: proc() -> i64 {
	f := &area_test
	bad := area_log_mismatches(&f.log_3d, f.areas_3d[:], f.bodies_3d[:], true)
	bad += area_log_mismatches(&f.log_2d, f.areas_2d[:], f.bodies_2d[:], true)
	godot.area_log_clear(&f.log_3d)
	godot.area_log_clear(&f.log_2d)
	at3: [AREAS]godot.Transform3D
	at2: [AREAS]godot.Transform2D
	for i in 0 ..< AREAS {
		p := area_at(i, 500 + 10 * f32(i))
		at3[i] = {Basis.new(), p}
		at2[i] = {{1, 0}, {0, 1}, p.xy}
	}
	godot.physics_areas_set_transforms_3d(f.areas_3d[:], at3[:])
	godot.physics_areas_set_transforms_2d(f.areas_2d[:], at2[:])
	return bad
}

// Counts the exits that differ from the layout's, then frees the areas, the bodies and the shapes.
bag_areas_done :: proc() -> i64 {
	f := &area_test
	bad := area_log_mismatches(&f.log_3d, f.areas_3d[:], f.bodies_3d[:], false)
	bad += area_log_mismatches(&f.log_2d, f.areas_2d[:], f.bodies_2d[:], false)
	godot.physics_areas_free_3d(f.areas_3d[:])
	godot.physics_areas_free_2d(f.areas_2d[:])
	godot.physics_bodies_free_3d(f.bodies_3d[:])
	godot.physics_bodies_free_2d(f.bodies_2d[:])
	PhysicsServer3D.free_rid(PhysicsServer3D.singleton(), f.shape_3d)
	PhysicsServer2D.free_rid(PhysicsServer2D.singleton(), f.shape_2d)
	return bad
}

// The navigation maps `paths_place` makes for test.gd, which lets them sync before `paths_done`
// queries them. Each holds one region: three 10-unit squares in an L, A at the origin, B beside it
// along x, C beside B along z (y in 2D), so a path from A to C turns at the corner A, B and C share.
Path_Fixture :: struct {
	map_3d, map_2d:       godot.RID,
	region_3d, region_2d: godot.RID,
	mesh:                 godot.NavigationMesh,
	polygon:              godot.NavigationPolygon,
}

path_test: Path_Fixture

// The L's corners, in the plane of the 2D map and as x and z on the 3D one, and its squares, each
// in the winding NavigationMesh and NavigationPolygon want.
@(private = "file")
PATH_CORNERS := [8]godot.Vector2{{0, 0}, {10, 0}, {20, 0}, {0, 10}, {10, 10}, {20, 10}, {10, 20}, {20, 20}}
@(private = "file")
PATH_SQUARES_3D := [3][4]i32{{3, 4, 1, 0}, {4, 5, 2, 1}, {6, 7, 5, 4}}
@(private = "file")
PATH_SQUARES_2D := [3][4]i32{{0, 3, 4, 1}, {1, 4, 5, 2}, {4, 6, 7, 5}}

// The ends of the paths `paths_done` asks for: A to C, C to A, A to B, and B to B.
@(private = "file")
PATH_FROM := [4]godot.Vector2{{5, 5}, {12, 18}, {5, 5}, {15, 5}}
@(private = "file")
PATH_TO := [4]godot.Vector2{{12, 18}, {5, 5}, {15, 5}, {16, 6}}

@(private = "file")
path_gap :: proc(a, b: $V) -> f32 {
	d := a - b
	sum: f32
	for x in d { sum += x * x }
	return math.sqrt(sum)
}

@(private = "file")
path_same :: proc(a, b: []$V) -> bool {
	if len(a) != len(b) { return false }
	for x, i in a { if x != b[i] { return false } }
	return true
}

@(private = "file")
path_at :: proc(p: godot.Vector2) -> godot.Vector3 { return {p.x, 0, p.y} }

// Makes the two maps, active, each with its region of the L. Free with `paths_done`.
bag_paths_place :: proc() {
	f := &path_test
	ns3 := NavigationServer3D.singleton()
	ns2 := NavigationServer2D.singleton()
	at3: [len(PATH_CORNERS)]godot.Vector3
	for c, i in PATH_CORNERS { at3[i] = path_at(c) }
	f.mesh = godot.construct(godot.NavigationMesh)
	f.polygon = godot.construct(godot.NavigationPolygon)
	vs3, vs2 := godot.packed_of_vector3(at3[:]), godot.packed_of_vector2(PATH_CORNERS[:])
	NavigationMesh.set_vertices(f.mesh, vs3)
	NavigationPolygon.set_vertices(f.polygon, vs2)
	godot.destroy[.PACKED_VECTOR3_ARRAY](&vs3)
	godot.destroy[.PACKED_VECTOR2_ARRAY](&vs2)
	for i in 0 ..< len(PATH_SQUARES_3D) {
		p3, p2 := godot.packed_of_int32(PATH_SQUARES_3D[i][:]), godot.packed_of_int32(PATH_SQUARES_2D[i][:])
		NavigationMesh.add_polygon(f.mesh, p3)
		NavigationPolygon.add_polygon(f.polygon, p2)
		godot.destroy[.PACKED_INT32_ARRAY](&p3)
		godot.destroy[.PACKED_INT32_ARRAY](&p2)
	}
	f.map_3d, f.map_2d = NavigationServer3D.map_create(ns3), NavigationServer2D.map_create(ns2)
	NavigationServer3D.map_set_active(ns3, f.map_3d, true)
	NavigationServer2D.map_set_active(ns2, f.map_2d, true)
	f.region_3d, f.region_2d = NavigationServer3D.region_create(ns3), NavigationServer2D.region_create(ns2)
	NavigationServer3D.region_set_navigation_mesh(ns3, f.region_3d, f.mesh)
	NavigationServer2D.region_set_navigation_polygon(ns2, f.region_2d, f.polygon)
	NavigationServer3D.region_set_map(ns3, f.region_3d, f.map_3d)
	NavigationServer2D.region_set_map(ns2, f.region_2d, f.map_2d)
	// Synchronous syncs, at the end of each physics frame: the default background syncs of map
	// and region land whenever their threads finish, so a loaded machine could read the map at
	// AREA_DONE_TICK before the region's L had reached it.
	NavigationServer3D.map_set_use_async_iterations(ns3, f.map_3d, false)
	NavigationServer2D.map_set_use_async_iterations(ns2, f.map_2d, false)
	NavigationServer3D.region_set_use_async_iterations(ns3, f.region_3d, false)
	NavigationServer2D.region_set_use_async_iterations(ns2, f.region_2d, false)
}

// How many of the 3D paths differ from the engine's own `map_get_path`, or from the L's shape:
// A to C and back turn at the corner; A to B runs straight but keeps the point where it crosses
// from A into B, as the engine's funnel does; B to B is one segment. A short points slice first
// checks that a path past its end keeps only the points that fit.
@(private = "file")
path_mismatches_3d :: proc(m: godot.RID) -> (bad: i64) {
	N :: len(PATH_FROM)
	ns := NavigationServer3D.singleton()
	if NavigationServer3D.map_get_iteration_id(ns, m) == 0 { return 1 }
	query := godot.construct(godot.NavigationPathQueryParameters3D)
	defer godot.release(query)
	result := godot.construct(godot.NavigationPathQueryResult3D)
	defer godot.release(result)
	NavigationPathQueryParameters3D.set_map(query, m)
	NavigationPathQueryParameters3D.set_metadata_flags(query, 0)
	from, to: [N]godot.Vector3
	for i in 0 ..< N { from[i], to[i] = path_at(PATH_FROM[i]), path_at(PATH_TO[i]) }
	short: [7]godot.Vector3
	cut: [N]godot.Nav_Path
	if godot.navigation_query_paths_3d(query, result, from[:], to[:], short[:], cut[:]) != 7 { bad += 1 }
	if cut[2] != {6, 1, 3, cut[2].length} || cut[3] != {7, 0, 2, cut[3].length} { bad += 1 }
	points: [4 * N]godot.Vector3
	out: [N]godot.Nav_Path
	written := godot.navigation_query_paths_3d(query, result, from[:], to[:], points[:], out[:])
	if written != 11 { bad += 1 }
	want_count := [N]i32{3, 3, 3, 2}
	for o, i in out {
		theirs := NavigationServer3D.map_get_path(ns, m, from[i], to[i], true, 1)
		defer godot.destroy[.PACKED_VECTOR3_ARRAY](&theirs)
		ps := godot.packed_read_vector3(&theirs)
		ours := points[o.first:][:o.count]
		length: f32
		for k in 1 ..< len(ps) { length += path_gap(ps[k], ps[k - 1]) }
		if o.count != want_count[i] || o.total != o.count || !path_same(ours, ps) { bad += 1 }
		if abs(o.length - length) > 1e-3 || cut[i].length != o.length { bad += 1 }
		if i < 2 && (o.count < 2 || path_gap(ours[1], {10, 0, 10}) > 1e-3) { bad += 1 }
	}
	return
}

@(private = "file")
path_mismatches_2d :: proc(m: godot.RID) -> (bad: i64) {
	N :: len(PATH_FROM)
	ns := NavigationServer2D.singleton()
	if NavigationServer2D.map_get_iteration_id(ns, m) == 0 { return 1 }
	query := godot.construct(godot.NavigationPathQueryParameters2D)
	defer godot.release(query)
	result := godot.construct(godot.NavigationPathQueryResult2D)
	defer godot.release(result)
	NavigationPathQueryParameters2D.set_map(query, m)
	NavigationPathQueryParameters2D.set_metadata_flags(query, 0)
	from, to := PATH_FROM, PATH_TO
	short: [7]godot.Vector2
	cut: [N]godot.Nav_Path
	if godot.navigation_query_paths_2d(query, result, from[:], to[:], short[:], cut[:]) != 7 { bad += 1 }
	if cut[2] != {6, 1, 3, cut[2].length} || cut[3] != {7, 0, 2, cut[3].length} { bad += 1 }
	points: [4 * N]godot.Vector2
	out: [N]godot.Nav_Path
	written := godot.navigation_query_paths_2d(query, result, from[:], to[:], points[:], out[:])
	if written != 11 { bad += 1 }
	want_count := [N]i32{3, 3, 3, 2}
	for o, i in out {
		theirs := NavigationServer2D.map_get_path(ns, m, from[i], to[i], true, 1)
		defer godot.destroy[.PACKED_VECTOR2_ARRAY](&theirs)
		ps := godot.packed_read_vector2(&theirs)
		ours := points[o.first:][:o.count]
		length: f32
		for k in 1 ..< len(ps) { length += path_gap(ps[k], ps[k - 1]) }
		if o.count != want_count[i] || o.total != o.count || !path_same(ours, ps) { bad += 1 }
		if abs(o.length - length) > 1e-3 || cut[i].length != o.length { bad += 1 }
		if i < 2 && (o.count < 2 || path_gap(ours[1], {10, 10}) > 1e-3) { bad += 1 }
	}
	return
}

// Counts the paths that differ, then frees the maps, regions and meshes.
bag_paths_done :: proc() -> i64 {
	f := &path_test
	bad := path_mismatches_3d(f.map_3d) + path_mismatches_2d(f.map_2d)
	ns3 := NavigationServer3D.singleton()
	ns2 := NavigationServer2D.singleton()
	if NavigationServer3D.region_get_iteration_id(ns3, f.region_3d) == 0 { bad += 1 }
	if NavigationServer2D.region_get_iteration_id(ns2, f.region_2d) == 0 { bad += 1 }
	NavigationServer3D.free_rid(ns3, f.region_3d)
	NavigationServer2D.free_rid(ns2, f.region_2d)
	NavigationServer3D.free_rid(ns3, f.map_3d)
	NavigationServer2D.free_rid(ns2, f.map_2d)
	godot.release(f.mesh)
	godot.release(f.polygon)
	return bad
}

// The avoidance agents `agents_place` makes for test.gd, on maps of their own, which the server
// steps each tick until `agents_done` reads what the agents' callbacks wrote. A and B face each other
// a unit either side of the origin, each wanting to close at 1 unit a second, so each must turn or
// slow; C stands far off, wanting to move along z (y in 2D), which nothing stops.
Agent_Fixture :: struct {
	map_3d, map_2d: godot.RID,
	agents_3d:      [AGENTS]godot.RID,
	agents_2d:      [AGENTS]godot.RID,
	velocities_3d:  [AGENTS]godot.Vector3,
	velocities_2d:  [AGENTS]godot.Vector2,
	sink_3d:        godot.Agent_Velocities_3D,
	sink_2d:        godot.Agent_Velocities_2D,
}

@(private = "file")
AGENTS :: 3
@(private = "file")
AGENT_MAX_SPEED :: 2
// What no callback writes: the velocities before the first step.
@(private = "file")
AGENT_UNSET :: 99

agent_test: Agent_Fixture

@(private = "file")
AGENT_AT := [AGENTS]godot.Vector2{{-1, 0}, {1, 0}, {100, 0}}
@(private = "file")
AGENT_WANTS := [AGENTS]godot.Vector2{{1, 0}, {-1, 0}, {0, 1}}

// Makes the two maps, active, each with its three agents, given the velocities they want. Free with
// `agents_done`.
bag_agents_place :: proc() {
	f := &agent_test
	ns3 := NavigationServer3D.singleton()
	ns2 := NavigationServer2D.singleton()
	f.map_3d, f.map_2d = NavigationServer3D.map_create(ns3), NavigationServer2D.map_create(ns2)
	NavigationServer3D.map_set_active(ns3, f.map_3d, true)
	NavigationServer2D.map_set_active(ns2, f.map_2d, true)
	at3, wants3: [AGENTS]godot.Vector3
	for i in 0 ..< AGENTS {
		at3[i], wants3[i] = path_at(AGENT_AT[i]), path_at(AGENT_WANTS[i])
		f.velocities_3d[i], f.velocities_2d[i] = AGENT_UNSET, AGENT_UNSET
	}
	f.sink_3d = {velocities = f.velocities_3d[:]}
	f.sink_2d = {velocities = f.velocities_2d[:]}
	godot.navigation_agents_make_3d(f.map_3d, at3[:], 0.5, AGENT_MAX_SPEED, &f.sink_3d, f.agents_3d[:])
	godot.navigation_agents_make_2d(f.map_2d, AGENT_AT[:], 0.5, AGENT_MAX_SPEED, &f.sink_2d, f.agents_2d[:])
	godot.navigation_agents_set_3d(f.agents_3d[:], at3[:], wants3[:])
	godot.navigation_agents_set_2d(f.agents_2d[:], AGENT_AT[:], AGENT_WANTS[:])
}

// How many of an agent fixture's checks fail: each step wrote all three agents; C, with nothing in
// its way, got the velocity it wants exactly; A and B got another, within the max speed. In 3D the
// agents avoid on the xz plane, so no velocity leaves it.
@(private = "file")
agent_mismatches :: proc(got: []$V, written: int, flat: proc(v: V) -> godot.Vector2) -> (bad: i64) {
	if written == 0 || written % AGENTS != 0 { bad += 1 }
	for v, i in got {
		p := flat(v)
		if p == AGENT_WANTS[i] && i < 2 { bad += 1 }
		if p != AGENT_WANTS[i] && i == 2 { bad += 1 }
		if path_gap(p, godot.Vector2{}) > AGENT_MAX_SPEED + 1e-4 { bad += 1 }
	}
	return
}

bag_agents_done :: proc() -> i64 {
	f := &agent_test
	xz :: proc(v: godot.Vector3) -> godot.Vector2 { return {v.x, v.z} if v.y == 0 else AGENT_UNSET }
	same :: proc(v: godot.Vector2) -> godot.Vector2 { return v }
	bad := agent_mismatches(f.velocities_3d[:], f.sink_3d.written, xz) + agent_mismatches(f.velocities_2d[:], f.sink_2d.written, same)
	godot.navigation_agents_free_3d(f.agents_3d[:])
	godot.navigation_agents_free_2d(f.agents_2d[:])
	ns3 := NavigationServer3D.singleton()
	ns2 := NavigationServer2D.singleton()
	NavigationServer3D.free_rid(ns3, f.map_3d)
	NavigationServer2D.free_rid(ns2, f.map_2d)
	return bad
}

// How many values the bulk bone procs got wrong on `skeleton`, which test.gd hands over in the tree
// with four bones: a chain 0, 1, 2 and a lone root 3, at rest at the identity. Each bulk write is
// checked against the node's own per-bone getters, each bulk read against what was written, the
// global poses against the chain worked out by hand, and a range write against the bones outside
// it. 0 when all match.
bag_skeleton_mismatches :: proc(self: ^Bag, skeleton: godot.Skeleton3D) -> (bad: i64) {
	BONES :: 4
	if Skeleton3D.get_bone_count(skeleton) != BONES { return 1 }
	rz :: proc(a: f32) -> godot.Quaternion { return Quaternion.from_euler({0, 0, a}) }
	positions := [BONES]godot.Vector3{{1, 0, 0}, {0, 2, 0}, {0, 0, 3}, {5, 0, 0}}
	rotations := [BONES]godot.Quaternion{rz(0), rz(0.5), rz(-0.25), rz(1)}
	scales := [BONES]godot.Vector3{{1, 1, 1}, {1, 1, 1}, {2, 2, 2}, {1, 1, 1}}
	godot.skeleton_set_bone_positions(skeleton, 0, positions[:])
	godot.skeleton_set_bone_rotations(skeleton, 0, rotations[:])
	godot.skeleton_set_bone_scales(skeleton, 0, scales[:])
	for i in 0 ..< BONES {
		b := i64(i)
		if Skeleton3D.get_bone_pose_position(skeleton, b) != positions[i] { bad += 1 }
		if Skeleton3D.get_bone_pose_rotation(skeleton, b) != rotations[i] { bad += 1 }
		if Skeleton3D.get_bone_pose_scale(skeleton, b) != scales[i] { bad += 1 }
	}
	got_p, got_s: [BONES]godot.Vector3
	got_q: [BONES]godot.Quaternion
	godot.skeleton_get_bone_positions(skeleton, 0, got_p[:])
	godot.skeleton_get_bone_rotations(skeleton, 0, got_q[:])
	godot.skeleton_get_bone_scales(skeleton, 0, got_s[:])
	if got_p != positions || got_q != rotations || got_s != scales { bad += 1 }
	// Bone 1 hangs off bone 0, which neither turns nor scales; bone 2's offset runs along z, which a
	// turn about z leaves alone.
	origins := [BONES]godot.Vector3{{1, 0, 0}, {1, 2, 0}, {1, 2, 3}, {5, 0, 0}}
	globals: [BONES]godot.Transform3D
	godot.skeleton_get_bone_global_poses(skeleton, 0, globals[:])
	for &g, i in globals {
		if g != Skeleton3D.get_bone_global_pose(skeleton, i64(i)) { bad += 1 }
		if !Vector3.is_equal_approx(&g.origin, origins[i]) { bad += 1 }
	}
	moved := [2]godot.Vector3{{7, 7, 7}, {8, 8, 8}}
	godot.skeleton_set_bone_positions(skeleton, 2, moved[:])
	godot.skeleton_get_bone_positions(skeleton, 0, got_p[:])
	if got_p != {positions[0], positions[1], moved[0], moved[1]} { bad += 1 }
	return
}

// How many values the bulk Bone2D procs got wrong on `skeleton`, which test.gd hands over in the
// tree with four Bone2D bones: a chain 0, 1, 2 and a lone 3. The nodes found must be the skeleton's
// own; each bulk write is checked against the nodes' own getters, each bulk read against what was
// written, and a range write against the bones outside it. 0 when all match.
bag_skeleton_mismatches_2d :: proc(self: ^Bag, skeleton: godot.Skeleton2D) -> (bad: i64) {
	BONES :: 4
	if Skeleton2D.get_bone_count(skeleton) != BONES { return 1 }
	bones: [BONES]godot.Bone2D
	godot.skeleton_get_bone_nodes_2d(skeleton, 0, bones[:])
	for b, i in bones {
		if b == nil || b != Skeleton2D.get_bone(skeleton, i64(i)) { bad += 1 }
	}
	positions := [BONES]godot.Vector2{{1, 0}, {0, 2}, {3, 0}, {5, 5}}
	rotations := [BONES]f32{0, 0.5, -0.25, 1}
	scales := [BONES]godot.Vector2{{1, 1}, {1, 2}, {2, 2}, {0.5, 1}}
	godot.bones_set_positions_2d(bones[:], positions[:])
	godot.bones_set_rotations_2d(bones[:], rotations[:])
	godot.bones_set_scales_2d(bones[:], scales[:])
	for b, i in bones {
		n := godot.Node2D(b)
		if Node2D.get_position(n) != positions[i] { bad += 1 }
		if f32(Node2D.get_rotation(n)) != rotations[i] { bad += 1 }
		if Node2D.get_scale(n) != scales[i] { bad += 1 }
	}
	got_p, got_s: [BONES]godot.Vector2
	got_r: [BONES]f32
	godot.bones_get_positions_2d(bones[:], got_p[:])
	godot.bones_get_rotations_2d(bones[:], got_r[:])
	godot.bones_get_scales_2d(bones[:], got_s[:])
	if got_p != positions || got_r != rotations || got_s != scales { bad += 1 }
	moved := [2]godot.Vector2{{7, 7}, {8, 8}}
	godot.bones_set_positions_2d(bones[2:], moved[:])
	godot.bones_get_positions_2d(bones[:], got_p[:])
	if got_p != {positions[0], positions[1], moved[0], moved[1]} { bad += 1 }
	return
}

// How many bone transforms a bare server skeleton of five bones, 3D and then 2D, gave back other
// than the bulk write set, read in bulk and bone by bone, and how many bones a range write touched
// outside its range.
// Needs a real renderer: the headless one keeps no skeleton data. 0 when all match.
bag_server_skeleton_mismatches :: proc(self: ^Bag) -> (bad: i64) {
	BONES :: 5
	rs := RenderingServer.singleton()
	bare := RenderingServer.skeleton_create(rs)
	defer RenderingServer.free_rid(rs, bare)
	RenderingServer.skeleton_allocate_data(rs, bare, BONES, false)
	if RenderingServer.skeleton_get_bone_count(rs, bare) != BONES { return 1 }
	ts: [BONES]godot.Transform3D
	for &t, i in ts {
		f := f32(i)
		t = {basis = {{1, f, 0}, {0, 2, f}, {f, 0, 3}}, origin = {f, -f, 10 + f}}
	}
	godot.server_skeleton_set_bones(bare, 0, ts[:])
	back: [BONES]godot.Transform3D
	godot.server_skeleton_get_bones(bare, 0, back[:])
	if back != ts { bad += 1 }
	for &t, i in back {
		if t != RenderingServer.skeleton_bone_get_transform(rs, bare, i64(i)) { bad += 1 }
	}
	moved := [2]godot.Transform3D{{basis = godot.Basis_IDENTITY, origin = {7, 7, 7}}, {basis = {{2, 0, 0}, {0, 2, 0}, {0, 0, 2}}}}
	godot.server_skeleton_set_bones(bare, 1, moved[:])
	godot.server_skeleton_get_bones(bare, 0, back[:])
	if back != {ts[0], moved[0], moved[1], ts[3], ts[4]} { bad += 1 }
	bad += server_skeleton_mismatches_2d(rs)
	return
}

// The same for a bare 2D server skeleton.
server_skeleton_mismatches_2d :: proc(rs: godot.RenderingServer) -> (bad: i64) {
	BONES :: 5
	bare := RenderingServer.skeleton_create(rs)
	defer RenderingServer.free_rid(rs, bare)
	RenderingServer.skeleton_allocate_data(rs, bare, BONES, true)
	if RenderingServer.skeleton_get_bone_count(rs, bare) != BONES { return 1 }
	ts: [BONES]godot.Transform2D
	for &t, i in ts {
		f := f32(i)
		t = {x = {1, f}, y = {-f, 2}, origin = {f, 10 - f}}
	}
	godot.server_skeleton_set_bones_2d(bare, 0, ts[:])
	back: [BONES]godot.Transform2D
	godot.server_skeleton_get_bones_2d(bare, 0, back[:])
	if back != ts { bad += 1 }
	for &t, i in back {
		if t != RenderingServer.skeleton_bone_get_transform_2d(rs, bare, i64(i)) { bad += 1 }
	}
	moved := [2]godot.Transform2D{{x = {1, 0}, y = {0, 1}, origin = {7, 7}}, {x = {2, 0}, y = {0, 2}}}
	godot.server_skeleton_set_bones_2d(bare, 1, moved[:])
	godot.server_skeleton_get_bones_2d(bare, 0, back[:])
	if back != {ts[0], moved[0], moved[1], ts[3], ts[4]} { bad += 1 }
	return
}

// The joints `joints_place` makes for test.gd, which lets physics step between it and
// `joints_done`. Each of the five joint types holds JOINT_PAIRS rigid bodies, each hung below a
// static anchor of its own. A twin joint between the same two bodies, made and tuned through the
// server's own single calls, is freed before the space steps. One more rigid body hangs from nothing.
JOINT_TYPES :: 5
JOINT_PAIRS :: 2
JOINTS :: JOINT_TYPES * JOINT_PAIRS

Joint_Fixture :: struct {
	anchors, hung: [JOINTS]godot.RID,
	joints, twins: [JOINTS]godot.RID,
	free_body:     [1]godot.RID,
	starts:        [JOINTS + 1]godot.Vector3,
	shape:         godot.RID,
}

joint_test: Joint_Fixture

// Where anchor `i` stands, far from the area fixture's bodies and ten units from the next.
@(private = "file")
joint_anchor_at :: proc(i: int) -> godot.Vector3 { return {3000 + 10 * f32(i), 3000, 0} }

// Makes the anchors, the hung bodies and the free one in `space`, every hung body falling at 5
// units a second, then the joints through `joints_make_3d` and the bulk setters, and their twins
// through the server. Returns how many joint types, parameters, flags and collision settings the
// bulk procs got different from the twins, or read back different from the server. Free with
// `joints_done`.
bag_joints_place :: proc(space: godot.RID) -> (bad: i64) {
	f := &joint_test
	ps := PhysicsServer3D.singleton()
	f.shape = sphere_shape_3d()
	at_a, at_b: [JOINTS]godot.Transform3D
	for i in 0 ..< JOINTS {
		p := joint_anchor_at(i)
		at_a[i] = {Basis.new(), p}
		at_b[i] = {Basis.new(), p - {0, 1.5, 0}}
		f.starts[i] = at_b[i].origin
	}
	free_at := [1]godot.Transform3D{{Basis.new(), joint_anchor_at(JOINTS) - {0, 1.5, 0}}}
	f.starts[JOINTS] = free_at[0].origin
	godot.physics_bodies_make_3d(space, f.shape, .BODY_MODE_STATIC, at_a[:], f.anchors[:])
	godot.physics_bodies_make_3d(space, f.shape, .BODY_MODE_RIGID, at_b[:], f.hung[:])
	godot.physics_bodies_make_3d(space, f.shape, .BODY_MODE_RIGID, free_at[:], f.free_body[:])
	states: [JOINTS + 1]godot.PhysicsDirectBodyState3D
	godot.physics_body_states_3d(f.hung[:], states[:JOINTS])
	godot.physics_body_states_3d(f.free_body[:], states[JOINTS:])
	falls: [JOINTS + 1]godot.Vector3
	for &v in falls { v = {0, -5, 0} }
	godot.physics_set_linear_velocities_3d(states[:], falls[:])

	// Both bodies' frames meet halfway between them, with no turn.
	fa, fb: [JOINT_PAIRS]godot.Transform3D
	for k in 0 ..< JOINT_PAIRS { fa[k], fb[k] = {Basis.new(), {0, -0.75, 0}}, {Basis.new(), {0, 0.75, 0}} }
	types := [JOINT_TYPES]godot.PhysicsServer3D_JointType{.JOINT_TYPE_PIN, .JOINT_TYPE_HINGE, .JOINT_TYPE_SLIDER, .JOINT_TYPE_CONE_TWIST, .JOINT_TYPE_6DOF}
	for type, t in types {
		r := t * JOINT_PAIRS
		a, b := f.anchors[r:][:JOINT_PAIRS], f.hung[r:][:JOINT_PAIRS]
		godot.joints_make_3d(type, a, b, fa[:], fb[:], f.joints[r:][:JOINT_PAIRS])
		for k in 0 ..< JOINT_PAIRS {
			j := PhysicsServer3D.joint_create(ps)
			f.twins[r + k] = j
			switch type {
			case .JOINT_TYPE_PIN:        PhysicsServer3D.joint_make_pin(ps, j, a[k], fa[k].origin, b[k], fb[k].origin)
			case .JOINT_TYPE_HINGE:      PhysicsServer3D.joint_make_hinge(ps, j, a[k], fa[k], b[k], fb[k])
			case .JOINT_TYPE_SLIDER:     PhysicsServer3D.joint_make_slider(ps, j, a[k], fa[k], b[k], fb[k])
			case .JOINT_TYPE_CONE_TWIST: PhysicsServer3D.joint_make_cone_twist(ps, j, a[k], fa[k], b[k], fb[k])
			case .JOINT_TYPE_6DOF:       PhysicsServer3D.joint_make_generic_6dof(ps, j, a[k], fa[k], b[k], fb[k])
			case .JOINT_TYPE_MAX:
			}
		}
	}
	for i in 0 ..< JOINTS {
		if PhysicsServer3D.joint_get_type(ps, f.joints[i]) != types[i / JOINT_PAIRS] { bad += 1 }
	}

	// Each parameter takes value `i` of `vs` on the pair's joint `i`, through the bulk setter on
	// ours and the server's on the twin; the bulk getter must then read what the server does.
	vs := [JOINT_PAIRS]f32{0.25, 0.5}
	got: [JOINT_PAIRS]f32
	pin, hinge, slider, cone, dof := f.joints[0:2], f.joints[2:4], f.joints[4:6], f.joints[6:8], f.joints[8:10]
	godot.pin_joints_set_params_3d(pin, .PIN_JOINT_BIAS, vs[:])
	godot.pin_joints_get_params_3d(pin, .PIN_JOINT_BIAS, got[:])
	for k in 0 ..< JOINT_PAIRS {
		PhysicsServer3D.pin_joint_set_param(ps, f.twins[k], .PIN_JOINT_BIAS, f64(vs[k]))
		want := PhysicsServer3D.pin_joint_get_param(ps, f.twins[k], .PIN_JOINT_BIAS)
		if PhysicsServer3D.pin_joint_get_param(ps, pin[k], .PIN_JOINT_BIAS) != want || f64(got[k]) != want { bad += 1 }
	}
	on := [JOINT_PAIRS]bool{true, true}
	godot.hinge_joints_set_params_3d(hinge, .HINGE_JOINT_LIMIT_UPPER, vs[:])
	godot.hinge_joints_set_flags_3d(hinge, .HINGE_JOINT_FLAG_USE_LIMIT, on[:])
	godot.hinge_joints_get_params_3d(hinge, .HINGE_JOINT_LIMIT_UPPER, got[:])
	for k in 0 ..< JOINT_PAIRS {
		tw := f.twins[2 + k]
		PhysicsServer3D.hinge_joint_set_param(ps, tw, .HINGE_JOINT_LIMIT_UPPER, f64(vs[k]))
		PhysicsServer3D.hinge_joint_set_flag(ps, tw, .HINGE_JOINT_FLAG_USE_LIMIT, true)
		want := PhysicsServer3D.hinge_joint_get_param(ps, tw, .HINGE_JOINT_LIMIT_UPPER)
		if PhysicsServer3D.hinge_joint_get_param(ps, hinge[k], .HINGE_JOINT_LIMIT_UPPER) != want || f64(got[k]) != want { bad += 1 }
		if PhysicsServer3D.hinge_joint_get_flag(ps, hinge[k], .HINGE_JOINT_FLAG_USE_LIMIT) != PhysicsServer3D.hinge_joint_get_flag(ps, tw, .HINGE_JOINT_FLAG_USE_LIMIT) { bad += 1 }
	}
	// Godot Physics on 4.7 reads no slider parameter: its getter wants a cone twist joint, errors
	// and returns 0. 4.8 fixed it, so the slider is read back there only.
	v: gde.GodotVersion2
	gde.get_godot_version2(&v)
	slider_reads := v.major > 4 || (v.major == 4 && v.minor >= 8)
	godot.slider_joints_set_params_3d(slider, .SLIDER_JOINT_LINEAR_LIMIT_UPPER, vs[:])
	if slider_reads { godot.slider_joints_get_params_3d(slider, .SLIDER_JOINT_LINEAR_LIMIT_UPPER, got[:]) }
	for k in 0 ..< JOINT_PAIRS {
		if !slider_reads { PhysicsServer3D.slider_joint_set_param(ps, f.twins[4 + k], .SLIDER_JOINT_LINEAR_LIMIT_UPPER, f64(vs[k])); continue }
		tw := f.twins[4 + k]
		PhysicsServer3D.slider_joint_set_param(ps, tw, .SLIDER_JOINT_LINEAR_LIMIT_UPPER, f64(vs[k]))
		want := PhysicsServer3D.slider_joint_get_param(ps, tw, .SLIDER_JOINT_LINEAR_LIMIT_UPPER)
		if PhysicsServer3D.slider_joint_get_param(ps, slider[k], .SLIDER_JOINT_LINEAR_LIMIT_UPPER) != want || f64(got[k]) != want { bad += 1 }
	}
	godot.cone_twist_joints_set_params_3d(cone, .CONE_TWIST_JOINT_SWING_SPAN, vs[:])
	godot.cone_twist_joints_get_params_3d(cone, .CONE_TWIST_JOINT_SWING_SPAN, got[:])
	for k in 0 ..< JOINT_PAIRS {
		tw := f.twins[6 + k]
		PhysicsServer3D.cone_twist_joint_set_param(ps, tw, .CONE_TWIST_JOINT_SWING_SPAN, f64(vs[k]))
		want := PhysicsServer3D.cone_twist_joint_get_param(ps, tw, .CONE_TWIST_JOINT_SWING_SPAN)
		if PhysicsServer3D.cone_twist_joint_get_param(ps, cone[k], .CONE_TWIST_JOINT_SWING_SPAN) != want || f64(got[k]) != want { bad += 1 }
	}
	godot.generic_6dof_joints_set_params_3d(dof, .AXIS_X, .G6DOF_JOINT_ANGULAR_UPPER_LIMIT, vs[:])
	godot.generic_6dof_joints_set_flags_3d(dof, .AXIS_X, .G6DOF_JOINT_FLAG_ENABLE_ANGULAR_LIMIT, on[:])
	godot.generic_6dof_joints_get_params_3d(dof, .AXIS_X, .G6DOF_JOINT_ANGULAR_UPPER_LIMIT, got[:])
	for k in 0 ..< JOINT_PAIRS {
		tw := f.twins[8 + k]
		PhysicsServer3D.generic_6dof_joint_set_param(ps, tw, .AXIS_X, .G6DOF_JOINT_ANGULAR_UPPER_LIMIT, f64(vs[k]))
		PhysicsServer3D.generic_6dof_joint_set_flag(ps, tw, .AXIS_X, .G6DOF_JOINT_FLAG_ENABLE_ANGULAR_LIMIT, true)
		want := PhysicsServer3D.generic_6dof_joint_get_param(ps, tw, .AXIS_X, .G6DOF_JOINT_ANGULAR_UPPER_LIMIT)
		if PhysicsServer3D.generic_6dof_joint_get_param(ps, dof[k], .AXIS_X, .G6DOF_JOINT_ANGULAR_UPPER_LIMIT) != want || f64(got[k]) != want { bad += 1 }
		if PhysicsServer3D.generic_6dof_joint_get_flag(ps, dof[k], .AXIS_X, .G6DOF_JOINT_FLAG_ENABLE_ANGULAR_LIMIT) != PhysicsServer3D.generic_6dof_joint_get_flag(ps, tw, .AXIS_X, .G6DOF_JOINT_FLAG_ENABLE_ANGULAR_LIMIT) { bad += 1 }
	}

	// No anchor touches its hung body, but the setting must still hold.
	godot.joints_disable_collisions_3d(f.joints[:], true)
	for i in 0 ..< JOINTS {
		PhysicsServer3D.joint_disable_collisions_between_bodies(ps, f.twins[i], true)
		if !PhysicsServer3D.joint_is_disabled_collisions_between_bodies(ps, f.joints[i]) { bad += 1 }
	}
	// Only the bulk-made joints hold the bodies while the space steps.
	godot.joints_free_3d(f.twins[:])
	return
}

// Counts the hung bodies that moved more than a tenth of a unit from where they started, and the
// free body if it fell less than half a unit, then frees the joints, the bodies and the shape.
bag_joints_done :: proc() -> (bad: i64) {
	f := &joint_test
	states: [JOINTS + 1]godot.PhysicsDirectBodyState3D
	godot.physics_body_states_3d(f.hung[:], states[:JOINTS])
	godot.physics_body_states_3d(f.free_body[:], states[JOINTS:])
	ts: [JOINTS + 1]godot.Transform3D
	godot.physics_get_transforms_3d(states[:], ts[:])
	for i in 0 ..< JOINTS {
		d := ts[i].origin - f.starts[i]
		if !(Vector3.length(&d) <= 0.1) { bad += 1 }
	}
	if f.starts[JOINTS].y - ts[JOINTS].origin.y < 0.5 { bad += 1 }
	godot.joints_free_3d(f.joints[:])
	godot.physics_bodies_free_3d(f.hung[:])
	godot.physics_bodies_free_3d(f.anchors[:])
	godot.physics_bodies_free_3d(f.free_body[:])
	PhysicsServer3D.free_rid(PhysicsServer3D.singleton(), f.shape)
	return
}

// The 2D joints `joints_place_2d` makes for test.gd, as `joints_place` does in 3D: each of the three
// joint types holds JOINT_PAIRS rigid bodies, each hung 50 pixels below a static anchor of its own,
// beside twins made through the server and freed before the space steps, and one more body hangs
// from nothing.
JOINT_TYPES_2D :: 3
JOINTS_2D :: JOINT_TYPES_2D * JOINT_PAIRS

Joint_Fixture_2D :: struct {
	anchors, hung: [JOINTS_2D]godot.RID,
	joints, twins: [JOINTS_2D]godot.RID,
	free_body:     [1]godot.RID,
	starts:        [JOINTS_2D + 1]godot.Vector2,
	shape:         godot.RID,
}

joint_test_2d: Joint_Fixture_2D

// Where anchor `i` stands, far from the other 2D fixtures' bodies and a hundred pixels from the next.
@(private = "file")
joint_anchor_at_2d :: proc(i: int) -> godot.Vector2 { return {30000 + 100 * f32(i), 30000} }

// Makes the anchors, the hung bodies and the free one in `space`, every hung body falling at 300
// pixels a second, then the pins, grooves and springs through the bulk makers and setters, and
// their twins through the server. Each pin holds its body at the point halfway to its anchor; each
// groove runs level across its body's center, 20 pixels to either side; each spring runs from the
// anchor's center to the body's, and the bulk setter stiffens it so the body hangs a few pixels
// lower. Returns how many joint types, parameters, flags and collision settings the bulk procs got
// different from the twins, or read back different from the server. Free with `joints_done_2d`.
bag_joints_place_2d :: proc(space: godot.RID) -> (bad: i64) {
	f := &joint_test_2d
	ps := PhysicsServer2D.singleton()
	f.shape = circle_shape_2d()
	at_a, at_b: [JOINTS_2D]godot.Transform2D
	for i in 0 ..< JOINTS_2D {
		p := joint_anchor_at_2d(i)
		at_a[i] = {x = {1, 0}, y = {0, 1}, origin = p}
		at_b[i] = {x = {1, 0}, y = {0, 1}, origin = p + {0, 50}}
		f.starts[i] = at_b[i].origin
	}
	free_at := [1]godot.Transform2D{{x = {1, 0}, y = {0, 1}, origin = joint_anchor_at_2d(JOINTS_2D) + {0, 50}}}
	f.starts[JOINTS_2D] = free_at[0].origin
	godot.physics_bodies_make_2d(space, f.shape, .BODY_MODE_STATIC, at_a[:], f.anchors[:])
	godot.physics_bodies_make_2d(space, f.shape, .BODY_MODE_RIGID, at_b[:], f.hung[:])
	godot.physics_bodies_make_2d(space, f.shape, .BODY_MODE_RIGID, free_at[:], f.free_body[:])
	states: [JOINTS_2D + 1]godot.PhysicsDirectBodyState2D
	godot.physics_body_states_2d(f.hung[:], states[:JOINTS_2D])
	godot.physics_body_states_2d(f.free_body[:], states[JOINTS_2D:])
	falls: [JOINTS_2D + 1]godot.Vector2
	for &v in falls { v = {0, 300} }
	godot.physics_set_linear_velocities_2d(states[:], falls[:])

	// Pair `k` of each type: anchor `r + k` and the body below it.
	pin_at, groove_from, groove_to, center_a, center_b: [JOINT_PAIRS]godot.Vector2
	types := [JOINT_TYPES_2D]godot.PhysicsServer2D_JointType{.JOINT_TYPE_PIN, .JOINT_TYPE_GROOVE, .JOINT_TYPE_DAMPED_SPRING}
	for type, t in types {
		r := t * JOINT_PAIRS
		a, b, out := f.anchors[r:][:JOINT_PAIRS], f.hung[r:][:JOINT_PAIRS], f.joints[r:][:JOINT_PAIRS]
		for k in 0 ..< JOINT_PAIRS {
			center_a[k], center_b[k] = at_a[r + k].origin, at_b[r + k].origin
			pin_at[k] = center_a[k] + {0, 25}
			groove_from[k], groove_to[k] = center_b[k] - {20, 0}, center_b[k] + {20, 0}
		}
		switch type {
		case .JOINT_TYPE_PIN:           godot.joints_make_pins_2d(a, b, pin_at[:], out)
		case .JOINT_TYPE_GROOVE:        godot.joints_make_grooves_2d(a, b, groove_from[:], groove_to[:], center_b[:], out)
		case .JOINT_TYPE_DAMPED_SPRING: godot.joints_make_springs_2d(a, b, center_a[:], center_b[:], out)
		case .JOINT_TYPE_MAX:
		}
		for k in 0 ..< JOINT_PAIRS {
			j := PhysicsServer2D.joint_create(ps)
			f.twins[r + k] = j
			switch type {
			case .JOINT_TYPE_PIN:           PhysicsServer2D.joint_make_pin(ps, j, pin_at[k], a[k], b[k])
			case .JOINT_TYPE_GROOVE:        PhysicsServer2D.joint_make_groove(ps, j, groove_from[k], groove_to[k], center_b[k], a[k], b[k])
			case .JOINT_TYPE_DAMPED_SPRING: PhysicsServer2D.joint_make_damped_spring(ps, j, center_a[k], center_b[k], a[k], b[k])
			case .JOINT_TYPE_MAX:
			}
		}
	}
	for i in 0 ..< JOINTS_2D {
		if PhysicsServer2D.joint_get_type(ps, f.joints[i]) != types[i / JOINT_PAIRS] { bad += 1 }
	}

	// Each parameter takes value `i` of its values on joint `i`, through the bulk setter on ours and
	// the server's on the twin; the bulk getter must then read what the server does.
	biases := [JOINTS_2D]f32{0.1, 0.2, 0.3, 0.4, 0.5, 0.6}
	got: [JOINTS_2D]f32
	godot.joints_set_params_2d(f.joints[:], .JOINT_PARAM_BIAS, biases[:])
	godot.joints_get_params_2d(f.joints[:], .JOINT_PARAM_BIAS, got[:])
	for i in 0 ..< JOINTS_2D {
		PhysicsServer2D.joint_set_param(ps, f.twins[i], .JOINT_PARAM_BIAS, f64(biases[i]))
		want := PhysicsServer2D.joint_get_param(ps, f.twins[i], .JOINT_PARAM_BIAS)
		if PhysicsServer2D.joint_get_param(ps, f.joints[i], .JOINT_PARAM_BIAS) != want || f64(got[i]) != want { bad += 1 }
	}
	pins, springs := f.joints[0:2], f.joints[4:6]
	// Each pin's angle stays within its limits, set wide: at the default of 0 to 0, Godot Physics
	// turned these half-pixel hung bodies' transforms to NaN within a few ticks.
	on := [JOINT_PAIRS]bool{true, true}
	pin_params := [3]godot.PhysicsServer2D_PinJointParam{.PIN_JOINT_SOFTNESS, .PIN_JOINT_LIMIT_LOWER, .PIN_JOINT_LIMIT_UPPER}
	pin_values := [3][JOINT_PAIRS]f32{{0.25, 0.5}, {-3, -2}, {2, 3}}
	for p, n in pin_params {
		godot.pin_joints_set_params_2d(pins, p, pin_values[n][:])
		godot.pin_joints_get_params_2d(pins, p, got[:JOINT_PAIRS])
		for k in 0 ..< JOINT_PAIRS {
			PhysicsServer2D.pin_joint_set_param(ps, f.twins[k], p, f64(pin_values[n][k]))
			want := PhysicsServer2D.pin_joint_get_param(ps, f.twins[k], p)
			if PhysicsServer2D.pin_joint_get_param(ps, pins[k], p) != want || f64(got[k]) != want { bad += 1 }
		}
	}
	godot.pin_joints_set_flags_2d(pins, .PIN_JOINT_FLAG_ANGULAR_LIMIT_ENABLED, on[:])
	for k in 0 ..< JOINT_PAIRS {
		tw := f.twins[k]
		PhysicsServer2D.pin_joint_set_flag(ps, tw, .PIN_JOINT_FLAG_ANGULAR_LIMIT_ENABLED, true)
		if PhysicsServer2D.pin_joint_get_flag(ps, pins[k], .PIN_JOINT_FLAG_ANGULAR_LIMIT_ENABLED) != PhysicsServer2D.pin_joint_get_flag(ps, tw, .PIN_JOINT_FLAG_ANGULAR_LIMIT_ENABLED) { bad += 1 }
	}
	stiff := [JOINT_PAIRS]f32{2000, 3000}
	godot.spring_joints_set_params_2d(springs, .DAMPED_SPRING_STIFFNESS, stiff[:])
	for p in ([2]godot.PhysicsServer2D_DampedSpringParam{.DAMPED_SPRING_STIFFNESS, .DAMPED_SPRING_REST_LENGTH}) {
		godot.spring_joints_get_params_2d(springs, p, got[:JOINT_PAIRS])
		for k in 0 ..< JOINT_PAIRS {
			tw := f.twins[4 + k]
			if p == .DAMPED_SPRING_STIFFNESS { PhysicsServer2D.damped_spring_joint_set_param(ps, tw, p, f64(stiff[k])) }
			want := PhysicsServer2D.damped_spring_joint_get_param(ps, tw, p)
			if PhysicsServer2D.damped_spring_joint_get_param(ps, springs[k], p) != want || f64(got[k]) != want { bad += 1 }
		}
	}

	godot.joints_disable_collisions_2d(f.joints[:], false)
	for i in 0 ..< JOINTS_2D {
		PhysicsServer2D.joint_disable_collisions_between_bodies(ps, f.twins[i], false)
		if PhysicsServer2D.joint_is_disabled_collisions_between_bodies(ps, f.joints[i]) != PhysicsServer2D.joint_is_disabled_collisions_between_bodies(ps, f.twins[i]) { bad += 1 }
	}
	// Only the bulk-made joints hold the bodies while the space steps.
	godot.joints_free_2d(f.twins[:])
	return
}

// Counts the hung bodies that moved more than JOINT_SLACK_2D pixels from where they started, and the
// free body if it fell less than JOINT_FALL_2D, then frees the joints, the bodies and the shape.
bag_joints_done_2d :: proc() -> (bad: i64) {
	f := &joint_test_2d
	states: [JOINTS_2D + 1]godot.PhysicsDirectBodyState2D
	godot.physics_body_states_2d(f.hung[:], states[:JOINTS_2D])
	godot.physics_body_states_2d(f.free_body[:], states[JOINTS_2D:])
	ts: [JOINTS_2D + 1]godot.Transform2D
	godot.physics_get_transforms_2d(states[:], ts[:])
	for i in 0 ..< JOINTS_2D {
		d := ts[i].origin - f.starts[i]
		if !(Vector2.length(&d) <= JOINT_SLACK_2D) { bad += 1 }
	}
	if ts[JOINTS_2D].origin.y - f.starts[JOINTS_2D].y < JOINT_FALL_2D { bad += 1 }
	godot.joints_free_2d(f.joints[:])
	godot.physics_bodies_free_2d(f.hung[:])
	godot.physics_bodies_free_2d(f.anchors[:])
	godot.physics_bodies_free_2d(f.free_body[:])
	PhysicsServer2D.free_rid(PhysicsServer2D.singleton(), f.shape)
	return
}

JOINT_SLACK_2D :: 5
JOINT_FALL_2D :: 20

// The bare particle systems `particles_place` made for particles_render_test.gd, which reads back
// what they drew.
PARTICLE_EMITTERS :: 4
particle_test_systems, particle_test_instances: [PARTICLE_EMITTERS]godot.RID

// Makes four particle systems in `scenario` through `particles_make`, each running
// `process_material` and drawing `mesh`, with 1 particle, and moves their instances half a unit
// above (x, z) = (-6, 0), (0, 0), (6, 0) and (-6, 6) with `instances_set_transforms`. Raises each
// to 4 particles with `particles_set_amounts`, gives them lifetimes of 100, 100, 0.2 and 100
// seconds with `particles_set_lifetimes`, and starts all but the second with
// `particles_set_emitting`. Stop them with `particles_stop`; free with `particles_done`.
bag_particles_place :: proc(self: ^Bag, scenario, process_material, mesh: godot.RID) {
	systems, instances := particle_test_systems[:], particle_test_instances[:]
	godot.particles_make(scenario, process_material, mesh, 1, systems, instances)
	ts: [PARTICLE_EMITTERS]godot.Transform3D
	places := [PARTICLE_EMITTERS]godot.Vector3{{-6, 0.5, 0}, {0, 0.5, 0}, {6, 0.5, 0}, {-6, 0.5, 6}}
	for &t, i in ts { t = {basis = godot.Basis_IDENTITY, origin = places[i]} }
	godot.instances_set_transforms(instances, ts[:])
	amounts := [PARTICLE_EMITTERS]i32{4, 4, 4, 4}
	godot.particles_set_amounts(systems, amounts[:])
	lifetimes := [PARTICLE_EMITTERS]f32{100, 100, 0.2, 100}
	godot.particles_set_lifetimes(systems, lifetimes[:])
	emitting := [PARTICLE_EMITTERS]bool{true, false, true, true}
	godot.particles_set_emitting(systems, emitting[:])
}

// Stops the first, third and fourth systems emitting, through sub-slices; the particles they have
// out live out their lifetimes, except the fourth's, which its new amount of 5 then clears.
bag_particles_stop :: proc(self: ^Bag) {
	off := [2]bool{false, false}
	godot.particles_set_emitting(particle_test_systems[0:1], off[:1])
	godot.particles_set_emitting(particle_test_systems[2:], off[:])
	five := [1]i32{5}
	godot.particles_set_amounts(particle_test_systems[3:], five[:])
}

bag_particles_done :: proc(self: ^Bag) { godot.particles_free(particle_test_systems[:], particle_test_instances[:]) }

// The bare emitters and colliders `particle_colliders_place` made for
// particle_colliders_render_test.gd, which reads back what the emitters drew.
collider_test_systems, collider_test_instances: [4]godot.RID
collider_test_boxes, collider_test_box_instances: [2]godot.RID
collider_test_spheres, collider_test_sphere_instances: [1]godot.RID

// Makes four emitters in `scenario` through `particles_make`, running `process_material` and
// drawing `mesh`, 8 particles a second each, half a unit above (x, z) = (-6, 0), (0, 0), (6, 0)
// and (-6, 6), all emitting. Makes two box colliders and one sphere collider through
// `particle_colliders_make` and places them with `instances_set_transforms`: the first box over
// the first emitter, with the half extents of 1.5 `particle_colliders_set_box_extents` gives it;
// the sphere 1.2 units off the second emitter, with a radius of 0.05; the second box 1.2 units off
// the fourth, with half extents of 0.05. Move and grow them with `particle_colliders_shift`; free
// with `particle_colliders_done`.
bag_particle_colliders_place :: proc(self: ^Bag, scenario, process_material, mesh: godot.RID) {
	godot.particles_make(scenario, process_material, mesh, 8, collider_test_systems[:], collider_test_instances[:])
	places := [4]godot.Vector3{{-6, 0.5, 0}, {0, 0.5, 0}, {6, 0.5, 0}, {-6, 0.5, 6}}
	ts: [4]godot.Transform3D
	for &t, i in ts { t = {basis = godot.Basis_IDENTITY, origin = places[i]} }
	godot.instances_set_transforms(collider_test_instances[:], ts[:])
	emitting := [4]bool{true, true, true, true}
	godot.particles_set_emitting(collider_test_systems[:], emitting[:])
	godot.particle_colliders_make(.PARTICLES_COLLISION_TYPE_BOX_COLLIDE, scenario, collider_test_boxes[:], collider_test_box_instances[:])
	godot.particle_colliders_make(.PARTICLES_COLLISION_TYPE_SPHERE_COLLIDE, scenario, collider_test_spheres[:], collider_test_sphere_instances[:])
	box_ts := [2]godot.Transform3D{ts[0], ts[3]}
	box_ts[1].origin.x += 1.2
	godot.instances_set_transforms(collider_test_box_instances[:], box_ts[:])
	extents := [2]godot.Vector3{{1.5, 1.5, 1.5}, {0.05, 0.05, 0.05}}
	godot.particle_colliders_set_box_extents(collider_test_boxes[:], extents[:])
	sphere_ts := [1]godot.Transform3D{ts[1]}
	sphere_ts[0].origin.x += 1.2
	godot.instances_set_transforms(collider_test_sphere_instances[:], sphere_ts[:])
	radii := [1]f32{0.05}
	godot.particle_colliders_set_sphere_radii(collider_test_spheres[:], radii[:])
}

// Moves the first box from over the first emitter to over the third, grows the sphere to a radius
// of 1.5 and the second box to half extents of 1.5, so each reaches its emitter, through
// sub-slices.
bag_particle_colliders_shift :: proc(self: ^Bag) {
	over := [1]godot.Transform3D{{basis = godot.Basis_IDENTITY, origin = {6, 0.5, 0}}}
	godot.instances_set_transforms(collider_test_box_instances[0:1], over[:])
	big := [1]godot.Vector3{{1.5, 1.5, 1.5}}
	godot.particle_colliders_set_box_extents(collider_test_boxes[1:], big[:])
	radii := [1]f32{1.5}
	godot.particle_colliders_set_sphere_radii(collider_test_spheres[:], radii[:])
}

bag_particle_colliders_done :: proc(self: ^Bag) {
	godot.particle_colliders_free(collider_test_boxes[:], collider_test_box_instances[:])
	godot.particle_colliders_free(collider_test_spheres[:], collider_test_sphere_instances[:])
	godot.particles_free(collider_test_systems[:], collider_test_instances[:])
}

// The bare emitters and height fields `particle_height_fields_place` made for
// particle_height_fields_render_test.gd, which reads back what the emitters drew.
height_field_test_systems, height_field_test_instances: [4]godot.RID
height_field_test_fields, height_field_test_field_instances: [4]godot.RID

// Makes four emitters in `scenario` through `particles_make`, running `process_material` and
// drawing `mesh`, 8 particles a second each, half a unit above (x, z) = (-8, -4), (0, -4), (8, -4)
// and (-8, 4), all emitting, and a height field centered under each through
// `particle_colliders_make`, its half extents 1.5 across and 2 up and down. Their masks take in
// render layer 2 only, but the second's, which takes in layer 3. Change them with `particle_height_fields_shift`; free with
// `particle_height_fields_done`.
bag_particle_height_fields_place :: proc(self: ^Bag, scenario, process_material, mesh: godot.RID) {
	godot.particles_make(scenario, process_material, mesh, 8, height_field_test_systems[:], height_field_test_instances[:])
	places := [4]godot.Vector3{{-8, 0.5, -4}, {0, 0.5, -4}, {8, 0.5, -4}, {-8, 0.5, 4}}
	ts: [4]godot.Transform3D
	for &t, i in ts { t = {basis = godot.Basis_IDENTITY, origin = places[i]} }
	godot.instances_set_transforms(height_field_test_instances[:], ts[:])
	emitting := [4]bool{true, true, true, true}
	godot.particles_set_emitting(height_field_test_systems[:], emitting[:])
	godot.particle_colliders_make(.PARTICLES_COLLISION_TYPE_HEIGHTFIELD_COLLIDE, scenario, height_field_test_fields[:], height_field_test_field_instances[:])
	for &t in ts { t.origin.y = 0 }
	godot.instances_set_transforms(height_field_test_field_instances[:], ts[:])
	extents := [4]godot.Vector3{{1.5, 2, 1.5}, {1.5, 2, 1.5}, {1.5, 2, 1.5}, {1.5, 2, 1.5}}
	godot.particle_colliders_set_box_extents(height_field_test_fields[:], extents[:])
	masks := [4]u32{0b10, 0b100, 0b10, 0b10}
	godot.particle_height_fields_set_masks(height_field_test_fields[:], masks[:])
}

// Drops the first height field to a resolution of 256, has the second's mask take in render
// layers 2 and 3, and has the third take in the geometry anew, through sub-slices; leaves the
// fourth alone.
bag_particle_height_fields_shift :: proc(self: ^Bag) {
	resolutions := [1]godot.RenderingServer_ParticlesCollisionHeightfieldResolution{.PARTICLES_COLLISION_HEIGHTFIELD_RESOLUTION_256}
	godot.particle_height_fields_set_resolutions(height_field_test_fields[0:1], resolutions[:])
	masks := [1]u32{0b110}
	godot.particle_height_fields_set_masks(height_field_test_fields[1:2], masks[:])
	godot.particle_height_fields_update(height_field_test_fields[2:3])
}

bag_particle_height_fields_done :: proc(self: ^Bag) {
	godot.particle_colliders_free(height_field_test_fields[:], height_field_test_field_instances[:])
	godot.particles_free(height_field_test_systems[:], height_field_test_instances[:])
}

// The bare emitters, SDF colliders and vector field `particle_fields_place` made for
// particle_fields_render_test.gd, which reads back what the emitters drew.
field_test_systems, field_test_instances: [3]godot.RID
field_test_sdfs, field_test_sdf_instances: [2]godot.RID
field_test_vectors, field_test_vector_instances: [1]godot.RID

// Makes three emitters in `scenario` through `particles_make`, running `process_material` and
// drawing `mesh`, 8 particles a second each, half a unit above (x, z) = (-8, -4), (0, -4) and
// (-8, 4), all emitting. Through `particle_colliders_make`, centers an SDF collider with half
// extents of 1.5 on each of the first two, reading the field textures `first` and `second`, and a
// vector field with half extents of 3 and a strength of 4 on the third, reading `vector`. Change
// the textures with `particle_fields_swap`; free with `particle_fields_done`.
bag_particle_fields_place :: proc(self: ^Bag, scenario, process_material, mesh, first, second, vector: godot.RID) {
	godot.particles_make(scenario, process_material, mesh, 8, field_test_systems[:], field_test_instances[:])
	places := [3]godot.Vector3{{-8, 0.5, -4}, {0, 0.5, -4}, {-8, 0.5, 4}}
	ts: [3]godot.Transform3D
	for &t, i in ts { t = {basis = godot.Basis_IDENTITY, origin = places[i]} }
	godot.instances_set_transforms(field_test_instances[:], ts[:])
	emitting := [3]bool{true, true, true}
	godot.particles_set_emitting(field_test_systems[:], emitting[:])
	godot.particle_colliders_make(.PARTICLES_COLLISION_TYPE_SDF_COLLIDE, scenario, field_test_sdfs[:], field_test_sdf_instances[:])
	godot.instances_set_transforms(field_test_sdf_instances[:], ts[:2])
	sdf_extents := [2]godot.Vector3{{1.5, 1.5, 1.5}, {1.5, 1.5, 1.5}}
	godot.particle_colliders_set_box_extents(field_test_sdfs[:], sdf_extents[:])
	sdf_textures := [2]godot.RID{first, second}
	godot.particle_colliders_set_field_textures(field_test_sdfs[:], sdf_textures[:])
	godot.particle_colliders_make(.PARTICLES_COLLISION_TYPE_VECTOR_FIELD_ATTRACT, scenario, field_test_vectors[:], field_test_vector_instances[:])
	godot.instances_set_transforms(field_test_vector_instances[:], ts[2:])
	vector_extents := [1]godot.Vector3{{3, 3, 3}}
	godot.particle_colliders_set_box_extents(field_test_vectors[:], vector_extents[:])
	strengths := [1]f32{4}
	godot.particle_attractors_set_strengths(field_test_vectors[:], strengths[:])
	vector_textures := [1]godot.RID{vector}
	godot.particle_colliders_set_field_textures(field_test_vectors[:], vector_textures[:])
}

// Gives the SDF colliders the field textures `first` and `second`, and the vector field `vector`.
bag_particle_fields_swap :: proc(self: ^Bag, first, second, vector: godot.RID) {
	sdf_textures := [2]godot.RID{first, second}
	godot.particle_colliders_set_field_textures(field_test_sdfs[:], sdf_textures[:])
	vector_textures := [1]godot.RID{vector}
	godot.particle_colliders_set_field_textures(field_test_vectors[:], vector_textures[:])
}

bag_particle_fields_done :: proc(self: ^Bag) {
	godot.particle_colliders_free(field_test_vectors[:], field_test_vector_instances[:])
	godot.particle_colliders_free(field_test_sdfs[:], field_test_sdf_instances[:])
	godot.particles_free(field_test_systems[:], field_test_instances[:])
}

// The bare emitters `particle_cycles_place` made for particle_cycles_render_test.gd, which reads
// back what they drew.
cycle_test_systems, cycle_test_instances: [5]godot.RID

// Makes five emitters in `scenario` through `particles_make`, running `process_material` and
// drawing `mesh`, half a unit above (x, z) = (-10, -6), (-10, 0), (-6, -6), (-6, 0) and (-6, 6),
// all emitting, each with one emission setting:
// - the first one-shot, with 1 particle living 1 second;
// - the second with an amount ratio of 0, its 1 particle living 100 seconds;
// - the third run 3 seconds ahead, its 1 particle living 100 seconds;
// - the fourth with an explosiveness of 1, its 2 particles living 4 seconds;
// - the fifth with a randomness of 1, its 3 particles living 3 seconds.
// Free with `particle_cycles_done`.
bag_particle_cycles_place :: proc(self: ^Bag, scenario, process_material, mesh: godot.RID) {
	godot.particles_make(scenario, process_material, mesh, 1, cycle_test_systems[:], cycle_test_instances[:])
	places := [5]godot.Vector3{{-10, 0.5, -6}, {-10, 0.5, 0}, {-6, 0.5, -6}, {-6, 0.5, 0}, {-6, 0.5, 6}}
	ts: [5]godot.Transform3D
	for &t, i in ts { t = {basis = godot.Basis_IDENTITY, origin = places[i]} }
	godot.instances_set_transforms(cycle_test_instances[:], ts[:])
	amounts := [5]i32{1, 1, 1, 2, 3}
	godot.particles_set_amounts(cycle_test_systems[:], amounts[:])
	lifetimes := [5]f32{1, 100, 100, 4, 3}
	godot.particles_set_lifetimes(cycle_test_systems[:], lifetimes[:])
	one_shot := [1]bool{true}
	godot.particles_set_one_shots(cycle_test_systems[0:1], one_shot[:])
	amount_ratios := [1]f32{0}
	godot.particles_set_amount_ratios(cycle_test_systems[1:2], amount_ratios[:])
	pre_process_times := [1]f32{3}
	godot.particles_set_pre_process_times(cycle_test_systems[2:3], pre_process_times[:])
	explosiveness := [1]f32{1}
	godot.particles_set_explosiveness_ratios(cycle_test_systems[3:4], explosiveness[:])
	randomness := [1]f32{1}
	godot.particles_set_randomness_ratios(cycle_test_systems[4:5], randomness[:])
	emitting := [5]bool{true, true, true, true, true}
	godot.particles_set_emitting(cycle_test_systems[:], emitting[:])
}

bag_particle_cycles_done :: proc(self: ^Bag) {
	godot.particles_free(cycle_test_systems[:], cycle_test_instances[:])
}

// The bare emitters `particle_steps_place` made for particle_steps_render_test.gd, which reads
// back what they drew.
step_test_systems, step_test_instances: [3]godot.RID
step_test_ending, step_test_ending_instances: [1]godot.RID

// Makes four emitters in `scenario` through `particles_make`, drawing `mesh` half a unit above
// (x, z) = (-10, -6), (-10, -2), (-10, 2) and (-10, 6), all emitting:
// - the first three running `process_material`: the first at 2 fixed steps a second, not
//   interpolated, the second at 2 interpolated, both with 1 particle living 100 seconds; the
//   third at 1 step a second, not interpolated, with fractional deltas, its 4 particles living 6
//   seconds;
// - the fourth running `shrinking_material`, its 1 particle living 100 seconds, interpolated to
//   the end of its life at once.
// Free with `particle_steps_done`.
bag_particle_steps_place :: proc(self: ^Bag, scenario, process_material, shrinking_material, mesh: godot.RID) {
	godot.particles_make(scenario, process_material, mesh, 1, step_test_systems[:], step_test_instances[:])
	godot.particles_make(scenario, shrinking_material, mesh, 1, step_test_ending[:], step_test_ending_instances[:])
	places := [4]godot.Vector3{{-10, 0.5, -6}, {-10, 0.5, -2}, {-10, 0.5, 2}, {-10, 0.5, 6}}
	ts: [4]godot.Transform3D
	for &t, i in ts { t = {basis = godot.Basis_IDENTITY, origin = places[i]} }
	godot.instances_set_transforms(step_test_instances[:], ts[:3])
	godot.instances_set_transforms(step_test_ending_instances[:], ts[3:])
	amounts := [3]i32{1, 1, 4}
	godot.particles_set_amounts(step_test_systems[:], amounts[:])
	lifetimes := [3]f32{100, 100, 6}
	godot.particles_set_lifetimes(step_test_systems[:], lifetimes[:])
	ending_lifetimes := [1]f32{100}
	godot.particles_set_lifetimes(step_test_ending[:], ending_lifetimes[:])
	fps := [3]i32{2, 2, 1}
	godot.particles_set_fixed_fps(step_test_systems[:], fps[:])
	interpolate := [3]bool{false, true, false}
	godot.particles_set_interpolations(step_test_systems[:], interpolate[:])
	fractional := [1]bool{true}
	godot.particles_set_fractional_deltas(step_test_systems[2:3], fractional[:])
	to_end := [1]f32{1}
	godot.particles_set_interp_to_ends(step_test_ending[:], to_end[:])
	emitting := [3]bool{true, true, true}
	godot.particles_set_emitting(step_test_systems[:], emitting[:])
	godot.particles_set_emitting(step_test_ending[:], emitting[:1])
}

bag_particle_steps_done :: proc(self: ^Bag) {
	godot.particles_free(step_test_ending[:], step_test_ending_instances[:])
	godot.particles_free(step_test_systems[:], step_test_instances[:])
}

// The bare emitters `particle_orders_place` made for particle_orders_render_test.gd, which reads
// back what they drew.
order_test_aligned, order_test_aligned_instances: [3]godot.RID
order_test_ordered, order_test_ordered_instances: [4]godot.RID

// Makes seven emitters in `scenario` through `particles_make`, all emitting:
// - three running `turned_material` and drawing `bar`, 1 particle each living 100 seconds, half a
//   unit above (x, z) = (-8, -6), (-2, -6) and (4, -6), aligned y to velocity, as a local
//   billboard keeping x, and as a z billboard turned by no CUSTOM channel;
// - four running `rising_material` and drawing `cube`, 2 particles each living 2 seconds, half a
//   unit above (-9, 2), (-4, 2), (1, 2) and (6, 2), drawn by index, by lifetime, by reverse
//   lifetime and by view depth.
// Free with `particle_orders_done`.
bag_particle_orders_place :: proc(self: ^Bag, scenario, turned_material, rising_material, bar, cube: godot.RID) {
	godot.particles_make(scenario, turned_material, bar, 1, order_test_aligned[:], order_test_aligned_instances[:])
	godot.particles_make(scenario, rising_material, cube, 2, order_test_ordered[:], order_test_ordered_instances[:])
	places := [7]godot.Vector3{{-8, 0.5, -6}, {-2, 0.5, -6}, {4, 0.5, -6}, {-9, 0.5, 2}, {-4, 0.5, 2}, {1, 0.5, 2}, {6, 0.5, 2}}
	ts: [7]godot.Transform3D
	for &t, i in ts { t = {basis = godot.Basis_IDENTITY, origin = places[i]} }
	godot.instances_set_transforms(order_test_aligned_instances[:], ts[:3])
	godot.instances_set_transforms(order_test_ordered_instances[:], ts[3:])
	aligned_lifetimes := [3]f32{100, 100, 100}
	godot.particles_set_lifetimes(order_test_aligned[:], aligned_lifetimes[:])
	ordered_lifetimes := [4]f32{2, 2, 2, 2}
	godot.particles_set_lifetimes(order_test_ordered[:], ordered_lifetimes[:])
	aligns := [3]godot.RenderingServer_ParticlesTransformAlign{.PARTICLES_TRANSFORM_ALIGN_Y_TO_VELOCITY, .PARTICLES_TRANSFORM_ALIGN_LOCAL_BILLBOARD, .PARTICLES_TRANSFORM_ALIGN_Z_BILLBOARD}
	godot.particles_set_transform_aligns(order_test_aligned[:], aligns[:])
	axes := [1]godot.RenderingServer_ParticlesTransformAlignAxis{.PARTICLES_ALIGN_AXIS_X}
	godot.particles_set_transform_align_axes(order_test_aligned[1:2], axes[:])
	filters := [1]godot.RenderingServer_ParticlesTransformAlignCustomSrc{.PARTICLES_ALIGN_CHANNEL_FILTER_DISABLED}
	godot.particles_set_transform_align_channel_filters(order_test_aligned[2:3], filters[:])
	orders := [4]godot.RenderingServer_ParticlesDrawOrder{.PARTICLES_DRAW_ORDER_INDEX, .PARTICLES_DRAW_ORDER_LIFETIME, .PARTICLES_DRAW_ORDER_REVERSE_LIFETIME, .PARTICLES_DRAW_ORDER_VIEW_DEPTH}
	godot.particles_set_draw_orders(order_test_ordered[:], orders[:])
	emitting := [4]bool{true, true, true, true}
	godot.particles_set_emitting(order_test_aligned[:], emitting[:3])
	godot.particles_set_emitting(order_test_ordered[:], emitting[:])
}

bag_particle_orders_done :: proc(self: ^Bag) {
	godot.particles_free(order_test_ordered[:], order_test_ordered_instances[:])
	godot.particles_free(order_test_aligned[:], order_test_aligned_instances[:])
}

// The bare emitters and sphere colliders `particle_queries_place` made for
// particle_queries_render_test.gd, which reads back what the emitters drew and what the server
// says of them.
query_test_asked, query_test_asked_instances: [2]godot.RID
query_test_far, query_test_far_instances: [1]godot.RID
query_test_touching, query_test_touching_instances: [4]godot.RID
query_test_spheres, query_test_sphere_instances: [4]godot.RID

// Makes seven emitters in `scenario` through `particles_make`, 1 particle each living 100
// seconds:
// - two running `still_material` and drawing `mesh`, half a unit above (x, z) = (-8, -6) and
//   (-2, -6), the first emitting and the second never;
// - one running `moving_material` and drawing `mesh`, emitting, half a unit above (100, 0), where
//   no camera sees it: `particle_queries_process` has it run;
// - four running `still_material` and drawing `mesh`, emitting, half a unit above (-8, 2), (-2, 2),
//   (-8, 6) and (-2, 6). Through `particle_colliders_make`, a sphere collider of radius 1 stands
//   1.5 units right of each of the first two, and one centred on each of the last two. The first
//   is 2 units large to colliders, and the third's sphere acts on no render layer.
// Free with `particle_queries_done`.
bag_particle_queries_place :: proc(self: ^Bag, scenario, still_material, moving_material, mesh: godot.RID) {
	godot.particles_make(scenario, still_material, mesh, 1, query_test_asked[:], query_test_asked_instances[:])
	godot.particles_make(scenario, moving_material, mesh, 1, query_test_far[:], query_test_far_instances[:])
	godot.particles_make(scenario, still_material, mesh, 1, query_test_touching[:], query_test_touching_instances[:])
	godot.particle_colliders_make(.PARTICLES_COLLISION_TYPE_SPHERE_COLLIDE, scenario, query_test_spheres[:], query_test_sphere_instances[:])
	places := [11]godot.Vector3{{-8, 0.5, -6}, {-2, 0.5, -6}, {100, 0.5, 0}, {-8, 0.5, 2}, {-2, 0.5, 2}, {-8, 0.5, 6}, {-2, 0.5, 6}, {-6.5, 0.5, 2}, {-0.5, 0.5, 2}, {-8, 0.5, 6}, {-2, 0.5, 6}}
	ts: [11]godot.Transform3D
	for &t, i in ts { t = {basis = godot.Basis_IDENTITY, origin = places[i]} }
	godot.instances_set_transforms(query_test_asked_instances[:], ts[0:2])
	godot.instances_set_transforms(query_test_far_instances[:], ts[2:3])
	godot.instances_set_transforms(query_test_touching_instances[:], ts[3:7])
	godot.instances_set_transforms(query_test_sphere_instances[:], ts[7:])
	lifetimes := [4]f32{100, 100, 100, 100}
	godot.particles_set_lifetimes(query_test_asked[:], lifetimes[:2])
	godot.particles_set_lifetimes(query_test_far[:], lifetimes[:1])
	godot.particles_set_lifetimes(query_test_touching[:], lifetimes[:])
	radii := [4]f32{1, 1, 1, 1}
	godot.particle_colliders_set_sphere_radii(query_test_spheres[:], radii[:])
	sizes := [1]f32{2}
	godot.particles_set_collision_base_sizes(query_test_touching[0:1], sizes[:])
	masks := [1]u32{0}
	godot.particle_colliders_set_cull_masks(query_test_spheres[2:3], masks[:])
	emitting := [4]bool{true, true, true, true}
	godot.particles_set_emitting(query_test_asked[0:1], emitting[:1])
	godot.particles_set_emitting(query_test_far[:], emitting[:1])
	godot.particles_set_emitting(query_test_touching[:], emitting[:])
}

// Has the emitter out of sight run a step on the next frame. Call it every frame.
bag_particle_queries_process :: proc(self: ^Bag) { godot.particles_request_process(query_test_far[:]) }

// What the server says of the emitters: whether each of the first two is set emitting, whether
// each is inactive, then the out-of-sight emitter's current box, its least x and its size along x.
bag_particle_queries_read :: proc(self: ^Bag) -> godot.PackedFloat32Array {
	emitting, inactive: [2]bool
	godot.particles_get_emitting(query_test_asked[:], emitting[:])
	godot.particles_are_inactive(query_test_asked[:], inactive[:])
	boxes: [1]godot.AABB
	godot.particles_get_current_aabbs(query_test_far[:], boxes[:])
	out := [6]f32{f32(int(emitting[0])), f32(int(emitting[1])), f32(int(inactive[0])), f32(int(inactive[1])), f32(boxes[0].position.x), f32(boxes[0].size.x)}
	return godot.packed_of(out[:])
}

bag_particle_queries_done :: proc(self: ^Bag) {
	godot.particle_colliders_free(query_test_spheres[:], query_test_sphere_instances[:])
	godot.particles_free(query_test_touching[:], query_test_touching_instances[:])
	godot.particles_free(query_test_far[:], query_test_far_instances[:])
	godot.particles_free(query_test_asked[:], query_test_asked_instances[:])
}

// The bare emitters and attractors `particle_attractors_place` made for
// particle_attractors_render_test.gd, which reads back what the emitters drew.
attractor_test_systems, attractor_test_instances: [4]godot.RID
attractor_test_spheres, attractor_test_sphere_instances: [2]godot.RID
attractor_test_boxes, attractor_test_box_instances: [2]godot.RID

// Makes four emitters in `scenario` through `particles_make`, running `process_material` and
// drawing `mesh`, each with 4 particles that live 100 seconds, half a unit above (x, z) = (-6, 0),
// (0, 0), (6, 0) and (-6, 6), all emitting. Makes two sphere and two box attractors through
// `particle_colliders_make`, all of radius or half extents 3 and strength 0, placed with
// `instances_set_transforms`: the first sphere 2 units +x of the first emitter, the second sphere
// on the second emitter with a directionality of 1, the first box 2 units +x of the third emitter
// with an attenuation of 30, the second box 2 units +x of the fourth. Start them pulling with
// `particle_attractors_pull`; free with `particle_attractors_done`.
bag_particle_attractors_place :: proc(self: ^Bag, scenario, process_material, mesh: godot.RID) {
	godot.particles_make(scenario, process_material, mesh, 4, attractor_test_systems[:], attractor_test_instances[:])
	places := [4]godot.Vector3{{-6, 0.5, 0}, {0, 0.5, 0}, {6, 0.5, 0}, {-6, 0.5, 6}}
	ts: [4]godot.Transform3D
	for &t, i in ts { t = {basis = godot.Basis_IDENTITY, origin = places[i]} }
	godot.instances_set_transforms(attractor_test_instances[:], ts[:])
	lifetimes := [4]f32{100, 100, 100, 100}
	godot.particles_set_lifetimes(attractor_test_systems[:], lifetimes[:])
	emitting := [4]bool{true, true, true, true}
	godot.particles_set_emitting(attractor_test_systems[:], emitting[:])
	godot.particle_colliders_make(.PARTICLES_COLLISION_TYPE_SPHERE_ATTRACT, scenario, attractor_test_spheres[:], attractor_test_sphere_instances[:])
	godot.particle_colliders_make(.PARTICLES_COLLISION_TYPE_BOX_ATTRACT, scenario, attractor_test_boxes[:], attractor_test_box_instances[:])
	sphere_ts := [2]godot.Transform3D{ts[0], ts[1]}
	sphere_ts[0].origin.x += 2
	godot.instances_set_transforms(attractor_test_sphere_instances[:], sphere_ts[:])
	box_ts := [2]godot.Transform3D{ts[2], ts[3]}
	for &t in box_ts { t.origin.x += 2 }
	godot.instances_set_transforms(attractor_test_box_instances[:], box_ts[:])
	radii := [2]f32{3, 3}
	godot.particle_colliders_set_sphere_radii(attractor_test_spheres[:], radii[:])
	extents := [2]godot.Vector3{{3, 3, 3}, {3, 3, 3}}
	godot.particle_colliders_set_box_extents(attractor_test_boxes[:], extents[:])
	zero := [2]f32{0, 0}
	godot.particle_attractors_set_strengths(attractor_test_spheres[:], zero[:])
	godot.particle_attractors_set_strengths(attractor_test_boxes[:], zero[:])
	one := [1]f32{1}
	godot.particle_attractors_set_directionalities(attractor_test_spheres[1:], one[:])
	thirty := [1]f32{30}
	godot.particle_attractors_set_attenuations(attractor_test_boxes[0:1], thirty[:])
}

// Gives every attractor a strength of 100.
bag_particle_attractors_pull :: proc(self: ^Bag) {
	hundred := [2]f32{100, 100}
	godot.particle_attractors_set_strengths(attractor_test_spheres[:], hundred[:])
	godot.particle_attractors_set_strengths(attractor_test_boxes[:], hundred[:])
}

bag_particle_attractors_done :: proc(self: ^Bag) {
	godot.particle_colliders_free(attractor_test_spheres[:], attractor_test_sphere_instances[:])
	godot.particle_colliders_free(attractor_test_boxes[:], attractor_test_box_instances[:])
	godot.particles_free(attractor_test_systems[:], attractor_test_instances[:])
}

// The bare emitters `particle_timing_place` made for particle_timing_render_test.gd, which reads
// back where their particles went.
timing_test_systems, timing_test_instances: [4]godot.RID

// Makes four emitters in `scenario` through `particles_make`, running `process_material` and
// drawing `mesh`, each with 4 particles that live 100 seconds, half a unit above (x, z) = (-10,
// -6), (-10, -2), (-10, 2) and (-10, 6), all emitting at speed 1. Change their timing with
// `particle_timing_shift`; free with `particle_timing_done`.
bag_particle_timing_place :: proc(self: ^Bag, scenario, process_material, mesh: godot.RID) {
	godot.particles_make(scenario, process_material, mesh, 4, timing_test_systems[:], timing_test_instances[:])
	ts: [4]godot.Transform3D
	for &t, i in ts { t = {basis = godot.Basis_IDENTITY, origin = {-10, 0.5, -6 + 4 * f32(i)}} }
	godot.instances_set_transforms(timing_test_instances[:], ts[:])
	lifetimes := [4]f32{100, 100, 100, 100}
	godot.particles_set_lifetimes(timing_test_systems[:], lifetimes[:])
	emitting := [4]bool{true, true, true, true}
	godot.particles_set_emitting(timing_test_systems[:], emitting[:])
}

// Freezes the first emitter's particles with a speed scale of 0, runs the second's at 3, and runs
// the third's 3 seconds ahead.
bag_particle_timing_shift :: proc(self: ^Bag) {
	scales := [2]f32{0, 3}
	godot.particles_set_speed_scales(timing_test_systems[0:2], scales[:])
	ahead := [1]f32{3}
	godot.particles_request_process_times(timing_test_systems[2:3], ahead[:])
}

bag_particle_timing_done :: proc(self: ^Bag) {
	godot.particles_free(timing_test_systems[:], timing_test_instances[:])
}

// The bare emitters `particle_emission_place` made for particle_emission_render_test.gd, which
// reads back where their particles went.
emission_test_systems, emission_test_instances: [4]godot.RID

// Makes four emitters in `scenario` through `particles_make`, running `process_material` and
// drawing `mesh`, each with 4 particles that live 100 seconds, half a unit above (x, z) = (-6, -6),
// (-6, -2), (-6, 2) and (-6, 6), all emitting. The first runs in world coordinates, the second in
// local ones; the third's emitter moves at 2 units a second along +x and the fourth's stands
// still. Move the first two with `particle_emission_move`; free with `particle_emission_done`.
bag_particle_emission_place :: proc(self: ^Bag, scenario, process_material, mesh: godot.RID) {
	godot.particles_make(scenario, process_material, mesh, 4, emission_test_systems[:], emission_test_instances[:])
	ts: [4]godot.Transform3D
	for &t, i in ts { t = {basis = godot.Basis_IDENTITY, origin = {-6, 0.5, -6 + 4 * f32(i)}} }
	godot.instances_set_transforms(emission_test_instances[:], ts[:])
	lifetimes := [4]f32{100, 100, 100, 100}
	godot.particles_set_lifetimes(emission_test_systems[:], lifetimes[:])
	local := [2]bool{false, true}
	godot.particles_set_local_coordinates(emission_test_systems[0:2], local[:])
	velocities := [2]godot.Vector3{{2, 0, 0}, {0, 0, 0}}
	godot.particles_set_emitter_velocities(emission_test_systems[2:4], velocities[:])
	emitting := [4]bool{true, true, true, true}
	godot.particles_set_emitting(emission_test_systems[:], emitting[:])
}

// Moves the first two emitters 6 units along +x.
bag_particle_emission_move :: proc(self: ^Bag) {
	ts: [2]godot.Transform3D
	for &t, i in ts { t = {basis = godot.Basis_IDENTITY, origin = {0, 0.5, -6 + 4 * f32(i)}} }
	godot.instances_set_transforms(emission_test_instances[0:2], ts[:])
}

bag_particle_emission_done :: proc(self: ^Bag) {
	godot.particles_free(emission_test_systems[:], emission_test_instances[:])
}

// The bare emitters `particle_draw_place` made for particle_draw_render_test.gd, which reads back
// what they drew.
draw_test_systems, draw_test_instances: [3]godot.RID

// Makes three emitters in `scenario` through `particles_make`, each with 4 particles that live 100
// seconds, all emitting: the first two run `still_material` and draw `box`, half a unit above (x,
// z) = (-6, -6) and (-6, -2); the third runs `moving_material` and draws `tube`, a trail mesh, half
// a unit above (-10, 2), bent through the bind poses of a trail mesh of 5 sections 0.2 long,
// TubeTrailMesh's default, once trails are on. Without `trails`, for a renderer that has none and
// warns when handed bind poses, it leaves the bind poses unset. Change how they draw with
// `particle_draw_change`; free with `particle_draw_done`.
bag_particle_draw_place :: proc(self: ^Bag, scenario, still_material, moving_material, box, tube: godot.RID, trails: bool) {
	godot.particles_make(scenario, still_material, box, 4, draw_test_systems[0:2], draw_test_instances[0:2])
	godot.particles_make(scenario, moving_material, tube, 4, draw_test_systems[2:3], draw_test_instances[2:3])
	ts := [3]godot.Transform3D{
		{basis = godot.Basis_IDENTITY, origin = {-6, 0.5, -6}},
		{basis = godot.Basis_IDENTITY, origin = {-6, 0.5, -2}},
		{basis = godot.Basis_IDENTITY, origin = {-10, 0.5, 2}},
	}
	godot.instances_set_transforms(draw_test_instances[:], ts[:])
	lifetimes := [3]f32{100, 100, 100}
	godot.particles_set_lifetimes(draw_test_systems[:], lifetimes[:])
	emitting := [3]bool{true, true, true}
	godot.particles_set_emitting(draw_test_systems[:], emitting[:])
	if !trails { return }
	poses: [6]godot.Transform3D
	godot.particle_trail_bind_poses(0.2, poses[:])
	godot.particles_set_trail_bind_poses(draw_test_systems[2:3], poses[:])
}

// Swaps the first emitter's mesh for `big_box`, gives the second a second draw pass drawing
// `big_box`, and, with `trails`, turns on the third's trails, 1 second long.
bag_particle_draw_change :: proc(self: ^Bag, big_box: godot.RID, trails: bool) {
	first := [1]godot.RID{big_box}
	godot.particles_set_draw_pass_meshes(draw_test_systems[0:1], 0, first[:], nil)
	counts := [1]i32{2}
	godot.particles_set_draw_pass_counts(draw_test_systems[1:2], counts[:], nil)
	godot.particles_set_draw_pass_meshes(draw_test_systems[1:2], 1, first[:], nil)
	if !trails { return }
	enabled := [1]bool{true}
	lifetime := [1]f32{1}
	godot.particles_set_trails(draw_test_systems[2:3], enabled[:], lifetime[:])
}

bag_particle_draw_done :: proc(self: ^Bag) {
	godot.particles_free(draw_test_systems[:], draw_test_instances[:])
}

// The bare emitters `particle_subemit_place` made for particle_subemit_render_test.gd, which reads
// back what they drew: two that spawn particles in sub-emitters, the two sub-emitters, and two
// that only emit what `particle_subemit_fire` hands them.
subemit_test_parents, subemit_test_parent_instances: [2]godot.RID
subemit_test_children, subemit_test_child_instances: [2]godot.RID
subemit_test_emitted, subemit_test_emitted_instances: [2]godot.RID

// Makes six emitters in `scenario` through `particles_make`, all of whose particles live 100
// seconds: two emitting, running `parent_material` and drawing `red_box`, 4 particles each, half a
// unit above (x, z) = (-8, -6) and (-8, -2); a sub-emitter beside each, not emitting, running
// `child_material` and drawing `green_box`, 32 particles each, the second's linked to the second
// emitter; and two more not emitting, running `still_material` and drawing `red_box`, half a unit
// above (-20, 2) and (-20, 6), off the left edge of particle_subemit_render_test.gd's view, their
// visibility boxes stretched 24 units along +x, over where `particle_subemit_fire` puts their
// particles. Free with `particle_subemit_done`.
bag_particle_subemit_place :: proc(self: ^Bag, scenario, parent_material, child_material, still_material, red_box, green_box: godot.RID) {
	godot.particles_make(scenario, parent_material, red_box, 4, subemit_test_parents[:], subemit_test_parent_instances[:])
	godot.particles_make(scenario, child_material, green_box, 32, subemit_test_children[:], subemit_test_child_instances[:])
	godot.particles_make(scenario, still_material, red_box, 4, subemit_test_emitted[:], subemit_test_emitted_instances[:])
	ts: [2]godot.Transform3D
	for &t, i in ts { t = {basis = godot.Basis_IDENTITY, origin = {-8, 0.5, -6 + 4 * f32(i)}} }
	godot.instances_set_transforms(subemit_test_parent_instances[:], ts[:])
	godot.instances_set_transforms(subemit_test_child_instances[:], ts[:])
	for &t, i in ts { t.origin = {-20, 0.5, 2 + 4 * f32(i)} }
	godot.instances_set_transforms(subemit_test_emitted_instances[:], ts[:])
	lifetimes := [2]f32{100, 100}
	godot.particles_set_lifetimes(subemit_test_parents[:], lifetimes[:])
	godot.particles_set_lifetimes(subemit_test_children[:], lifetimes[:])
	godot.particles_set_lifetimes(subemit_test_emitted[:], lifetimes[:])
	aabbs := [2]godot.AABB{{position = {-2, -2, -2}, size = {26, 4, 4}}, {position = {-2, -2, -2}, size = {26, 4, 4}}}
	godot.particles_set_visibility_aabbs(subemit_test_emitted[:], aabbs[:])
	godot.particles_set_subemitters(subemit_test_parents[1:2], subemit_test_children[1:2])
	emitting := [2]bool{true, true}
	godot.particles_set_emitting(subemit_test_parents[:], emitting[:])
}

// Links the first emitter to its sub-emitter and detaches the second's; has the third emit one
// particle at (2, 0.5, 2), with its position only, and the fourth one at (-4, 0.5, 6) going +x at
// 4 units a second, with its position and velocity.
bag_particle_subemit_fire :: proc(self: ^Bag) {
	subs := [2]godot.RID{subemit_test_children[0], {}}
	godot.particles_set_subemitters(subemit_test_parents[:], subs[:])
	at := [1]godot.Transform3D{{basis = godot.Basis_IDENTITY, origin = {2, 0.5, 2}}}
	godot.particles_emit(subemit_test_emitted[0:1], {.POSITION}, at[:], nil, nil, nil)
	at[0].origin = {-4, 0.5, 6}
	velocity := [1]godot.Vector3{{4, 0, 0}}
	godot.particles_emit(subemit_test_emitted[1:2], {.POSITION, .VELOCITY}, at[:], velocity[:], nil, nil)
}

bag_particle_subemit_done :: proc(self: ^Bag) {
	godot.particles_free(subemit_test_parents[:], subemit_test_parent_instances[:])
	godot.particles_free(subemit_test_children[:], subemit_test_child_instances[:])
	godot.particles_free(subemit_test_emitted[:], subemit_test_emitted_instances[:])
}

// The bare 2D particle systems `canvas_particles_place` made for canvas_particles_render_test.gd,
// which reads back what they drew.
canvas_particle_test_systems, canvas_particle_test_items: [4]godot.RID

// Makes four 2D particle systems on `canvas` through `canvas_particles_make`, each running
// `process_material` and drawing `mesh` with no texture, 4 particles at once, and moves them to
// pixels (120, 240), (320, 240), (520, 240) and (320, 100) with `canvas_particles_set_transforms`.
// Gives them lifetimes of 100, 100, 0.2 and 100 seconds, tints the first red and the third green
// through their items' modulates, and starts all but the second. Stop them with
// `canvas_particles_stop`; free with `canvas_particles_done`.
bag_canvas_particles_place :: proc(self: ^Bag, canvas, process_material, mesh: godot.RID) {
	systems, items := canvas_particle_test_systems[:], canvas_particle_test_items[:]
	godot.canvas_particles_make(canvas, process_material, mesh, {}, 4, systems, items)
	ts: [4]godot.Transform2D
	for &t, i in ts[:3] { t = {x = {1, 0}, y = {0, 1}, origin = {120 + 200 * f32(i), 240}} }
	ts[3] = {x = {1, 0}, y = {0, 1}, origin = {320, 100}}
	godot.canvas_particles_set_transforms(systems, items, ts[:])
	tints := [4]godot.Color{{1, 0, 0, 1}, {1, 1, 1, 1}, {0, 1, 0, 1}, {1, 1, 1, 1}}
	godot.canvas_items_set_modulates(items, tints[:])
	lifetimes := [4]f32{100, 100, 0.2, 100}
	godot.particles_set_lifetimes(systems, lifetimes[:])
	emitting := [4]bool{true, false, true, true}
	godot.particles_set_emitting(systems, emitting[:])
}

// Stops the first, third and fourth systems emitting, moves the first to pixel (120, 100) and
// restarts the fourth, through sub-slices: the particles the first has out stay where they were
// emitted, and the fourth's, which would live 100 seconds, are cleared.
bag_canvas_particles_stop :: proc(self: ^Bag) {
	off := [2]bool{false, false}
	godot.particles_set_emitting(canvas_particle_test_systems[0:1], off[:1])
	godot.particles_set_emitting(canvas_particle_test_systems[2:], off[:])
	up := [1]godot.Transform2D{{x = {1, 0}, y = {0, 1}, origin = {120, 100}}}
	godot.canvas_particles_set_transforms(canvas_particle_test_systems[0:1], canvas_particle_test_items[0:1], up[:])
	godot.particles_restart(canvas_particle_test_systems[3:])
}

bag_canvas_particles_done :: proc(self: ^Bag) {
	godot.canvas_particles_free(canvas_particle_test_systems[:], canvas_particle_test_items[:])
}

// How many results the handle pool and handle sets got wrong: about 20 000 random adds and
// removes on a pool of 64, from a fixed seed, against a plain model of the live entities, then a
// full pool, the zero handle and out-of-range slots, and a forced generation wrap. 0 when all match.
bag_handle_mismatches :: proc() -> (bad: i64) {
	bad += handle_churn_mismatches()
	bad += handle_edge_mismatches()
	bad += handle_wrap_mismatches()
	return
}

@(private = "file")
HANDLE_TEST_CAP :: 64

@(private = "file")
HANDLE_TEST_OPS :: 20000

// The model of the churn test: the live entities' handles, payloads and whether the tagged set
// holds them, in no order, and the last removed handles.
@(private = "file")
Handle_Model :: struct {
	handles:  [HANDLE_TEST_CAP]godot.Handle,
	payloads: [HANDLE_TEST_CAP]u32,
	tagged:   [HANDLE_TEST_CAP]bool,
	n:        int,
	removed:  [HANDLE_TEST_CAP]godot.Handle, // a ring of the last removed handles
	removals: int,
	stale:    int, // removed handles the tagged set still holds
}

// Two columns, moved by `column_move` on each removal, each row holding a function of its
// entity's payload.
@(private = "file")
Handle_Columns :: struct {
	ids:    []u32,
	halves: []f64,
}

@(private = "file")
handle_churn_mismatches :: proc() -> (bad: i64) {
	pool := godot.handle_pool_make(HANDLE_TEST_CAP)
	defer godot.handle_pool_destroy(&pool)
	tags := godot.handle_set_make(HANDLE_TEST_CAP)
	defer godot.handle_set_destroy(&tags)
	cols := Handle_Columns{make([]u32, HANDLE_TEST_CAP), make([]f64, HANDLE_TEST_CAP)}
	defer { delete(cols.ids); delete(cols.halves) }
	m: Handle_Model
	rng := u32(20261218)
	next_id := u32(1)
	for op in 0 ..< HANDLE_TEST_OPS {
		r := handle_test_random(&rng)
		// Phases of 500 ops lean to adds, then to removes, so the pool fills and drains.
		adding := r % 10 < (7 if (op / 500) % 2 == 0 else 3)
		if adding || m.n == 0 {
			bad += handle_churn_add(&pool, &tags, cols, &m, next_id, r & 0x100 != 0)
			next_id += 1
		} else {
			bad += handle_churn_remove(&pool, &tags, cols, &m, int(r >> 8) % m.n, r & 0x200 != 0)
		}
		bad += handle_model_mismatches(&pool, cols, &m)
		if op % 1000 == 999 { bad += handle_tags_mismatches(&pool, &tags, &m) }
	}
	return
}

@(private = "file")
handle_test_random :: proc "contextless" (s: ^u32) -> u32 {
	x := s^
	x ~= x << 13
	x ~= x >> 17
	x ~= x << 5
	s^ = x
	return x
}

// Adds entity `id`, tagged when `tag`; on a full pool, checks the add fails and changes nothing.
@(private = "file")
handle_churn_add :: proc(pool: ^godot.Handle_Pool, tags: ^godot.Handle_Set, cols: Handle_Columns, m: ^Handle_Model, id: u32, tag: bool) -> (bad: i64) {
	count, head := pool.count, pool.free_head
	h, row, ok := godot.handle_pool_add(pool)
	if m.n == HANDLE_TEST_CAP {
		if ok || pool.count != count || pool.free_head != head { bad += 1 }
		return
	}
	if !ok || row != pool.count - 1 || h.gen == 0 { return bad + 1 }
	cols.ids[row] = id
	cols.halves[row] = f64(id) * 0.5
	// A stale handle of the same slot, left for the prune, is replaced in place.
	if tag && tags.at[h.index] != 0 { m.stale -= 1 }
	if tag && !godot.handle_set_insert(tags, h) { bad += 1 }
	// A second insert of the same handle is refused.
	if tag && godot.handle_set_insert(tags, h) { bad += 1 }
	m.handles[m.n], m.payloads[m.n], m.tagged[m.n] = h, id, tag
	m.n += 1
	return
}

// Removes the model's entity `k`, first from the tagged set when `untag`, else leaving it there
// stale for the next prune.
@(private = "file")
handle_churn_remove :: proc(pool: ^godot.Handle_Pool, tags: ^godot.Handle_Set, cols: Handle_Columns, m: ^Handle_Model, k: int, untag: bool) -> (bad: i64) {
	h := m.handles[k]
	if m.tagged[k] {
		if untag {
			if !godot.handle_set_remove(tags, h) || godot.handle_set_has(tags, h) { bad += 1 }
		} else {
			m.stale += 1
		}
	} else if godot.handle_set_remove(tags, h) {
		bad += 1
	}
	row, _ := godot.handle_pool_dense(pool, h)
	to, from, ok := godot.handle_pool_remove(pool, h)
	if !ok || to != row || from != pool.count { return bad + 1 }
	godot.column_move(cols.ids, to, from)
	godot.column_move(cols.halves, to, from)
	// A second removal of the same handle is refused.
	if _, _, again := godot.handle_pool_remove(pool, h); again { bad += 1 }
	last := m.n - 1
	m.handles[k], m.payloads[k], m.tagged[k] = m.handles[last], m.payloads[last], m.tagged[last]
	m.n = last
	m.removed[m.removals % HANDLE_TEST_CAP] = h
	m.removals += 1
	return
}

// Checks the count, that every live handle resolves to the row of its payload in both columns and
// is that row's handle, and that every recently removed handle resolves to nothing.
@(private = "file")
handle_model_mismatches :: proc(pool: ^godot.Handle_Pool, cols: Handle_Columns, m: ^Handle_Model) -> (bad: i64) {
	if pool.count != m.n { bad += 1 }
	for k in 0 ..< m.n {
		row, ok := godot.handle_pool_dense(pool, m.handles[k])
		if !ok { bad += 1; continue }
		id := m.payloads[k]
		if cols.ids[row] != id || cols.halves[row] != f64(id) * 0.5 { bad += 1 }
		if godot.handle_pool_handle(pool, row) != m.handles[k] { bad += 1 }
	}
	for k in 0 ..< min(m.removals, HANDLE_TEST_CAP) {
		if godot.handle_pool_live(pool, m.removed[k]) { bad += 1 }
	}
	return
}

// Prunes the tagged set, checks it dropped exactly the stale handles, then checks it holds
// exactly the tagged live entities, packed.
@(private = "file")
handle_tags_mismatches :: proc(pool: ^godot.Handle_Pool, tags: ^godot.Handle_Set, m: ^Handle_Model) -> (bad: i64) {
	if godot.handle_set_prune(tags, pool) != m.stale { bad += 1 }
	m.stale = 0
	tagged := 0
	for k in 0 ..< m.n {
		if !m.tagged[k] { continue }
		tagged += 1
		if !godot.handle_set_has(tags, m.handles[k]) { bad += 1 }
	}
	items := godot.handle_set_items(tags)
	if len(items) != tagged { bad += 1 }
	for h in items {
		if !godot.handle_pool_live(pool, h) { bad += 1 }
	}
	return
}

// A full pool, a pool of no capacity, the zero handle, slots past the capacity, and a set's
// handle replaced by a newer one of the same slot.
@(private = "file")
handle_edge_mismatches :: proc() -> (bad: i64) {
	pool := godot.handle_pool_make(4)
	defer godot.handle_pool_destroy(&pool)
	first: godot.Handle
	for i in 0 ..< 4 {
		h, row, ok := godot.handle_pool_add(&pool)
		if !ok || row != i { bad += 1 }
		if i == 0 { first = h }
	}
	if _, _, ok := godot.handle_pool_add(&pool); ok || pool.count != 4 { bad += 1 }
	none := godot.handle_pool_make(0)
	if _, _, ok := godot.handle_pool_add(&none); ok { bad += 1 }
	godot.handle_pool_destroy(&none)
	zero, past := godot.Handle{}, godot.Handle{index = 4, gen = 1}
	if godot.handle_pool_live(&pool, zero) || godot.handle_pool_live(&pool, past) { bad += 1 }
	if _, _, ok := godot.handle_pool_remove(&pool, zero); ok { bad += 1 }
	if _, _, ok := godot.handle_pool_remove(&pool, past); ok || pool.count != 4 { bad += 1 }
	set := godot.handle_set_make(4)
	defer godot.handle_set_destroy(&set)
	if godot.handle_set_insert(&set, zero) || godot.handle_set_insert(&set, past) || godot.handle_set_has(&set, past) { bad += 1 }
	if !godot.handle_set_insert(&set, first) { bad += 1 }
	godot.handle_pool_remove(&pool, first)
	newer, _, ok := godot.handle_pool_add(&pool)
	if !ok || newer.index != first.index || newer.gen == first.gen { bad += 1 }
	if !godot.handle_set_insert(&set, newer) || set.count != 1 { bad += 1 }
	if godot.handle_set_has(&set, first) || !godot.handle_set_has(&set, newer) { bad += 1 }
	// The stale handle, inserted after the newer one, must not push the live member out.
	if godot.handle_set_insert(&set, first) || !godot.handle_set_has(&set, newer) || set.count != 1 { bad += 1 }
	if godot.handle_set_remove(&set, first) || !godot.handle_set_remove(&set, newer) || set.count != 0 { bad += 1 }
	return
}

// Slot 0's generation set just under the top: two removals wrap it past 0 to 1, and every handle
// it gave before stays stale.
@(private = "file")
handle_wrap_mismatches :: proc() -> (bad: i64) {
	pool := godot.handle_pool_make(2)
	defer godot.handle_pool_destroy(&pool)
	pool.gens[0] = max(u32) - 1
	old: [2]godot.Handle
	for i in 0 ..< 2 {
		h, _, ok := godot.handle_pool_add(&pool)
		if !ok || h.index != 0 || h.gen != max(u32) - 1 + u32(i) { bad += 1 }
		old[i] = h
		if _, _, removed := godot.handle_pool_remove(&pool, h); !removed { bad += 1 }
	}
	h, _, ok := godot.handle_pool_add(&pool)
	if !ok || h.index != 0 || h.gen != 1 { bad += 1 }
	if godot.handle_pool_live(&pool, old[0]) || godot.handle_pool_live(&pool, old[1]) || !godot.handle_pool_live(&pool, h) { bad += 1 }
	// Across the wrap, generation 1 is newer than max - 1: it replaces that stale member, and the
	// stale one cannot come back in over it.
	set := godot.handle_set_make(2)
	defer godot.handle_set_destroy(&set)
	if !godot.handle_set_insert(&set, old[0]) || !godot.handle_set_insert(&set, h) || !godot.handle_set_has(&set, h) { bad += 1 }
	if godot.handle_set_insert(&set, old[1]) || set.count != 1 { bad += 1 }
	return
}
