extends SceneTree

# Prints nanoseconds per call for each binding path, best of ROUNDS runs of N calls.
#   godot --headless --path bench/project -s bench.gd
#   godot --headless --path bench/project -s bench.gd -- PackedInt64Array "Odin packed_"
# The second form runs only the rows whose label contains one of the words after `--`.

const N: int = 1_000_000
const ROUNDS: int = 5


# The GDScript side of the `_process` comparison.
class GdTicker extends Node:
	var ticks: int = 0

	func _process(_delta: float) -> void:
		ticks += 1


func _initialize() -> void:
	var gate: ErrorGate = ErrorGate.new()
	OS.add_logger(gate)
	var b: Bench = Bench.new()
	var u: Variant = b
	_report("GDScript -> Odin, typed, 1 arg", func() -> float: return _typed(b))
	_report("GDScript -> Odin, typed, 3 args", func() -> float: return _typed3(b))
	_report("GDScript -> Odin, untyped, 1 arg", func() -> float: return _untyped(u))
	_report("GDScript -> Odin, untyped, 3 args", func() -> float: return _untyped3(u))
	_report("GDScript loop only (baseline)", func() -> float: return _empty())
	var c: Curve = Curve.new()
	var cu: Variant = c
	_report("GDScript -> engine, typed, 1 arg", func() -> float: return _native(c))
	_report("GDScript -> engine, untyped, 1 arg", func() -> float: return _native_untyped(cu))
	_report("Odin -> engine ptrcall", func() -> float: return b.engine_call_ns(N))
	_report("Odin construct + release", func() -> float: return b.construct_ns(N))
	var xs := PackedInt64Array()
	xs.resize(1000)
	_report("Odin sum PackedInt64Array, get(), per element", func() -> float: return b.packed_get_ns(xs, N / 1000))
	_report("Odin sum PackedInt64Array, packed_read, per element", func() -> float: return b.packed_read_ns(xs, N / 1000))
	_report("Odin build PackedInt64Array, set(), per element", func() -> float: return b.packed_build_ns(false, N / 1000))
	_report("Odin build PackedInt64Array, packed_of, per element", func() -> float: return b.packed_build_ns(true, N / 1000))
	var text := "the quick brown fox jumps over the lazy dog, ".repeat(20)
	_report("Odin scan String, unicode_at(), per char", func() -> float: return b.string_scan_ns(text, false, N / 1000))
	_report("Odin scan String, string_read, per char", func() -> float: return b.string_scan_ns(text, true, N / 1000))
	var words: Array = []
	for i in 1000:
		words.append("word %d" % i)
	_report("Odin read Array of Strings, get(), per element", func() -> float: return b.array_read_ns(words, false, N / 1000))
	_report("Odin read Array of Strings, array_at, per element", func() -> float: return b.array_read_ns(words, true, N / 1000))
	_report("Odin build Array of ints, push_back(), per element", func() -> float: return b.array_build_ns(false, false, N / 1000))
	_report("Odin build Array of ints, array_of, per element", func() -> float: return b.array_build_ns(false, true, N / 1000))
	_report("Odin build Array[int], push_back(), per element", func() -> float: return b.array_build_ns(true, false, N / 1000))
	_report("Odin build Array[int], array_typed_of, per element", func() -> float: return b.array_build_ns(true, true, N / 1000))
	_report("Odin build Dictionary of ints, set(), per entry", func() -> float: return b.dict_build_ns(false, N / 1000))
	_report("Odin build Dictionary of ints, dict_of, per entry", func() -> float: return b.dict_build_ns(true, N / 1000))
	_report("Odin Dictionary get, dictionary_get", func() -> float: return b.dict_get_ns(0, N / 1000))
	_report("Odin Dictionary get, dict_get", func() -> float: return b.dict_get_ns(1, N / 1000))
	_report("Odin Dictionary get, dict_get_into", func() -> float: return b.dict_get_ns(2, N / 1000))
	_report("Odin set Array of ints, set(), per element", func() -> float: return b.array_write_ns(false, false, N / 1000))
	_report("Odin set Array of ints, array_write, per element", func() -> float: return b.array_write_ns(false, true, N / 1000))
	_report("Odin set Array[int], set(), per element", func() -> float: return b.array_write_ns(true, false, N / 1000))
	_report("Odin set Array[int], array_write_typed, per element", func() -> float: return b.array_write_ns(true, true, N / 1000))
	_report("Odin name_of + destroy, short identifier", func() -> float: return b.ident_ns(0, N))
	_report("Odin path_of + destroy, short path", func() -> float: return b.ident_ns(1, N))
	_report("Odin string_of + destroy, short identifier", func() -> float: return b.ident_ns(2, N))
	_report("Odin utf8, short identifier", func() -> float: return b.ident_ns(3, N))
	_report("Odin intern, short identifier", func() -> float: return b.ident_ns(4, N))
	_report("Odin intern_path, short path", func() -> float: return b.ident_ns(5, N))
	var tree: Node2D = Node2D.new()
	var body: Node2D = Node2D.new()
	body.name = "Body"
	tree.add_child(body)
	var sprite: Sprite2D = Sprite2D.new()
	sprite.name = "Sprite"
	body.add_child(sprite)
	_report("Odin get_node, intern_path + class", func() -> float: return b.scene_path_ns(tree, false, N))
	_report("Odin get_node, scene path constant", func() -> float: return b.scene_path_ns(tree, true, N))
	tree.free()
	_report("Odin intern_text, short identifier", func() -> float: return b.ident_ns(6, N))
	_report("Odin temp_text in an engine-call scope", func() -> float: return b.ident_ns(7, N))
	_report("Odin string_length, short String", func() -> float: return b.ident_ns(8, N))
	_report("engine String ==, short equal Strings", func() -> float: return b.ident_ns(9, N))
	_report("Odin string_equal, short equal Strings", func() -> float: return b.ident_ns(10, N))
	_report("engine String ==, String and its copy", func() -> float: return b.ident_ns(12, N))
	_report("Odin string_equal, String and its copy", func() -> float: return b.ident_ns(13, N))
	_report("engine string_of + String == + destroy, short text", func() -> float: return b.ident_ns(14, N))
	_report("Odin string_equal_text, short equal text", func() -> float: return b.ident_ns(11, N))
	_report("Odin string_begins_with, cached String prefix", func() -> float: return b.ident_ns(15, N))
	_report("Odin string_begins_with_text, Odin text prefix", func() -> float: return b.ident_ns(16, N))
	_report("Odin string_ends_with_text, Odin text suffix", func() -> float: return b.ident_ns(17, N))
	_report("engine String == over 8 names, match last", func() -> float: return b.ident_ns(18, N))
	_report("Odin string_equal_text over 8 names, match last", func() -> float: return b.ident_ns(19, N))
	_report("Odin string_which over 8 names, match last", func() -> float: return b.ident_ns(20, N))
	_report("Engine String.find call, cached String in a sentence", func() -> float: return b.ident_ns(47, N))
	_report("Odin string_find, cached String in a sentence", func() -> float: return b.ident_ns(21, N))
	_report("Odin string_find_text, Odin text in a sentence", func() -> float: return b.ident_ns(22, N))
	_report("Odin same_name on intern of 8 names, match last", func() -> float: return b.ident_ns(23, N))
	_report("Odin name_which over 8 names, match last", func() -> float: return b.ident_ns(24, N))
	_report("Engine String.rfind call, cached String in a sentence", func() -> float: return b.ident_ns(48, N))
	_report("Odin string_rfind, cached String in a sentence", func() -> float: return b.ident_ns(25, N))
	_report("Odin string_rfind_text, Odin text in a sentence", func() -> float: return b.ident_ns(26, N))
	_report("Engine String.findn call, cached String in a sentence", func() -> float: return b.ident_ns(49, N))
	_report("Odin string_findn, cached String in a sentence", func() -> float: return b.ident_ns(27, N))
	_report("Odin string_findn_text, Odin text in a sentence", func() -> float: return b.ident_ns(28, N))
	_report("Engine String.nocasecmp_to call, cached String", func() -> float: return b.ident_ns(50, N))
	_report("Odin string_nocasecmp_to, cached String", func() -> float: return b.ident_ns(29, N))
	_report("Odin string_equal_text_nocase, Odin text", func() -> float: return b.ident_ns(30, N))
	_report("Odin string_count_text, Odin text in a sentence", func() -> float: return b.ident_ns(32, N))
	_report("Odin string_begins_with_text_nocase, Odin text", func() -> float: return b.ident_ns(33, N))
	_report("Engine String.replace call, cached Strings in a sentence", func() -> float: return b.ident_ns(51, N))
	_report("Odin string_replace, cached Strings in a sentence", func() -> float: return b.ident_ns(34, N))
	_report("Odin string_replace_text, Odin text in a sentence", func() -> float: return b.ident_ns(35, N))
	_report("Engine String.rfindn call, cached String in a sentence", func() -> float: return b.string_ns(0, N))
	_report("Odin string_rfindn, cached String in a sentence", func() -> float: return b.string_ns(1, N))
	_report("Engine String.contains call, cached String in a sentence", func() -> float: return b.string_ns(2, N))
	_report("Odin string_contains, cached String in a sentence", func() -> float: return b.string_ns(3, N))
	_report("Engine String.containsn call, cached String in a sentence", func() -> float: return b.string_ns(4, N))
	_report("Odin string_containsn, cached String in a sentence", func() -> float: return b.string_ns(5, N))
	_report("Engine String.count call, cached String in a sentence", func() -> float: return b.string_ns(6, N))
	_report("Odin string_count, cached String in a sentence", func() -> float: return b.string_ns(7, N))
	_report("Engine String.countn call, cached String in a sentence", func() -> float: return b.string_ns(8, N))
	_report("Odin string_countn, cached String in a sentence", func() -> float: return b.string_ns(9, N))
	_report("Engine String.begins_with call, cached String on a sentence", func() -> float: return b.string_ns(10, N))
	_report("Odin string_begins_with, cached String on a sentence", func() -> float: return b.string_ns(11, N))
	_report("Engine String.ends_with call, cached String on a sentence", func() -> float: return b.string_ns(12, N))
	_report("Odin string_ends_with, cached String on a sentence", func() -> float: return b.string_ns(13, N))
	_report("Engine String.casecmp_to call, equal Strings", func() -> float: return b.string_ns(14, N))
	_report("Odin string_casecmp_to, equal Strings", func() -> float: return b.string_ns(15, N))
	_report("Engine String.replacen call, cached Strings in a sentence", func() -> float: return b.string_ns(16, N))
	_report("Odin string_replacen, cached Strings in a sentence", func() -> float: return b.string_ns(17, N))
	_report("Engine String.substr call, 5 characters of a sentence", func() -> float: return b.string_ns(18, N))
	_report("Odin string_substr, 5 characters of a sentence", func() -> float: return b.string_ns(19, N))
	_report("Engine String.left call, 9 characters of a sentence", func() -> float: return b.string_ns(20, N))
	_report("Odin string_left, 9 characters of a sentence", func() -> float: return b.string_ns(21, N))
	_report("Engine String.right call, 8 characters of a sentence", func() -> float: return b.string_ns(22, N))
	_report("Odin string_right, 8 characters of a sentence", func() -> float: return b.string_ns(23, N))
	_report("Engine String.to_upper call, cached String of a sentence", func() -> float: return b.string_ns(24, N))
	_report("Odin string_to_upper, cached String of a sentence", func() -> float: return b.string_ns(25, N))
	_report("Engine String.to_lower call, cached String of a sentence", func() -> float: return b.string_ns(26, N))
	_report("Odin string_to_lower, cached String of a sentence", func() -> float: return b.string_ns(27, N))
	_report("Engine String.get_slice call, part 3 of a sentence split on spaces", func() -> float: return b.string_ns(28, N))
	_report("Odin string_get_slice, part 3 of a sentence split on spaces", func() -> float: return b.string_ns(29, N))
	_report("Engine String.trim_prefix call, two words off a sentence", func() -> float: return b.string_ns(30, N))
	_report("Odin string_trim_prefix, two words off a sentence", func() -> float: return b.string_ns(31, N))
	_report("Engine String.trim_suffix call, two words off a sentence", func() -> float: return b.string_ns(32, N))
	_report("Odin string_trim_suffix, two words off a sentence", func() -> float: return b.string_ns(33, N))
	_report("Engine String.strip_edges call, four characters off a sentence", func() -> float: return b.string_ns(34, N))
	_report("Odin string_strip_edges, four characters off a sentence", func() -> float: return b.string_ns(35, N))
	_report("Engine String.lstrip call, four characters off a sentence, a set of four", func() -> float: return b.string_ns(36, N))
	_report("Odin string_lstrip, four characters off a sentence, a set of four", func() -> float: return b.string_ns(37, N))
	_report("Engine String.rstrip call, four characters off a sentence, a set of four", func() -> float: return b.string_ns(38, N))
	_report("Odin string_rstrip, four characters off a sentence, a set of four", func() -> float: return b.string_ns(39, N))
	_report("Engine String.capitalize call, cached String of a sentence", func() -> float: return b.string_ns(40, N))
	_report("Odin string_capitalize, cached String of a sentence", func() -> float: return b.string_ns(41, N))
	_report("Engine String.to_camel_case call, cached String of a sentence", func() -> float: return b.string_ns(42, N))
	_report("Odin string_to_camel_case, cached String of a sentence", func() -> float: return b.string_ns(43, N))
	_report("Engine String.to_pascal_case call, cached String of a sentence", func() -> float: return b.string_ns(44, N))
	_report("Odin string_to_pascal_case, cached String of a sentence", func() -> float: return b.string_ns(45, N))
	_report("Engine String.to_snake_case call, cached String of a sentence", func() -> float: return b.string_ns(46, N))
	_report("Odin string_to_snake_case, cached String of a sentence", func() -> float: return b.string_ns(47, N))
	_report("Engine String.to_kebab_case call, cached String of a sentence", func() -> float: return b.string_ns(48, N))
	_report("Odin string_to_kebab_case, cached String of a sentence", func() -> float: return b.string_ns(49, N))
	_report("Engine String.get_extension call, a scene path", func() -> float: return b.string_ns(50, N))
	_report("Odin string_get_extension, a scene path", func() -> float: return b.string_ns(51, N))
	_report("Engine String.get_basename call, a scene path", func() -> float: return b.string_ns(52, N))
	_report("Odin string_get_basename, a scene path", func() -> float: return b.string_ns(53, N))
	_report("Engine String.get_file call, a scene path", func() -> float: return b.string_ns(54, N))
	_report("Odin string_get_file, a scene path", func() -> float: return b.string_ns(55, N))
	_report("Engine String.get_base_dir call, a scene path", func() -> float: return b.string_ns(56, N))
	_report("Odin string_get_base_dir, a scene path", func() -> float: return b.string_ns(57, N))
	_report("Engine String.naturalcasecmp_to call, two numbered file names", func() -> float: return b.string_ns(58, N))
	_report("Odin string_naturalcasecmp_to, two numbered file names", func() -> float: return b.string_ns(59, N))
	_report("Engine String.naturalnocasecmp_to call, two numbered file names", func() -> float: return b.string_ns(60, N))
	_report("Odin string_naturalnocasecmp_to, two numbered file names", func() -> float: return b.string_ns(61, N))
	_report("Engine String.filecasecmp_to call, two numbered file names", func() -> float: return b.string_ns(62, N))
	_report("Odin string_filecasecmp_to, two numbered file names", func() -> float: return b.string_ns(63, N))
	_report("Engine String.filenocasecmp_to call, two numbered file names", func() -> float: return b.string_ns(64, N))
	_report("Odin string_filenocasecmp_to, two numbered file names", func() -> float: return b.string_ns(65, N))
	_report("Engine String.path_join call, a folder and a file name", func() -> float: return b.string_ns(66, N))
	_report("Odin string_path_join, a folder and a file name", func() -> float: return b.string_ns(67, N))
	_report("Engine String.simplify_path call, a path with . and ..", func() -> float: return b.string_ns(68, N))
	_report("Odin string_simplify_path, a path with . and ..", func() -> float: return b.string_ns(69, N))
	_report("Engine String.simplify_path call, a simple path", func() -> float: return b.string_ns(70, N))
	_report("Odin string_simplify_path, a simple path", func() -> float: return b.string_ns(71, N))
	_report("Engine String.repeat call, a path 4 times", func() -> float: return b.string_ns(72, N))
	_report("Odin string_repeat, a path 4 times", func() -> float: return b.string_ns(73, N))
	_report("Engine String.reverse call, a path", func() -> float: return b.string_ns(74, N))
	_report("Odin string_reverse, a path", func() -> float: return b.string_ns(75, N))
	_report("Engine String.insert call, a file name into a path", func() -> float: return b.string_ns(76, N))
	_report("Odin string_insert, a file name into a path", func() -> float: return b.string_ns(77, N))
	_report("Engine String.erase call, 7 characters of a path", func() -> float: return b.string_ns(78, N))
	_report("Odin string_erase, 7 characters of a path", func() -> float: return b.string_ns(79, N))
	_report("Engine String.replace_char call, 3 hits in a path", func() -> float: return b.string_ns(80, N))
	_report("Odin string_replace_char, 3 hits in a path", func() -> float: return b.string_ns(81, N))
	_report("Engine String.remove_char call, 3 hits in a path", func() -> float: return b.string_ns(82, N))
	_report("Odin string_remove_char, 3 hits in a path", func() -> float: return b.string_ns(83, N))
	_report("Engine String.replace_chars call, 4 hits of 2 characters in a path", func() -> float: return b.string_ns(84, N))
	_report("Odin string_replace_chars, 4 hits of 2 characters in a path", func() -> float: return b.string_ns(85, N))
	_report("Engine String.remove_chars call, 4 hits of 2 characters in a path", func() -> float: return b.string_ns(86, N))
	_report("Odin string_remove_chars, 4 hits of 2 characters in a path", func() -> float: return b.string_ns(87, N))
	_report("Engine String.remove_chars call, 1040 characters", func() -> float: return b.string_ns(88, N))
	_report("Odin string_remove_chars, 1040 characters", func() -> float: return b.string_ns(89, N))
	_report("Engine String.remove_char call, 1040 characters", func() -> float: return b.string_ns(90, N))
	_report("Odin string_remove_char, 1040 characters", func() -> float: return b.string_ns(91, N))
	_report("Engine String.lpad call, a number to 10 characters", func() -> float: return b.string_ns(92, N))
	_report("Odin string_lpad, a number to 10 characters", func() -> float: return b.string_ns(93, N))
	_report("Engine String.rpad call, a number to 10 characters", func() -> float: return b.string_ns(94, N))
	_report("Odin string_rpad, a number to 10 characters", func() -> float: return b.string_ns(95, N))
	_report("Engine String.pad_zeros call, a number to 6 digits", func() -> float: return b.string_ns(96, N))
	_report("Odin string_pad_zeros, a number to 6 digits", func() -> float: return b.string_ns(97, N))
	_report("Engine String.pad_decimals call, a number to 4 decimals", func() -> float: return b.string_ns(98, N))
	_report("Odin string_pad_decimals, a number to 4 decimals", func() -> float: return b.string_ns(99, N))
	_report("Engine String.indent call, 4 lines of code", func() -> float: return b.string_ns(100, N))
	_report("Odin string_indent, 4 lines of code", func() -> float: return b.string_ns(101, N))
	_report("Engine String.dedent call, 4 lines of code", func() -> float: return b.string_ns(102, N))
	_report("Odin string_dedent, 4 lines of code", func() -> float: return b.string_ns(103, N))
	_report("Engine String.strip_escapes call, 4 lines of code", func() -> float: return b.string_ns(104, N))
	_report("Odin string_strip_escapes, 4 lines of code", func() -> float: return b.string_ns(105, N))
	_report("Engine String.get_slicec call, part 3 of a path", func() -> float: return b.string_ns(106, N))
	_report("Odin string_get_slicec, part 3 of a path", func() -> float: return b.string_ns(107, N))
	_report("Engine String.indent call, 160 lines of code", func() -> float: return b.string_ns(108, N))
	_report("Odin string_indent, 160 lines of code", func() -> float: return b.string_ns(109, N))
	_report("Engine String.dedent call, 160 lines of code", func() -> float: return b.string_ns(110, N))
	_report("Odin string_dedent, 160 lines of code", func() -> float: return b.string_ns(111, N))
	_report("Engine String.strip_escapes call, 160 lines of code", func() -> float: return b.string_ns(112, N))
	_report("Odin string_strip_escapes, 160 lines of code", func() -> float: return b.string_ns(113, N))
	_report("Engine String.bigrams call, a file name", func() -> float: return b.string_ns(114, N))
	_report("Odin string_bigrams, a file name", func() -> float: return b.string_ns(115, N))
	_report("Engine String.similarity call, a path to a file name", func() -> float: return b.string_ns(116, N))
	_report("Odin string_similarity, a path to a file name", func() -> float: return b.string_ns(117, N))
	_report("Engine String.rsplit call, a sentence on spaces", func() -> float: return b.string_ns(118, N))
	_report("Odin string_rsplit, a sentence on spaces", func() -> float: return b.string_ns(119, N))
	_report("Engine String.split_floats call, 5 numbers", func() -> float: return b.string_ns(120, N))
	_report("Odin string_split_floats, 5 numbers", func() -> float: return b.string_ns(121, N))
	_report("Engine String.join call, 9 words", func() -> float: return b.string_ns(122, N))
	_report("Odin string_join, 9 words", func() -> float: return b.string_ns(123, N))
	_report("Engine String.validate_node_name call, a valid name", func() -> float: return b.string_ns(124, N))
	_report("Odin string_validate_node_name, a valid name", func() -> float: return b.string_ns(125, N))
	_report("Engine String.validate_node_name call, 2 replaced", func() -> float: return b.string_ns(126, N))
	_report("Odin string_validate_node_name, 2 replaced", func() -> float: return b.string_ns(127, N))
	_report("Engine String.validate_filename call, 2 replaced", func() -> float: return b.string_ns(128, N))
	_report("Odin string_validate_filename, 2 replaced", func() -> float: return b.string_ns(129, N))
	_report("Engine String.is_valid_unicode_identifier call", func() -> float: return b.string_ns(130, N))
	_report("Odin string_is_valid_unicode_identifier", func() -> float: return b.string_ns(131, N))
	_report("Engine String.num_int64 call, 7 digits in base 16", func() -> float: return b.string_ns(132, N))
	_report("Odin string_num_int64, 7 digits in base 16", func() -> float: return b.string_ns(133, N))
	_report("Engine String.num_uint64 call, 16 digits in base 16", func() -> float: return b.string_ns(134, N))
	_report("Odin string_num_uint64, 16 digits in base 16", func() -> float: return b.string_ns(135, N))
	_report("Engine String.num call, -123.456", func() -> float: return b.string_ns(136, N))
	_report("Odin string_num, -123.456", func() -> float: return b.string_ns(137, N))
	_report("Engine String.chr call", func() -> float: return b.string_ns(138, N))
	_report("Odin string_chr", func() -> float: return b.string_ns(139, N))
	_report("Engine String.num_scientific call, -123.456", func() -> float: return b.string_ns(140, N))
	_report("Odin string_num_scientific, -123.456", func() -> float: return b.string_ns(141, N))
	_report("Engine String.c_escape call, 5 escaped", func() -> float: return b.string_ns(142, N))
	_report("Odin string_c_escape, 5 escaped", func() -> float: return b.string_ns(143, N))
	_report("Engine String.json_escape call, 5 escaped", func() -> float: return b.string_ns(144, N))
	_report("Odin string_json_escape, 5 escaped", func() -> float: return b.string_ns(145, N))
	_report("Engine String.xml_escape call, 8 escaped", func() -> float: return b.string_ns(146, N))
	_report("Odin string_xml_escape, 8 escaped", func() -> float: return b.string_ns(147, N))
	_report("Engine String.c_unescape call, 5 escapes", func() -> float: return b.string_ns(148, N))
	_report("Odin string_c_unescape, 5 escapes", func() -> float: return b.string_ns(149, N))
	_report("Engine String.xml_unescape call, 8 entities", func() -> float: return b.string_ns(150, N))
	_report("Odin string_xml_unescape, 8 entities", func() -> float: return b.string_ns(151, N))
	_report("Engine String.uri_encode call, 7 encoded", func() -> float: return b.string_ns(152, N))
	_report("Odin string_uri_encode, 7 encoded", func() -> float: return b.string_ns(153, N))
	_report("Engine String.uri_decode call, 7 escapes", func() -> float: return b.string_ns(154, N))
	_report("Odin string_uri_decode, 7 escapes", func() -> float: return b.string_ns(155, N))
	_report("Engine String.uri_file_decode call, 7 escapes", func() -> float: return b.string_ns(156, N))
	_report("Odin string_uri_file_decode, 7 escapes", func() -> float: return b.string_ns(157, N))
	_report("Engine String.hex_decode call, 12 bytes", func() -> float: return b.string_ns(158, N))
	_report("Odin string_hex_decode, 12 bytes", func() -> float: return b.string_ns(159, N))
	_report("Engine String.to_ascii_buffer call, 24 characters", func() -> float: return b.string_ns(160, N))
	_report("Odin string_to_ascii_buffer, 24 characters", func() -> float: return b.string_ns(161, N))
	_report("Engine String.to_utf8_buffer call, 24 characters", func() -> float: return b.string_ns(162, N))
	_report("Odin string_to_utf8_buffer, 24 characters", func() -> float: return b.string_ns(163, N))
	_report("Engine String.to_utf16_buffer call, 24 characters", func() -> float: return b.string_ns(164, N))
	_report("Odin string_to_utf16_buffer, 24 characters", func() -> float: return b.string_ns(165, N))
	_report("Engine String.to_utf32_buffer call, 24 characters", func() -> float: return b.string_ns(166, N))
	_report("Odin string_to_utf32_buffer, 24 characters", func() -> float: return b.string_ns(167, N))
	_report("Engine String.to_wchar_buffer call, 24 characters", func() -> float: return b.string_ns(168, N))
	_report("Odin string_to_wchar_buffer, 24 characters", func() -> float: return b.string_ns(169, N))
	_report("Engine PackedByteArray.get_string_from_ascii call, 24 characters", func() -> float: return b.string_ns(170, N))
	_report("Odin packed_byte_array_get_string_from_ascii, 24 characters", func() -> float: return b.string_ns(171, N))
	_report("Engine PackedByteArray.get_string_from_utf8 call, 24 characters", func() -> float: return b.string_ns(172, N))
	_report("Odin packed_byte_array_get_string_from_utf8, 24 characters", func() -> float: return b.string_ns(173, N))
	_report("Engine PackedByteArray.get_string_from_utf16 call, 24 characters", func() -> float: return b.string_ns(174, N))
	_report("Odin packed_byte_array_get_string_from_utf16, 24 characters", func() -> float: return b.string_ns(175, N))
	_report("Engine PackedByteArray.get_string_from_utf32 call, 24 characters", func() -> float: return b.string_ns(176, N))
	_report("Odin packed_byte_array_get_string_from_utf32, 24 characters", func() -> float: return b.string_ns(177, N))
	_report("Engine PackedByteArray.get_string_from_wchar call, 24 characters", func() -> float: return b.string_ns(178, N))
	_report("Odin packed_byte_array_get_string_from_wchar, 24 characters", func() -> float: return b.string_ns(179, N))
	_report("Engine PackedByteArray.hex_encode call, 12 bytes", func() -> float: return b.string_ns(180, N))
	_report("Odin packed_byte_array_hex_encode, 12 bytes", func() -> float: return b.string_ns(181, N))
	_report("Engine String.md5_text call, 24 characters", func() -> float: return b.string_ns(182, N))
	_report("Odin string_md5_text, 24 characters", func() -> float: return b.string_ns(183, N))
	_report("Engine String.sha1_text call, 24 characters", func() -> float: return b.string_ns(184, N))
	_report("Odin string_sha1_text, 24 characters", func() -> float: return b.string_ns(185, N))
	_report("Engine String.sha256_text call, 24 characters", func() -> float: return b.string_ns(186, N))
	_report("Odin string_sha256_text, 24 characters", func() -> float: return b.string_ns(187, N))
	_report("Engine String.md5_buffer call, 24 characters", func() -> float: return b.string_ns(188, N))
	_report("Odin string_md5_buffer, 24 characters", func() -> float: return b.string_ns(189, N))
	_report("Engine String.sha1_buffer call, 24 characters", func() -> float: return b.string_ns(190, N))
	_report("Odin string_sha1_buffer, 24 characters", func() -> float: return b.string_ns(191, N))
	_report("Engine String.sha256_buffer call, 24 characters", func() -> float: return b.string_ns(192, N))
	_report("Odin string_sha256_buffer, 24 characters", func() -> float: return b.string_ns(193, N))
	_report("Engine String.humanize_size call, 100 B", func() -> float: return b.string_ns(194, N))
	_report("Odin string_humanize_size, 100 B", func() -> float: return b.string_ns(195, N))
	_report("Engine String.humanize_size call, 1.50 KiB", func() -> float: return b.string_ns(196, N))
	_report("Odin string_humanize_size, 1.50 KiB", func() -> float: return b.string_ns(197, N))
	_report("Engine NodePath.slice call, 3 of 5", func() -> float: return b.string_ns(198, N))
	_report("Odin node_path_slice, 3 of 5", func() -> float: return b.string_ns(199, N))
	_report("Engine NodePath.get_as_property_path call, 1 name", func() -> float: return b.string_ns(200, N))
	_report("Odin node_path_get_as_property_path, 1 name", func() -> float: return b.string_ns(201, N))
	_report("Engine NodePath.get_as_property_path call, 2 names", func() -> float: return b.string_ns(202, N))
	_report("Odin node_path_get_as_property_path, 2 names", func() -> float: return b.string_ns(203, N))
	_report("Engine String.format call, 2 Array values", func() -> float: return b.string_ns(204, N))
	_report("Odin string_format, 2 Array values", func() -> float: return b.string_ns(205, N))
	_report("Engine String.format call, 2 Dictionary values", func() -> float: return b.string_ns(206, N))
	_report("Odin string_format, 2 Dictionary values", func() -> float: return b.string_ns(207, N))
	_report("Engine String.to_multibyte_char_buffer call, CP1252", func() -> float: return b.string_ns(208, N))
	_report("Odin string_to_multibyte_char_buffer, CP1252", func() -> float: return b.string_ns(209, N))
	_report("Engine PackedByteArray.get_string_from_multibyte_char call, CP1252", func() -> float: return b.string_ns(210, N))
	_report("Odin packed_byte_array_get_string_from_multibyte_char, CP1252", func() -> float: return b.string_ns(211, N))
	_report("Engine String(NodePath) call, 3 names and 2 subnames", func() -> float: return b.string_ns(212, N))
	_report("Odin string_new_from_node_path, 3 names and 2 subnames", func() -> float: return b.string_ns(213, N))
	_report("Engine NodePath copy and destroy calls", func() -> float: return b.string_ns(214, N))
	_report("Odin node_path_new_from_node_path and node_path_destroy", func() -> float: return b.string_ns(215, N))
	_report("Engine NodePath(String) call, 3 names and 2 subnames", func() -> float: return b.string_ns(216, N))
	_report("Odin node_path_new_from_string, 3 names and 2 subnames", func() -> float: return b.string_ns(217, N))
	_report("Engine PackedInt64Array copy and destroy calls, 16 numbers", func() -> float: return b.string_ns(218, N))
	_report("Odin packed_int64_array_new_from_packed_int64_array and packed_int64_array_destroy", func() -> float: return b.string_ns(219, N))
	_report("Engine PackedInt64Array(Array) and destroy calls, 16 ints", func() -> float: return b.string_ns(220, N))
	_report("Odin packed_int64_array_new_from_array and packed_int64_array_destroy", func() -> float: return b.string_ns(221, N))
	_report("Engine Array(PackedInt64Array) and destroy calls, 16 numbers", func() -> float: return b.string_ns(222, N))
	_report("Odin array_new_from_packed_int64_array and array_destroy", func() -> float: return b.string_ns(223, N))
	_report("Engine Array copy constructor and destroy calls, 16 ints", func() -> float: return b.string_ns(224, N))
	_report("Odin array_new_from_array and array_destroy", func() -> float: return b.string_ns(225, N))
	_report("Engine Array default constructor and destroy calls", func() -> float: return b.string_ns(226, N))
	_report("Odin array_new and array_destroy", func() -> float: return b.string_ns(227, N))
	_report("Engine Dictionary copy constructor and destroy calls, 16 ints", func() -> float: return b.string_ns(228, N))
	_report("Odin dictionary_new_from_dictionary and dictionary_destroy", func() -> float: return b.string_ns(229, N))
	_report("Engine Dictionary default constructor, set and destroy calls, 16 ints", func() -> float: return b.string_ns(230, N))
	_report("Odin dictionary_new, dictionary_set and dictionary_destroy, 16 ints", func() -> float: return b.string_ns(231, N))
	_report("Engine Dictionary default constructor and destroy calls, empty", func() -> float: return b.string_ns(232, N))
	_report("Odin dictionary_new and dictionary_destroy, empty", func() -> float: return b.string_ns(233, N))
	_report("Engine typed Array constructor and destroy calls, 16 ints to int", func() -> float: return b.string_ns(234, N))
	_report("Odin array_new_from_array_int_string_name_variant and array_destroy, 16 ints to int", func() -> float: return b.string_ns(235, N))
	_report("Engine typed Dictionary constructor and destroy calls, 16 ints to int", func() -> float: return b.string_ns(236, N))
	_report("Odin dictionary_new_from_dictionary_int_string_name_variant_int_string_name_variant and dictionary_destroy, 16 ints to int", func() -> float: return b.string_ns(237, N))
	_report("Engine typed Array constructor and destroy calls, 16 ints to float", func() -> float: return b.string_ns(238, N))
	_report("Odin array_new_from_array_int_string_name_variant and array_destroy, 16 ints to float", func() -> float: return b.string_ns(239, N))
	_report("Engine typed Dictionary constructor and destroy calls, 16 ints to float", func() -> float: return b.string_ns(240, N))
	_report("Odin dictionary_new_from_dictionary_int_string_name_variant_int_string_name_variant and dictionary_destroy, 16 ints to float", func() -> float: return b.string_ns(241, N))
	_report("Engine Array.assign call, 16 ints into a float Array", func() -> float: return b.string_ns(242, N))
	_report("Odin array_assign, 16 ints into a float Array", func() -> float: return b.string_ns(243, N))
	_report("Engine Dictionary.assign call, 16 ints into a float Dictionary", func() -> float: return b.string_ns(244, N))
	_report("Odin dictionary_assign, 16 ints into a float Dictionary", func() -> float: return b.string_ns(245, N))
	_report("Engine Array.assign call, 16 RefCounted into a RefCounted Array", func() -> float: return b.string_ns(246, N))
	_report("Odin array_assign, 16 RefCounted into a RefCounted Array", func() -> float: return b.string_ns(247, N))
	_report("Engine Dictionary.assign call, 16 RefCounted into a RefCounted Dictionary", func() -> float: return b.string_ns(248, N))
	_report("Odin dictionary_assign, 16 RefCounted into a RefCounted Dictionary", func() -> float: return b.string_ns(249, N))
	_report("Engine String.split call, cached String on a sentence", func() -> float: return b.ident_ns(52, N))
	_report("Engine StringName.length call", func() -> float: return b.ident_ns(53, N))
	_report("Odin string_name_length", func() -> float: return b.ident_ns(54, N))
	_report("Engine StringName.hash call", func() -> float: return b.ident_ns(55, N))
	_report("Odin string_name_hash", func() -> float: return b.ident_ns(56, N))
	_report("Engine StringName.find call, cached String in a sentence", func() -> float: return b.ident_ns(57, N))
	_report("Odin string_name_find, cached String in a sentence", func() -> float: return b.ident_ns(58, N))
	_report("Odin string_split, cached String on a sentence", func() -> float: return b.ident_ns(36, N))
	_report("Odin string_split_text, Odin text on a sentence", func() -> float: return b.ident_ns(37, N))
	_report("Odin string_split_parts, each part read in place", func() -> float: return b.ident_ns(38, N))
	_report("Engine String.to_int call, cached String", func() -> float: return b.ident_ns(59, N))
	_report("Odin string_to_int, cached String", func() -> float: return b.ident_ns(39, N))
	_report("Odin runes_to_int, the String read in place", func() -> float: return b.ident_ns(40, N))
	_report("Engine String.to_float call, cached String", func() -> float: return b.ident_ns(60, N))
	_report("Odin string_to_float, cached String", func() -> float: return b.ident_ns(41, N))
	_report("Odin runes_to_float, the String read in place", func() -> float: return b.ident_ns(42, N))
	_report("Engine String.is_valid_float call, cached String", func() -> float: return b.ident_ns(61, N))
	_report("Odin string_is_valid_float, cached String", func() -> float: return b.ident_ns(62, N))
	_report("Engine NodePath.get_name_count call", func() -> float: return b.ident_ns(63, N))
	_report("Odin node_path_get_name_count", func() -> float: return b.ident_ns(64, N))
	_report("Engine NodePath.hash call", func() -> float: return b.ident_ns(65, N))
	_report("Odin node_path_hash", func() -> float: return b.ident_ns(66, N))
	_report("Engine NodePath.get_name call", func() -> float: return b.ident_ns(67, N))
	_report("Odin node_path_get_name", func() -> float: return b.ident_ns(68, N))
	_report("Engine Array.get call, a StringName element", func() -> float: return b.ident_ns(69, N))
	_report("Odin array_get, a StringName element", func() -> float: return b.ident_ns(70, N))
	_report("Engine StringName copy constructor", func() -> float: return b.ident_ns(71, N))
	_report("Odin name_copy", func() -> float: return b.ident_ns(72, N))
	_report("Engine Array.get call, a String element", func() -> float: return b.ident_ns(73, N))
	_report("Odin array_get, a String element", func() -> float: return b.ident_ns(74, N))
	_report("Engine String copy constructor", func() -> float: return b.ident_ns(75, N))
	_report("Odin string_copy", func() -> float: return b.ident_ns(76, N))
	_report("Engine STRING_NAME Variant constructor", func() -> float: return b.ident_ns(77, N))
	_report("Odin variant of a StringName", func() -> float: return b.ident_ns(78, N))
	_report("Engine STRING Variant constructor", func() -> float: return b.ident_ns(79, N))
	_report("Odin variant of a String", func() -> float: return b.ident_ns(80, N))
	_report("Odin string to Variant, as before", func() -> float: return b.ident_ns(81, N))
	_report("Odin variant of an Odin string", func() -> float: return b.ident_ns(82, N))
	_report("Engine PackedByteArray.decode_u32 call", func() -> float: return b.ident_ns(83, N))
	_report("Odin packed_byte_array_decode_u32", func() -> float: return b.ident_ns(84, N))
	_report("Engine PackedByteArray.decode_half call", func() -> float: return b.ident_ns(85, N))
	_report("Odin packed_byte_array_decode_half", func() -> float: return b.ident_ns(86, N))
	_report("Engine String.unicode_at call", func() -> float: return b.ident_ns(87, N))
	_report("Odin string_unicode_at", func() -> float: return b.ident_ns(88, N))
	_report("Engine String.hex_to_int call", func() -> float: return b.ident_ns(89, N))
	_report("Odin string_hex_to_int", func() -> float: return b.ident_ns(90, N))
	_report("Engine String.hash call", func() -> float: return b.ident_ns(91, N))
	_report("Odin string_hash", func() -> float: return b.ident_ns(92, N))
	_report("Engine String.is_valid_filename call", func() -> float: return b.ident_ns(93, N))
	_report("Odin string_is_valid_filename", func() -> float: return b.ident_ns(94, N))
	_report("Engine Array.is_typed call", func() -> float: return b.ident_ns(95, N))
	_report("Odin array_is_typed", func() -> float: return b.ident_ns(96, N))
	_report("Engine String.is_valid_html_color call", func() -> float: return b.ident_ns(97, N))
	_report("Odin string_is_valid_html_color", func() -> float: return b.ident_ns(98, N))
	_report("Engine String.is_valid_ip_address call", func() -> float: return b.ident_ns(99, N))
	_report("Odin string_is_valid_ip_address", func() -> float: return b.ident_ns(100, N))
	_report("Engine Array.is_same_typed call", func() -> float: return b.ident_ns(101, N))
	_report("Odin array_is_same_typed", func() -> float: return b.ident_ns(102, N))
	_report("Engine Dictionary.is_same_typed call", func() -> float: return b.ident_ns(103, N))
	_report("Odin dictionary_is_same_typed", func() -> float: return b.ident_ns(104, N))
	_report("Engine Callable.is_null call", func() -> float: return b.ident_ns(105, N))
	_report("Odin callable_is_null", func() -> float: return b.ident_ns(106, N))
	_report("Engine Callable.get_object_id call", func() -> float: return b.ident_ns(107, N))
	_report("Odin callable_get_object_id", func() -> float: return b.ident_ns(108, N))
	_report("Engine Signal.is_null call", func() -> float: return b.ident_ns(109, N))
	_report("Odin signal_is_null", func() -> float: return b.ident_ns(110, N))
	_report("Engine PackedInt64Array.set call", func() -> float: return b.ident_ns(111, N))
	_report("Odin packed_int64_array_set", func() -> float: return b.ident_ns(112, N))
	_report("Engine PackedVector3Array.set call", func() -> float: return b.ident_ns(113, N))
	_report("Odin packed_vector3_array_set", func() -> float: return b.ident_ns(114, N))
	_report("Engine PackedByteArray.encode_u32 call", func() -> float: return b.ident_ns(115, N))
	_report("Odin packed_byte_array_encode_u32", func() -> float: return b.ident_ns(116, N))
	_report("Engine PackedByteArray.encode_half call", func() -> float: return b.ident_ns(117, N))
	_report("Odin packed_byte_array_encode_half", func() -> float: return b.ident_ns(118, N))
	_report("Engine PackedByteArray.bswap32 call", func() -> float: return b.ident_ns(119, N))
	_report("Odin packed_byte_array_bswap32", func() -> float: return b.ident_ns(120, N))
	_report("Engine PackedByteArray.bswap16_long call", func() -> float: return b.ident_ns(121, N / 100))
	_report("Odin packed_byte_array_bswap16_long", func() -> float: return b.ident_ns(122, N / 100))
	_report("Engine String.get_slice_count call", func() -> float: return b.ident_ns(123, N))
	_report("Odin string_get_slice_count", func() -> float: return b.ident_ns(124, N))
	_report("Engine String.match call", func() -> float: return b.ident_ns(125, N))
	_report("Odin string_match", func() -> float: return b.ident_ns(126, N))
	_report("Engine String.matchn call", func() -> float: return b.ident_ns(127, N))
	_report("Odin string_matchn", func() -> float: return b.ident_ns(128, N))
	_report("Engine String.is_subsequence_of call", func() -> float: return b.ident_ns(129, N))
	_report("Odin string_is_subsequence_of", func() -> float: return b.ident_ns(130, N))
	_report("Engine String.is_subsequence_ofn call", func() -> float: return b.ident_ns(131, N))
	_report("Odin string_is_subsequence_ofn", func() -> float: return b.ident_ns(132, N))
	_report("Engine PackedInt64Array.fill call", func() -> float: return b.ident_ns(133, N))
	_report("Odin packed_int64_array_fill", func() -> float: return b.ident_ns(134, N))
	_report("Engine PackedInt64Array.reverse call", func() -> float: return b.ident_ns(135, N))
	_report("Odin packed_int64_array_reverse", func() -> float: return b.ident_ns(136, N))
	_report("Engine PackedByteArray.fill call", func() -> float: return b.ident_ns(137, N))
	_report("Odin packed_byte_array_fill", func() -> float: return b.ident_ns(138, N))
	_report("Engine PackedByteArray.decode_var call", func() -> float: return b.ident_ns(139, N))
	_report("Odin packed_byte_array_decode_var", func() -> float: return b.ident_ns(140, N))
	_report("Engine PackedByteArray.encode_var call", func() -> float: return b.ident_ns(141, N))
	_report("Odin packed_byte_array_encode_var", func() -> float: return b.ident_ns(142, N))
	_report("Engine PackedByteArray.to_float32_array call, 64 bytes", func() -> float: return b.ident_ns(143, N))
	_report("Odin packed_byte_array_to_float32_array, 64 bytes", func() -> float: return b.ident_ns(144, N))
	_report("Engine PackedVector3Array.to_byte_array call, 16", func() -> float: return b.ident_ns(145, N))
	_report("Odin packed_vector3_array_to_byte_array, 16", func() -> float: return b.ident_ns(146, N))
	_report("Engine PackedStringArray.to_byte_array call, 3", func() -> float: return b.ident_ns(147, N))
	_report("Odin packed_string_array_to_byte_array, 3", func() -> float: return b.ident_ns(148, N))
	_report("Engine PackedInt32Array.insert and remove_at calls, 64", func() -> float: return b.ident_ns(149, N))
	_report("Odin packed_int32_array_insert and remove_at, 64", func() -> float: return b.ident_ns(150, N))
	_report("Engine PackedInt32Array.erase call, 64 none equal", func() -> float: return b.ident_ns(151, N))
	_report("Odin packed_int32_array_erase, 64 none equal", func() -> float: return b.ident_ns(152, N))
	_report("Engine Array.push_back and pop_back calls, 64", func() -> float: return b.ident_ns(153, N))
	_report("Odin array_push_back and array_pop_back, 64", func() -> float: return b.ident_ns(154, N))
	_report("Engine Array.insert and remove_at calls, 64", func() -> float: return b.ident_ns(226, N))
	_report("Odin array_insert and array_remove_at, 64", func() -> float: return b.ident_ns(227, N))
	_report("Engine Array.push_back calls, 64 from empty, then clear", func() -> float: return b.ident_ns(155, N))
	_report("Odin array_push_back, 64 from empty, then clear", func() -> float: return b.ident_ns(156, N))
	_report("mem_realloc2 through CowData's growth to 64 Variants", func() -> float: return b.ident_ns(157, N))
	_report("Engine PackedInt32Array.push_back call, shared 64", func() -> float: return b.ident_ns(158, N))
	_report("Odin packed_int32_array_push_back, shared 64", func() -> float: return b.ident_ns(159, N))
	_report("Engine Array.push_back call, shared 64", func() -> float: return b.ident_ns(160, N))
	_report("Odin array_push_back, shared 64", func() -> float: return b.ident_ns(161, N))
	_report("Engine PackedStringArray.set, push_back and remove_at calls, 64", func() -> float: return b.ident_ns(162, N))
	_report("Odin packed_string_array_set, push_back and remove_at, 64", func() -> float: return b.ident_ns(163, N))
	_report("Engine PackedStringArray.push_back call, shared 64", func() -> float: return b.ident_ns(164, N))
	_report("Odin packed_string_array_push_back, shared 64", func() -> float: return b.ident_ns(165, N))
	_report("Engine Array.duplicate call, 64", func() -> float: return b.ident_ns(166, N))
	_report("Odin array_duplicate, 64", func() -> float: return b.ident_ns(167, N))
	_report("Engine Array.slice call, every other of 64", func() -> float: return b.ident_ns(168, N))
	_report("Odin array_slice, every other of 64", func() -> float: return b.ident_ns(169, N))
	_report("Engine Array.resize call, Array[int] 0 to 64, then clear", func() -> float: return b.ident_ns(170, N))
	_report("Odin array_resize, Array[int] 0 to 64, then array_clear", func() -> float: return b.ident_ns(171, N))
	_report("Engine Array.push_back call, shared Array[int] of 64", func() -> float: return b.ident_ns(172, N))
	_report("Odin array_push_back, shared Array[int] of 64", func() -> float: return b.ident_ns(173, N))
	_report("Engine Array.append_array call, Array[int] of 64 onto 1, then clear", func() -> float: return b.ident_ns(174, N))
	_report("Odin array_append_array, Array[int] of 64 onto 1, then array_clear", func() -> float: return b.ident_ns(175, N))
	_report("Engine Array.assign call, Array of 64", func() -> float: return b.ident_ns(176, N))
	_report("Odin array_assign, Array of 64", func() -> float: return b.ident_ns(177, N))
	_report("Engine Array.min call, Array of 64 ints", func() -> float: return b.ident_ns(178, N))
	_report("Odin array_min, Array of 64 ints", func() -> float: return b.ident_ns(179, N))
	_report("Engine Array.sort call, Array of 64 ints, assigned first", func() -> float: return b.ident_ns(180, N))
	_report("Odin array_sort, Array of 64 ints, assigned first", func() -> float: return b.ident_ns(181, N))
	_report("Engine Array.sort call, Array of 64 Strings, assigned first", func() -> float: return b.ident_ns(182, N))
	_report("Odin array_sort, Array of 64 Strings, assigned first", func() -> float: return b.ident_ns(183, N))
	_report("Engine Array.bsearch call, sorted Array of 64 ints", func() -> float: return b.ident_ns(184, N))
	_report("Odin array_bsearch, sorted Array of 64 ints", func() -> float: return b.ident_ns(185, N))
	_report("Engine Array.hash call, Array of 64 ints", func() -> float: return b.ident_ns(186, N))
	_report("Odin array_hash, Array of 64 ints", func() -> float: return b.ident_ns(187, N))
	_report("Engine Array.get_typed_class_name call, destroyed", func() -> float: return b.ident_ns(188, N))
	_report("Odin array_get_typed_class_name, destroyed", func() -> float: return b.ident_ns(189, N))
	_report("Engine Array.make_read_only call, new Array, destroyed", func() -> float: return b.ident_ns(190, N))
	_report("Odin array_make_read_only, new Array, destroyed", func() -> float: return b.ident_ns(191, N))
	_report("Engine Array.duplicate_deep call, Array of 64 ints, destroyed", func() -> float: return b.ident_ns(192, N))
	_report("Odin array_duplicate_deep, Array of 64 ints, destroyed", func() -> float: return b.ident_ns(193, N))
	_report("Engine Dictionary.hash call, 64 ints to ints", func() -> float: return b.ident_ns(194, N))
	_report("Odin dictionary_hash, 64 ints to ints", func() -> float: return b.ident_ns(195, N))
	_report("Engine Dictionary.get_typed_key_class_name call, destroyed", func() -> float: return b.ident_ns(196, N))
	_report("Odin dictionary_get_typed_key_class_name, destroyed", func() -> float: return b.ident_ns(197, N))
	_report("Engine Dictionary.make_read_only call, new Dictionary, destroyed", func() -> float: return b.ident_ns(198, N))
	_report("Odin dictionary_make_read_only, new Dictionary, destroyed", func() -> float: return b.ident_ns(199, N))
	_report("Engine Array.pick_random call, 64 ints", func() -> float: return b.ident_ns(200, N))
	_report("Odin array_pick_random, 64 ints", func() -> float: return b.ident_ns(201, N))
	_report("Engine PackedInt64Array.duplicate call, 64 ints", func() -> float: return b.ident_ns(202, N))
	_report("Odin packed_int64_array_duplicate, 64 ints", func() -> float: return b.ident_ns(203, N))
	_report("Engine Callable.hash call", func() -> float: return b.ident_ns(204, N))
	_report("Odin callable_hash", func() -> float: return b.ident_ns(205, N))
	_report("Engine Callable.get_method call", func() -> float: return b.ident_ns(206, N))
	_report("Odin callable_get_method", func() -> float: return b.ident_ns(207, N))
	_report("Engine Callable.get_bound_arguments_count call", func() -> float: return b.ident_ns(208, N))
	_report("Odin callable_get_bound_arguments_count", func() -> float: return b.ident_ns(209, N))
	_report("Engine Signal.get_name call", func() -> float: return b.ident_ns(210, N))
	_report("Odin signal_get_name", func() -> float: return b.ident_ns(211, N))
	_report("Engine Callable.create call, made and destroyed", func() -> float: return b.ident_ns(212, N))
	_report("Odin callable_create, made and destroyed", func() -> float: return b.ident_ns(213, N))
	_report("Engine PackedByteArray.decompress of 300 bytes deflated", func() -> float: return b.ident_ns(214, N))
	_report("Odin packed_byte_array_decompress, 300 bytes deflated", func() -> float: return b.ident_ns(215, N))
	_report("Engine PackedByteArray.decompress of 200 KB deflated", func() -> float: return b.ident_ns(216, N / 1000))
	_report("Odin packed_byte_array_decompress, 200 KB deflated", func() -> float: return b.ident_ns(217, N / 1000))
	_report("Engine PackedByteArray.decompress of 200 KB gzipped", func() -> float: return b.ident_ns(218, N / 1000))
	_report("Odin packed_byte_array_decompress, 200 KB gzipped", func() -> float: return b.ident_ns(219, N / 1000))
	_report("Engine PackedByteArray.decompress of 200 KB FastLZ", func() -> float: return b.ident_ns(220, N / 1000))
	_report("Odin packed_byte_array_decompress, 200 KB FastLZ", func() -> float: return b.ident_ns(221, N / 1000))
	_report("Engine PackedByteArray.decompress_dynamic of 200 KB deflated", func() -> float: return b.ident_ns(222, N / 1000))
	_report("Odin packed_byte_array_decompress_dynamic, 200 KB deflated", func() -> float: return b.ident_ns(223, N / 1000))
	_report("Engine StringName(String) constructor", func() -> float: return b.ident_ns(224, N))
	_report("Odin string_name_new_from_string, cached", func() -> float: return b.ident_ns(225, N))
	_report("Engine String.num_int64 call, made and destroyed", func() -> float: return b.ident_ns(43, N))
	_report("Odin string_of_int, made and destroyed", func() -> float: return b.ident_ns(44, N))
	_report("Engine String.num call, made and destroyed", func() -> float: return b.ident_ns(45, N))
	_report("Odin string_of_float, made and destroyed", func() -> float: return b.ident_ns(46, N))
	_report("Engine Vector3.length call", func() -> float: return b.vector_ns(0, N))
	_report("Odin vector3_length", func() -> float: return b.vector_ns(1, N))
	_report("Engine Vector3.normalized call", func() -> float: return b.vector_ns(2, N))
	_report("Odin vector3_normalized", func() -> float: return b.vector_ns(3, N))
	_report("Engine Vector3.dot call", func() -> float: return b.vector_ns(4, N))
	_report("Odin vector3_dot", func() -> float: return b.vector_ns(5, N))
	_report("Engine Vector3.lerp call", func() -> float: return b.vector_ns(6, N))
	_report("Odin vector3_lerp", func() -> float: return b.vector_ns(7, N))
	_report("Engine Vector3i.length call", func() -> float: return b.vectori_ns(0, N))
	_report("Odin vector3i_length", func() -> float: return b.vectori_ns(1, N))
	_report("Engine Vector3i.distance_squared_to call", func() -> float: return b.vectori_ns(2, N))
	_report("Odin vector3i_distance_squared_to", func() -> float: return b.vectori_ns(3, N))
	_report("Engine Vector3i.snapped call", func() -> float: return b.vectori_ns(4, N))
	_report("Odin vector3i_snapped", func() -> float: return b.vectori_ns(5, N))
	_report("Engine Color.to_rgba32 call", func() -> float: return b.color_ns(0, N))
	_report("Odin color_to_rgba32", func() -> float: return b.color_ns(1, N))
	_report("Engine Color.lerp call", func() -> float: return b.color_ns(2, N))
	_report("Odin color_lerp", func() -> float: return b.color_ns(3, N))
	_report("Engine Color.linear_to_srgb call", func() -> float: return b.color_ns(4, N))
	_report("Odin color_linear_to_srgb", func() -> float: return b.color_ns(5, N))
	_report("Engine Color.from_hsv call", func() -> float: return b.color_ns(6, N))
	_report("Odin color_from_hsv", func() -> float: return b.color_ns(7, N))
	_report("Engine Color.to_html call", func() -> float: return b.color_ns(8, N))
	_report("Odin color_to_html", func() -> float: return b.color_ns(9, N))
	_report("Engine Color.from_string call", func() -> float: return b.color_ns(10, N))
	_report("Odin color_from_string", func() -> float: return b.color_ns(11, N))
	_report("Engine Color.from_ok_hsl call", func() -> float: return b.color_ns(12, N))
	_report("Odin color_from_ok_hsl", func() -> float: return b.color_ns(13, N))
	_report("Engine Basis.inverse call", func() -> float: return b.basis_ns(0, N))
	_report("Odin basis_inverse", func() -> float: return b.basis_ns(1, N))
	_report("Engine Basis.rotated call", func() -> float: return b.basis_ns(2, N))
	_report("Odin basis_rotated", func() -> float: return b.basis_ns(3, N))
	_report("Engine Basis.get_euler call", func() -> float: return b.basis_ns(4, N))
	_report("Odin basis_get_euler", func() -> float: return b.basis_ns(5, N))
	_report("Engine Basis.slerp call", func() -> float: return b.basis_ns(6, N))
	_report("Odin basis_slerp", func() -> float: return b.basis_ns(7, N))
	_report("Engine Transform2D.affine_inverse call", func() -> float: return b.transform_ns(0, N))
	_report("Odin transform2d_affine_inverse", func() -> float: return b.transform_ns(1, N))
	_report("Engine Transform2D.interpolate_with call", func() -> float: return b.transform_ns(2, N))
	_report("Odin transform2d_interpolate_with", func() -> float: return b.transform_ns(3, N))
	_report("Engine Transform3D.affine_inverse call", func() -> float: return b.transform_ns(4, N))
	_report("Odin transform3d_affine_inverse", func() -> float: return b.transform_ns(5, N))
	_report("Engine Transform3D.interpolate_with call", func() -> float: return b.transform_ns(6, N))
	_report("Odin transform3d_interpolate_with", func() -> float: return b.transform_ns(7, N))
	_report("Engine Quaternion.slerp call", func() -> float: return b.quaternion_ns(0, N))
	_report("Odin quaternion_slerp", func() -> float: return b.quaternion_ns(1, N))
	_report("Engine Quaternion.spherical_cubic_interpolate call", func() -> float: return b.quaternion_ns(2, N))
	_report("Odin quaternion_spherical_cubic_interpolate", func() -> float: return b.quaternion_ns(3, N))
	_report("Engine Quaternion.get_euler call", func() -> float: return b.quaternion_ns(4, N))
	_report("Odin quaternion_get_euler", func() -> float: return b.quaternion_ns(5, N))
	_report("Engine Quaternion.inverse call", func() -> float: return b.quaternion_ns(6, N))
	_report("Odin quaternion_inverse", func() -> float: return b.quaternion_ns(7, N))
	_report("Engine Quaternion.log call", func() -> float: return b.quaternion_ns(8, N))
	_report("Odin quaternion_log", func() -> float: return b.quaternion_ns(9, N))
	_report("Engine Quaternion.exp call", func() -> float: return b.quaternion_ns(10, N))
	_report("Odin quaternion_exp", func() -> float: return b.quaternion_ns(11, N))
	_report("Engine Quaternion.spherical_cubic_interpolate_in_time call", func() -> float: return b.quaternion_ns(12, N))
	_report("Odin quaternion_spherical_cubic_interpolate_in_time", func() -> float: return b.quaternion_ns(13, N))
	_report("Engine Transform2D * Transform2D call", func() -> float: return b.product_ns(0, N))
	_report("Odin mul Transform2D * Transform2D", func() -> float: return b.product_ns(1, N))
	_report("Engine Transform2D * Rect2 call", func() -> float: return b.product_ns(2, N))
	_report("Odin mul Transform2D * Rect2", func() -> float: return b.product_ns(3, N))
	_report("Engine Transform2D * PackedVector2Array(64) call", func() -> float: return b.product_ns(4, N / 10))
	_report("Odin mul Transform2D * PackedVector2Array(64)", func() -> float: return b.product_ns(5, N / 10))
	_report("Engine Transform3D * Transform3D call", func() -> float: return b.product_ns(6, N))
	_report("Odin mul Transform3D * Transform3D", func() -> float: return b.product_ns(7, N))
	_report("Engine Transform3D * Vector3 call", func() -> float: return b.product_ns(8, N))
	_report("Odin mul Transform3D * Vector3", func() -> float: return b.product_ns(9, N))
	_report("Engine Transform3D * AABB call", func() -> float: return b.product_ns(10, N))
	_report("Odin mul Transform3D * AABB", func() -> float: return b.product_ns(11, N))
	_report("Engine AABB * Transform3D call", func() -> float: return b.product_ns(12, N))
	_report("Odin mul AABB * Transform3D", func() -> float: return b.product_ns(13, N))
	_report("Engine Transform3D * Plane call", func() -> float: return b.product_ns(14, N))
	_report("Odin mul Transform3D * Plane", func() -> float: return b.product_ns(15, N))
	_report("Engine Transform3D * PackedVector3Array(64) call", func() -> float: return b.product_ns(16, N / 10))
	_report("Odin mul Transform3D * PackedVector3Array(64)", func() -> float: return b.product_ns(17, N / 10))
	_report("Engine PackedVector3Array(64) * Transform3D call", func() -> float: return b.product_ns(18, N / 10))
	_report("Odin mul PackedVector3Array(64) * Transform3D", func() -> float: return b.product_ns(19, N / 10))
	_report("Engine Quaternion * Quaternion call", func() -> float: return b.product_ns(20, N))
	_report("Odin mul Quaternion * Quaternion", func() -> float: return b.product_ns(21, N))
	_report("Engine Quaternion * Vector3 call", func() -> float: return b.product_ns(22, N))
	_report("Odin mul Quaternion * Vector3", func() -> float: return b.product_ns(23, N))
	_report("Engine Projection * Projection call", func() -> float: return b.product_ns(24, N))
	_report("Odin mul Projection * Projection", func() -> float: return b.product_ns(25, N))
	_report("Engine Projection * Vector4 call", func() -> float: return b.product_ns(26, N))
	_report("Odin mul Projection * Vector4", func() -> float: return b.product_ns(27, N))
	_report("Engine Plane.normalized call", func() -> float: return b.plane_ns(0, N))
	_report("Odin plane_normalized", func() -> float: return b.plane_ns(1, N))
	_report("Engine Plane.distance_to call", func() -> float: return b.plane_ns(2, N))
	_report("Odin plane_distance_to", func() -> float: return b.plane_ns(3, N))
	_report("Engine Plane.intersect_3 call", func() -> float: return b.plane_ns(4, N))
	_report("Odin plane_intersect_3", func() -> float: return b.plane_ns(5, N))
	_report("Engine Plane.intersects_ray call", func() -> float: return b.plane_ns(6, N))
	_report("Odin plane_intersects_ray", func() -> float: return b.plane_ns(7, N))
	_report("Engine AABB.merge call", func() -> float: return b.aabb_ns(0, N))
	_report("Odin aabb_merge", func() -> float: return b.aabb_ns(1, N))
	_report("Engine AABB.intersects call", func() -> float: return b.aabb_ns(2, N))
	_report("Odin aabb_intersects", func() -> float: return b.aabb_ns(3, N))
	_report("Engine AABB.intersects_plane call", func() -> float: return b.aabb_ns(4, N))
	_report("Odin aabb_intersects_plane", func() -> float: return b.aabb_ns(5, N))
	_report("Engine AABB.intersects_ray call", func() -> float: return b.aabb_ns(6, N))
	_report("Odin aabb_intersects_ray", func() -> float: return b.aabb_ns(7, N))
	_report("Engine Rect2.has_point call", func() -> float: return b.rect2_ns(0, N))
	_report("Odin rect2_has_point", func() -> float: return b.rect2_ns(1, N))
	_report("Engine Rect2.intersection call", func() -> float: return b.rect2_ns(2, N))
	_report("Odin rect2_intersection", func() -> float: return b.rect2_ns(3, N))
	_report("Engine Rect2.merge call", func() -> float: return b.rect2_ns(4, N))
	_report("Odin rect2_merge", func() -> float: return b.rect2_ns(5, N))
	_report("Engine Rect2i.intersection call", func() -> float: return b.rect2_ns(6, N))
	_report("Odin rect2i_intersection", func() -> float: return b.rect2_ns(7, N))
	_report("Engine Projection.inverse call", func() -> float: return b.projection_ns(0, N))
	_report("Odin projection_inverse", func() -> float: return b.projection_ns(1, N))
	_report("Engine Projection.determinant call", func() -> float: return b.projection_ns(2, N))
	_report("Odin projection_determinant", func() -> float: return b.projection_ns(3, N))
	_report("Engine Projection.get_projection_plane call", func() -> float: return b.projection_ns(4, N))
	_report("Odin projection_get_projection_plane", func() -> float: return b.projection_ns(5, N))
	_report("Engine Projection.create_perspective call", func() -> float: return b.projection_ns(6, N))
	_report("Odin projection_create_perspective", func() -> float: return b.projection_ns(7, N))
	_report("Engine sin call", func() -> float: return b.utility_ns(0, N))
	_report("Odin utility_sin", func() -> float: return b.utility_ns(1, N))
	_report("Engine asin call", func() -> float: return b.utility_ns(2, N))
	_report("Odin utility_asin", func() -> float: return b.utility_ns(3, N))
	_report("Engine atan2 call", func() -> float: return b.utility_ns(4, N))
	_report("Odin utility_atan2", func() -> float: return b.utility_ns(5, N))
	_report("Engine fposmod call", func() -> float: return b.utility_ns(6, N))
	_report("Odin utility_fposmod", func() -> float: return b.utility_ns(7, N))
	_report("Engine posmod call", func() -> float: return b.utility_ns(8, N))
	_report("Odin utility_posmod", func() -> float: return b.utility_ns(9, N))
	_report("Engine floori call", func() -> float: return b.utility_ns(10, N))
	_report("Odin utility_floori", func() -> float: return b.utility_ns(11, N))
	_report("Engine snappedf call", func() -> float: return b.utility_ns(12, N))
	_report("Odin utility_snappedf", func() -> float: return b.utility_ns(13, N))
	_report("Engine pow call", func() -> float: return b.utility_ns(14, N))
	_report("Odin utility_pow", func() -> float: return b.utility_ns(15, N))
	_report("Engine ease call", func() -> float: return b.utility_ns(16, N))
	_report("Odin utility_ease", func() -> float: return b.utility_ns(17, N))
	_report("Engine step_decimals call", func() -> float: return b.utility_ns(18, N))
	_report("Odin utility_step_decimals", func() -> float: return b.utility_ns(19, N))
	_report("Engine cubic_interpolate_in_time call", func() -> float: return b.utility_ns(20, N))
	_report("Odin utility_cubic_interpolate_in_time", func() -> float: return b.utility_ns(21, N))
	_report("Engine cubic_interpolate_angle call", func() -> float: return b.utility_ns(22, N))
	_report("Odin utility_cubic_interpolate_angle", func() -> float: return b.utility_ns(23, N))
	_report("Engine bezier_interpolate call", func() -> float: return b.utility_ns(24, N))
	_report("Odin utility_bezier_interpolate", func() -> float: return b.utility_ns(25, N))
	_report("Engine smoothstep call", func() -> float: return b.utility_ns(26, N))
	_report("Odin utility_smoothstep", func() -> float: return b.utility_ns(27, N))
	_report("Engine rotate_toward call", func() -> float: return b.utility_ns(28, N))
	_report("Odin utility_rotate_toward", func() -> float: return b.utility_ns(29, N))
	_report("Engine wrapf call", func() -> float: return b.utility_ns(30, N))
	_report("Odin utility_wrapf", func() -> float: return b.utility_ns(31, N))
	_report("Engine wrapi call", func() -> float: return b.utility_ns(32, N))
	_report("Odin utility_wrapi", func() -> float: return b.utility_ns(33, N))
	_report("Engine pingpong call", func() -> float: return b.utility_ns(34, N))
	_report("Odin utility_pingpong", func() -> float: return b.utility_ns(35, N))
	_report("Engine clampf call", func() -> float: return b.utility_ns(36, N))
	_report("Odin utility_clampf", func() -> float: return b.utility_ns(37, N))
	_report("Engine nearest_po2 call", func() -> float: return b.utility_ns(38, N))
	_report("Odin utility_nearest_po2", func() -> float: return b.utility_ns(39, N))
	_report("Engine is_equal_approx call", func() -> float: return b.utility_ns(40, N))
	_report("Odin utility_is_equal_approx", func() -> float: return b.utility_ns(41, N))
	_report("Engine floor of a float call", func() -> float: return b.variant_utility_ns(0, N))
	_report("Odin utility_floor of a float", func() -> float: return b.variant_utility_ns(1, N))
	_report("Engine lerp of a Vector3 call", func() -> float: return b.variant_utility_ns(2, N))
	_report("Odin utility_lerp of a Vector3", func() -> float: return b.variant_utility_ns(3, N))
	_report("Engine clamp of ints call", func() -> float: return b.variant_utility_ns(4, N))
	_report("Odin utility_clamp of ints", func() -> float: return b.variant_utility_ns(5, N))
	_report("Engine max of three floats call", func() -> float: return b.variant_utility_ns(6, N))
	_report("Odin utility_max of three floats", func() -> float: return b.variant_utility_ns(7, N))
	_report("Engine wrap of ints call", func() -> float: return b.variant_utility_ns(8, N))
	_report("Odin utility_wrap of ints", func() -> float: return b.variant_utility_ns(9, N))
	_report("Engine snapped of a Vector2 call", func() -> float: return b.variant_utility_ns(10, N))
	_report("Odin utility_snapped of a Vector2", func() -> float: return b.variant_utility_ns(11, N))
	_report("Engine typeof of a Vector3 call", func() -> float: return b.variant_utility_ns(12, N))
	_report("Odin utility_typeof of a Vector3", func() -> float: return b.variant_utility_ns(13, N))
	_report("Engine is_same of two Vector3 call", func() -> float: return b.variant_utility_ns(14, N))
	_report("Odin utility_is_same of two Vector3", func() -> float: return b.variant_utility_ns(15, N))
	_report("Engine is_instance_valid of an object call", func() -> float: return b.variant_utility_ns(16, N))
	_report("Odin utility_is_instance_valid of an object", func() -> float: return b.variant_utility_ns(17, N))
	_report("Engine type_string call", func() -> float: return b.variant_utility_ns(18, N))
	_report("Odin utility_type_string", func() -> float: return b.variant_utility_ns(19, N))
	_report("Engine str of a float call", func() -> float: return b.variant_utility_ns(20, N))
	_report("Odin utility_str of a float", func() -> float: return b.variant_utility_ns(21, N))
	_report("Engine str of a Vector3 call", func() -> float: return b.variant_utility_ns(22, N))
	_report("Odin utility_str of a Vector3", func() -> float: return b.variant_utility_ns(23, N))
	_report("Engine str of an Array call", func() -> float: return b.variant_utility_ns(24, N))
	_report("Odin utility_str of an Array", func() -> float: return b.variant_utility_ns(25, N))
	_report("Engine type_convert of a float to int call", func() -> float: return b.variant_utility_ns(26, N))
	_report("Odin utility_type_convert of a float to int", func() -> float: return b.variant_utility_ns(27, N))
	_report("Engine type_convert of a Vector2i to Vector3 call", func() -> float: return b.variant_utility_ns(28, N))
	_report("Odin utility_type_convert of a Vector2i to Vector3", func() -> float: return b.variant_utility_ns(29, N))
	_report("Engine type_convert of a PackedInt32Array to Array call", func() -> float: return b.variant_utility_ns(30, N))
	_report("Odin utility_type_convert of a PackedInt32Array to Array", func() -> float: return b.variant_utility_ns(31, N))
	_report("Engine var_to_str of a float call", func() -> float: return b.variant_utility_ns(32, N))
	_report("Odin utility_var_to_str of a float", func() -> float: return b.variant_utility_ns(33, N))
	_report("Engine var_to_str of a Vector3 call", func() -> float: return b.variant_utility_ns(34, N))
	_report("Odin utility_var_to_str of a Vector3", func() -> float: return b.variant_utility_ns(35, N))
	_report("Engine var_to_str of a Dictionary call", func() -> float: return b.variant_utility_ns(36, N))
	_report("Odin utility_var_to_str of a Dictionary", func() -> float: return b.variant_utility_ns(37, N))
	_report("Engine str_to_var of a float call", func() -> float: return b.variant_utility_ns(38, N))
	_report("Odin utility_str_to_var of a float", func() -> float: return b.variant_utility_ns(39, N))
	_report("Engine str_to_var of a Vector3 call", func() -> float: return b.variant_utility_ns(40, N))
	_report("Odin utility_str_to_var of a Vector3", func() -> float: return b.variant_utility_ns(41, N))
	_report("Engine str_to_var of a Dictionary call", func() -> float: return b.variant_utility_ns(42, N))
	_report("Odin utility_str_to_var of a Dictionary", func() -> float: return b.variant_utility_ns(43, N))
	_report("Engine hash of a Vector3 call", func() -> float: return b.variant_utility_ns(44, N))
	_report("Odin utility_hash of a Vector3", func() -> float: return b.variant_utility_ns(45, N))
	_report("Engine hash of 64 bytes call", func() -> float: return b.variant_utility_ns(46, N))
	_report("Odin utility_hash of 64 bytes", func() -> float: return b.variant_utility_ns(47, N))
	_report("Engine hash of an Array of 8 Vector2 call", func() -> float: return b.variant_utility_ns(48, N))
	_report("Odin utility_hash of an Array of 8 Vector2", func() -> float: return b.variant_utility_ns(49, N))
	_report("Engine var_to_bytes of a Vector3 call", func() -> float: return b.variant_utility_ns(50, N))
	_report("Odin utility_var_to_bytes of a Vector3", func() -> float: return b.variant_utility_ns(51, N))
	_report("Engine var_to_bytes of a String call", func() -> float: return b.variant_utility_ns(52, N))
	_report("Odin utility_var_to_bytes of a String", func() -> float: return b.variant_utility_ns(53, N))
	_report("Engine var_to_bytes of a Dictionary call", func() -> float: return b.variant_utility_ns(54, N))
	_report("Odin utility_var_to_bytes of a Dictionary", func() -> float: return b.variant_utility_ns(55, N))
	_report("Engine bytes_to_var of a Vector3 call", func() -> float: return b.variant_utility_ns(56, N))
	_report("Odin utility_bytes_to_var of a Vector3", func() -> float: return b.variant_utility_ns(57, N))
	_report("Engine bytes_to_var of a String call", func() -> float: return b.variant_utility_ns(58, N))
	_report("Odin utility_bytes_to_var of a String", func() -> float: return b.variant_utility_ns(59, N))
	_report("Engine bytes_to_var of a Dictionary call", func() -> float: return b.variant_utility_ns(60, N))
	_report("Odin utility_bytes_to_var of a Dictionary", func() -> float: return b.variant_utility_ns(61, N))
	_report("Engine get_indexed of a PackedFloat32Array call", func() -> float: return b.variant_utility_ns(62, N))
	_report("Odin variant_get_index of a PackedFloat32Array", func() -> float: return b.variant_utility_ns(63, N))
	_report("Engine get_indexed of an Array call", func() -> float: return b.variant_utility_ns(64, N))
	_report("Odin variant_get_index of an Array", func() -> float: return b.variant_utility_ns(65, N))
	_report("Engine set_indexed of a PackedFloat32Array call", func() -> float: return b.variant_utility_ns(66, N))
	_report("Odin variant_set_index of a PackedFloat32Array", func() -> float: return b.variant_utility_ns(67, N))
	_report("Engine booleanize of a String call", func() -> float: return b.variant_utility_ns(68, N))
	_report("Odin variant_booleanize of a String", func() -> float: return b.variant_utility_ns(69, N))
	_report("Engine can_convert_strict call", func() -> float: return b.variant_utility_ns(70, N))
	_report("Odin variant_can_convert strict", func() -> float: return b.variant_utility_ns(71, N))
	_report("Engine has_member call", func() -> float: return b.variant_utility_ns(72, N))
	_report("Odin variant_has_member", func() -> float: return b.variant_utility_ns(73, N))
	_report("Engine get_named of Vector2.y call", func() -> float: return b.variant_utility_ns(74, N))
	_report("Odin variant_get_named of Vector2.y", func() -> float: return b.variant_utility_ns(75, N))
	_report("Engine set_named of Color.r8 call", func() -> float: return b.variant_utility_ns(76, N))
	_report("Odin variant_set_named of Color.r8", func() -> float: return b.variant_utility_ns(77, N))
	_report("Engine get_named of a Dictionary key call", func() -> float: return b.variant_utility_ns(78, N))
	_report("Odin variant_get_named of a Dictionary key", func() -> float: return b.variant_utility_ns(79, N))
	_report("Engine has_key of a Dictionary of 8 String keys call", func() -> float: return b.variant_utility_ns(80, N))
	_report("Odin variant_has_key of a Dictionary of 8 String keys", func() -> float: return b.variant_utility_ns(81, N))
	_report("Engine duplicate of an Array of 8 floats call", func() -> float: return b.variant_utility_ns(82, N))
	_report("Odin variant_duplicate of an Array of 8 floats", func() -> float: return b.variant_utility_ns(83, N))
	_report("Engine duplicate of a Dictionary of 8 String keys call", func() -> float: return b.variant_utility_ns(84, N))
	_report("Odin variant_duplicate of a Dictionary of 8 String keys", func() -> float: return b.variant_utility_ns(85, N))
	_report("Engine duplicate of a String call", func() -> float: return b.variant_utility_ns(86, N))
	_report("Odin variant_duplicate of a String", func() -> float: return b.variant_utility_ns(87, N))
	_report("Engine evaluate of int + int call", func() -> float: return b.variant_utility_ns(88, N))
	_report("Odin variant_eval of int + int", func() -> float: return b.variant_utility_ns(89, N))
	_report("Engine evaluate of float * int call", func() -> float: return b.variant_utility_ns(90, N))
	_report("Odin variant_eval of float * int", func() -> float: return b.variant_utility_ns(91, N))
	_report("Engine evaluate of float < float call", func() -> float: return b.variant_utility_ns(92, N))
	_report("Odin variant_eval of float < float", func() -> float: return b.variant_utility_ns(93, N))
	_report("Engine evaluate of int == float call", func() -> float: return b.variant_utility_ns(94, N))
	_report("Odin variant_eval of int == float", func() -> float: return b.variant_utility_ns(95, N))
	_report("Engine evaluate of Vector2 + Vector2 call", func() -> float: return b.variant_utility_ns(96, N))
	_report("Odin variant_eval of Vector2 + Vector2", func() -> float: return b.variant_utility_ns(97, N))
	_report("Engine evaluate of Vector3 * float call", func() -> float: return b.variant_utility_ns(98, N))
	_report("Odin variant_eval of Vector3 * float", func() -> float: return b.variant_utility_ns(99, N))
	_report("Engine evaluate of Vector2i < Vector2i call", func() -> float: return b.variant_utility_ns(100, N))
	_report("Odin variant_eval of Vector2i < Vector2i", func() -> float: return b.variant_utility_ns(101, N))
	_report("Engine evaluate of String + String call", func() -> float: return b.variant_utility_ns(102, N))
	_report("Odin variant_eval of String + String", func() -> float: return b.variant_utility_ns(103, N))
	_report("Engine evaluate of String == StringName call", func() -> float: return b.variant_utility_ns(104, N))
	_report("Odin variant_eval of String == StringName", func() -> float: return b.variant_utility_ns(105, N))
	_report("Engine evaluate of String in String call", func() -> float: return b.variant_utility_ns(106, N))
	_report("Odin variant_eval of String in String", func() -> float: return b.variant_utility_ns(107, N))
	_report("Engine PackedInt64Array.size call", func() -> float: return b.packed_ns(0, N))
	_report("Odin packed_int64_array_size", func() -> float: return b.packed_ns(1, N))
	_report("Engine PackedInt64Array.get call", func() -> float: return b.packed_ns(2, N))
	_report("Odin packed_int64_array_get", func() -> float: return b.packed_ns(3, N))
	_report("Engine PackedInt64Array.find call", func() -> float: return b.packed_ns(4, N))
	_report("Odin packed_int64_array_find", func() -> float: return b.packed_ns(5, N))
	_report("Engine PackedStringArray.find call", func() -> float: return b.packed_ns(6, N))
	_report("Odin packed_string_array_find", func() -> float: return b.packed_ns(7, N))
	_report("Engine PackedInt64Array.slice call", func() -> float: return b.packed_ns(8, N))
	_report("Odin packed_int64_array_slice", func() -> float: return b.packed_ns(9, N))
	_report("Engine PackedStringArray.slice call, 12 of 16", func() -> float: return b.packed_ns(16, N))
	_report("Odin packed_string_array_slice, 12 of 16", func() -> float: return b.packed_ns(17, N))
	_report("Engine PackedInt64Array.push_back call", func() -> float: return b.packed_ns(10, N))
	_report("Odin packed_int64_array_push_back", func() -> float: return b.packed_ns(11, N))
	_report("Engine PackedInt64Array.resize call", func() -> float: return b.packed_ns(12, N))
	_report("Odin packed_int64_array_resize", func() -> float: return b.packed_ns(13, N))
	_report("Engine PackedInt64Array.append_array call", func() -> float: return b.packed_ns(14, N))
	_report("Odin packed_int64_array_append_array", func() -> float: return b.packed_ns(15, N))
	_report("Engine PackedInt32Array.sort of 16 call", func() -> float: return b.packed_sort_ns(0, 16, N))
	_report("Odin packed_int32_array_sort of 16", func() -> float: return b.packed_sort_ns(1, 16, N))
	_report("Engine PackedInt32Array.sort of 256 call", func() -> float: return b.packed_sort_ns(0, 256, N / 16))
	_report("Odin packed_int32_array_sort of 256", func() -> float: return b.packed_sort_ns(1, 256, N / 16))
	_report("Engine PackedInt32Array.sort of 4096 call", func() -> float: return b.packed_sort_ns(0, 4096, N / 256))
	_report("Odin packed_int32_array_sort of 4096", func() -> float: return b.packed_sort_ns(1, 4096, N / 256))
	_report("Engine PackedFloat32Array.sort of 256 call", func() -> float: return b.packed_sort_ns(2, 256, N / 16))
	_report("Odin packed_float32_array_sort of 256", func() -> float: return b.packed_sort_ns(3, 256, N / 16))
	_report("Engine PackedFloat32Array.sort of 4096 call", func() -> float: return b.packed_sort_ns(2, 4096, N / 256))
	_report("Odin packed_float32_array_sort of 4096", func() -> float: return b.packed_sort_ns(3, 4096, N / 256))
	_report("Engine PackedInt64Array.sort of 4096 call", func() -> float: return b.packed_sort_ns(4, 4096, N / 256))
	_report("Odin packed_int64_array_sort of 4096", func() -> float: return b.packed_sort_ns(5, 4096, N / 256))
	_report("Engine PackedInt64Array.sort of 16384 call", func() -> float: return b.packed_sort_ns(4, 16384, N / 1024))
	_report("Odin packed_int64_array_sort of 16384", func() -> float: return b.packed_sort_ns(5, 16384, N / 1024))
	_report("Engine PackedFloat64Array.sort of 256 call", func() -> float: return b.packed_sort_ns(6, 256, N / 16))
	_report("Odin packed_float64_array_sort of 256", func() -> float: return b.packed_sort_ns(7, 256, N / 16))
	_report("Engine PackedFloat64Array.sort of 4096 call", func() -> float: return b.packed_sort_ns(6, 4096, N / 256))
	_report("Odin packed_float64_array_sort of 4096", func() -> float: return b.packed_sort_ns(7, 4096, N / 256))
	_report("Engine PackedByteArray.sort of 4096 call", func() -> float: return b.packed_sort_ns(8, 4096, N / 256))
	_report("Odin packed_byte_array_sort of 4096", func() -> float: return b.packed_sort_ns(9, 4096, N / 256))
	_report("Engine PackedStringArray.sort of 16 call", func() -> float: return b.packed_sort_ns(12, 16, N / 4))
	_report("Odin packed_string_array_sort of 16", func() -> float: return b.packed_sort_ns(13, 16, N / 4))
	_report("Engine PackedStringArray.sort of 64 call", func() -> float: return b.packed_sort_ns(12, 64, N / 16))
	_report("Odin packed_string_array_sort of 64", func() -> float: return b.packed_sort_ns(13, 64, N / 16))
	_report("Engine PackedStringArray.sort of 1024 call", func() -> float: return b.packed_sort_ns(12, 1024, N / 256))
	_report("Odin packed_string_array_sort of 1024", func() -> float: return b.packed_sort_ns(13, 1024, N / 256))
	_report("Engine PackedVector2Array.sort of 256 call", func() -> float: return b.packed_sort_ns(14, 256, N / 16))
	_report("Odin packed_vector2_array_sort of 256", func() -> float: return b.packed_sort_ns(15, 256, N / 16))
	_report("Engine PackedVector2Array.sort of 1024 call", func() -> float: return b.packed_sort_ns(14, 1024, N / 256))
	_report("Odin packed_vector2_array_sort of 1024", func() -> float: return b.packed_sort_ns(15, 1024, N / 256))
	_report("Engine PackedVector3Array.sort of 1024 call", func() -> float: return b.packed_sort_ns(16, 1024, N / 256))
	_report("Odin packed_vector3_array_sort of 1024", func() -> float: return b.packed_sort_ns(17, 1024, N / 256))
	_report("Engine PackedColorArray.sort of 1024 call", func() -> float: return b.packed_sort_ns(18, 1024, N / 256))
	_report("Odin packed_color_array_sort of 1024", func() -> float: return b.packed_sort_ns(19, 1024, N / 256))
	_report("Engine PackedVector4Array.sort of 1024 call", func() -> float: return b.packed_sort_ns(20, 1024, N / 256))
	_report("Odin packed_vector4_array_sort of 1024", func() -> float: return b.packed_sort_ns(21, 1024, N / 256))
	_report("Engine PackedVector3Array.sort of 8192 call", func() -> float: return b.packed_sort_ns(16, 8192, N / 2048))
	_report("Odin packed_vector3_array_sort of 8192", func() -> float: return b.packed_sort_ns(17, 8192, N / 2048))
	_report("Engine PackedColorArray.sort of 8192 call", func() -> float: return b.packed_sort_ns(18, 8192, N / 2048))
	_report("Odin packed_color_array_sort of 8192", func() -> float: return b.packed_sort_ns(19, 8192, N / 2048))
	_report("Engine PackedVector4Array.sort of 8192 call", func() -> float: return b.packed_sort_ns(20, 8192, N / 2048))
	_report("Odin packed_vector4_array_sort of 8192", func() -> float: return b.packed_sort_ns(21, 8192, N / 2048))
	_report("Engine PackedInt32Array.clear call", func() -> float: return b.packed_sort_ns(10, 16, N))
	_report("Odin packed_int32_array_clear", func() -> float: return b.packed_sort_ns(11, 16, N))
	_report("Engine Array.size call", func() -> float: return b.array_ns(0, N))
	_report("Odin array_size", func() -> float: return b.array_ns(1, N))
	_report("Engine Array.get call", func() -> float: return b.array_ns(2, N))
	_report("Odin array_get", func() -> float: return b.array_ns(3, N))
	_report("Engine Array.find call on ints", func() -> float: return b.array_ns(4, N))
	_report("Odin array_find on ints", func() -> float: return b.array_ns(5, N))
	_report("Engine Array.find call on Strings", func() -> float: return b.array_ns(6, N))
	_report("Odin array_find on Strings", func() -> float: return b.array_ns(7, N))
	_report("Engine Array.set call", func() -> float: return b.array_ns(8, N))
	_report("Odin array_set", func() -> float: return b.array_ns(9, N))
	_report("Engine Array.set call, a String then an int", func() -> float: return b.array_ns(10, N))
	_report("Odin array_set, a String then an int", func() -> float: return b.array_ns(11, N))
	_report("Engine Array.set call, a StringName then an int", func() -> float: return b.array_ns(12, N))
	_report("Odin array_set, a StringName then an int", func() -> float: return b.array_ns(13, N))
	_report("Engine Array.fill call", func() -> float: return b.array_ns(14, N / 10))
	_report("Odin array_fill", func() -> float: return b.array_ns(15, N / 10))
	_report("Engine Array.fill call, a String last", func() -> float: return b.array_ns(16, N / 10))
	_report("Odin array_fill, a String last", func() -> float: return b.array_ns(17, N / 10))
	_report("Engine Array.reverse call", func() -> float: return b.array_ns(18, N / 10))
	_report("Odin array_reverse", func() -> float: return b.array_ns(19, N / 10))
	_report("Engine Array.set call, a RefCounted into Array[RefCounted]", func() -> float: return b.array_ns(20, N))
	_report("Odin array_set, a RefCounted into Array[RefCounted]", func() -> float: return b.array_ns(21, N))
	_report("Engine Dictionary.size call", func() -> float: return b.dict_ns(0, N))
	_report("Odin dictionary_size", func() -> float: return b.dict_ns(1, N))
	_report("Engine Dictionary.has call on ints", func() -> float: return b.dict_ns(2, N))
	_report("Odin dictionary_has on ints", func() -> float: return b.dict_ns(3, N))
	_report("Engine Dictionary.get call on ints", func() -> float: return b.dict_ns(4, N))
	_report("Odin dictionary_get on ints", func() -> float: return b.dict_ns(5, N))
	_report("Engine Dictionary.has call on Strings", func() -> float: return b.dict_ns(6, N))
	_report("Odin dictionary_has on Strings", func() -> float: return b.dict_ns(7, N))
	_report("Engine Dictionary.keys call, 64 ints", func() -> float: return b.dict_ns(8, N / 10))
	_report("Odin dictionary_keys, 64 ints", func() -> float: return b.dict_ns(9, N / 10))
	_report("Engine Dictionary.values call, 64 ints", func() -> float: return b.dict_ns(10, N / 10))
	_report("Odin dictionary_values, 64 ints", func() -> float: return b.dict_ns(11, N / 10))
	_report("Engine Dictionary.find_key call, 41st of 64", func() -> float: return b.dict_ns(12, N))
	_report("Odin dictionary_find_key, 41st of 64", func() -> float: return b.dict_ns(13, N))
	_report("Engine Dictionary.set call", func() -> float: return b.dict_ns(14, N))
	_report("Odin dictionary_set", func() -> float: return b.dict_ns(15, N))
	_report("Engine Dictionary.get_or_add call", func() -> float: return b.dict_ns(16, N))
	_report("Odin dictionary_get_or_add", func() -> float: return b.dict_ns(17, N))
	_report("Engine Dictionary.set call, 64 new ints, then clear", func() -> float: return b.dict_ns(18, N / 100))
	_report("Odin dictionary_set, 64 new ints, then dictionary_clear", func() -> float: return b.dict_ns(19, N / 100))
	_report("Engine Dictionary.erase call, then set back", func() -> float: return b.dict_ns(20, N))
	_report("Odin dictionary_erase, then dictionary_set back", func() -> float: return b.dict_ns(21, N))
	_report("Engine Dictionary.duplicate call, 64 ints", func() -> float: return b.dict_ns(22, N / 100))
	_report("Odin dictionary_duplicate, 64 ints", func() -> float: return b.dict_ns(23, N / 100))
	_report("Engine Dictionary.merge call, 16 Strings present", func() -> float: return b.dict_ns(24, N / 10))
	_report("Odin dictionary_merge, 16 Strings present", func() -> float: return b.dict_ns(25, N / 10))
	_report("Engine Dictionary.assign call, 64 ints", func() -> float: return b.dict_ns(26, N / 100))
	_report("Odin dictionary_assign, 64 ints", func() -> float: return b.dict_ns(27, N / 100))
	_report("Engine Dictionary.sort call, 64 ints, one out of place", func() -> float: return b.dict_ns(28, N / 100))
	_report("Odin dictionary_sort, 64 ints, one out of place", func() -> float: return b.dict_ns(29, N / 100))
	_report("Engine Dictionary.recursive_equal call, 64 ints", func() -> float: return b.dict_ns(30, N / 10))
	_report("Odin dictionary_recursive_equal, 64 ints", func() -> float: return b.dict_ns(31, N / 10))
	_report("Engine Dictionary.has call on RefCounted keys typed RefCounted", func() -> float: return b.dict_ns(32, N))
	_report("Odin dictionary_has on RefCounted keys typed RefCounted", func() -> float: return b.dict_ns(33, N))
	_report("GDScript -> Odin, typed, String param", func() -> float: return _string_param(b, false))
	_report("GDScript -> Odin, typed, string param", func() -> float: return _string_param(b, true))
	var table: Dictionary = {}
	for i in 1000:
		table["key %d" % i] = i
	_report("Odin sum Dictionary values, keys() + get(), per entry", func() -> float: return b.dict_iter_ns(table, false, N / 1000))
	_report("Odin sum Dictionary values, dict_items, per entry", func() -> float: return b.dict_iter_ns(table, true, N / 1000))
	_report("Odin fill Image, set_pixel(), per pixel", func() -> float: return b.image_fill_ns(false, N / 4096))
	_report("Odin fill Image, image_write, per pixel", func() -> float: return b.image_fill_ns(true, N / 4096))
	var data := PackedByteArray()
	data.resize(1 << 20)
	var fw: FileAccess = FileAccess.open("user://bench_read.bin", FileAccess.WRITE)
	fw.store_buffer(data)
	fw.close()
	_report("Odin read file, get_buffer(), per 4 KiB", func() -> float: return b.file_read_ns("user://bench_read.bin", false, N / 100000))
	_report("Odin read file, file_read, per 4 KiB", func() -> float: return b.file_read_ns("user://bench_read.bin", true, N / 100000))
	_report("Odin run_task + wait_task, per task", func() -> float: return b.task_ns(N / 1000))
	_report("GDScript add_task + wait, per task (Callable)", func() -> float: return _gd_tasks())
	_report("Odin run_group of 1024 + wait, per call", func() -> float: return b.group_item_ns(N / 10000))
	_report("GDScript add_group_task of 1024 + wait, per call", func() -> float: return _gd_groups())
	_report("Odin move 1M particles, serial loop, per particle", func() -> float: return b.parallel_for_ns(false, N / 50000))
	_report("Odin move 1M particles, parallel_for 16384, per particle", func() -> float: return b.parallel_for_ns(true, N / 50000))
	var space: RID = get_root().world_3d.space
	_report("Odin body_get_state transform, 10000 bodies, per body", func() -> float: return b.body_read_ns(space, 10000, false, N / 50000))
	_report("Odin physics_get_transforms_3d, 10000 bodies, per body", func() -> float: return b.body_read_ns(space, 10000, true, N / 50000))
	b.ray_bodies_make(space, 1000)
	_report("GDScript intersect_ray, query per ray, 1000 spheres, per ray", func() -> float: return _gd_rays(space, N / 5000))
	_report("Odin intersect_ray, query per ray, 1000 spheres, per ray", func() -> float: return b.ray_cast_ns(space, false, N / 5000))
	_report("Odin physics_intersect_rays_3d, 1000 spheres, per ray", func() -> float: return b.ray_cast_ns(space, true, N / 5000))
	_report("GDScript intersect_shape, one query object, 1000 spheres, per query", func() -> float: return _gd_shapes(space, N / 5000))
	_report("Odin intersect_shape, one query object, 1000 spheres, per query", func() -> float: return b.shape_query_ns(space, false, N / 5000))
	_report("Odin physics_intersect_shapes_3d, 1000 spheres, per query", func() -> float: return b.shape_query_ns(space, true, N / 5000))
	b.ray_bodies_free()
	var bump: Callable = func(x: int) -> int: return x + 1
	_report("Odin -> Callable.call (GDScript lambda)", func() -> float: return b.callable_call_ns(bump, N))
	_report("GDScript -> Callable.call (same lambda)", func() -> float: return _callable_calls(bump))
	_report("Odin emit, 1 arg, no connections", func() -> float: return b.emit_ns(N))
	_report("GDScript emit (same signal)", func() -> float: return _emits(b))
	_report("GDScript -> Odin field get, typed", func() -> float: return _field_get(b))
	_report("GDScript -> Odin field set, typed", func() -> float: return _field_set(b))
	var w: BenchWide = BenchWide.new()
	_report("GDScript -> Odin field get, typed, 40th of 40", func() -> float: return _wide_get(w))
	_report("GDScript -> engine property get by name, past 40 fields", func() -> float: return _wide_miss(w))
	var timer: Timer = Timer.new()
	_report("GDScript -> engine property get, typed", func() -> float: return _prop_get(timer))
	_report("GDScript -> engine property set, typed", func() -> float: return _prop_set(timer))
	timer.free()
	_report("GDScript Bench.new() + release", func() -> float: return _new_bench())
	_report("GDScript RefCounted.new() + release", func() -> float: return _new_refcounted())
	_report("GDScript BenchHolder.new() + release, 5 fields", func() -> float: return _new_holder())
	var h: BenchHolder = BenchHolder.new()
	var held: Node = Node.new()
	h.any = held
	h.node = held
	h.res = c
	h.weak = held
	_report("GDScript -> Odin field get, Object", func() -> float: return _holder_get_any(h))
	_report("GDScript -> Odin field get, Node", func() -> float: return _holder_get_node(h))
	_report("GDScript -> Odin field get, Weak Node", func() -> float: return _holder_get_weak(h))
	_report("GDScript -> Odin field get, Resource", func() -> float: return _holder_get_res(h))
	_report("GDScript -> Odin field get, Array", func() -> float: return _holder_get_items(h))
	_report("GDScript -> Odin field set, Object", func() -> float: return _holder_set_any(h, held))
	_report("GDScript -> Odin field set, Node", func() -> float: return _holder_set_node(h, held))
	_report("GDScript -> Odin field set, Weak Node", func() -> float: return _holder_set_weak(h, held))
	_report("GDScript -> Odin field set, Resource", func() -> float: return _holder_set_res(h, c))
	_report("Odin object_call by name, 1 arg", func() -> float: return h.object_call_ns(N))
	held.free()
	_report("GDScript -> Callable.call (Odin proc)", func() -> float: return _callable_calls(b.odin_callable()))
	_report("GDScript -> Callable.call (Odin proc, no args)", func() -> float: return _plain_callable_calls(b.odin_callable_plain()))
	_report("GDScript -> Callable.call (GDScript lambda, no args)", func() -> float: return _plain_callable_calls(func() -> void: pass))
	var plain: Node = Node.new()
	var odin: Node = BenchTicker.new()
	var gd: Node = GdTicker.new()
	_report("Node._process, no override (baseline)", func() -> float: return _process_calls(plain))
	_report("Node._process, Odin override", func() -> float: return _process_calls(odin))
	_report("Node._process, GDScript override", func() -> float: return _process_calls(gd))
	# Every other replaced method, from tools/bench_gen.py.
	for i in b.replaced_count():
		_report("Engine %s call" % b.replaced_label(i, true), func() -> float: return b.replaced_ns(i, true, N))
		_report("Odin %s" % b.replaced_label(i, false), func() -> float: return b.replaced_ns(i, false, N))
	plain.free()
	odin.free()
	gd.free()
	OS.remove_logger(gate)
	if gate.count() > 0:
		print("bench: FAIL (%d errors or warnings above)" % gate.count())
		quit(1)
		return
	quit(0)


# The words after `--` on the command line, of which a row's label must contain one for the row to
# run; every row runs when there are none.
var _only: PackedStringArray = OS.get_cmdline_user_args()


func _report(label: String, run: Callable) -> void:
	if not _only.is_empty() and not Array(_only).any(func(w: String) -> bool: return label.contains(w)):
		return
	var best: float = INF
	for i in ROUNDS:
		best = minf(best, run.call())
	print("%-52s %8.2f ns" % [label, best])


func _typed(b: Bench) -> float:
	var t: int = Time.get_ticks_usec()
	for i in N:
		b.add(i)
	return float(Time.get_ticks_usec() - t) * 1000.0 / N


func _typed3(b: Bench) -> float:
	var t: int = Time.get_ticks_usec()
	for i in N:
		b.add3(i, i, i)
	return float(Time.get_ticks_usec() - t) * 1000.0 / N


func _untyped(u: Variant) -> float:
	var t: int = Time.get_ticks_usec()
	for i in N:
		u.add(i)
	return float(Time.get_ticks_usec() - t) * 1000.0 / N


func _untyped3(u: Variant) -> float:
	var t: int = Time.get_ticks_usec()
	for i in N:
		u.add3(i, i, i)
	return float(Time.get_ticks_usec() - t) * 1000.0 / N


# An engine method of the same shape (one float in, one float out), for the cost the engine's
# own call machinery adds before any binding runs.
func _native(c: Curve) -> float:
	var t: int = Time.get_ticks_usec()
	for i in N:
		c.sample_baked(i)
	return float(Time.get_ticks_usec() - t) * 1000.0 / N


func _native_untyped(u: Variant) -> float:
	var t: int = Time.get_ticks_usec()
	for i in N:
		u.sample_baked(i)
	return float(Time.get_ticks_usec() - t) * 1000.0 / N


func _empty() -> float:
	var t: int = Time.get_ticks_usec()
	var s: int = 0
	for i in N:
		s += i
	return float(Time.get_ticks_usec() - t) * 1000.0 / N


# One NOTIFICATION_PROCESS reaches `_process` through the engine's virtual call, as a frame does.
func _process_calls(n: Node) -> float:
	var t: int = Time.get_ticks_usec()
	for i in N:
		n.notification(Node.NOTIFICATION_PROCESS)
	return float(Time.get_ticks_usec() - t) * 1000.0 / N


func _callable_calls(f: Callable) -> float:
	var t: int = Time.get_ticks_usec()
	for i in N:
		f.call(1)
	return float(Time.get_ticks_usec() - t) * 1000.0 / N


func _plain_callable_calls(f: Callable) -> float:
	var t: int = Time.get_ticks_usec()
	for i in N:
		f.call()
	return float(Time.get_ticks_usec() - t) * 1000.0 / N


# Queues one empty task on the pool and waits for it, N / 1000 times.
# Nanoseconds per ray to cast one ray down onto each of the 1000 spheres of ray_bodies_make, `n`
# rounds, as GDScript usually does: a new query per ray, the hit's position read from its Dictionary.
func _gd_rays(space: RID, n: int) -> float:
	var state: PhysicsDirectSpaceState3D = PhysicsServer3D.space_get_direct_state(space)
	var sum := 0.0
	var start := Time.get_ticks_usec()
	for _r in n:
		for i in 1000:
			var at := Vector3((i % 100) * 2, (i / 100 % 100) * 2, 0)
			var q := PhysicsRayQueryParameters3D.create(at + Vector3(0, 0, 5), at - Vector3(0, 0, 5))
			var hit: Dictionary = state.intersect_ray(q)
			sum += (hit.position as Vector3).z
	var ns := float(Time.get_ticks_usec() - start) * 1000.0 / float(n * 1000)
	if sum == 1.0e30:
		print(sum)
	return ns

# Nanoseconds per query to place a sphere on each of the 1000 spheres of ray_bodies_make, `n`
# rounds, as GDScript usually does: one query object moved per query, the id of the body it overlaps
# read from the answer's first Dictionary.
func _gd_shapes(space: RID, n: int) -> float:
	var state: PhysicsDirectSpaceState3D = PhysicsServer3D.space_get_direct_state(space)
	var q := PhysicsShapeQueryParameters3D.new()
	var shape := SphereShape3D.new()
	shape.radius = 0.5
	q.shape = shape
	var sum := 0
	var start := Time.get_ticks_usec()
	for _r in n:
		for i in 1000:
			q.transform = Transform3D(Basis.IDENTITY, Vector3((i % 100) * 2, (i / 100 % 100) * 2, 0))
			var hits: Array[Dictionary] = state.intersect_shape(q, 1)
			sum += hits[0].collider_id as int
	var ns := float(Time.get_ticks_usec() - start) * 1000.0 / float(n * 1000)
	if sum == -1:
		print(sum)
	return ns

func _gd_tasks() -> float:
	var f: Callable = func() -> void: pass
	var t: int = Time.get_ticks_usec()
	for i in N / 1000:
		WorkerThreadPool.wait_for_task_completion(WorkerThreadPool.add_task(f))
	return float(Time.get_ticks_usec() - t) * 1000.0 / (N / 1000)


# Queues a 1024-call group of empty calls and waits for it, N / 10000 times.
func _gd_groups() -> float:
	var f: Callable = func(_i: int) -> void: pass
	var t: int = Time.get_ticks_usec()
	for i in N / 10000:
		WorkerThreadPool.wait_for_group_task_completion(WorkerThreadPool.add_group_task(f, 1024))
	return float(Time.get_ticks_usec() - t) * 1000.0 / (N / 10000 * 1024)


func _emits(b: Bench) -> float:
	var t: int = Time.get_ticks_usec()
	for i in N:
		b.ping.emit(i)
	return float(Time.get_ticks_usec() - t) * 1000.0 / N


func _field_get(b: Bench) -> float:
	var t: int = Time.get_ticks_usec()
	var s: float = 0.0
	for i in N:
		s += b.rate
	return float(Time.get_ticks_usec() - t) * 1000.0 / N


func _wide_get(w: BenchWide) -> float:
	var t: int = Time.get_ticks_usec()
	var s: int = 0
	for i in N:
		s += w.f39
	return float(Time.get_ticks_usec() - t) * 1000.0 / N


func _wide_miss(w: BenchWide) -> float:
	var t: int = Time.get_ticks_usec()
	for i in N:
		w.get(&"script")
	return float(Time.get_ticks_usec() - t) * 1000.0 / N


func _field_set(b: Bench) -> float:
	var t: int = Time.get_ticks_usec()
	for i in N:
		b.rate = 1.5
	return float(Time.get_ticks_usec() - t) * 1000.0 / N


func _prop_get(timer: Timer) -> float:
	var t: int = Time.get_ticks_usec()
	var s: float = 0.0
	for i in N:
		s += timer.wait_time
	return float(Time.get_ticks_usec() - t) * 1000.0 / N


func _prop_set(timer: Timer) -> float:
	var t: int = Time.get_ticks_usec()
	for i in N:
		timer.wait_time = 1.5
	return float(Time.get_ticks_usec() - t) * 1000.0 / N


func _new_bench() -> float:
	var t: int = Time.get_ticks_usec()
	for i in N:
		var x: Bench = Bench.new()
	return float(Time.get_ticks_usec() - t) * 1000.0 / N


func _new_holder() -> float:
	var t: int = Time.get_ticks_usec()
	for i in N:
		var x: BenchHolder = BenchHolder.new()
	return float(Time.get_ticks_usec() - t) * 1000.0 / N


func _holder_get_any(h: BenchHolder) -> float:
	var t: int = Time.get_ticks_usec()
	for i in N:
		var x: Object = h.any
	return float(Time.get_ticks_usec() - t) * 1000.0 / N


func _holder_get_node(h: BenchHolder) -> float:
	var t: int = Time.get_ticks_usec()
	for i in N:
		var x: Node = h.node
	return float(Time.get_ticks_usec() - t) * 1000.0 / N


func _holder_get_weak(h: BenchHolder) -> float:
	var t: int = Time.get_ticks_usec()
	for i in N:
		var x: Node = h.weak
	return float(Time.get_ticks_usec() - t) * 1000.0 / N


func _holder_get_res(h: BenchHolder) -> float:
	var t: int = Time.get_ticks_usec()
	for i in N:
		var x: Resource = h.res
	return float(Time.get_ticks_usec() - t) * 1000.0 / N


func _holder_get_items(h: BenchHolder) -> float:
	var t: int = Time.get_ticks_usec()
	for i in N:
		var x: Array = h.items
	return float(Time.get_ticks_usec() - t) * 1000.0 / N


func _holder_set_any(h: BenchHolder, to: Object) -> float:
	var t: int = Time.get_ticks_usec()
	for i in N:
		h.any = to
	return float(Time.get_ticks_usec() - t) * 1000.0 / N


func _holder_set_node(h: BenchHolder, to: Node) -> float:
	var t: int = Time.get_ticks_usec()
	for i in N:
		h.node = to
	return float(Time.get_ticks_usec() - t) * 1000.0 / N


func _holder_set_weak(h: BenchHolder, to: Node) -> float:
	var t: int = Time.get_ticks_usec()
	for i in N:
		h.weak = to
	return float(Time.get_ticks_usec() - t) * 1000.0 / N


func _holder_set_res(h: BenchHolder, to: Resource) -> float:
	var t: int = Time.get_ticks_usec()
	for i in N:
		h.res = to
	return float(Time.get_ticks_usec() - t) * 1000.0 / N


func _new_refcounted() -> float:
	var t: int = Time.get_ticks_usec()
	for i in N:
		var x: RefCounted = RefCounted.new()
	return float(Time.get_ticks_usec() - t) * 1000.0 / N


func _string_param(b: Bench, odin_text: bool) -> float:
	var s: String = "player_jump"
	var sum: int = 0
	var t: int = Time.get_ticks_usec()
	if odin_text:
		for i in N:
			sum += b.text_len(s)
	else:
		for i in N:
			sum += b.string_len(s)
	return float(Time.get_ticks_usec() - t) * 1000.0 / N


## Counts every error and warning reported while it is installed, from any thread, so that one the
## checks themselves do not catch still fails the run.
class ErrorGate:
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
		_error_type: int,
		_script_backtraces: Array[ScriptBacktrace],
	) -> void:
		_lock.lock()
		_count += 1
		_lock.unlock()

	func count() -> int:
		_lock.lock()
		var n: int = _count
		_lock.unlock()
		return n
