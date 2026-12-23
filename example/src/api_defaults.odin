// Calls that leave an argument out, for example/project/api_test.gd: one for each kind of default
// value, the zero value of each opaque type first of all, held against the same call with the
// argument passed and against GDScript's own call without it.
package example

import "../../godot"
import gde "../../gdextension"

// Adds each result to `all` by name: [with the argument left out, with it passed].
api_default_calls :: proc(all: ^godot.Dictionary) {
	api_default_texts(all)
	api_default_containers(all)
	api_default_packed(all)
	api_default_objects(all)
	api_default_values_with_members(all)
	api_default_numbers(all)
}

// Stores the two results under `name` and destroys them.
@(private = "file")
pair :: proc(all: ^godot.Dictionary, name: string, omitted, passed: $T) {
	results := [2]godot.Variant{godot.variant(omitted), godot.variant(passed)}
	both := godot.array_new()
	defer godot.array_destroy(&both)
	for &r in results {
		godot.array_append(&both, r)
		gde.variant_destroy(&r)
	}
	godot.dict_set(all, name, both)
}

// String, StringName, NodePath.
@(private = "file")
api_default_texts :: proc(all: ^godot.Dictionary) {
	empty := godot.string_new()
	defer godot.string_destroy(&empty)

	data := godot.variant(godot.Vector2{1, 2})
	json := [2]godot.String{godot.json_stringify(data), godot.json_stringify(data, empty)}
	defer for &s in json { godot.string_destroy(&s) }
	pair(all, "String", json[0], json[1])

	name := godot.string_name_new()
	defer godot.string_name_destroy(&name)
	label := godot.construct(godot.Label)
	defer gde.object_destroy(gde.ObjectPtr(label))
	size := godot.intern("font_size")
	control := godot.Control(label)
	pair(all, "StringName", godot.control_get_theme_font_size(control, size), godot.control_get_theme_font_size(control, size, name))

	path := godot.node_path_new()
	defer godot.node_path_destroy(&path)
	tree := godot.SceneTree(godot.engine_get_main_loop(godot.engine_singleton()))
	mine, theirs := godot.scene_tree_get_multiplayer(tree), godot.scene_tree_get_multiplayer(tree, path)
	defer godot.release(mine)
	defer godot.release(theirs)
	pair(all, "NodePath", mine, theirs)
}

// Array, a typed Array, Dictionary, and a Callable.
@(private = "file")
api_default_containers :: proc(all: ^godot.Dictionary) {
	inputs := godot.array_new()
	defer godot.array_destroy(&inputs)
	sum := godot.construct(godot.Expression)
	defer godot.release(sum)
	text := godot.string_of("[1 + 2]")
	defer godot.string_destroy(&text)
	assert(godot.expression_parse(sum, text) == .OK)
	totals := [2]godot.Variant{godot.expression_execute(sum), godot.expression_execute(sum, inputs)}
	defer for &t in totals { gde.variant_destroy(&t) }
	pair(all, "Array", totals[0], totals[1])

	excluded := godot.TypedArray(godot.RID){}
	mask := i64(max(u32))
	queries := [2]godot.PhysicsRayQueryParameters2D {
		godot.physics_ray_query_parameters2d_create({1, 2}, {3, 4}),
		godot.physics_ray_query_parameters2d_create({1, 2}, {3, 4}, mask, excluded),
	}
	defer for q in queries { godot.release(q) }
	lists: [2]godot.TypedArray(godot.RID)
	defer for &l in lists { godot.array_destroy(&l) }
	for q, i in queries { lists[i] = godot.physics_ray_query_parameters2d_get_exclude(q) }
	pair(all, "TypedArray", lists[0], lists[1])
	pair(all, "int", godot.physics_ray_query_parameters2d_get_collision_mask(queries[0]), mask)

	svg := godot.string_of(`<svg width="4" height="4" xmlns="http://www.w3.org/2000/svg"/>`)
	defer godot.string_destroy(&svg)
	colors := godot.dictionary_new()
	defer godot.dictionary_destroy(&colors)
	images := [2]godot.DPITexture {
		godot.dpi_texture_create_from_string(svg),
		godot.dpi_texture_create_from_string(svg, 1, 1, colors),
	}
	defer for t in images { godot.release(t) }
	maps: [2]godot.Dictionary
	defer for &m in maps { godot.dictionary_destroy(&m) }
	for t, i in images { maps[i] = godot.dpi_texture_get_color_map(t) }
	pair(all, "Dictionary", maps[0], maps[1])

	none := godot.callable_new()
	defer godot.callable_destroy(&none)
	server := godot.navigation_server2d_singleton()
	ask := godot.construct(godot.NavigationPathQueryParameters2D)
	defer godot.release(ask)
	// The window's own map: the server keeps the free of a new one queued until the frame ends, which
	// golden_trace.gd --growth would count as growth.
	tree := godot.SceneTree(godot.engine_get_main_loop(godot.engine_singleton()))
	world := godot.viewport_find_world_2d(godot.Viewport(godot.scene_tree_get_root(tree)))
	defer godot.release(world)
	godot.navigation_path_query_parameters2d_set_map(ask, godot.world2d_get_navigation_map(world))
	found := [2]godot.NavigationPathQueryResult2D{godot.construct(godot.NavigationPathQueryResult2D), godot.construct(godot.NavigationPathQueryResult2D)}
	defer for r in found { godot.release(r) }
	godot.navigation_server2d_query_path(server, ask, found[0])
	godot.navigation_server2d_query_path(server, ask, found[1], none)
	paths: [2]godot.PackedVector2Array
	defer for &p in paths { godot.packed_vector2_array_destroy(&p) }
	for r, i in found { paths[i] = godot.navigation_path_query_result2d_get_path(r) }
	pair(all, "Callable", paths[0], paths[1])
}

// The packed arrays a call can show: of bytes, Strings, Vector2, Vector3 and Color.
@(private = "file")
api_default_packed :: proc(all: ^godot.Dictionary) {
	block, iv := godot.packed_byte_array_new(), godot.packed_byte_array_new()
	defer godot.packed_byte_array_destroy(&block)
	defer godot.packed_byte_array_destroy(&iv)
	godot.packed_byte_array_resize(&block, 16)
	godot.packed_byte_array_fill(&block, 7)
	sealed: [2]godot.PackedByteArray
	defer for &s in sealed { godot.packed_byte_array_destroy(&s) }
	for &out, i in sealed {
		aes := godot.construct(godot.AESContext)
		defer godot.release(aes)
		if i == 0 {
			assert(godot.aes_context_start(aes, .MODE_ECB_ENCRYPT, block) == .OK)
		} else {
			assert(godot.aes_context_start(aes, .MODE_ECB_ENCRYPT, block, iv) == .OK)
		}
		out = godot.aes_context_update(aes, block)
		godot.aes_context_finish(aes)
	}
	pair(all, "PackedByteArray", sealed[0], sealed[1])

	names := godot.packed_string_array_new()
	defer godot.packed_string_array_destroy(&names)
	text := godot.string_of("6 * 7")
	defer godot.string_destroy(&text)
	sum := godot.construct(godot.Expression)
	defer godot.release(sum)
	parsed := [2]godot.Error{godot.expression_parse(sum, text), godot.expression_parse(sum, text, names)}
	pair(all, "PackedStringArray", i64(parsed[0]), i64(parsed[1]))

	corners := godot.packed_vector3_array_new()
	defer godot.packed_vector3_array_destroy(&corners)
	for p in ([3]godot.Vector3{{}, {1, 0, 0}, {0, 1, 0}}) { godot.packed_vector3_array_append(&corners, p) }
	uvs := godot.packed_vector2_array_new()
	defer godot.packed_vector2_array_destroy(&uvs)
	colors := godot.packed_color_array_new()
	defer godot.packed_color_array_destroy(&colors)
	normals := godot.packed_vector3_array_new()
	defer godot.packed_vector3_array_destroy(&normals)
	fans: [2]godot.Array
	defer for &f in fans { godot.array_destroy(&f) }
	for &out, i in fans {
		tool := godot.construct(godot.SurfaceTool)
		defer godot.release(tool)
		godot.surface_tool_begin(tool, .PRIMITIVE_TRIANGLES)
		if i == 0 {
			godot.surface_tool_add_triangle_fan(tool, corners)
		} else {
			godot.surface_tool_add_triangle_fan(tool, corners, uvs, colors, uvs, normals)
		}
		out = godot.surface_tool_commit_to_arrays(tool)
	}
	pair(all, "PackedVectorArrays", fans[0], fans[1])
}

// A null object, a nil Variant, a Variant of 0, and a RID.
@(private = "file")
api_default_objects :: proc(all: ^godot.Dictionary) {
	text := godot.string_of("speed")
	defer godot.string_destroy(&text)
	lists: [2]godot.TypedArray(godot.Dictionary)
	defer for &l in lists { godot.array_destroy(&l) }
	for &out, i in lists {
		edit := godot.construct(godot.CodeEdit)
		defer gde.object_destroy(gde.ObjectPtr(edit))
		if i == 0 {
			godot.code_edit_add_code_completion_option(edit, .KIND_MEMBER, text, text)
		} else {
			nothing: godot.Variant
			gde.variant_new_nil(&nothing)
			godot.code_edit_add_code_completion_option(edit, .KIND_MEMBER, text, text, {1, 1, 1, 1}, nil, nothing, 1024)
		}
		godot.code_edit_update_code_completion_options(edit, true)
		out = godot.code_edit_get_code_completion_options(edit)
	}
	pair(all, "Object", lists[0], lists[1])

	empty := godot.dictionary_new()
	defer godot.dictionary_destroy(&empty)
	key, nothing := godot.variant(i64(1)), godot.Variant{}
	gde.variant_new_nil(&nothing)
	pair(all, "Variant nil", godot.dictionary_get(&empty, key), godot.dictionary_get(&empty, key, nothing))

	pattern := godot.string_of("p(e+)")
	defer godot.string_destroy(&pattern)
	regex := godot.reg_ex_create_from_string(pattern)
	defer godot.release(regex)
	match := godot.reg_ex_search(regex, text)
	defer godot.release(match)
	groups := [2]godot.String{godot.reg_ex_match_get_string(match), godot.reg_ex_match_get_string(match, godot.variant(i64(0)))}
	defer for &g in groups { godot.string_destroy(&g) }
	pair(all, "Variant 0", groups[0], groups[1])

	physics := godot.physics_server2d_singleton()
	body, joints := godot.physics_server2d_body_create(physics), [2]godot.RID{}
	nobody: godot.RID
	for &j in joints { j = godot.physics_server2d_joint_create(physics) }
	godot.physics_server2d_joint_make_pin(physics, joints[0], {}, body)
	godot.physics_server2d_joint_make_pin(physics, joints[1], {}, body, nobody)
	pair(all, "RID", i64(godot.physics_server2d_joint_get_type(physics, joints[0])), i64(godot.physics_server2d_joint_get_type(physics, joints[1])))
	for j in joints { godot.physics_server2d_free_rid(physics, j) }
	godot.physics_server2d_free_rid(physics, body)
}

// Vectors, Rect2, Color and the transforms.
@(private = "file")
api_default_values_with_members :: proc(all: ^godot.Dictionary) {
	curve := godot.construct(godot.Curve2D)
	defer godot.release(curve)
	godot.curve2d_add_point(curve, {1, 2})
	godot.curve2d_add_point(curve, {1, 2}, {0, 0}, {0, 0}, -1)
	pair(all, "Vector2", godot.curve2d_get_point_in(curve, 0), godot.curve2d_get_point_in(curve, 1))

	tiles := godot.construct(godot.TileMapPattern)
	defer godot.release(tiles)
	godot.tile_map_pattern_set_cell(tiles, {0, 0}, 5)
	godot.tile_map_pattern_set_cell(tiles, {1, 0}, 5, {-1, -1})
	pair(all, "Vector2i", godot.tile_map_pattern_get_cell_atlas_coords(tiles, {0, 0}), godot.tile_map_pattern_get_cell_atlas_coords(tiles, {1, 0}))

	looks: [2]godot.Transform3D
	for &out, i in looks {
		node := godot.construct(godot.Node3D)
		defer gde.object_destroy(gde.ObjectPtr(node))
		if i == 0 {
			godot.node3d_look_at_from_position(node, {1, 2, 3}, {4, 6, 9})
		} else {
			godot.node3d_look_at_from_position(node, {1, 2, 3}, {4, 6, 9}, {0, 1, 0}, false)
		}
		out = godot.node3d_get_transform(node)
	}
	pair(all, "Vector3", looks[0], looks[1])

	bright := godot.Color{2, -1, 0.5, 3}
	pair(all, "Color", godot.color_clamp(&bright), godot.color_clamp(&bright, {0, 0, 0, 0}, {1, 1, 1, 1}))

	letter := godot.string_of("A")
	defer godot.string_destroy(&letter)
	font := godot.theme_db_get_fallback_font(godot.theme_db_singleton())
	defer godot.release(font)
	caps: [2]godot.Vector2
	for &out, i in caps {
		text := godot.construct(godot.TextParagraph)
		defer godot.release(text)
		if i == 0 {
			godot.text_paragraph_set_dropcap(text, letter, font, 32)
		} else {
			godot.text_paragraph_set_dropcap(text, letter, font, 32, {{0, 0}, {0, 0}})
		}
		out = godot.text_paragraph_get_dropcap_size(text)
	}
	pair(all, "Rect2", caps[0], caps[1])
	api_default_transforms(all)
}

@(private = "file")
api_default_transforms :: proc(all: ^godot.Dictionary) {
	flat := godot.physics_server2d_singleton()
	body, shape := godot.physics_server2d_body_create(flat), godot.physics_server2d_circle_shape_create(flat)
	godot.physics_server2d_body_add_shape(flat, body, shape)
	godot.physics_server2d_body_add_shape(flat, body, shape, godot.transform2d_new())
	pair(all, "Transform2D", godot.physics_server2d_body_get_shape_transform(flat, body, 0), godot.physics_server2d_body_get_shape_transform(flat, body, 1))
	godot.physics_server2d_free_rid(flat, body)
	godot.physics_server2d_free_rid(flat, shape)

	deep := godot.physics_server3d_singleton()
	body, shape = godot.physics_server3d_body_create(deep), godot.physics_server3d_sphere_shape_create(deep)
	godot.physics_server3d_body_add_shape(deep, body, shape)
	godot.physics_server3d_body_add_shape(deep, body, shape, godot.transform3d_new())
	pair(all, "Transform3D", godot.physics_server3d_body_get_shape_transform(deep, body, 0), godot.physics_server3d_body_get_shape_transform(deep, body, 1))
	godot.physics_server3d_free_rid(deep, body)
	godot.physics_server3d_free_rid(deep, shape)
}

// bool, float, enum and bitfield.
@(private = "file")
api_default_numbers :: proc(all: ^godot.Dictionary) {
	star := godot.construct(godot.AStar2D)
	defer godot.release(star)
	godot.a_star2d_add_point(star, 1, {0, 0})
	godot.a_star2d_add_point(star, 2, {1, 0}, 1.0)
	pair(all, "float", godot.a_star2d_get_point_weight_scale(star, 1), godot.a_star2d_get_point_weight_scale(star, 2))
	godot.a_star2d_connect_points(star, 1, 2, false)
	pair(all, "bool", godot.a_star2d_are_points_connected(star, 2, 1), godot.a_star2d_are_points_connected(star, 2, 1, true))

	line := godot.packed_vector2_array_new()
	defer godot.packed_vector2_array_destroy(&line)
	for p in ([2]godot.Vector2{{}, {10, 0}}) { godot.packed_vector2_array_append(&line, p) }
	geometry := godot.geometry2d_singleton()
	outlines := [2]godot.TypedArray(godot.PackedVector2Array) {
		godot.geometry2d_offset_polyline(geometry, line, 2),
		godot.geometry2d_offset_polyline(geometry, line, 2, .JOIN_SQUARE, .END_SQUARE),
	}
	defer for &o in outlines { godot.array_destroy(&o) }
	pair(all, "enum", outlines[0], outlines[1])

	words := godot.string_of("one two")
	defer godot.string_destroy(&words)
	font := godot.theme_db_get_fallback_font(godot.theme_db_singleton())
	defer godot.release(font)
	pair(all, "bitfield",
		godot.font_get_string_size(font, words, .HORIZONTAL_ALIGNMENT_FILL, 200),
		godot.font_get_string_size(font, words, .HORIZONTAL_ALIGNMENT_FILL, 200, 16, 3))
}
