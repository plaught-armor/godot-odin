# Replaced builtin methods

`tools/odin_bindgen.py` leaves the builtin methods in its `REPLACED` set out of
`godot/gen_builtins.odin`. Each is defined instead in `godot/access.odin` under the same name and
signature, reading the String's storage in place, so callers see no change except speed.

Every replacement is checked in `example/project/test.gd` against the engine's own method, called
from GDScript, which does not go through these bindings: `_check_replaced_ops`,
`_check_replaced_strs` and `_check_replaced_matches` run every method in the table on fixed edge
cases and on 3000 seeded random Strings, and `_check_replaced_wildcards` runs the last five on
20000 seeded random patterns and texts. When upgrading the engine, regenerate the bindings, run
`example/build.sh`, and update the "Checked against" column once it passes, along with
`REPLACED_CHECKED_MAJOR` and `REPLACED_CHECKED_MINOR` in `godot/class.odin`. On an engine newer
than those, the library logs one warning at load; the replacements still run. A failure there means
the engine changed the method's behaviour, and the replacement must follow it or be dropped from
`REPLACED`.

| Method | Replacement | Checked against | Engine call | Replacement |
|---|---|---|---|---|
| `String.find` | `string_find` | Godot 4.7-stable | 70 ns | 9.4 ns |
| `String.rfind` | `string_rfind` | Godot 4.7-stable | 74 ns | 8.1 ns |
| `String.findn` | `string_findn` | Godot 4.7-stable | 644 ns | 15 ns |
| `String.rfindn` | `string_rfindn` | Godot 4.7-stable | 571 ns | 17 ns |
| `String.contains` | `string_contains` | Godot 4.7-stable | 71 ns | 8.9 ns |
| `String.containsn` | `string_containsn` | Godot 4.7-stable | 646 ns | 14 ns |
| `String.count` | `string_count` | Godot 4.7-stable | 79 ns | 11 ns |
| `String.countn` | `string_countn` | Godot 4.7-stable | 641 ns | 19 ns |
| `String.begins_with` | `string_begins_with` | Godot 4.7-stable | 4.3 ns | 2.6 ns |
| `String.ends_with` | `string_ends_with` | Godot 4.7-stable | 4.1 ns | 2.6 ns |
| `String.casecmp_to` | `string_casecmp_to` | Godot 4.7-stable | 17 ns | 7.5 ns |
| `String.nocasecmp_to` | `string_nocasecmp_to` | Godot 4.7-stable | 333 ns | 13 ns |
| `String.replace` | `string_replace` | Godot 4.7-stable | 107 ns | 34 ns |
| `String.replacen` | `string_replacen` | Godot 4.7-stable | 661 ns | 41 ns |
| `String.split` | `string_split` | Godot 4.7-stable | 235 ns | 146 ns |
| `String.get_slice_count` | `string_get_slice_count` | Godot 4.7-stable | 13 ns | 10.1 ns |
| `String.match` | `string_match` | Godot 4.7-stable | 33 ns | 25 ns |
| `String.matchn` | `string_matchn` | Godot 4.7-stable | 371 ns | 32 ns |
| `String.is_subsequence_of` | `string_is_subsequence_of` | Godot 4.7-stable | 11 ns | 11 ns |
| `String.is_subsequence_ofn` | `string_is_subsequence_ofn` | Godot 4.7-stable | 339 ns | 20 ns |
| `String.substr` | `string_substr` | Godot 4.7-stable | 18.8 ns | 10.8 ns |
| `String.left` | `string_left` | Godot 4.7-stable | 18.8 ns | 10.9 ns |
| `String.right` | `string_right` | Godot 4.7-stable | 18.6 ns | 10.6 ns |
| `String.to_upper` | `string_to_upper` | Godot 4.7-stable | 329 ns | 22 ns |
| `String.to_lower` | `string_to_lower` | Godot 4.7-stable | 377 ns | 26 ns |
| `String.get_slice` | `string_get_slice` | Godot 4.7-stable | 33 ns | 29 ns |
| `String.trim_prefix` | `string_trim_prefix` | Godot 4.7-stable | 25 ns | 13 ns |
| `String.trim_suffix` | `string_trim_suffix` | Godot 4.7-stable | 26 ns | 14 ns |
| `String.strip_edges` | `string_strip_edges` | Godot 4.7-stable | 22 ns | 13 ns |
| `String.lstrip` | `string_lstrip` | Godot 4.7-stable | 30 ns | 15 ns |
| `String.rstrip` | `string_rstrip` | Godot 4.7-stable | 30 ns | 15 ns |
| `String.capitalize` | `string_capitalize` | Godot 4.7-stable | 1970 ns | 145 ns |
| `String.to_camel_case` | `string_to_camel_case` | Godot 4.7-stable | 1933 ns | 130 ns |
| `String.to_pascal_case` | `string_to_pascal_case` | Godot 4.7-stable | 1953 ns | 130 ns |
| `String.to_snake_case` | `string_to_snake_case` | Godot 4.7-stable | 1141 ns | 121 ns |
| `String.to_kebab_case` | `string_to_kebab_case` | Godot 4.7-stable | 1140 ns | 121 ns |
| `String.get_extension` | `string_get_extension` | Godot 4.7-stable | 31 ns | 11 ns |
| `String.get_basename` | `string_get_basename` | Godot 4.7-stable | 33 ns | 11 ns |
| `String.get_file` | `string_get_file` | Godot 4.7-stable | 30 ns | 13 ns |
| `String.get_base_dir` | `string_get_base_dir` | Godot 4.7-stable | 85 ns | 18 ns |
| `String.naturalcasecmp_to` | `string_naturalcasecmp_to` | Godot 4.7-stable | 18 ns | 14 ns |
| `String.naturalnocasecmp_to` | `string_naturalnocasecmp_to` | Godot 4.7-stable | 682 ns | 14 ns |
| `String.filecasecmp_to` | `string_filecasecmp_to` | Godot 4.7-stable | 17 ns | 13 ns |
| `String.filenocasecmp_to` | `string_filenocasecmp_to` | Godot 4.7-stable | 656 ns | 13 ns |
| `String.path_join` | `string_path_join` | Godot 4.7-stable | 47 ns | 12 ns |
| `String.simplify_path` | `string_simplify_path` | Godot 4.7-stable | 396 ns | 46 ns |
| `String.repeat` | `string_repeat` | Godot 4.7-stable | 27 ns | 17 ns |
| `String.reverse` | `string_reverse` | Godot 4.7-stable | 20 ns | 11 ns |
| `String.insert` | `string_insert` | Godot 4.7-stable | 22 ns | 14 ns |
| `String.erase` | `string_erase` | Godot 4.7-stable | 54 ns | 12 ns |
| `String.replace_char` | `string_replace_char` | Godot 4.7-stable | 26 ns | 14 ns |
| `String.remove_char` | `string_remove_char` | Godot 4.7-stable | 27 ns | 16 ns |
| `String.replace_chars` | `string_replace_chars` | Godot 4.7-stable | 48 ns | 31 ns |
| `String.remove_chars` | `string_remove_chars` | Godot 4.7-stable | 41 ns | 30 ns |
| `String.lpad` | `string_lpad` | Godot 4.7-stable | 56 ns | 19 ns |
| `String.rpad` | `string_rpad` | Godot 4.7-stable | 51 ns | 18 ns |
| `String.pad_zeros` | `string_pad_zeros` | Godot 4.7-stable | 61 ns | 12 ns |
| `String.pad_decimals` | `string_pad_decimals` | Godot 4.7-stable | 67 ns | 12 ns |
| `String.indent` | `string_indent` | Godot 4.7-stable | 200 ns | 50 ns |
| `String.dedent` | `string_dedent` | Godot 4.7-stable | 173 ns | 30 ns |
| `String.strip_escapes` | `string_strip_escapes` | Godot 4.7-stable | 226 ns | 17 ns |
| `String.get_slicec` | `string_get_slicec` | Godot 4.7-stable | 25 ns | 19 ns |
| `String.bigrams` | `string_bigrams` | Godot 4.7-stable | 279 ns | 192 ns |
| `String.similarity` | `string_similarity` | Godot 4.7-stable | 75 ns | 70 ns |
| `String.rsplit` | `string_rsplit` | Godot 4.7-stable | 251 ns | 153 ns |
| `String.split_floats` | `string_split_floats` | Godot 4.7-stable | 115 ns | 66 ns |
| `String.join` | `string_join` | Godot 4.7-stable | 55 ns | 39 ns |
| `String.validate_node_name` | `string_validate_node_name` | Godot 4.7-stable | 45 ns | 15 ns |
| `String.validate_filename` | `string_validate_filename` | Godot 4.7-stable | 267 ns | 22 ns |
| `String.is_valid_unicode_identifier` | `runes_is_valid_unicode_identifier` | Godot 4.7-stable | 57 ns | 30 ns |
| `String.num_int64` | `string_of_int` | Godot 4.7-stable | 19 ns | 15 ns |
| `String.num_uint64` | `string_of_uint` | Godot 4.7-stable | 52 ns | 36 ns |
| `String.num` | `string_of_float` | Godot 4.7-stable | 162 ns | 49 ns |
| `String.chr` | `string_of_runes` | Godot 4.7-stable | 16 ns | 8.5 ns |
| `String.num_scientific` | `string_num_scientific` | Godot 4.7-stable | 38 ns | 24 ns |
| `String.c_escape` | `string_c_escape` | Godot 4.7-stable | 409 ns | 55 ns |
| `String.json_escape` | `string_json_escape` | Godot 4.7-stable | 360 ns | 48 ns |
| `String.xml_escape` | `string_xml_escape` | Godot 4.7-stable | 346 ns | 60 ns |
| `String.c_unescape` | `string_c_unescape` | Godot 4.7-stable | 441 ns | 121 ns |
| `String.xml_unescape` | `string_xml_unescape` | Godot 4.7-stable | 53 ns | 26 ns |
| `String.uri_encode` | `string_uri_encode` | Godot 4.7-stable | 254 ns | 39 ns |
| `String.uri_decode` | `string_uri_decode` | Godot 4.7-stable | 229 ns | 43 ns |
| `String.uri_file_decode` | `string_uri_file_decode` | Godot 4.7-stable | 235 ns | 40 ns |
| `String.hex_decode` | `string_hex_decode` | Godot 4.7-stable | 24 ns | 24 ns |
| `String.to_ascii_buffer` | `string_to_ascii_buffer` | Godot 4.7-stable | 43 ns | 17 ns |
| `String.to_utf8_buffer` | `string_to_utf8_buffer` | Godot 4.7-stable | 47 ns | 34 ns |
| `String.to_utf16_buffer` | `string_to_utf16_buffer` | Godot 4.7-stable | 42 ns | 28 ns |
| `String.to_utf32_buffer` | `string_to_utf32_buffer` | Godot 4.7-stable | 17 ns | 16 ns |
| `String.to_wchar_buffer` | `string_to_wchar_buffer` | Godot 4.7-stable | 18 ns | 16 ns |
| `String.md5_text` | `string_md5_text` | Godot 4.7-stable | 117 ns | 94 ns |
| `String.sha1_text` | `string_sha1_text` | Godot 4.7-stable | 112 ns | 85 ns |
| `String.sha256_text` | `string_sha256_text` | Godot 4.7-stable | 195 ns | 77 ns |
| `String.md5_buffer` | `string_md5_buffer` | Godot 4.7-stable | 108 ns | 94 ns |
| `String.sha1_buffer` | `string_sha1_buffer` | Godot 4.7-stable | 105 ns | 84 ns |
| `String.sha256_buffer` | `string_sha256_buffer` | Godot 4.7-stable | 179 ns | 71 ns |
| `String.humanize_size` | `string_humanize_size` | Godot 4.7-stable | 286 ns | 89 ns |
| `PackedByteArray.get_string_from_ascii` | `packed_byte_array_get_string_from_ascii` | Godot 4.7-stable | 37 ns | 17 ns |
| `PackedByteArray.get_string_from_utf8` | `packed_byte_array_get_string_from_utf8` | Godot 4.7-stable | 30 ns | 28 ns |
| `PackedByteArray.get_string_from_utf16` | `packed_byte_array_get_string_from_utf16` | Godot 4.7-stable | 39 ns | 19 ns |
| `PackedByteArray.get_string_from_utf32` | `packed_byte_array_get_string_from_utf32` | Godot 4.7-stable | 25 ns | 16 ns |
| `PackedByteArray.get_string_from_wchar` | `packed_byte_array_get_string_from_wchar` | Godot 4.7-stable | 26 ns | 16 ns |
| `PackedByteArray.hex_encode` | `packed_byte_array_hex_encode` | Godot 4.7-stable | 19 ns | 12 ns |

Timings are from `bench/build.sh`, the argument Strings already made: a short word found in, or
replaced in, a 43-character sentence; an 11-character name compared in the other case; the
sentence split on spaces into nine Strings, which making those Strings dominates; `begins_with`
and `ends_with` of a two-word start and end of the sentence; `casecmp_to` of the sentence and an
equal one in separate storage; `get_slice_count` of "/" in "res://scenes/level_01.tscn", that path
matched with "res://*level_??.tscn", and "lvl01" as a subsequence of it, the argument in upper
case for `matchn` and `is_subsequence_ofn`; `substr` of 5 characters from character 4 of the
sentence, `left` of 9 and `right` of 8, the result destroyed each round.

`string_substr`, `string_left` and `string_right` copy the characters into storage they allocate
themselves, and return a copy that shares the storage when the slice is the whole String, as the
engine does. The start and count wrap to 32 bits as the engine's `int` parameters do. A start
plus a count past 2^31 overflows in the engine; here the sum is taken in 64 bits and the slice
stops at the end. `_check_replaced_slices` checks them on every start and count either side of
0 and of each end, and on ones that wrap to those.

`string_match` and `string_matchn` do not call themselves as the engine's matcher does. They
remember the last `*` and how many characters it has taken, and give it one more on a mismatch,
within a fixed number of rounds. The result is the same for every pattern, including a `?` that
does not stand for a full stop and a zero character ending either String. They read the
terminator that follows a String's characters as the end, with no length check each round.

`string_to_upper` and `string_to_lower` change each character as the engine's case tables do,
ASCII by arithmetic, and time the sentence. Eight ASCII characters at a time are changed with no
branch per character, which LLVM turns into vector code; from the first block holding a character
past ASCII they go one at a time through the tables. The branch per character this replaces ran
at 22 or 28 ns on the sentence depending on where the loop fell in the code. The tables are those of the running engine: Godot 4.8
added the 20 pairs of Unicode 18 to each table of 4.7, so `godot/gen_caps.odin` holds the 4.7
tables, `godot/gen_caps_48.odin` the 4.8 ones, and `check_caps_version` picks at load. Every
replacement that ignores case folds through the same tables. `_check_replaced_cases` checks both
methods on every character from 1 to 0x1FFFF but the surrogates, on 4.7 and on 4.8. The engine
stops at a zero character inside a String and leaves the rest of the result unset; the
replacements change the rest too.

`string_get_slice`, `string_trim_prefix`, `string_trim_suffix` and `string_strip_edges` find the
part to keep with the replaced searches and return it as `string_substr` does, a copy that shares
the storage when nothing is cut. `get_slice` returns all of the String when the delimiter is not
in it, whatever the part asked for, as the engine does, and its part number wraps to 32 bits. The
timings are part 3 of the sentence split on spaces, the sentence's first and last two words
trimmed, and both edges stripped of the sentence with two spaces before it and a tab and a
newline after. `_check_replaced_trims` checks all four, as String and as StringName, on fixed
cases and on 2000 seeded random Strings, for every part either side of the first and the last.
`string_lstrip` and `string_rstrip` cut the run of characters that are in the given set from one
end the same way, timed cutting four characters of the sentence with a set of four, and the same
check covers them.

`string_get_extension`, `string_get_basename` and `string_get_file` search back once from the end
for the full stop or the separator and return the slice, where the engine searches the whole
String up to three times. `string_get_base_dir` finds the start the engine keeps whole, which is
a URL scheme, a drive, a network share or the root, by the engine's own order of searches, and
returns one slice up to the last separator after it. The timings are of
`res://scenes/level_01.tscn`. `_check_replaced_file_paths` checks all four, as String and as
StringName, on fixed paths of each kind of start and on 30000 seeded random Strings over
`.`, `/`, `\`, `:` and two letters. `string_path_join` writes both paths and the `/` between them
into storage of the right size at once, where the engine makes a String per `+`; it is timed
joining `res://scenes` and `level_01.tscn`, and the same check compares every pair of 15 fixed
parts with the engine's.

`string_simplify_path` copies the start the engine keeps as it is and then writes each name once,
taking the last one back for a `..`, where the engine replaces, splits into a String per name and
joins. A path of up to 256 characters is worked out on the stack, and one that is simple already
comes back as a copy that shares the storage, which takes 31 ns against 233 ns for
`res://scenes/level_01.tscn`. The timing in the table is of
`res://scenes/../levels/./level_01.tscn`. `_check_replaced_file_paths` checks it with the four
above, with fixed paths of `.` and `..` in each place and paths either side of 256 characters.

`string_repeat`, `string_reverse`, `string_insert`, `string_erase`, `string_replace_char` and
`string_remove_char` each write the result once into storage of the final size; the engine's
`erase` makes two Strings and joins them. `string_remove_char` filters in one pass into storage
made for the whole length and then lowers the stored length, so the result keeps the storage of
the longer String, where the engine shrinks it. A result equal to the String comes
back as a copy that shares the storage. The numbers are read as the engine reads them, in 32 bits,
and the errors the engine prints (a negative `repeat` count, a negative `erase` position or count,
a `replace_char` to the NUL character) are printed by the same methods here with the same results.
The timings are of `res://scenes/level_01.tscn`: repeated 4 times, reversed, with `level_01.tscn`
inserted at 6, with 7 characters erased at 6, and with its three `/` replaced or removed.
`_check_replaced_edits` checks all six, as String and as StringName, on fixed Strings with counts
and positions at and past each end, on the refused arguments, on numbers past 32 bits and on
20000 seeded random rounds.

`string_replace_chars` and `string_remove_chars` are the same two with a String of characters to
look for, searched for each character as the engine does; a set of one character goes to the
single-character method, as in the engine. They are timed replacing and removing `/` and `_` in
the same path, and `remove_char` and `remove_chars` are also benched on that path 40 times over
(1040 characters: 443 ns to 328 ns and 996 ns to 902 ns). `_check_replaced_char_sets` checks
both, as String and as StringName, on every pair of 9 fixed Strings and 11 sets, on longer
Strings, on the refused NUL replacement and on 20000 seeded random rounds.

`string_lpad`, `string_rpad`, `string_pad_zeros` and `string_pad_decimals` work out the length of
the result and write it once, where the engine builds the padding as a String of its own and then
joins or inserts it. `lpad` and `rpad` repeat the whole padding String once for each missing
character, as the engine does, so a padding of two characters overshoots the length. They are
timed on `12.5`: padded to 10 characters with `0`, to 6 digits and to 4 decimals.
`_check_replaced_pads` checks all four, as String and as StringName, on 15 fixed Strings with 9
lengths and 5 paddings, on a number past 32 bits and on 20000 seeded random rounds. A digit count
near the 32-bit limits is not checked, since the engine itself overflows and crashes on one.

`string_indent` counts the lines that get the prefix and writes the result once; `string_dedent`
and `string_strip_escapes` write into storage as long as the String and lower its stored length,
as `string_remove_char` does. The engine appends to its result a line or a character at a time.
The three are timed on four lines of code with tabs, and on those 40 times over (160 lines: 6137
ns to 1585 ns, 4597 ns to 935 ns and 5385 ns to 357 ns). `string_get_slicec` is timed taking
part 3 of the scene path split on `/`, `string_bigrams` on `level_01.tscn`, which costs one
allocation for each pair in either, and `string_similarity` on the path against that file name:
both walk the same pairs, so that one is a tie.
`_check_replaced_texts` checks all six, as String and as StringName, on 18 fixed Strings with 4
prefixes, 4 delimiters and 5 parts, on each pair of them for similarity, on numbers past 32 bits
and on 20000 seeded random rounds.

`string_rsplit` walks the parts from the right as the engine does, counts them first and writes
each into its final place, where the engine appends them in reverse and then reverses the array.
`string_split_floats` counts the parts, sizes the array once and reads each part in place with
`runes_to_float`; the engine copies the whole String and writes a terminator after each part. It
prints the engine's "Exponent too high" warning for a part whose exponent passes 511.
`string_join` sums the lengths and fills one allocation, as the engine does, without the engine's
call overhead. They are timed on a 43-character sentence split on spaces, on five numbers
between commas and on the sentence's nine words joined with `, `.
`_check_replaced_splits` checks all three, as String and as StringName, on 17 fixed Strings with
7 delimiters, both settings of `allow_empty` and 5 limits, on limits past 32 bits, on 200 parts
(more than the bounds kept while counting), on exponents past the limit and on 20000 seeded
random rounds, with the numbers compared as bytes.

`string_validate_node_name` and `string_validate_filename` share `string_underscored`: a String
with nothing to replace shares its storage (39 ns to 10 ns for a valid node name), and otherwise
one allocation is written in one pass, where the engine's `validate_filename` trims and then
makes a new String for each of its ten characters. `runes_is_valid_unicode_identifier` tests
ASCII by comparison and other characters against the identifier ranges of the running engine's
Unicode version, which `tools/gen_caps.py` writes beside the case tables for 4.7 and 4.8.
The three are timed on `Player.Body:1`, on ` my file: draft?.txt ` and on `héllo_wörld2`.
`_check_replaced_validates` checks them, as String and as StringName, on fixed Strings, on every
character up to 0x3000 alone and after a letter, on every 97th character above, and on 20000
seeded random texts.

The static `string_num_int64`, `string_num_uint64` and `string_chr` answer from `string_of_int`,
`string_of_uint` and `string_of_runes`, and call the engine only where it prints an error: a base
outside 2 to 36, and a character that is 0, a surrogate or past U+10FFFF. `string_num` is
`string_of_float`, which never prints. The base, the place count and the character are read as
32 bits, as the engine reads them. They are timed on -1234567 in base 16 (7 digits signed, 16
unsigned), on -123.456 at the default places and on U+00E9. `_check_replaced_num_texts` checks
them on the edges of the 64-bit range in every base from 2 to 36 and in bases the engine
refuses, on every character up to 0x3000 and every 97th above, on place counts past both ends,
and on 2000 seeded random integers and floats.

`string_num_scientific` is the engine's Grisu2 (`thirdparty/grisu2/grisu2.h`, the same file in
4.7 and 4.8) step for step, so it gives the engine's digits where Grisu2's are not the shortest.
Its multiply is one 128-bit product where the C code adds four 32-bit ones, and the digits are
written straight to their place where the C code moves them. It is timed on -123.456 and checked
on every power of ten and of two a double holds, the doubles beside each power of ten, and
100000 doubles of random bits, NaN and infinity among them.

`string_humanize_size` writes the number itself, with `string_num`'s digits and `pad_decimals`'s
cut, and asks the TranslationServer for the unit's name on every call, as the engine's `RTR` does:
the editor's translations first on an editor build, when they change the name, then the project's.
The names are not kept, since the locale and the loaded translations can change at any time. The
editor's domain is fetched once and kept by instance id, and only on an editor build, where the
engine has made it; elsewhere fetching it would add it. Timed on 1536 bytes, 286 ns for the engine
and 89 ns here, and on 100 bytes, 147 ns and 65 ns. `_check_replaced_sizes` checks every size up
to 3000, each power of 1024 and its neighbours, negative sizes and 2000 seeded random sizes, with
no translation, with French unit names, and on an editor build with an editor translation that
changes one name and keeps another.

`string_c_escape`, `string_json_escape` and `string_xml_escape` share `string_escaped`: one pass
counts, one writes into a single allocation, and a String with nothing to escape shares its
storage. The engine replaces one kind of character at a time, a new String each, which gives the
same text because no escape holds a character a later replacement looks for. That does not hold
for `c_unescape`, whose ten replacements run in order with `\\` last, so a backslash made by one
never pairs with the next character: `string_c_unescape` runs the same ten passes in one buffer.
`string_xml_unescape` and `string_uri_encode` answer in place and call the engine only where it
prints an error: a decimal entity past 64 bits, and a character that is 0, a surrogate or past
U+10FFFF. A numbered entity is taken from 1 to 0xFFFFFFFF without a Unicode check, as the engine
takes it. They are timed on a 35-character line with 5 characters to escape, on a 29-character
tag with 8, on the escaped forms of both, and on a 21-character file name with 7 characters to
encode. `_check_replaced_escapes` checks
them, as String and as StringName, on fixed Strings, on every character up to 0x3000 alone and
between letters, on every 97th character above, and on 30000 seeded random texts built from
pieces of escapes.

`string_uri_decode` and `string_uri_file_decode` read each `%` and two digits as a byte and decode
the bytes as UTF-8 straight into the result, where the engine builds a UTF-8 copy, a byte buffer
and then the String. The digits follow the engine's version: 4.8 takes any hexadecimal digit, 4.7
a digit or an upper-case letter, so `%c3` stays as written on 4.7. A `%` whose first digit is good
and second is not is dropped, as the engine drops it. The engine is called for everything else it
treats specially: a byte of 0, bytes that are not UTF-8 or that form a character only together
with text outside the escapes, a byte order mark at the front, a character that is not a Unicode
one, and on 4.7 a letter from G to Z after `%`. They are timed on a 38-character file name with 7
escapes. `_check_replaced_uri_decodes` checks them, as String and as StringName, on fixed Strings,
on every character up to 0x3000 alone and after an escape, on every 97th character above, and on
10000 seeded random texts built from pieces of escapes.

`string_hex_decode`, `string_to_ascii_buffer`, `string_to_utf8_buffer`, `string_to_utf16_buffer`,
`string_to_utf32_buffer` and `string_to_wchar_buffer` write their bytes into storage that
`packed_byte_storage` allocates with the engine's allocator and heads as the engine's `resize`
would, when `packed_layout_known`; the engine grows and frees it as its own. Making and sizing the
array through the engine costs two calls, and `hex_decode` built that way measured 35 ns against
the engine's 25 ns. Each reads the String once before it allocates, and calls the engine where it
prints an error: an odd length or a character that is no hexadecimal digit for `hex_decode`, a
character above 0x7F for the ASCII buffer, one above 0x1FFFFF for UTF-8, and half of a surrogate
pair or a character above 0x10FFFF for UTF-16. The UTF-32 buffer is a copy of the characters, and
the wide character buffer is the same where a wide character is 32 bits. They are timed on 24
hexadecimal digits, a 24-character ASCII line, and a 24-character line with 3 characters that are
not ASCII. `_check_replaced_buffers` checks them, as String and as StringName, on fixed Strings,
on every character up to 0x300 alone and after a letter, on every 97th character above, and on
4000 seeded random texts, and has the engine append a byte to each buffer so it grows storage the
bindings made.

`multibyte_buffered` (godot/multibyte.odin, Linux only) makes `to_multibyte_char_buffer` in house,
on String and StringName, and `bytes_multibyte_text` makes `PackedByteArray.get_string_from_multibyte_char`.
Both call the C library's iconv as the engine's OS_Unix::string_to_multibyte and multibyte_to_string
call it, with the encoding name as UTF-8 or the locale's `nl_langinfo(CODESET)` when it is empty, so
every encoding the system has gives the engine's bytes. The buffer is the String's UTF-8 with its
terminator converted, so it ends in the encoding's 0 for any String but the empty one. The text is
the converted UTF-8 up to its first 0, read as `get_string_from_utf8` reads it. The engine still
answers where it prints an error: an encoding iconv does not know, a character or byte it cannot
convert, and a character past 0x1FFFFF. Where the engine opens an iconv descriptor on each call,
each thread keeps its last four open (`iconv_descriptor`) and puts one back in its initial state
before each use, which is the state a new one starts in. They stay open until the thread ends.
In CP1252, `"café crème, s'il vous plaît"` takes 124 ns against the engine's 263 ns to encode and
101 ns against 283 ns to decode on Godot 4.7-stable. `_check_multibyte` checks both against the
engine in the locale's encoding, UTF-8, ISO-8859-1, CP1252, SHIFT_JIS, EUC-JP, ISO-2022-JP, UTF-16LE, UTF-16, UTF-32 and UTF-32BE, on ASCII, Latin, CP1252 and Japanese texts, and on
ISO-8859-1 bytes with a 0 in them. It leaves out UTF-16 and UTF-32 texts shorter than 7 bytes: the
engine divides by zero on them, as its first buffer has no room for the byte order mark and the
first character.

`string_format` and `string_name_format` make `format` with an Array or Dictionary of values in house: the same replaces
in the same order as the engine's String::format, with each value turned to text as `str` turns
it, Strings, StringNames, ints and bools in place and any other type by the engine. A placeholder
with a '_' has it put as each index or key; one without has its first match replaced by each Array
value in turn. The engine still answers for an Object, for any other type of values, and for an
Array holding an Array, the key/value pair it warns is deprecated, since it prints there. With two
values, `"{0} is level {1}"` takes 120 ns against the engine's 256 ns on Godot 4.7-stable, and
`"{name} is level {level}"` 96 ns against 232 ns. `_check_formatted` checks both against the
engine's `format` on texts with indexed, first-match, empty and non-ASCII placeholders, and on
Arrays and Dictionaries holding values of each type.

`string_md5_text`, `string_sha1_text`, `string_sha256_text` and their buffers hash the String's
UTF-8 as the engine's `utf8()` would write it, in runs of 512 bytes from a stack buffer, so they
allocate only the result; the engine makes a UTF-8 copy first. They call the engine for a character
above 0x1FFFFF, where its `utf8()` prints an error. SHA-256 is `core:crypto/sha2`, which uses the
CPU's SHA instructions where it has them; the engine's mbedtls has none on x86, and spends about 172
ns on each 64-byte block. MD5 and SHA-1 are written out in `godot/digest.odin`. Odin's
`core:crypto/legacy` versions copy a byte at a time and lost to the engine (138 and 200 ns against
121). For the baseline x86-64 target, LLVM writes each 32-bit rotate as `shld r, r, imm`, which is
slow on AMD's Zen cores. There a block took 80 ns for MD5 and 112 ns for SHA-1, against the
engine's 110 and 90. With BMI1 and BMI2 it writes `rorx` and `andn`, and the blocks take 76 and 63
ns, so each is compiled twice and the CPU's features pick the copy at run time, as
`core:crypto/sha2` picks its SHA code. The padding is zeroed in one call: a byte-at-a-time loop cost
6 ns on a short line. They are timed on the 24-character line with 3 characters that are not ASCII.
`_check_replaced_digests` checks all six, as String and as StringName, on fixed Strings, on every
character up to 0x300, on every 997th character above, on repeats of one- to four-byte characters
whose UTF-8 ends on, before and after each 64-byte and 512-byte boundary, and on 500 seeded random
texts, and has the engine append a byte to each buffer so it grows storage the bindings made.

`packed_byte_array_get_string_from_ascii`, `packed_byte_array_get_string_from_utf8`,
`packed_byte_array_get_string_from_utf16`, `packed_byte_array_get_string_from_utf32`,
`packed_byte_array_get_string_from_wchar` and `packed_byte_array_hex_encode` read the bytes in
place and write the characters into storage that `string_storage` makes. The ASCII text takes
each byte up to the first 0 as a character, as the engine does, and the hexadecimal text never
fails. The others call the engine where it prints an error or treats the bytes specially: bytes
that are not UTF-8, a byte, unit or character of 0, a byte order mark at the front of UTF-8 or
UTF-16, half of a surrogate pair, and a character above 0x10FFFF. The UTF-8 and UTF-16 texts are
decoded in one pass into storage sized for one character a byte or a unit, and the stored length
is lowered afterwards. They are timed on a 24-character ASCII line, a 24-character line with 3
characters that are not ASCII in each encoding, and 12 bytes. `_check_replaced_byte_texts` checks
them on fixed byte arrays, on every byte alone, on 17 first bytes before every second byte, and
on 6000 seeded random arrays built from pieces of the three encodings. It leaves the UTF-16 text
out where the first half of a surrogate pair comes before an ordinary unit: the engine counts
that half and never writes it, so its answer ends in a character that differs from call to call.

`string_naturalcasecmp_to`, `string_naturalnocasecmp_to`, `string_filecasecmp_to` and
`string_filenocasecmp_to` share `compare_natural`, which follows the engine's walk step for step
and reads through each String's terminator as the engine does. It skips characters that are the
same in both and are neither a digit nor a zero four at a time, which is where the time under the
engine's comes from; the engine's two that ignore case look every character up in the case table.
The timings are of `_scene_010_boss_fight.tscn` to `_scene_10_boss_fight.tscn`, which compare
equal. `_check_replaced_naturals` checks all four, as String and as StringName, on every pair of
47 fixed Strings and on 20000 seeded random pairs, half of them one edit apart.

`string_capitalize`, `string_to_camel_case`, `string_to_pascal_case`, `string_to_snake_case` and
`string_to_kebab_case` share `runes_recase`, which splits words where the engine's
`_separate_compound_words` does and writes them in one convention, where the engine builds a
String per word. A text of up to 128 characters is written once into a buffer on the stack and
copied into storage of the right size; a longer one is counted first and then written, so the
routine runs twice. Whether a character is an upper or a lower case letter comes from the engine's range
tables, which differ between 4.7 and 4.8 as the case tables do and sit in the same generated
files. The timings are of the sentence. `_check_replaced_recases` checks all five, as String and
as StringName, on fixed cases, on every character from 1 to 0x1FFFF but the surrogates after a
lower case letter and after a digit, on 3000 seeded random Strings, and on texts either side of
128 characters. A zero character inside
a String is outside the check, as for `to_lower`, which the engine's methods end with.

## Vector2, Vector3 and Vector4

`REPLACED_TYPES` in `tools/odin_bindgen.py` leaves out every method and constructor of `Vector2`,
`Vector3` and `Vector4`. `godot/vector.odin` defines all 140 under the same names and signatures
as plain `f32` arithmetic that copies the engine's operation order, so results match bit for bit,
except those built on a sine or cosine (see [Sine and cosine](#sine-and-cosine)).
Checked against Godot 4.7-stable by `_check_replaced_vectors`, which calls every method from
GDScript and from `Bag.replaced_vectors` on edge cases (signed zeros, units, halves, infinities,
NaNs, tiny and huge values, normals that are not normalized, zero and normal lengths) and on 2000
seeded random cases, and compares the float bits.

| Method | Engine call | Replacement |
|---|---|---|
| `Vector3.length` | 2.2 ns | 0.9 ns |
| `Vector3.normalized` | 3.0 ns | 1.5 to 1.5 ns |
| `Vector3.dot` | 2.2 ns | 0.6 ns |
| `Vector3.lerp` | 2.8 ns | 0.6 ns |

Known differences from the engine, all deliberate:

- Error messages, such as a `slide` or `reflect` normal that is not normalized, are fixed text.
  The engine's message also prints the vector's value.
- A NaN result may carry a different sign bit. Which NaN survives an operation depends on operand
  order in the compiled code, so the test accepts any NaN for a NaN.

Two engine behaviours are copied on purpose: `Vector3.rotated` with an axis that is not normalized
reports the error and transforms by the identity Basis, so an infinite component yields NaN, and
`snapped` and `snappedf` divide in double precision.

When writing tests for these, note that GDScript pools equal constants: a literal `-0.0` in a
script that also uses `0.0` becomes `+0.0`. Build a negative zero at run time, as the test does.

## Vector2i, Vector3i and Vector4i

`REPLACED_TYPES` also leaves out every method and constructor of `Vector2i`, `Vector3i` and
`Vector4i`. `godot/vectori.odin` defines them under the same names and signatures with the
engine's `int32` semantics: components wrap, `int` arguments truncate to `int32`, and `length`,
`distance_to` and `aspect` take the engine's precision steps (`int64` squares, a `double` square
root, `float` division for `aspect`). Checked against Godot 4.7-stable by
`_check_replaced_vectorsi`, which compares every result from GDScript and from
`Bag.replaced_vectorsi` on edge cases (zero, `int32` limits, wrapping sums, out-of-range `int`
scalars, infinite, NaN and out-of-range float sources) and on 2000 seeded random cases.

| Method | Engine call | Replacement |
|---|---|---|
| `Vector3i.length` | 2.4 ns | 1.6 ns |
| `Vector3i.distance_squared_to` | 2.4 ns | 0.9 to 0.9 ns |
| `Vector3i.snapped` | 6.4 ns | 0.4 to 0.4 ns |

Float to `int32` conversion, in the constructors from float vectors and in `snapped`, follows the
x86-64 engine build: a value outside the `int32` range, or NaN, becomes `-2147483648`. Odin's own
conversion saturates or wraps instead, so `i_of_double` checks the range first.

## Color

The `Color` methods and constructors are all defined in `godot/color.odin` under the same names
and signatures: the constructors from floats, from another Color and from a String, the `to_*32`
and `to_*64` packings, `clamp`, `inverted`, `lerp`, `lightened`,
`darkened`, `blend`, `get_luminance`, `srgb_to_linear`, `linear_to_srgb`, `is_equal_approx`, `hex`,
`hex64`, `from_hsv`, `from_rgbe9995`, `from_rgba8`, `to_html`, `html`, `html_is_valid`,
`from_string` and `from_ok_hsl`. Each copies the engine's single-precision
operation order and its libm calls (`powf`, `fmodf`, `floorf`), so results match bit for bit.
Checked against Godot 4.7-stable by `_check_replaced_colors`, which compares every result from
GDScript and from `Bag.replaced_colors` on edge cases (signed zeros, values outside 0 to 1 and past
`int32` once scaled, infinities, NaNs, the sRGB thresholds, channels half a step from a byte,
transparent colors) and on 2000 seeded random cases. `_check_replaced_color_texts` does the same
for the String methods and `from_ok_hsl` against `Bag.replaced_color_texts`, on edge codes and names
and on 500 seeded random Strings and OkHSL inputs.

| Method | Engine call | Replacement |
|---|---|---|
| `Color.to_rgba32` | 6.6 ns | 1.1 ns |
| `Color.lerp` | 2.2 ns | 0.6 ns |
| `Color.linear_to_srgb` | 13.5 ns | 10.4 ns |
| `Color.from_hsv` | 11.3 ns | 2.2 ns |
| `Color.to_html` | 20.6 ns | 10.5 ns |
| `Color.from_string` | 163 ns | 76 ns |
| `Color.from_ok_hsl` | 110 ns | 96 ns |

The packings round each channel half away from zero as `roundf` does, but inline: within the
`int32` range the fraction `x - trunc(x)` is exact, and the result matches `roundf` on every one of
the 2^32 floats. Like the engine's x86-64 build, they convert through a 32-bit integer and keep the
low byte or word, so a channel outside 0 to 1 wraps instead of clamping, and a NaN, an infinity or
anything past the `int32` range packs as 0. `linear_to_srgb` keeps most of its cost because the
engine's `powf` call dominates it.

A NaN result may carry a different sign or payload than the engine's, so the test treats every
NaN as one value. `srgb_to_linear` depends on the last bit of the double constant
`1.0 / (1.0 + 0.055)`; the edge cases include 17700158, the least float where a one-bit change
shows.

`html` reads each digit as the engine's `_parse_col4` does, through a `char`, so only a
character's low byte counts: U+0130 reads as `0`, though `html_is_valid`, which tests whole
characters, rejects it. A valid first digit of a pair before an invalid second still gives a
positive value, as in the engine; only a negative component, or a digit count other than 3, 4, 6
or 8 after an optional `#`, is an error. Names are looked up as the engine does, without the
characters `" -_'."` and upper-cased by the engine's case table, so U+0131 and U+017F match `I`
and `S`; the table is the engine's `color_names.inc` with `_` removed, sorted for a binary search.
The errors the engine prints for an invalid code (`Invalid color code: ...`) or, from the String
constructors, an invalid name (`Invalid color name: ...`) are printed by the same methods here,
encoded to UTF-8 as the engine encodes them, and the result is then `Color()`; the test checks
that every message is printed as often by the replacements as by the engine. The benched name is
`"Dark Olive Green"`.

`from_ok_hsl` follows `thirdparty/misc/ok_color.h` operation for operation, with glibc's `powf`
as the engine imports it; the sine and cosine of the hue come from `godot/trig.odin` (see
[Sine and cosine](#sine-and-cosine)). The cube root is the C library's `cbrtf`, correctly rounded in
current glibc (checked on 2.44), which an engine built on the host calls too. The 4.7-stable binary links its
own, FreeBSD's as musl carries it (two Newton steps in double): within one unit in the last
place of the correct root, and about 20 cycles longer on a call that is one chain of dependent
operations. `fmin` and `fmax` follow the engine's inlined form, which returns the second argument when the
first is NaN. The constants the engine folds in single precision (`2 * pi`, `(1 + 0.206) / (1 +
0.03)`) are written by their bits. Its cost stays near the engine's because the whole call is one chain of
about 530 cycles of dependent operations (nine divisions, the cube root, `powf`), the same in
both.

## RID

The `RID` methods and constructors are defined in `godot/rid.odin`: an RID is one 64-bit id, so
`is_valid` tests it against zero, `get_id` returns it, and the constructors give zero or a copy.
`_check_replaced_color_texts` checks them against the engine's on zero, one, -1 and the extremes
of `int64` and on random ids. They are not benched; each is a load and at most a compare.

## Basis

The `Basis` entries in `REPLACED`, and the constructors in `REPLACED_CONSTRUCTORS`, are defined in
`godot/basis.odin` under the same names and signatures: the constructors (empty, from a Basis, a
Quaternion, an axis and angle, three columns), `inverse`, `transposed`, `orthonormalized`,
`determinant`, `rotated`, `scaled`, `scaled_local`, `get_scale`, `get_euler`, `tdotx`, `tdoty`,
`tdotz`, `slerp`, `is_conformal`, `is_equal_approx`, `is_finite`, `is_orthonormal`,
`get_rotation_quaternion`, `looking_at`, `from_scale` and `from_euler`. Each follows
`core/math/basis.cpp` and `quaternion.cpp` of Godot 4.7-stable: the same single-precision
operation order, the same matrix product order in `from_euler`, the same branches and thresholds in
the six `get_euler` orders, and the one double step in `Quaternion::slerp`. Checked against Godot
4.7-stable by `_check_replaced_bases`, which compares every result from GDScript and from
`Bag.replaced_bases` on edge cases (the identity, zero and singular bases, rotations about one axis
that take the `get_euler` shortcuts, gimbal-locked and half-turn rotations, scaled and reflected
rotations, signed zeros, huge entries, infinities and NaNs, zero, parallel and unnormalized
vectors, every Euler order and invalid ones) and on 1500 seeded random cases. `Vector3.rotated`
now builds its rotation with the same `b_axis_angle` helper.

| Method | Engine call | Replacement |
|---|---|---|
| `Basis.inverse` | 6.2 ns | 1.7 ns |
| `Basis.rotated` | 13.3 ns | 3.5 ns |
| `Basis.get_euler` | 15 to 15 ns | 12.7 ns |
| `Basis.slerp` | 60 ns | 45 ns |

`get_euler` and `slerp` keep most of their cost in the libm calls (`atan2f`, `asinf`, `acosf`,
`sin`). The editor and debug builds of the engine compile with `MATH_CHECKS`, and the replacements
reproduce those checks on them. A release build leaves the checks out and computes on through, so
`load_variants` reads `OS.is_debug_build` into `math_checks`, and with it false every replacement
here and in the sections below skips the same checks and prints nothing the engine would not. With
the checks, `inverse` of a singular basis prints an error and returns the basis unchanged,
`Basis(axis, angle)` with an unnormalized axis gives the identity, `slerp` between bases that are
not rotations prints an error and falls back the way the engine does, and `looking_at` with a zero
target or up gives the identity. The checks every build makes stay on: an invalid Euler order
prints an error and returns the identity or a zero vector. The `Basis.x`, `y` and `z` fields in Odin are rows, as the
engine stores them; GDScript's `.x`, `.y` and `.z` are columns.

## Transform2D and Transform3D

The `Transform2D` and `Transform3D` entries in `REPLACED`, and their constructors in
`REPLACED_CONSTRUCTORS`, are defined in `godot/transform.odin` under the same names and
signatures. For Transform2D: the constructors (empty, from a Transform2D, a rotation and position,
a rotation, scale, skew and position, three columns), `inverse`, `affine_inverse`,
`get_rotation`, `get_origin`, `get_scale`, `get_skew`, `orthonormalized`, `rotated`,
`rotated_local`, `scaled`, `scaled_local`, `translated`, `translated_local`, `determinant`,
`basis_xform`, `basis_xform_inv`, `interpolate_with`, `is_conformal`, `is_equal_approx`,
`is_finite` and `looking_at`. For Transform3D: the constructors (empty, from a Transform3D, a
basis and origin, four columns, a Projection), `inverse`, `affine_inverse`, `orthonormalized`,
`rotated`, `rotated_local`, `scaled`, `scaled_local`, `translated`, `translated_local`,
`looking_at`, `interpolate_with`, `is_equal_approx` and `is_finite`. Each follows
`core/math/transform_2d.cpp` and `transform_3d.cpp` of Godot 4.7-stable with the same
single-precision operation order and libm calls (sine and cosine excepted, see
[Sine and cosine](#sine-and-cosine)), including `Math::acos`'s clamp in `get_skew` and
the two `fmodf` calls of `Math::lerp_angle`; the Transform3D methods reuse the Basis helpers in
`godot/basis.odin`. Checked against Godot 4.7-stable by `_check_replaced_transforms`, which
compares every result from GDScript and from `Bag.replaced_transforms2d` and
`Bag.replaced_transforms3d` on edge cases (the identity, zero and singular bases, exact rotations,
skewed, scaled and flipped bases, signed zeros including a determinant of -0, huge entries,
infinities and NaNs in the basis and the origin, columns whose normalized dot rounds past 1 and
-1 so the acos clamp applies, skews exactly PI apart, targets at or near the origin, colinear up
vectors) and on 1500 seeded random cases of each type.

| Method | Engine call | Replacement |
|---|---|---|
| `Transform2D.affine_inverse` | 3.5 ns | 0.8 ns |
| `Transform2D.interpolate_with` | 69 ns | 27 ns |
| `Transform3D.affine_inverse` | 8.9 ns | 2.2 ns |
| `Transform3D.interpolate_with` | 134 ns | 105 ns |

`Transform3D.interpolate_with` keeps most of its cost in two serial chains of square roots and
divisions, one per basis, as each is orthonormalized and turned into a quaternion, and in the
slerp's `acosf` and sines. Both chains are inlined so they run side by side, which also speeds up
`Basis.slerp`. The replacements reproduce the engine's `MATH_CHECKS`:
`affine_inverse` of a singular Transform2D prints an error and returns the transform unchanged,
that of a singular Transform3D prints an error, keeps the basis and still carries the origin
through it, and `Transform3D.looking_at` with a target approximately at the origin prints an
error and returns the identity. The Transform2D fields `x`, `y` and `origin` are the engine's
columns; the Transform3D basis keeps the engine's rows, as `Basis` does.

## Quaternion

The `Quaternion` methods and constructors are defined in `godot/quaternion.odin` under the same
names and signatures: the constructors (empty, from a Quaternion, a Basis, an axis and angle, the
shortest arc between two vectors, four components), `length`, `length_squared`, `normalized`,
`is_normalized`, `is_equal_approx`, `is_finite`, `inverse`, `log`, `exp`, `angle_to`, `dot`,
`slerp`, `slerpni`, `spherical_cubic_interpolate`, `spherical_cubic_interpolate_in_time`,
`get_euler`, `from_euler`, `get_axis` and `get_angle`. Each follows `core/math/quaternion.cpp` and
`quaternion.h` of Godot 4.7-stable with the same single-precision operation order and libm calls
(sine and cosine excepted, see [Sine and cosine](#sine-and-cosine)).
Godot 4.8 changed three of them: `log` returns twice the x, y and z of a quaternion near the
identity, and the two spherical cubic interpolations take one cubic in the space of the ends'
normalized slerp instead of slerping between a cubic around each end (engine commit 2413ef6ba9).
The library reads the engine's version once at load and runs the 4.8 code on 4.8 or later.
The engine's `CMP_EPSILON` is a double literal, so `get_axis`'s `1 - CMP_EPSILON` and `exp`'s
`theta < CMP_EPSILON` compare in double here too, and division by a length multiplies by its
reciprocal as the engine's `operator/` does. The spherical cubic first replaces each quaternion
by the rotation of its own basis, with the Basis helpers in `godot/basis.odin`, then makes the
engine's sign flips, including the `<= 0` test that applies only after the second flip. Checked
against Godot 4.7-stable by `_check_replaced_quaternions`, which compares every result from
GDScript and from `Bag.replaced_quaternions` on edge cases (the identity, zero, unnormalized and
opposite quaternions, signed zeros, huge components, infinities and NaNs, `w` a float either side
of `1 - CMP_EPSILON`, a vector part either side of `CMP_EPSILON`, dots a float either side of
`slerpni`'s 0.9999 and the shortest arc's `ALMOST_ONE`, parallel and opposite arcs along each axis,
every Euler order and invalid ones) and on 1500 seeded random cases.

| Method | Engine call | Replacement |
|---|---|---|
| `Quaternion.inverse` | 2.8 ns | 1.0 ns |
| `Quaternion.slerp` | 19.1 ns | 18.9 ns |
| `Quaternion.get_euler` | 21 ns | 19 ns |
| `Quaternion.log` | 8.8 ns | 4.4 ns |
| `Quaternion.exp` | 10.6 ns | 6.3 ns |
| `Quaternion.spherical_cubic_interpolate` | 339 ns | 249 ns |
| `Quaternion.spherical_cubic_interpolate_in_time` | 335 ns | 252 ns |

On the Godot 4.8 beta build, where the 4.8 code runs, the same rows read 6.8 ns and 4.7 ns for
`log`, 342 ns and 243 ns for the spherical cubic, and 344 ns and 247 ns for the one in time.

`slerp`, `get_euler` and the spherical cubic keep most of their cost in sines, cosines and
libm (`acosf`, `atan2f`, `asinf`, and `sin` in double for `slerp`), so the gain is the call overhead and
the inlined Basis round trips. The replacements reproduce the engine's `MATH_CHECKS`: `inverse`,
`slerpni`, `exp`'s axis and both quaternion arguments of the spherical cubic print an error and give
the identity when not normalized, `get_euler` gives a zero vector, `Quaternion(axis, angle)` with an
unnormalized axis gives the identity, the shortest arc from or to a zero vector prints an error and
gives the identity, and an arc that cannot be normalized prints the engine's warning.

## Plane

The `Plane` methods and constructors are defined in `godot/plane.odin` under the same names and
signatures: the constructors (empty, from a Plane, a normal, a normal and distance, a normal and a
point, three points, four components), `normalized`, `get_center`, `is_equal_approx`, `is_finite`,
`is_point_over`, `distance_to`, `has_point`, `project`, `intersect_3`, `intersects_ray` and
`intersects_segment`. Each follows `core/math/plane.cpp` and `plane.h` of Godot 4.7-stable with the
same single-precision operation order. `normalized` divides the normal and the distance by the
normal's length, as the engine does, rather than multiplying by a reciprocal. The three-point
constructor takes the clockwise cross product and normalizes it as `Vector3::normalize` does. The
ray and segment tests compare against `CMP_EPSILON` and `1 + CMP_EPSILON` in single precision, and a
NaN distance passes them, as in the engine. The intersection methods return a Variant holding the
Vector3 found, written in place in the layout `check_borrow_layout` proves at load, or a nil
Variant when there is none. Checked against Godot 4.7-stable by `_check_replaced_planes`, which
compares every result from GDScript and from `Bag.replaced_planes` on edge cases (zero, unnormalized
and axis planes, signed zeros, huge and tiny components, infinities and NaNs, collinear and
coincident points, a ray start and a segment crossing a float either side of `CMP_EPSILON`,
`-CMP_EPSILON` and `1 + CMP_EPSILON`, denominators a float either side of `is_zero_approx`'s bound,
and a `has_point` tolerance equal to the distance and a float either side) and on 1500 seeded random
cases.

| Method | Engine call | Replacement |
|---|---|---|
| `Plane.distance_to` | 2.5 ns | 0.6 ns |
| `Plane.intersects_ray` | 4.7 ns | 1.3 ns |
| `Plane.intersect_3` | 6.6 ns | 2.1 ns |
| `Plane.normalized` | 13.2 ns | 1.5 ns |

The intersection replacements also skip the engine's Variant construction and assignment of the
result. `normalized` reproduces the engine's `MATH_CHECKS` warning for a non-finite plane, and the
three-point constructor the Vector3 warning for a normal that cannot be normalized.

## AABB

The `AABB` methods and constructors are defined in `godot/aabb.odin` under the same names and
signatures: the constructors (empty, from an AABB, from a position and a size), `abs`,
`get_center`, `get_volume`, `has_volume`, `has_surface`, `has_point`, `is_equal_approx`,
`is_finite`, `intersects`, `encloses`, `intersects_plane`, `intersection`, `merge`, `expand`,
`grow`, `get_support`, the longest and shortest axis, index and size, `get_endpoint`,
`intersects_segment` and `intersects_ray`. Each follows `core/math/aabb.cpp` and `aabb.h` of Godot
4.7-stable with the same single-precision operation order and the same comparisons, so ties and
NaNs fall the same way: the longest and shortest axis keep the first of equal sizes, the ray test
treats only an exact zero direction component as parallel and lets a later axis win a tie in entry
distance, and it sets the entry point exactly onto the face it crosses. `get_endpoint` reads its
index as the engine's 32-bit `int`. The segment and ray tests return a Variant holding the Vector3
found, written in place as the Plane intersections are, or a nil Variant when there is none; the
ray returns its start when it begins inside the box, as the engine's bind does. Checked against
Godot 4.7-stable by `_check_replaced_aabbs`, which compares every result from GDScript and from
`Bag.replaced_aabbs` on edge cases (empty, flat, negative-size, signed-zero, huge and tiny,
infinite and NaN boxes, touching and nested pairs, every endpoint index and ones out of range,
segments and rays along each axis from just outside each face, and ray directions with a
component as small as 1e-38), on 1500 seeded random cases with points often on a face, and on 500
rays aimed at a box corner, where the axes' entry distances tie.

| Method | Engine call | Replacement |
|---|---|---|
| `AABB.merge` | 3.9 ns | 0.9 ns |
| `AABB.intersects` | 2.9 ns | 1.8 ns |
| `AABB.intersects_plane` | 7.5 ns | 3.0 ns |
| `AABB.intersects_ray` | 11.1 ns | 4.8 ns |

The ray replacement also skips the engine's Variant construction and assignment of the result.
The error the engine prints under `MATH_CHECKS` for a negative size is printed by the same methods
here (once for a two-box method, whichever box is negative), as is `get_endpoint`'s error for an
index outside 0 to 7.

## Rect2 and Rect2i

The `Rect2` and `Rect2i` methods and constructors are defined in `godot/rect2.odin` under the same
names and signatures: the constructors (empty, from either rect type, from a position and a size,
from four numbers), `get_center`, `get_area`, `has_area`, `has_point`, `intersects`, `encloses`,
`intersection`, `merge`, `expand`, `grow`, `grow_side`, `grow_individual` and `abs`, and for
`Rect2` also `is_equal_approx`, `is_finite` and `get_support`. Each follows `core/math/rect2.h`,
`rect2.cpp`, `rect2i.h` and `rect2i.cpp` of Godot 4.7-stable with the same operation order and the
same comparisons. `Rect2` results match bit for bit, NaN and signed zero included: a point with a
NaN coordinate counts as inside, as in the engine, and `grow_individual` adds left and right
together before adding them to the width. `Rect2i` arithmetic wraps on 32-bit overflow, as the
engine's `int` arithmetic does on x86-64, and `get_center` halves the size with truncation toward
zero. Integer arguments keep only their low 32 bits, as the engine's `int` and `uint32_t`
parameters do, so a `grow_side` side outside 0 to 3 grows nothing. `Rect2i(Rect2)` converts each
component as x86-64's `cvttss2si` does: toward zero, and `INT32_MIN` for NaN or a value outside
the `int32` range. Checked against Godot 4.7-stable by `_check_replaced_rect2s` and
`_check_replaced_rect2is`, which compare every result from GDScript and from
`Bag.replaced_rect2s` and `Bag.replaced_rect2is` on edge cases (empty, flat, negative-size,
signed-zero, huge, infinite and NaN rects, `int32` limits that overflow, touching and nested
pairs, every side and ones out of range) and on 1500 seeded random cases for each type, with
points often on an edge.

| Method | Engine call | Replacement |
|---|---|---|
| `Rect2.has_point` | 2.5 ns | 1.0 ns |
| `Rect2.intersection` | 3.2 ns | 0.9 ns |
| `Rect2.merge` | 2.6 ns | 0.7 ns |
| `Rect2i.intersection` | 3.2 ns | 0.8 ns |

The error the engine prints under `MATH_CHECKS` for a negative size is printed by the same methods
here, once for a two-rect method, whichever rect is negative. `intersection` prints it through its
intersection test, as the engine's does.

## Projection

The `Projection` methods and constructors are defined in `godot/projection.odin` under the same
names and signatures: the constructors (identity, from a projection, from a `Transform3D`, from
four columns), the static `create_depth_correction`, `create_light_atlas_rect`,
`create_perspective`, `create_perspective_hmd`, `create_for_hmd`, `create_orthogonal`,
`create_orthogonal_aspect`, `create_frustum`, `create_frustum_aspect`, `create_fit_aabb` and
`get_fovy`, and `determinant`, `perspective_znear_adjusted`, `get_projection_plane`, `flipped_y`,
`jitter_offseted`, `get_z_far`, `get_z_near`, `get_aspect`, `get_fov`, `is_orthogonal`,
`get_viewport_half_extents`, `get_far_plane_half_extents`, `inverse`, `get_pixels_per_meter` and
`get_lod_multiplier`. Each follows `core/math/projection.cpp` and `projection.h` of Godot
4.7-stable with the same operation order, so results match bit for bit, NaN and signed zero
included, except `create_perspective`, which takes a sine and cosine (see
[Sine and cosine](#sine-and-cosine)). Where a double literal in the engine's code widens an expression to double (`/ 2.0`,
`* 0.5`, `1.0 /`, the double overload of `Math::deg_to_rad`), the replacement computes that step
in double too, and it calls the same libm functions: `atan2f` on floats, `tan` and `atan` on
doubles. Products such as `-2 * far * near` keep the engine's order, since the first
product can overflow on its own. Plane and eye indices keep only their low 32 bits, as the engine's
`int` parameters do: a plane outside the enum gives the zero plane, and an eye other than 1 or 2
gives the mono projection, or the identity from `create_for_hmd`.
`get_pixels_per_meter` truncates to `int` as x86-64's `cvttss2si` does. `inverse` runs the
engine's Gauss-Jordan elimination with the same pivot swaps and the same skipped zero entries,
holding each row as two four-lane values swapped by value rather than through row pointers, so
the rows stay in registers. Checked against Godot 4.7-stable by `_check_replaced_projections`,
which compares every result from GDScript and from `Bag.replaced_projections` on edge cases (the
identity, the zero matrix, perspective, orthogonal and asymmetric frustums, a permutation that
needs every pivot swap, matrices singular at each pivot, signed-zero, infinite, NaN and huge
entries, refused frustums, zero aspects and depth ranges, far planes and sizes that overflow in
one order of operations but not another, subnormal sizes, every plane and eye and ones out of
range, pixel widths beyond a C `int`) and on 1500 seeded random cases. One random case in five
takes most matrix entries from 0, -0, ±1 and ±2, so pivot candidates tie in magnitude.

| Method | Engine call | Replacement |
|---|---|---|
| `Projection.inverse` | 30.5 ns | 12.1 ns |
| `Projection.determinant` | 10.1 ns | 7.5 ns |
| `Projection.get_projection_plane` | 13.8 ns | 2.1 ns |
| `Projection.create_perspective` | 11.1 ns | 5.6 ns |

The errors the engine prints when it refuses a frustum (`p_right <= p_left`, `p_top <= p_bottom`,
`p_far <= p_near`) or meets a zero pivot in `inverse` (`0.0 == r0[0]` to `0.0 == r3[3]`) are
printed by the same methods here, and the result is then what the engine returns: the matrix as
it stood before the frustum was set, or the matrix itself for a singular inverse.

## Packed arrays

The reads of all ten packed array types are defined in `godot/packed.odin` under the same names
and signatures: `get`, `has`, `find`, `rfind`, `count` and `bsearch`. Each reads the array's
storage in place through `packed_read`, following `core/templates/vector.h` and `span.h` of Godot
4.7-stable: `find` and `rfind` count a negative `from` back from the end and answer -1 for a start
still outside the array, `has` is `find` from 0, and `bsearch` is the engine's bisection, before or
after the elements equal to the value. Elements compare as the engine's `==` and `<` do: floats by
IEEE rules, so -0 equals 0 and NaN equals nothing; vectors and Colors per component, a later
component deciding `<` only when the earlier ones are equal; Strings by character code. Arguments
are converted as the ptrcall converts them, so a byte array searched for 300 looks for 44, an
`int32` one keeps the low 32 bits, and a `float32` one rounds the double to float. `get` out of
range prints the engine's `Index p_index = ... is out of bounds (p_instance->size() = ...).` error
and returns the type's default: zero, an empty String, or opaque black for a Color, as `Color()`
is. A String result is a new reference the caller destroys. A search of a PackedStringArray reads
the needle's storage pointer and length once before the loop, not once per element:
`PackedStringArray.has` of "12" in the Strings "0" to "15" went from 47 ns to 29 ns, against 125 ns
for the engine call.

The generated `size` and `is_empty` of the packed types read the element count from the storage
header, as the String `length` does. `check_packed_layout`, run at load, proves that header on a
shared array, a pushed one whose capacity differs from its size, and an emptied one; when it fails,
these and `packed_read` fall back to engine calls.

The generated `set` of the ten packed types stores the element in place (`packed_stored_set`) when
the index is in range and the reference count in that header is 1, and copies storage shared with
another array first (`cow_fork`), as CowData's `copy_on_write` does: a new allocation of the same
capacity, the elements copied, one reference taken off the old storage and the old storage freed
when that was the last. The engine is called for an index out of range, where it prints. A String
element takes a reference to the new String (`string_ref`) before it gives up the old one's
(`string_release`, which frees that storage when it held the last), and a copy of shared storage
takes one on each String it copies, so the String methods need `check_string_layout` to have proved
the String header too.

The generated `fill` (`packed_stored_fill`) and `reverse` of all ten (`packed_stored_reverse`) write
the storage in place under the same condition, a reference count of 1, and copy shared storage first
as `set` does. `reverse` moves a String as its one pointer, as the engine's swap does; `fill` stores
each String as `set` does.

The generated `slice` of all ten types (`packed_sliced`) follows `Vector::slice`: `begin` and `end`
are held to the size either side of 0 and counted from the end when negative, and the elements
between them are copied into storage that `packed_storage` allocates with its header already
written. Plain values are copied as bytes; each String takes one more reference on its storage, as
String's copy constructor does, and only once `string_layout_known`. An empty range gives an empty
array with no allocation. The engine is called when `begin` lies after `end`, where it prints.
`PackedStringArray.slice` of 12 of 16 Strings takes 37.2 ns against 41.2 ns for the engine call:
the allocation and the twelve atomic increments are most of both. `to_byte_array` and the
`to_int32_array` family of `PackedByteArray` always call the engine: a replacement of each was
written and measured no faster than the engine call.

`PackedByteArray.decompress` and `decompress_dynamic` of FastLZ, Deflate and GZip data decode in
`godot/compression.odin`, once `packed_layout_known`:

- FastLZ is a port of the engine's level 1 and level 2 decoders with their bounds checks. The
  engine decodes a buffer under 16 bytes into 16 bytes on its stack and copies the requested
  count. A stream that decodes short leaves stack bytes in that copy, so those calls go to the
  engine.
- Deflate is an inflate of our own. Its decode tables have 9 and 6 root bits, as zlib's do, with
  subtables for longer codes. It rejects every stream zlib rejects: over-subscribed codes,
  incomplete codes other than one code of length 1, too many codes, a repeat before any length,
  symbols 286 and 287, distance codes 30 and 31, a distance before the output, a bad stored
  length, block type 3, and a truncated stream.
- The zlib header is checked as zlib checks it: the check bits, method 8, a window of at most 32K
  and no preset dictionary. The Adler-32 trailer is checked too.
- The GZip header is checked as zlib checks it: the extra field, the name, the comment, the header
  CRC and the reserved flags. The CRC-32 and size trailer are checked too. CRC-32 folds 64 bytes
  per step with carry-less multiplies when the CPU has PCLMULQDQ, using the constants of Linux's
  crc32-pclmul, and uses slice-by-8 tables otherwise.
- `decompress_dynamic` grows its storage as the stream needs, up to `max_output_size`.
- Any stream the decoders reject, and any size the engine refuses, goes to the engine call. That
  call prints the engine's error and returns its own result.
- Bytes after the end of a stream are the one place the results differ. The in-house
  `decompress_dynamic` returns the stream's data. The engine's call never returns: its inner loop
  in `Compression::decompress_dynamic` calls `inflate` again while input and output room remain,
  and keeps getting `Z_STREAM_END`.

`compress` stays with the engine. It runs the engine's encoders at the levels and window sizes the
project settings give, and only the engine's own encoder writes the engine's bytes. Zstandard and
Brotli decompression also stay with the engine. Any correct decoder returns the same bytes, but
each of those decoders is many thousand lines of C to port.

The generated `duplicate` of all ten (`packed_stored_duplicate`) is `Vector::duplicate`, which
returns `*this`: the copy shares the storage, with one more reference counted on its header as
CowData's copy counts it, and an empty array gives an empty one. The copy is written as the type's
two words. It ran level with the call or slightly behind while the opaque types were bytes, since
the copy was then stored a byte at a time; with the types as words it runs at 2.4 ns against 6.4 ns.

The generated `push_back`, `append`, `resize` and `append_array` of all ten
(`packed_stored_push`, `packed_stored_resize`, `packed_stored_append`) write the storage in place
when its reference count is 1 or there is none, and allocate, grow, shrink and free it themselves
through the allocator CowData uses (`static_alloc`, `static_realloc`, `static_free`): libc's
`malloc`, `realloc` and `free` on a release engine, where `Memory::alloc_static`, `realloc_static`
and `free_static` are those bare calls, and `mem_alloc2`, `mem_realloc2` and `mem_free2` on a
debug or editor engine, which pads each block and counts it in a usage no API lets an extension
add to. String storage that `string_storage` makes and NodePath data that `node_path_built`
makes come from the same allocator. On a 4.8 release build that takes 24-character
`get_string_from_ascii` from 18.6 ns to 16.5 ns and `NodePath.slice` of 3 of 5 names from 31 ns
to 26 ns. The storage takes the capacities CowData picks (`cow_reserve`, `cow_shrink`): growth
past the capacity to `max(c + (c + 1) / 2, 2)` or the new size, whichever is more, storage made from nothing at the size or 2, whichever is more,
storage that empties freed, and storage left with fewer elements than a quarter of its capacity
reallocated to the growth of its size. `resize` gives new elements the value the engine constructs,
zero or opaque black for a Color, and `append_array` of an array onto itself copies the elements as
they stood, after the storage moves. Shared storage is copied first, as `set` copies it, into the
capacity CowData's growth picks for the new size; a removal copies it at its capacity and then
shrinks it, which gives the capacity CowData's copy picks, and a removal of the last element or a
`resize` to 0 only takes the reference off. `append_array` onto an empty array shares the other's
storage in 4.8, one more reference, and allocates in 4.7, as each engine's CowData does. The engine
is called for a negative size, where it prints. A String stored takes a reference, once the room
for it is made, and one removed or cut off by `resize` gives its reference up, as `set` does.

`insert`, `remove_at` and `erase` of all ten (`packed_stored_insert`,
`packed_stored_remove_at`, `packed_stored_erase`) move the elements in place under the same
conditions, growing, shrinking and freeing the storage as those do. `insert` then returns OK.
`erase` finds the value with `packed_find`, so a NaN matches nothing and -0 matches 0 as in the
engine, and a value no element equals gives false in place whoever holds the storage. The engine is
called for an index out of range, where it prints; shared storage is copied first as above.

`clear` of all ten (`packed_stored_clear`) does what CowData's `_unref` does: it empties the array,
takes one off the reference count, and frees the storage when that was the last reference, each
String in it released first. `sort` of the five number types (`packed_stored_sort`) sorts in place
when the storage is not shared, or once copied as `set` copies it, and no float is -0 unless one is
a NaN. With neither, two elements neither of which sorts before the other have the same bits, so
any correct sort gives the engine's order. Up to 16 elements are sorted by insertion. Bytes from 64 are sorted by counting.
4-byte numbers from 256, and 8-byte ones from 8192, are sorted by radix: one stable pass per byte
of a 4-byte key and per 11 bits of an 8-byte one, six passes, on keys that order as the numbers do,
skipping a pass where every key holds the same digit. 8-byte numbers from 128 to 8191 are sorted by a quicksort whose partition has no branch on the compare,
with a heapsort past twice log2 of the size in depth. Every other size calls the engine, whose
introsort measured as fast there or faster. `PackedStringArray.sort` sorts at every size, as
`Array.sort` sorts Strings: by insertion up to 16 and by the same quicksort above, on the Strings'
pointers, with `string_less` as the compare inlined. It calls the engine when a String holds a
character 0, as `Array.sort` does. Two Strings that neither
sorts before are then equal, so the engine's order and this one differ only in which of two equal
Strings' storage lands first, which nothing can observe. 16, 64 and 1024 Strings of the numbers
below 101 sort in 106 ns, 599 ns and 17.1 µs against 286 ns, 1609 ns and 32.7 µs for the engine
call, whose compare goes through `String::operator<` out of line. The vector and Color arrays sort
in house from 256 Vector2s and from 384 Vector3s, Vector4s or Colors, under the same check. Each float becomes a key that orders as the float does: its bits with the sign bit set when
positive, all bits flipped when negative. A Vector2's two keys sit first component highest in one
u64, written over the element in place, sorted as the 8-byte numbers above and turned back into
the same bits. A Vector3, Vector4 or Color gets one u64 in a scratch block: its first component's
key above its index. Those are sorted the same way, except that the radix takes over from 768 and neither
counts nor sorts the four index bytes, which are in order already and stay so under the stable
passes, so three 11-bit passes cover the key. The elements, copied
to the scratch block first, are written back in that order, and each run that shares a first
component is sorted again by the quicksort with the element compare. Below those sizes the
engine's introsort is faster, and a 4.8 release build's ties ours at 384 Colors. Sorting the whole
element by the quicksort, as u128 keys or with the element compare, lost to the engine below 8192
elements. On a 4.8 release build the eight vector rows in the table below take 1790 ns, 9.5 µs,
10.5 µs, 9.1 µs, 9.2 µs, 363 µs, 356 µs and 356 µs in the engine, against 1700 ns, 8.2 µs, 7.0 µs,
7.6 µs, 7.5 µs, 52 µs, 56 µs and 56 µs here.

A float, Vector or Color array that holds a NaN is sorted in house at every size, by the quicksort
with its own total order, and never reaches the engine. The engine's `<` is false both ways
between a NaN and a number, and for vectors it is not even consistent, so its introsort has no
order to find; a 4.8 release build, whose `SortArray` checks its bounds only in debug builds, then
writes past the array, and glibc aborts on the corrupted heap (768 Vector2s, 12 of them holding a
NaN, are enough). Here the first component whose bits differ decides. A NaN sorts after every
number and NaNs order by their bits as unsigned; numbers order by the keys above, so -0 sorts
before 0. Only bit-identical elements tie, so the result is the same whatever the sort. The test
checks that order against one built in GDScript from fixed-width keys per component.

`find` and `rfind` test whole blocks of eight elements with no branch per element, so the
compares vectorize, and search the block holding a match one by one. Vector4 and Color elements
are the exception: each is compared as one four-float vector, element by element, and `rfind`
takes four of them to a pass so the loop's own test runs once for four. Vector3
elements go four at a time: their twelve floats are compared as three vectors of four against the
value repeated in step, and the twelve-bit mask is folded to one bit per whole element, which
`find` and `rfind` scan for the first or last bit and `count` counts. `count` adds
bytes up 255 at a time in a byte, so those compares stay sixteen to an instruction. `bsearch`
checks its 64-step bound once per eight unrolled steps: tested on every step, the counter is a
third branch in a two-branch loop and cost about half as much again as the engine's unbounded
loop, and how much depended on where the loop fell in its 64-byte lines. `<` has no
branch per component: two-component vectors combine the scalar compares, and three- and
four-component ones compare all lanes at once and take the answer of the first lane that differs.
Checked against Godot
4.7-stable by `_check_replaced_packed`, which compares every read of every type from GDScript and
from `Bag.replaced_packed`, the out-of-range errors included, on empty, sorted and unsorted arrays
holding repeats, NaN, -0 and the extremes; on values that hit, miss, or hit only after the ptrcall
conversion; on indices and starts either side of 0, of each end, and the `int64` extremes; on 600
seeded random sets, half of them of up to 40 elements with a value set at random places. `set` is
checked by `_check_packed_set_case`: two sets in turn on a copy of each array, in range and out of
it, on storage shared and then not, against the engine's and with the original unchanged. `fill`
and `reverse` are checked by `_check_packed_fill_case` on three copies of each array, reversed
twice, reversed then filled, and filled while the storage is still shared. `slice` is checked by
`_check_replaced_packed_copies`: 3000 seeded arrays of every type, each sliced at bounds either
side of 0, of each end and of each other, the result grown and shrunk to prove its storage, with
`duplicate`, `to_byte_array` and the byte array conversions compared alongside. The writes that
change the size are checked by `_check_replaced_packed_edits`: on 1500 seeded arrays of every
type, `push_back`, `append`, `resize`, `insert`, `remove_at`, `erase` and `append_array` in turn,
on storage shared and not, within the capacity and past it, at indices in range and out of it,
with the bytes after each step and every returned value compared, and then the capacity, read
from the header by `Bag.storage_capacity`, after each step, after 40 pushes and after each removal
from the middle that empties the array. `insert`, `remove_at` and
`erase` are also checked by `_check_replaced_moves`: 60 seeded arrays of up to 12 elements, each
given 30 random ops on every type, a third of the cases mostly removals so the size falls under a
quarter of the capacity, with values that make -0 and NaN floats. `sort` and `clear` are
checked by `_check_replaced_packed_sorts`: 900 seeded byte arrays, each read as every type, sized
either side of each switch between the engine and the sorts above and taking bytes that give NaN,
-0, many equal elements or neither; each is sorted with storage shared and not, cleared, cleared
twice, and grown again from empty. `PackedStringArray.sort` is checked by
`_check_replaced_string_sorts`: 400 seeded arrays of 0 to 300 Strings, sized either side of where
insertion gives way to quicksort, from a few characters that give equal Strings, prefixes of each
other and characters past 0xFFFF, with a character 0 in one round in eight; each is sorted with
storage shared and not, against the engine's sort, and the array passed in left unchanged.
`duplicate` is checked by `_check_replaced_packed_duplicate`
through `Bag.replaced_packed_duplicate` on empty, one-element and longer arrays of every type:
the same elements as the engine's `duplicate`, the same capacity as the storage it shares, and an
append to the copy that leaves the original unchanged.
`decompress` and `decompress_dynamic` are checked by `_check_replaced_decompress` through
`Bag.replaced_decompress`. The payloads are random bytes of 1 to 5000, word text of 300 to 200000
bytes, and a 70000-byte pattern of runs. Each payload is compressed in FastLZ, Deflate and GZip, then
fed as is, cut short by one byte and by half, with three bytes after it, and with four single bit
flips. GZip data is also fed with an extra field, a name and a comment, with and without a header
CRC, and with a wrong one. Each input decodes into buffers exact, one byte larger, much larger, one
byte short and under 16 bytes. `decompress_dynamic` decodes with no limit, the exact size, one byte
short and 0. Every result must match the engine's. Valid streams must decode in house, which
`Bag.decompressed_in_house` counts in a debug build. With bytes after the stream, the result must
equal the payload, because the engine's call does not return.

| Method | Engine call | Replacement |
|---|---|---|
| `PackedInt64Array.size` | 2.2 ns | 1.1 ns |
| `PackedInt64Array.get` | 1.7 ns | 0.6 ns |
| `PackedInt64Array.find` | 10.4 ns | 4.3 ns |
| `PackedStringArray.find` | 12.3 ns | 10.1 ns |
| `PackedByteArray.count` | 22.9 ns | 2.1 ns |
| `PackedByteArray.bsearch` | 4.5 ns | 2.1 ns |
| `PackedVector2Array.rfind` | 11.2 ns | 6.2 ns |
| `PackedVector4Array.find` | 17.7 ns | 11.4 ns |
| `PackedVector4Array.rfind` | 8.9 ns | 6.4 ns |
| `PackedVector3Array.find` | 17.6 ns | 10.8 ns |
| `PackedVector3Array.count` | 25.5 ns | 15.6 ns |
| `PackedVector4Array.count` | 25.5 ns | 21.9 ns |
| `PackedVector4Array.bsearch` | 7.2 ns | 3.7 ns |
| `PackedInt64Array.set` | 2.60 ns | 1.53 ns |
| `PackedVector3Array.set` | 3.88 ns | 0.77 ns |
| `PackedInt64Array.fill` of 16 | 5.6 ns | 1.5 ns |
| `PackedInt64Array.reverse` of 16 | 5.4 ns | 4.0 ns |
| `PackedByteArray.fill` of 256 | 102 ns | 1.7 ns |
| `PackedStringArray.bsearch` | 11.7 ns | 8.7 ns |
| `PackedInt64Array.slice` of 32 | 20.6 ns | 16.6 ns |
| `PackedStringArray.slice` of 12 of 16 | 41.2 ns | 37.2 ns |
| `PackedInt64Array.push_back` | 4.2 ns | 1.8 ns |
| `PackedInt64Array.resize` | 4.5 ns | 3.3 ns |
| `PackedInt64Array.append_array` of 8 | 10.7 ns | 3.5 ns |
| `PackedInt32Array.insert` then `remove_at`, at 32 of 64 | 8.9 ns | 6.7 to 6.7 ns |
| `PackedInt32Array.erase`, none of 64 equal | 15.1 ns | 4.2 ns |
| `PackedInt32Array.push_back` onto shared storage of 64 | 27.9 ns | 24.1 ns |
| `PackedStringArray.set`, `push_back` and `remove_at`, 64 Strings | 14.5 ns | 5.7 ns |
| `PackedStringArray.push_back` onto shared storage of 64 | 250 ns | 196 ns |
| `PackedInt32Array.sort` of 16 | 35.6 ns | 24.9 ns |
| `PackedInt32Array.sort` of 256 | 1451 ns | 848 ns |
| `PackedInt32Array.sort` of 4096 | 33.1 µs | 10.9 µs |
| `PackedFloat32Array.sort` of 256 | 1375 ns | 1193 ns |
| `PackedFloat32Array.sort` of 4096 | 33.6 µs | 16.4 µs |
| `PackedFloat64Array.sort` of 256 | 1306 ns | 1306 ns |
| `PackedInt64Array.sort` of 4096 | 33.3 µs | 25.0 µs |
| `PackedFloat64Array.sort` of 4096 | 39.9 µs | 29.0 µs |
| `PackedInt64Array.sort` of 16384 | 578 µs | 101 µs |
| `PackedByteArray.sort` of 4096 | 28.3 µs | 1.13 µs |
| `PackedStringArray.sort` of 16 | 286 ns | 106 ns |
| `PackedStringArray.sort` of 64 | 1609 ns | 599 ns |
| `PackedStringArray.sort` of 1024 | 32.7 µs | 17.1 µs |
| `PackedVector2Array.sort` of 256 | 1695 ns | 1549 ns |
| `PackedVector2Array.sort` of 1024 | 8.8 µs | 7.4 µs |
| `PackedVector3Array.sort` of 1024 | 11.1 µs | 7.1 µs |
| `PackedColorArray.sort` of 1024 | 11.2 µs | 7.4 µs |
| `PackedVector4Array.sort` of 1024 | 11.0 µs | 7.3 µs |
| `PackedVector3Array.sort` of 8192 | 357 µs | 52 µs |
| `PackedColorArray.sort` of 8192 | 383 µs | 56 µs |
| `PackedVector4Array.sort` of 8192 | 392 µs | 56 µs |
| `PackedInt32Array.clear` of 16 | 10.9 ns | 10.2 ns |
| `PackedInt64Array.duplicate` of 64, destroyed | 6.4 ns | 2.4 ns |
| `PackedByteArray.decompress` of 300 bytes deflated | 1204 ns | 1149 ns |
| `PackedByteArray.decompress` of 200 KB deflated | 121.6 µs | 109.6 µs |
| `PackedByteArray.decompress` of 200 KB gzipped | 133.9 µs | 81.2 µs |
| `PackedByteArray.decompress` of 200 KB FastLZ | 124.6 µs | 120.5 to 125.6 µs |
| `PackedByteArray.decompress_dynamic` of 200 KB deflated | 134.0 µs | 111.3 µs |

Timings are from `bench/build.sh`: `get` of element 40 and `find` of 40 in an array of 0 to 63, and
`find` of "12" in a PackedStringArray of "0" to "15". The rows from `PackedByteArray.count` down
search 64 ascending elements for element 40, `rfind` from the end. `set` stores at index 4 of 16 in
an array that shares its storage with no other, as do the `fill` and `reverse` rows. `slice` takes
elements 8 to 40 of 64 and destroys the result. The last three rows write an array of 32 to 64
elements in storage for 64: `resize` goes between 32 and 40 elements, and the other two include a
`resize` back to 32 each time the storage fills. The `insert` row inserts 7 at 32 of 64 elements and
removes it again, in storage the first engine `insert` grows to 128; the replacement measured 6.8 ns
in some runs and 8.9 ns in others of the same build. The `erase` row looks for 7 among 64 zeros. The
shared `push_back` row pushes onto a copy that shares the 64 elements' storage, which the push
copies into storage for 96, and destroys the copy. The two `PackedStringArray` rows hold 64
references to one String: the first sets element 32 to it, pushes it and removes it again, and the
shared row pushes onto a copy as the `PackedInt32Array` row does, taking a reference on each of the
64 Strings that the copy's destroy gives back. Each `sort` row copies the same seeded random numbers
into an array of its own and sorts them, and the `clear` row includes the `resize` back to 16
elements, which allocates; the engine and replacement rows differ only in the `sort` or `clear`
call. These rows ran pinned to one core with `taskset -c 2`. The `duplicate` row takes a copy of 64
elements and destroys it through the engine's destructor, and gives the range of three runs on the
4.8 source and release builds, unpinned. The decompress rows decode text built from eight words picked by a fixed LCG,
compressed once by the engine, and destroy each result. With PCLMULQDQ, the CRC-32 of the GZip
trailer costs less than the Adler-32 of the Deflate one. On a 4.8 release build the Deflate rows
take 156 µs and 170 µs for the engine (decompress and decompress_dynamic) against 110 µs, GZip
145 µs against 81 µs, and the 300-byte row 1186 ns against 1145 ns.

## Packed array constructors

The generated default and copy constructors and destructors of the ten packed array types work in
place once `check_packed_layout` has proven the layout, as Vector's do in
`core/templates/cowdata.h` of Godot 4.7-stable. The default constructor makes the empty array, with
no storage. `packed_ref` copies an array by one more reference on its copy-on-write storage, whose
64-bit count sits 32 bytes before the elements, and leaves the copy's write proxy word empty; as
with String, the copy constructor's conditional increment is a plain atomic add on a live array.
The destructor is `packed_stored_clear`, Vector's `clear`: one reference given up with an atomic
decrement and, when that was the last, the storage freed by `static_free`, each String in a
PackedStringArray released first. The PackedStringArray destructor needs the String layout proven
too.

The constructors from an Array build the packed array in place too, once the Array layout is
proven as well, as `VariantConstructorFromArray::ptr_construct` in `core/variant/variant_construct.h`
does: storage for every element, each converted as Variant's `operator` for the element type does
in `core/variant/variant.h` and `variant.cpp`. `packed_converted` holds those conversions. A number
comes from nil, a bool, an int or a float, cast as C++ casts it, and is 0 from any other type. A
vector comes from any float or int vector, its missing components 0, and is the zero vector from
anything else. A Color comes from a Color or from an int through `Color::hex`, and is opaque black
from anything else. A String array takes each String with one more reference. An Array with an
element the engine converts by a call of its own goes to the engine whole: a String into a number
or Color array, anything but a String into a String array, and a NaN or out-of-range float into an
integer array, where the C++ cast is undefined. The elements written so far are released first.

The Array constructors from each packed type work in place the other way, as
`VariantConstructorToArray::ptr_construct` in the same file does (`array_from_packed`). The new
Array is untyped: `array_untyped` allocates its ArrayPrivate as `Array()` does, a reference count
of 1, no read-only proxy and a ContainerTypeValidate of type NIL whose `where` is the engine's own
"container" string, which `check_array_layout` reads from an empty Array the engine made. Its
storage is sized as `Array::resize` sizes it for that many elements, none for an empty packed
array, and each element becomes the Variant the engine constructs: an integer as an INT, a float
as a FLOAT, a String with one more reference, and a vector or Color inline. These need the
ArrayPrivate layout proven, and the String layout for a String array.

The Array default and copy constructors and destructor work in place too, as `Array::Array()`,
`Array::_ref` and `Array::_unref` do in `core/variant/array.cpp` of Godot 4.7-stable. The default
constructor is `array_untyped`, the empty untyped Array the constructors from packed arrays start
from, and falls back to the engine's when the allocator fails. `array_ref` copies an Array by one more
reference on its ArrayPrivate, with a plain atomic add as for a packed array. `array_stored_destroy`
gives up one reference and, when that was the last, frees the ArrayPrivate in the order
`~ArrayPrivate` does: the ContainerTypeValidate's class name released first, then the elements'
storage through `array_unref`, then the ArrayPrivate by `static_free`. An Array with a read-only
proxy or a script in its ContainerTypeValidate goes to the engine's destructor, which deletes the
proxy and releases the script reference. `load_lifetimes` points the Array entries of the
`make_empty`, `copy_from` and `destroy` tables at the same procedures (`array_lifetimes`), keeping
the engine's for those fallbacks.

The typed Array constructor runs in house for a builtin type, or OBJECT, with no script
(`array_typed`). It builds what Array(const Array &, uint32_t, const StringName &, const Variant &)
in core/variant/array.cpp of 4.7-stable builds: a new ArrayPrivate typed as `Array::set_typed`
types it, its `where` the engine's "TypedArray" (read in `check_array_layout`, and set even for
NIL), then `Array::assign` of the base. For NIL, or a base typed the same, the new Array shares the
base's storage with one more reference. Otherwise it gets storage of its own sized as
`Array::resize` sizes it: from an untyped base, a copy of each element that holds the type and the
conversion of each that does not; from a base typed otherwise, the conversion of each. A
conversion is built as `Variant::construct` builds it (`array_convert`), for the pairs
`Variant::can_convert_strict` allows among bool, int and float and between the integer and float
forms of Vector2, Vector3, Vector4 and Rect2 (`array_converts`). A bool is whether the number is
not zero, so NaN is true. An int from a float drops the fraction, and a NaN or a float out of
range gives the minimum int, as the engine's x86-64 conversion gives it; a plain Odin cast is
undefined there. Typed to OBJECT, the new Array takes the class name with one more reference and
shares the base's storage where `object_take` finds `Array::assign` would: from a base typed the
same, and into OBJECT with no class name from a base typed to OBJECT. From an untyped base, or one
typed to OBJECT with no class name, into OBJECT with no class name or an engine class, it shares
once each element passes `object_fits`, as `ContainerTypeValidate::validate_object` checks it: NIL
or a null Object, or a live one of the class or one inheriting it. The class is checked by
`object_cast_to` with the class's tag, which `native_class_tag` caches per class name for engine
classes only (`ClassDB::get_api_type` of core or editor); an extension class's tag is its engine
parent's, so it would pass Objects of the parent. Within one walk, an Object whose C++ vtable is
that of the last one that passed passes too, with no call: `Object::is_class_ptr` is a virtual of
the engine class, and extension and script instances have their engine class's vtable. An Object
whose ObjectID has bit 63 set is a RefCounted, which the Variant keeps alive, so its pointer is
taken from the Variant with no lookup by ID; any other Object is looked up by ID, and a freed one
fails. The engine is called for a script, for a class name on another type, for an OBJECT pair
`object_take` leaves to it (another class name on the base, an extension class, a script on the
base), for an element that fails, where it prints its error, and for a base it converts otherwise,
such as a String to a StringName, or rejects.

`load_lifetimes` points the packed entries of the `make_empty`, `copy_from` and `destroy` tables
at the same procedures (`packed_lifetimes`). `check_packed_layout` also proves, in
`packed_lifetimes_hold`, that a `packed_ref` copy of a shared array adds one reference and that
clearing it takes the reference away, and that the last clear of a String array gives up the
reference it held on its String.

Checked against Godot 4.7-stable by `Bag.packed_copies_counted`, which reads the reference count
around the generated copy constructor and destructor and the `copy_from` and `destroy` tables for
each of the ten types, empty and not, and for String arrays checks that storage of their own gives
up one reference on each String when the generated destructor frees it. `Bag.replaced_packed_from_array`
builds each of the ten types from Arrays that mix every element type, with the Strings, NaNs,
infinities and out-of-range numbers that go to the engine, and test.gd compares the bytes
`var_to_bytes` makes of each, and the capacity, with the engine's. `Bag.replaced_array_from_packed`
builds an Array from each of the ten types, empty, with edge values (NaN, infinities, -0, extreme
ints, repeated Strings) and with 40 elements, and test.gd compares the bytes and the capacity with
the engine's `Array(packed)`, checks the result is untyped and writable, and appends to both,
which must leave them alike and the packed array as it was. `Bag.array_copies_counted` reads an
Array's reference count around the generated copy constructor and destructor and the `copy_from`
and `destroy` tables, and checks that the last destroy of each of four deep duplicates, some made
read-only, gives up its reference on the class name. test.gd runs it on empty, mixed, typed,
object-holding, script-typed and read-only Arrays and checks that a held RefCounted's count comes
back to what it was. `Bag.replaced_array_new` makes an empty Array by the generated default
constructor and by the `make_empty` table, and test.gd compares the bytes and capacity with the
engine's `Array()`, checks it is untyped and writable, and appends to both.
`Bag.replaced_array_typed` runs the generated typed constructor, and test.gd compares it with the
engine's `Array(base, type, class_name, script)` on empty, untyped, typed, nested,
object-holding and script-typed bases, typed to NIL, to the base's own type, to each type it
converts to in house, with NaN, infinities, -0 and floats out of the int range, to types the engine
converts to or rejects, and to OBJECT with a class name and with a script. The OBJECT cases take
untyped bases of RefCounted, Resources, Images, null, a freed Object, a non-Object and the Bag
extension class, and bases typed to Resource and to OBJECT with no class name, into RefCounted,
Resource, Image, Node, Object, Bag and no class name. Each case runs in its own function, so the
GDScript temporaries that hold Objects are gone when a held RefCounted's count is read. It checks
that the two
have the same `var_to_str` text, which unlike == holds for NaN, element for element of the same
type, that they are typed alike, of the same capacity and writable, that popping from both leaves
them the same and the base as it was, and that a held RefCounted's count comes back to what it
was.

| Method | Engine call | Replacement |
|---|---|---|
| PackedInt64Array copy constructor and destructor | 7.9 ns | 2.4 ns |
| PackedInt64Array(Array) and destructor | 77.4 ns | 13.9 ns |
| Array(PackedInt64Array) and destructor | 98.7 ns | 29.8 ns |
| Array copy constructor and destructor | 8.4 ns | 2.6 ns |
| Array default constructor and destructor | 12.6 ns | 10.0 ns |
| Typed Array constructor of 16 ints to int, and destructor | 67.2 ns | 25.0 ns |
| Typed Array constructor of 16 ints to float, and destructor | 166.6 ns | 56.9 ns |

Timed on Godot 4.7-stable: a copy of 16 numbers made and destroyed, an array of 16 numbers built
from an Array of 16 ints and destroyed, an Array built from a PackedInt64Array of 16 numbers and
destroyed, a copy of an Array of 16 ints made and destroyed, and an empty Array made and
destroyed. The typed rows type an untyped Array of 16 ints to int, which copies the elements, and
to float, which converts each, and destroy the result. On 4.8 the engine calls take 6.5 ns,
81.8 ns, 98.9 ns, 8.6 ns, 14.7 ns, 68.1 ns and 193.1 ns, against 2.3 ns, 14.0 ns, 29.6 ns, 2.7 ns,
10.5 ns, 25.6 ns and 56.3 ns. The empty Array's row is mostly the allocation and
free of its ArrayPrivate, which both pay. Most of what is
left of the Array(PackedInt64Array) row is the engine's allocator and the atomic decrement on the
fresh storage's count, which the engine's destructor pays too.

## Sine and cosine

`godot/trig.odin` computes the sine and cosine of an `f32` correctly rounded: each result is the
float nearest the exact value, for every input, checked against MPFR over all 2^32 for both. It
follows CORE-MATH's `sincosf`: the angle is reduced to a multiple of pi/16 plus a remainder in
double precision, a 32-entry sine table and two cubic polynomials in the squared remainder give
the pair, and a separate path handles tiny, huge, infinite and NaN inputs and the four inputs the
main path rounds wrongly. Below pi/4 two polynomials in double precision answer instead, with no
reduction and no table: the six-coefficient kernels of fdlibm's `sin` and `cos`. glibc takes the
same shortcut, and without it the methods fed small angles ran behind the engine.

The engine calls the C library's `sinf` and `cosf`, which glibc does not round correctly for
every input. The replacements built on a sine or cosine therefore do not promise the engine's
bits; they promise the result of the engine's formula on correctly rounded sines and cosines.
Those are `Vector2.from_angle`, `rotated` and `slerp` of Vector2 and Vector3, the axis-angle and
Euler constructors of Basis and Quaternion, `rotated`, `rotated_local`, `slerp` and
`interpolate_with` of Basis, Transform2D and Transform3D, the Transform2D rotation constructors
and `looking_at`, `Quaternion.exp`, `slerp`, `slerpni` and both spherical cubics,
`Projection.create_perspective` and `Color.from_ok_hsl`. Every other replacement still matches bit
for bit.

The tests wrap the engine's result of each such call in `_trig`, and accept a difference of up to
16 units in the last place of the result's largest finite component there; the largest seen is 4.
Everything else is still compared by bits. `_check_sine_cosine` checks the sine and cosine
themselves on 4000 seeded angles from 2^-30 to 2^40 and near multiples of pi/2, bit for bit
against GDScript's double `sin` and `cos` rounded to single.

The pair takes 2.7 ns below pi/4 and 4.1 ns above, against 3.8 ns and 4.1 ns for separate calls
of glibc's `sinf` and `cosf`. The methods built on it are at or ahead of the engine, since they
take the pair in one call and skip the engine's call overhead: `Quaternion.from_euler` takes
7.5 ns against 9.0 ns, `Basis.from_euler` 11.2 ns against 14.1 ns, `Vector2.from_angle` 2.0 ns
against 3.5 ns, `Vector2.slerp` 12.9 ns against 13.3 ns on 4.7-stable and 12.9 ns against 14.5 ns
on a locally built 4.8.

Three things in the code are there for speed and all were rechecked against MPFR over all 2^32
inputs. The products of the remainder with the table values start beside the polynomials instead
of after them, which shortens the chain of dependent operations: `Quaternion.from_euler` went
from 15.5 ns to 11.5 ns. The path below pi/4 took it from there to 7.6 ns. That path computes
both polynomials in one two-lane vector, sine in lane 0 and cosine in lane 1, because the
compiler left to itself emits scalar code for both. The count matters where the angle comes from
`atan2f`, as in `Vector2.slerp`: each call is then one long chain of dependent operations, the
processor overlaps fewer than two calls, and every pending operation costs time. With
eight-term Taylor series in scalar code that method ran behind the 4.8 engine, 13.8 ns against
13.1 ns.

## Benching every replacement

`tools/bench_gen.py` writes `bench/src/gen_replaced.odin`: one engine-against-replacement pair
for every method in `REPLACED` and `REPLACED_TYPES` that `bench/project/bench.gd` does not time
by hand, with sample arguments picked by type and argument name. Run it after adding a
replacement, then `bench/build.sh`; a replacement slower than its engine call is a defect to fix
or drop. On Godot 4.7-stable every pair is at or ahead of the engine within run-to-run noise of
about 5%, and the same holds on a locally built 4.8. Where a loop lands in the library can move
a row by 1 ns between builds with no change in its code: `PackedVector4Array.rfind` and
`PackedColorArray.rfind` once read 8.6 ns and 9.8 ns against the engine's 9.2 ns for that reason,
and now take four elements to a pass and read 6.4 ns.

The replacement's loop rereads a pointer to every argument each round and loads through it, as
the engine call must. Passing an argument as a loop constant lets the compiler hoist whatever
depends on it alone, which once made `Transform3D.interpolate_with` read 77 ns when it takes
105 ns; rereading the value instead of a pointer hides the cost of loading it.

Two replacements are written for the compiler rather than for the reader. `is_equal_approx` of
Basis, Transform2D and Transform3D compares through pointers, so that a mismatch returns before
the rest is loaded: 1.8 ns against the engine's 2.6 ns for Transform3D, where comparing loaded
values took 2.8 ns. `Vector2.cubic_interpolate` uses explicit four-lane vectors with two lanes
unused, 1.9 ns against 2.9 ns; as plain code the compiler emits scalar instructions for two
lanes, 3.0 ns.

`PackedVector3Array.count` compares four elements as three vectors of four floats and counts the
matches from the twelve-bit mask, 16 ns against the engine's 20 ns on 4.8.

Timings of branch-dense loops move with code placement, so a change elsewhere in a file can put
an untouched pair behind. `bsearch` did that when the Vector3 `find` was added: the same loop
went from 2.9 ns to 4.6 ns for 64 floats, with no mispredicted branch and the front end starved.
Counting the bound once per eight steps removed the branch that made it sensitive, and it now
takes 2.5 ns.

Two findings from that pass apply beyond one method. Normalizing tests the squared length alone
when it is finite and not zero, since an infinite or NaN component cannot give such a length;
that took `Basis.looking_at` from 12.9 ns to 9.9 ns (engine 11.8 ns). And a method that needs both
the sine and the cosine of one angle takes them as a pair from `m_sincos`, which shares the
argument reduction.

## Array

The Array reads `get`, `front`, `back`, `find`, `rfind`, `count` and `has` are defined in
`godot/array.odin` under the same names and signatures, and the generated `size` and `is_empty` read
the element count from the storage. They read the `Vector<Variant>` of the engine's `ArrayPrivate`
in place, following `core/variant/array.cpp` of Godot 4.7-stable. `check_array_layout`, run at
load, proves where the storage and the type of a typed Array lie, on a shared Array, a pushed one,
an emptied one, and Arrays typed to int and StringName; when it fails, the extension logs an engine error and stops at load.

`find`, `rfind`, `count` and `has` compare as the engine's `StringLikeVariantComparator` does: a
value equals an element of the same type only, with ints, bools and RIDs by value, floats and the
float vectors, rectangles, planes, quaternions and colors per component with NaN equal to NaN and
-0 to 0, the int vectors and Rect2i per component, Strings by character code, and StringNames by
identity. A String and a StringName of the same text are equal, and the engine answers whenever the
search meets one of the other kind, as it does for values of any other type, which it compares with
its own `==`. A typed Array whose type differs from the value's goes to the engine too, which
converts the value or prints its error. As in the engine, the start of `find` and `rfind` is a
32-bit int, so only the low 32 bits of `from` count; `find` from a negative start finds nothing, and
`rfind` counts a negative start back from the end and clamps one still outside the array to the
last element. `get`, `front` and `back` copy the element, a new reference for a String, a StringName
or any type the engine owns, and out of range return nil after the engine prints its error. A
StringName or String element is copied in place by one more reference on its data (see "StringName
copies" and "String copies" below); the others through the engine's Variant copy.

`pick_random` copies element `Math::rand() % size` as `get` does (`array_stored_pick_random`). The
draw comes from the engine's global generator through the `randi` utility, which returns
`Math::rand()`, so `seed` gives the same picks as the engine's. That generator's state lives in the
engine, so the draw itself stays an engine call. An empty Array goes to the engine, which prints
its error and returns nil.

`set` stores in place (`array_stored_set`) when the engine would only store: the Array is not read-
only, the index is in range, and the value fits the Array as it is (`array_value_fits`). Any value
fits an untyped Array, and a value of its type fits a typed one. Into an Array typed to OBJECT, nil
fits, and so does a live Object that `object_fits` finds to be of the Array's class or one
inheriting it (`container_object_fits`), when that class is one the engine defines itself and the
type names no script. A value of a type the reads copy in place, over an element that holds nothing
counted or allocated, is written as it is, a String or StringName taking one more reference. Any
other value is copied as the reads copy it (`stored_copy`), through the engine's Variant copy for a
type the engine owns, and the old element is then released through the engine's Variant destructor
(`stored_release`), as the engine's assignment releases it. An Object that is not a RefCounted
holds no reference (`ObjData::ref` takes one only for an ObjectID with bit 63 set), so it is copied
and released as its words, freed or not. Storage shared with a duplicate is copied first
(`array_fork`): each element copied as the reads copy it, one reference taken off the old storage,
and the old elements released and the storage freed when that was the last. An Array typed to a
scalar holds nothing to count, so its storage is copied as its bytes and the old elements are not
released. Every other case goes to the engine call, which prints its error or converts the value:
a value of another type than a typed Array's, and into an Array typed to OBJECT, a freed Object,
one of another class, a class an extension registers or a type with a script. The value is
copied as its type and two words, not as one 24-byte block, which would wait on a value the caller
or the engine's Variant copy has just written (`stored_write`, `stored_move`).

The class check keeps, for each class name it has looked up, the C++ vtable of the last Object that
passed against that class, shared by every thread (`native_class_tag`). An Object with the same
vtable passes with no `object_cast_to`, since `Object::is_class_ptr` is a virtual of the engine's
C++ class and a vtable that passed once passes for good.

`fill` and `reverse` write in place (`array_stored_fill`, `array_stored_reverse`) when the Array is
not read-only, copying storage shared with a duplicate first as `set` does. `reverse` swaps the
elements as their 24 bytes, as the engine's swap moves a Variant. `fill` stores a value that fits
the Array as `set` finds it, one more reference per element for a String or StringName and one
engine Variant copy per element for a type the engine owns; an element that holds something
counted or allocated is first released through the engine's Variant destructor, as the engine's
assignment releases it. A value that does not fit goes to the engine call with nothing written.

`insert`, `push_back`, `push_front` and `append` store in place (`array_stored_insert`) when the
Array is not read-only, the index is in range, counted from the end when negative as the engine
counts it, and the value fits the Array as `set` finds it, copied as `set` copies it; the elements from the index move up as their 24
bytes, as CowData relocates them, and full or absent storage grows or is made as the packed arrays'
does (`cow_reserve`). `insert` then returns 0. `remove_at`, `pop_at`, `pop_back` and `pop_front`
move in place (`array_stored_remove_at`, `array_stored_pop_at`) when the Array is not read-only and
the index is in range, and free or shrink the storage as the packed arrays' removals do
(`cow_shrink`). `remove_at` releases the element through the engine's Variant destructor when it
holds something counted or allocated; the pops move it out with its references. The pops return nil
for an empty Array with no error, as the engine does. `erase` searches as `find` does and removes as
`remove_at` does; a value it finds nowhere leaves the Array alone. Shared storage is copied first as
`set` copies it, at the capacity the packed arrays' copy picks. Every other case calls the engine,
which prints its error or converts the value.

`clear` and `resize` change the size in place (`array_stored_clear`, `array_stored_resize`) when the
Array is not read-only and the size is not negative: `clear` and a resize to 0 give up the
storage's reference as CowData's `_unref` does, releasing each element on the last one unless the
Array is typed to a scalar, a shrink releases the elements cut off and shrinks the storage as the
removals do, and a growth fills the new elements with the default `VariantInternal::initialize`
gives the Array's type, nil untyped or typed to an object, zeros but a Quaternion's w and a Color's
alpha of 1 otherwise. `duplicate` and `slice` make the new Array in house (`array_stored_duplicate`,
`array_stored_slice`) once `check_array_layout` proves the rest of the engine's `ArrayPrivate`: its
64 bytes, the allocation size a debug build keeps before them, and the debug name of an untyped and
a typed Array. The new one gets a reference count of 1 and the source's type, its class name with
one more reference. A shallow `duplicate` shares the storage with one more reference, as a copy of
the Vector does; `slice` truncates its bounds and step to 32 bits as the engine does, clamps them
as it does and copies each element it picks into storage of exactly their number, and a deep copy
is the same unless an element is one the engine copies deeply. The engine is called for a type
whose default it allocates, for an Array typed to a script, whose reference it counts, for a deep
copy of a nested container, an Object or another type it allocates, for a step of 0 and bounds
that run against the step, where it prints its error, and when the allocator fails.

`append_array` and `assign` take the other Array's elements in house (`array_stored_append_array`,
`array_stored_assign`) when the engine would take them as they are: the Array is untyped, or both
are typed to the same builtin type other than Object. `append_array` copies each element as the
reads copy it, or as its bytes from an Array typed to a scalar, onto the end of storage forked if
shared and grown as `push_back` grows it, and reads the other's elements after the growth, so an
Array appended to itself or to one sharing its storage reads them where they then are. On 4.8 an
Array with no storage shares the other's instead, with one more reference, as `CowData::append`
does; 4.7 allocates it. A read-only Array goes to the engine, which prints its error. `assign`
gives up the Array's storage as `clear` does and shares the other's, with one more reference, and
does nothing when the two already share it. As in the engine, `assign` does not check read-only.
Into an Array typed to a builtin other than Object, `assign` converts the other's elements in
house as the typed constructor converts them (`array_converts_all`, `array_fill_converted`): each
element is checked first, then copied into new storage of the other's size, those of the type as
they are and the rest converted, and the Array's old storage given up. Into or from an Array
typed to OBJECT, `assign` shares the other's storage where `object_take` lets it, as the typed
constructor does, once each element passes `object_fits` where it must be checked. Any other pair
of types, and an element the engine converts or rejects, goes to the engine.

`min`, `max`, `sort` and `bsearch` compare in house (`array_less`) what the engine's `<` compares
as numbers or text: two ints, an int and a float as doubles, and two Strings by their characters
as `string_less` reads them. `min` and `max` run the engine's loop, keeping the first element each
later one is not below (above for `max`), and answer a copy of it, NIL for an empty Array.
`bsearch` runs `Span::bisect` with the same comparison. `sort` takes an Array whose elements are
all ints, all floats with no -0 unless one is a NaN, or all Strings with no character 0: it gathers the 8
byte values to the front of the storage, forked if shared, sorts them there as the packed sorts do
(`sort_keys`), and spreads them back to their Variants, so it needs no storage but the radix
scratch. Floats holding a NaN sort in the packed float arrays' NaN order: the engine's introsort
cannot order a NaN and on a release build may run past the array. Ints and floats mixed with a
NaN sort the same way, each value with its tag, 16 bytes gathered: by value as doubles in that
order, then an int before a float of the same double, then two ints by their own value, so only
elements of the same type and bits tie. The engine is called for what
only its own steps decide: a pair `<` cannot compare, for which `min` and `max` answer NIL; a sort
of floats with -0 and no NaN, of ints and floats with no NaN, with character 0 or another mix of
types, whose
order the engine's introsort fixes; a sort of a read-only Array, where it prints its error; a
`bsearch` with a value of another type than the Array's, which it converts or refuses, or into an
Array typed to a class, whose value it checks against the class; and a failed allocation.

`hash` runs the engine's `Array::recursive_hash` in house: murmur3 of the ARRAY type, then of each
element's hash, then its final mix. Each element is hashed as `Variant::recursive_hash` hashes it:
NIL as 0, a bool as 0 or 1, an int or RID by `hash_one_uint64`, a float by `murmur3_one_double`, an
Object by its pointer, a String by djb2 up to its first character 0, a StringName by the hash it
keeps, and a nested Array by the same steps. `get_typed_class_name` answers a reference to the
class name the Array keeps, and `get_typed_script` the Object Variant with no object that the
engine makes of an Array with no script. `make_read_only` stores a zeroed Variant from `static_alloc`
where the engine's `memnew` puts it, and does nothing to an Array already read-only.
`duplicate_deep` is `duplicate` with `deep`, whatever its mode, which only changes how the engine
copies Objects and Resources. The engine is called for what only it can do: `hash` of another
element type, which runs that type's own hash, or of Arrays nested past `MAX_RECURSION` (100),
where it prints its error; `get_typed_script` of an Array typed to a script, whose reference it
counts; `make_read_only` when the allocation fails; and `duplicate_deep` of an element the engine
copies itself, as for `duplicate`.

`filter`, `map`, `reduce`, `any`, `all`, `find_custom`, `rfind_custom`, `sort_custom` and
`bsearch_custom` stay engine calls.
Each one calls its Callable once per element (`sort_custom` about n log n times), and GDExtension
has no entry point that calls a Callable directly. In our code, each of those calls would go
through `variant_call` of `call`, which wraps the Callable in a Variant and looks the method up by
name. The engine runs the same loop on `Callable::callp` behind one ptrcall. An in-house loop would
add the cost of one `variant_call` per element and still leave the call itself to the engine. The
Callables `callable` makes cannot be called directly in their place, because they return nothing
and so cannot answer a predicate or a comparison.

`shuffle` stays an engine call for a similar reason. It takes one draw from the global generator
per element, and a draw from our code is a `randi` utility call. 63 of those calls take 180 ns on
the 4.8 release template, more than the engine's whole `shuffle` of 64 ints, 178 ns, before any
element is swapped. A generator of our own would be faster, but `seed` would no longer repeat the
order.

Checked against Godot 4.7-stable by `_check_replaced_array`, which compares every read from
GDScript and from `Bag.replaced_array`, the errors included, on empty, mixed and typed Arrays of
every type, with NaN, -0, Strings and StringNames of the same texts, values that differ only in
their last component, and two RIDs; on indices and starts either side of 0, of each end, beyond 32
bits and the `int64` extremes; and on 300 seeded random sets of four Arrays, half of them typed.
`_check_replaced_array_set` stores every value of those types over every element of the same
Arrays through `Bag.replaced_array_set` and through the engine's `set`, in storage shared with a
duplicate and not, at indices either side of each end and the `int64` extremes, into a read-only
Array, and on 300 more seeded random sets. The values include a RefCounted, a RegEx and a plain
Object, and the Arrays include ones typed to Object with no class, to RefCounted, to RegEx, to
Object and to the extension class Bag, each holding Objects that fit and ones that do not. A freed
Object is set and filled into each Object-typed Array and an untyped one, compared with the engine's
answer and its error; it is kept out of the other checks, since the engine's own `find` in an
Array typed to RID crashes on 4.8 converting a freed Object (`Variant::operator RID` checks for a
freed Object only while the debugger runs), and 4.7's deep `duplicate` of an Array holding one
crashes too. Once all those Arrays are gone, each RefCounted must be back at its reference count.
`_check_replaced_array_fill` fills the same Arrays
with every one of those values and reverses them through `Bag.replaced_array_fill` and through the
engine, in storage shared and not, a read-only Array and a duplicate included, and on 300 more
seeded random sets. `_check_replaced_array_moves` runs every one of those edits with every value
of the Array's type at each end and inside the same Arrays through `Bag.replaced_array_moves` and
through the engine, in storage shared and not, a read-only Array and a duplicate included, and 200
seeded runs of 30 random edits, one run in three mostly removals so the storage shrinks and empties,
the capacity compared after each run.
`_check_replaced_array_sizes` runs `clear`, `resize` to every size either side of each end,
`duplicate` and `slice` through `Bag.replaced_array_sizes` and through the engine on the same
Arrays and on ones typed to Color, Quaternion, Transform3D, Plane, RID, a class and a script, in
storage shared and not, every slice the engine takes without an error from and to either side of
each end, beyond 32 bits and the `int64` extremes, by steps of either sign, a read-only Array, a
deep and a shallow copy of nested containers, and 300 seeded runs of 12 random edits, comparing
each Array left and made, its capacity and its typing.
`_check_replaced_array_joins` runs `append_array` and `assign` of every pair of those Arrays and
ones typed to a class and a script that the engine takes without an error, of each Array with
itself, onto empty Arrays of each type and onto a read-only Array, in storage shared and not, and
300 seeded runs of random joins with an Array, its duplicate and itself, through
`Bag.replaced_array_joins` and through the engine, comparing each Array left, its capacity and its
typing, and that the others are left as they were. `_check_replaced_array_typed` also assigns each
of its bases to an empty Array of each of its types, to one sharing its storage with another, which
must keep its elements, and to a read-only one, comparing each element's type and text, the
capacity and the base left.
`_check_replaced_array_orders` runs `min`, `max`, `bsearch` either way of every value before and
after `sort` through `Bag.replaced_array_orders` and through the engine on all those Arrays, on
seeded ints, floats and Strings of 0 to 13000 elements, typed and not, either side of the
insertion sort and radix bounds, floats of every size with NaNs of both signs and -0 put in, alone and mixed with ints,
checked against that NaN order built in GDScript, mixed ints and floats, each with NaN, -0, a String with character
0, a StringName, null or a Vector2 put in, on a read-only Array, on Arrays typed to a class with
values of other classes, and on 300 seeded random Arrays, in storage shared and not, comparing
every answer, each Array left, its capacity and its typing, and that the source is left as it was.
`_check_replaced_array_traits` runs `hash`, `get_typed_class_name`, `get_typed_script`,
`duplicate_deep` with modes none and all, and `make_read_only` through `Bag.replaced_array_traits`
and through the engine on all those Arrays, on Arrays typed to RefCounted, to a script, to Node
and to RID, on a String with character 0, StringNames and bools, on Arrays nested 1, 2, 99, 100,
101 and 102 deep, on a read-only Array and on 300 seeded random Arrays, comparing every answer, the
copies' capacity and typing, and the read-only state left.
`_check_replaced_array_picks` seeds the global generator the same before 64 picks through
`Bag.replaced_array_picks` and before 64 of the engine's, from each non-empty one of those Arrays
with three seeds, and compares the picks in order.

| Method | Engine call | Replacement |
|---|---|---|
| `Array.size` | 2.3 ns | 1.5 ns |
| `Array.get` | 7.1 ns | 2.5 ns |
| `Array.pick_random` of 64 ints | 7.2 ns | 5.8 ns |
| `Array.find` on ints | 107 ns | 23 ns |
| `Array.find` on Strings | 65 ns | 17 ns |
| `Array.set` | 9.0 ns | 2.8 ns |
| `Array.set` of a RefCounted into an `Array[RefCounted]` | 14.2 ns | 15.8 ns |
| `Array.fill` of 64 ints | 148 ns | 52 ns |
| `Array.reverse` of 64 ints | 49 ns | 19 ns |
| `Array.push_back` then `pop_back` on 64 ints | 15.6 ns | 4.2 ns |
| `Array.push_back` of 64 ints from empty, then `clear` | 644 ns | 377 ns |
| `Array.push_back` onto a shallow `duplicate` of 64 ints | 192 ns | 111 ns |
| `Array.push_back` onto a shallow `duplicate` of an `Array[int]` of 64 | 149 ns | 68 ns |
| `Array.duplicate` of 64 ints | 19.7 ns | 11.7 ns |
| `Array.slice` of every other one of 64 ints | 204 ns | 55 ns |
| `Array.resize` of an `Array[int]` from empty to 64, then `clear` | 86 ns | 69 ns |
| `Array.append_array` of an `Array[int]` of 64 onto one of 1, then `clear` | 217 ns | 42 ns |
| `Array.assign` of an Array of 64 | 4.8 ns | 3.2 ns |
| `Array.assign` of 16 ints into an `Array[float]` | 150.7 ns | 51.5 ns |
| `Array.assign` of 16 RefCounted into an `Array[RefCounted]` | 48.0 ns | 17.2 ns |
| `Array.min` of 64 ints | 229 ns | 37 ns |
| `Array.assign` then `sort` of 64 ints | 2768 ns | 346 ns |
| `Array.assign` then `sort` of 64 Strings | 4154 ns | 1017 ns |
| `Array.bsearch` in 64 sorted ints | 26.2 ns | 5.0 ns |
| `Array.hash` of 64 ints | 148 ns | 109 ns |
| `Array.get_typed_class_name`, destroyed | 8.9 ns | 2.5 ns |
| `Array.make_read_only` of a new Array, destroyed | 20.7 ns | 20.7 ns |
| `Array.duplicate_deep` of 64 ints, destroyed | 422 ns | 130 ns |

Timings are from `bench/build.sh`: `get` of element 40 and `find` of 40 in an Array of the ints 0
to 63, `find` of "12" in an Array of the Strings "0" to "15", and `set` of element 40 of the ints
to 40. On a 4.8 source build the `set` call takes 6.3 ns. Storing a String or StringName over that
int and then the int back takes 9.9 ns against 13.9 ns for the two engine calls, and on a 4.8
source build 9.4 ns against 14.9 ns: the first store is in place, and the second releases the
String through the engine's Variant destructor and stores the int in place. The RefCounted row sets
element 40 of an `Array[RefCounted]` of 64 to each of two held RefCounted in turn; on a 4.8 source
build it takes 14.0 ns against 15.0 ns. The replacement is the slower one: one engine Variant copy
and one engine Variant destructor call, which take the new reference and give up the old, are most
of its time, and the engine makes the same two steps inside its one call. `RefCounted::reference`
and `unreference` run the script instance's, the extension's and the instance bindings' callbacks,
so they stay the engine's. A 16-byte load of the copy's two value words stalled on the engine's
8-byte stores of them and took half of `array_set`'s own time, and an `object_cast_to` per set
another; with both gone the replacement went from 17.9 ns to 15.8 ns. The copy and its
release sit out of line (`array_stored_replace`): inlined into `array_set`, they made LLVM keep the
value in memory, copied as one 16-byte load that waited on the caller's stores, and the int `set`
went from 2.9 ns to 6.7 ns. `fill` and `reverse` run
on the 64 ints; `fill` of an int after a String was stored as the last element takes 57 ns against
151 ns.
The 64 pushes from empty grow the storage ten times, each through `mem_realloc2` at CowData's
capacities; the allocator alone, `mem_realloc2` through the same ten capacities and then
`mem_free2`, takes 145 ns of the 377, and glibc's `realloc` is a third of the samples under
`perf`. On a 4.8 source build the engine calls take 487 ns and the replacement 367 ns. On a 4.8
release build, where the storage comes straight from libc's `realloc`, they take 486 ns against
348 ns, down from 381 ns through `mem_realloc2`. There the shared `push_back` row takes 143 ns
against 120 ns, 6 ns more than through `mem_alloc2`. The difference is all in `array_fork`'s
element copy loop, which did not change, so it is the code's layout and not the allocator.
The shared `push_back` row includes the `duplicate`, whose result shares the 64 ints' storage, the
push that copies it into storage for 94, the capacity the 64 pushes grew it to, and the
duplicate's destruction; on a 4.8 source build it takes 135 ns against 110 ns. The `Array[int]`
row copies the 64 ints' storage as its bytes; on a 4.8 source build it takes 142 ns against 66
ns.
`duplicate` and `slice` include destroying the new Array. On a 4.8 source build the `slice` call
takes 166 ns, and the `resize` and `clear` calls 68 ns against 59 ns.
The `append_array` row pushes one int, appends the 64 and clears, each through the engine call or
in house; the 64 ints are copied as their bytes and not released by `clear`. `assign` alternates
between two untyped Arrays of 64, sharing each one's storage in turn. On a 4.8 source build they
take 181 ns against 45 ns and 4.9 ns against 3.2 ns. The float row assigns an untyped Array of the
ints 0 to 15 to an `Array[float]`, which converts each; on 4.8 it takes 178.5 ns against 51.8 ns.
The RefCounted row assigns an untyped Array of 16 RefCounted to an `Array[RefCounted]`, which
checks each and shares the storage; on 4.8 it takes 64.2 ns against 17.1 ns. Looking each Object
up by ID and casting each, with no RefCounted or vtable shortcut, took 76 ns on 4.7.
`min` runs on the ints `i * 37 % 101` for i from 0 to 63, and `bsearch` looks for each of 0 to 127
in the even ints 0 to 126. Each
`sort` first takes an unsorted source of the same 64 values by `assign`, so it sorts a fresh copy
of the storage each time; the Strings are those values' texts. On a 4.8 source build the rows
take 241 ns against 37 ns, 2732 ns against 335 ns, 4126 ns against 994 ns and 27.9 ns against 5.1
ns.
`hash` runs on the same ints `i * 37 % 101`. Both answers wait on the murmur3 chain, each element's
step needing the last one's result. Odin's default x86-64-v2 tuning would rotate by `shld`, a
cycle slower on Zen 4 than the engine build's `rol`, and split `h * 5 + c` into a `lea` and an
`add`, which lost the engine call saved and more; `HASH_TUNING` turns both tuning choices off for
the hash procs, and the replacement then also skips the type jump for an int. The first rotate
of each step comes right after a multiply by a constant, and LLVM folds its left shift into a
second multiply, which costs more than the rotate. The loop reads that multiplier from
`murmur_c1`, stored at load, and passes it to `murmur3_one_32_by`, so the rotate stays a `rol`; that
took 127 ns to 109 ns. The
`get_typed_class_name` row reads an Array typed to RefCounted. `make_read_only` includes making and
destroying the Array, and its time is those and the allocation. On a 4.8 source build the rows
take 145 ns against 109 ns, 8.0 ns against 2.5 ns, 22.3 ns against 22.3 ns and 400 ns against 128
ns.

## Dictionary

The Dictionary reads `has`, `has_all` and `get` are defined in `godot/dictionary.odin` under the
same names and signatures, the generated `size` and `is_empty` read the entry count from the
storage, and the generated `find_key`, `keys` and `values` walk its entries. They read the `HashMap<Variant, Variant>` of the engine's `DictionaryPrivate` in place,
following `core/variant/dictionary.cpp` and `core/templates/hash_map.h` of Godot 4.7-stable.
`check_dict_layout`, run at load, proves where the map and the key and value types of a typed
Dictionary lie,
and where a StringName keeps its hash, on a Dictionary of ints, Strings, StringNames (the empty one
too), floats, bools and nil, an emptied one and one typed from int to float, then finds every key of the first
through the in-place lookup at the entry the engine lists it at. When any of it fails, the
extension logs an engine error and stops at load.

The lookup is the engine's: the key's hash (`Variant::recursive_hash`, with 0 made 1) picks a
first slot, `hash % capacity` taken by the engine's division-free `fastmod`, and the probe walks
on until an empty slot, or one whose entry lies nearer its own first slot than the probe has come.
Only keys of the types whose hash it computes in place are looked up so: nil, bool, int, float
(with -0 hashed as 0 and every NaN as one), String (djb2 to its first NUL), StringName, RID and
Object, which hashes by the hash_one_uint64 of the Object pointer its Variant holds, even once the
Object is freed. Keys of any other type go to the engine, as does a key whose type differs from a
typed Dictionary's, which the engine converts or rejects with its error. Two Object keys compare
as the engine's `OP_EQUAL` compares them (`object_same`): equal for the same ObjectID, or when
neither is a live Object, being null or freed, so a freed key never equals a live one at the same
address. In a Dictionary whose keys are typed to OBJECT the key is first checked as
`ContainerTypeValidate` checks it (`dict_object_fits`): null passes, and a live Object of an
engine class passes when it is of the typed class (`object_fits`). A freed Object, one of another
class, and keys typed to a script or an extension class go to the engine, which checks them and
prints its error. Keys compare as the engine's
`StringLikeVariantComparator` compares them: of the same type by `hash_compare`, so NaN equals NaN
and -0 equals 0, and a String and a StringName of the same text equal. `get` copies the value or
`default`, as `Array.get` copies an element.

`find_key`, `keys` and `values` follow the entries in insertion order, as the engine's iterator
does. `find_key` returns a copy of the first key whose value equals the one sought under
`Variant::hash_compare`, the engine's `==`: of the same type only, so a String never equals a
StringName, with NaN equal to NaN and -0 to 0. It compares values of the types `Array.find` compares
in place and calls the engine for any other, and for a value whose type differs from a typed
Dictionary's, which the engine converts or rejects. `keys` and `values` make a new Array, size it
through the engine, then copy each key or value into its storage, which no other Array shares yet;
of a typed Dictionary they call the engine, which types the Array.

The generated `set` and `get_or_add` use the same lookup when the key is already in the
Dictionary. `set` then stores a copy of the value over the old one and returns true, as
`Array.set` stores an element: only over a value that holds nothing counted or allocated, only a
value of a type copied in place (a String or StringName takes a reference), and in a Dictionary
with typed values only a value of that type; over any other value it copies the new one and
releases the old. `get_or_add` then returns a copy of the value.

A key not yet there is added in house as the engine's `HashMap::insert` adds it. The first add
allocates zeroed hashes and then the elements at the starting capacity. On a release engine,
where `Memory::alloc_static` is a bare `malloc` and `Memory::free_static` a bare `free`, every table
and element comes straight from libc's `malloc` and goes back to its `free`. A debug or editor
engine pads each block with its size and adds it to the static memory usage, a count no API lets an
extension add to, so there they come from `mem_alloc2` and go back through `mem_free2`. A Dictionary past three quarters full grows to the next
prime, refiling every slot in order and freeing the old tables. The new element is allocated,
holds copies of the key and value, is linked at the end of the insertion order, and is filed by
Robin Hood probing, taking the slot of any element nearer its home slot. `erase` finds the
element's slot by hash and element, shifts the elements after it back, unlinks it and frees its
value, then its key. `clear` frees every element from the last, zeroes the hashes and keeps the
tables, as the engine does.

The engine is called for what only it can do, or must report: a read-only Dictionary, where it
prints its error and `get_or_add` returns from its scratch Variant; a key or value whose type
differs from a typed Dictionary's, which it converts or rejects, and an Object key or value it
checks, typed to a script or an extension class, freed or of another class; a Dictionary at its largest capacity, where it prints its error; an allocation
that fails; and a key of a type the in-house hash does not cover.

`duplicate` and `duplicate_deep` build the copy in house as `Dictionary::recursive_duplicate`
does. A new DictionaryPrivate is allocated as `memnew` allocates one, from libc on a release
engine and `mem_alloc2` otherwise: a reference count of 1, an empty table at the starting
capacity, and the key and value types copied from the source, with a reference taken on each
class name. Its capacity is reserved for the source's size as `HashMap::reserve` reserves it, and
each entry is added in insertion order with copies of its key and value, the same add `set` makes.
A deep copy of a key or value of a kind that needs no copy of its own (nil, bool, int, float, the
vectors, String and StringName) is that same copy. `merged` is that copy with the other Dictionary
merged in. `merge` takes each entry of the other Dictionary in its insertion order and, when
overwriting or when the key is not there yet, stores it as `set` stores it; merging a Dictionary
into itself changes nothing. The engine makes the copy when the keys or values are typed to a
script, whose reference it counts, for a key of a type the in-house hash does not cover, and in a
deep copy for any Array, Dictionary, packed array or Object, which it copies itself, and on a
failed allocation. `merge` hands an entry to the engine where `set` would, and on a read-only
Dictionary, where it prints its error. The engine then merges from the first entry again, which
leaves the entries already merged as they are. `dict_private_known` holds the copy until the
layout checks prove a new Dictionary and typed ones are laid out as the copy fills them, and in a
debug build that the engine pads each one with its 128-byte size.

`assign` takes the engine's direct path when the key and value types each match the source's or
are untyped: the Dictionary is cleared, its table grown to the source's capacity when that is
larger, as `HashMap::operator=` reserves it, and each source entry added in insertion order as
`set` adds it; assigning a Dictionary its own storage changes nothing. `sort` runs the engine's
`SortList` merge sort over the insertion-order list in house: the sorted prefix is found first,
the rest is split and merged as `SortList` splits and merges it, taking the second list's head only
when it is less, and the result merged with the prefix, so equal keys keep their order. It sorts
keys all of one type, ints, floats compared with `<` (so a NaN is never less) or Strings with no
character 0. `recursive_equal` answers true for the same storage and false for another size, then
finds each key in the other Dictionary and compares the values as
`Variant::hash_compare` does without semantic comparison: values of two types are never equal, a
float compares by `==`, so NaN equals nothing and -0 equals 0, and the vector kinds by `is_same`,
under which NaN equals NaN. It walks both insertion orders side by side. When the element after
the last one found in the other Dictionary has an equal key, the probe would find that element,
because keys are unique, so the key is neither hashed nor probed. Otherwise the same probe `has`
uses finds it. Where the key or value types differ and each is NIL, the source's, a builtin
other than Object, or OBJECT where `object_take` lets the side be taken whole or checked, `assign`
converts in house (`dict_assign_converted`). The engine builds a new HashMap of
the smallest capacity whose prime holds the source's size and puts it in the Dictionary; the
replacement skips that map. It checks every key and value first (`dict_converts`), clears the
Dictionary, and sets its capacity as the engine's map would leave it. On 4.8, which moves the map
in, the slot arrays are freed and the capacity is the new map's. On 4.7, which copies it, the
capacity is raised to it or to the minimum. Then each key and value is converted as the typed
constructor converts it and inserted (`dict_insert_converted`). Keys that convert to the same key
keep the first one's place and take the last one's value. When no key converts (keys typed
OBJECT, or typed as the source's), each key is unlike every other, so each is added with no
probe, filed by the probe's hash. The engine is
called for `assign` when the types differ in other ways, which converts or checks a script, for a key or value it converts or
rejects, and on a read-only Dictionary, which the engine's `assign` changes anyway; for
`sort` of keys of other or mixed types and of a read-only Dictionary, where it prints its error;
and for `recursive_equal` past `MAX_RECURSION` (100), where it prints its error, for a key of a
type the probe does not cover, and for values of kinds it compares itself, such as nested Arrays,
Dictionaries, packed arrays and Objects. An `assign` the engine finishes starts again from its
clear.

`hash` runs the engine's `Dictionary::recursive_hash` in house: murmur3 of the DICTIONARY type,
then of each key's hash and each value's in insertion order, then its final mix. Keys and values
are hashed as `Array.hash` hashes its elements, a nested Dictionary by the same steps, and an int
without the jump over the types, the common case. `get_typed_key_class_name` and
`get_typed_value_class_name` answer a reference to the class name the Dictionary keeps for its
keys or values, and `get_typed_key_script` and `get_typed_value_script` the Object Variant with no
object that the engine makes when they have no script. `make_read_only` stores a zeroed Variant
from `static_alloc` where the engine's `memnew` puts it, and does nothing to a Dictionary already
read-only. The engine is called for what only it can do: `hash` of a key or value of another type,
which runs that type's own hash, or of nesting past `MAX_RECURSION` (100), where it prints its
error; the script getters of keys or values typed to a script, whose reference it counts; and
`make_read_only` when the allocation fails. Each waits for the layout checks that prove where it
reads: `dict_layout_known`, and `name_layout_known` for the class names.

The Dictionary default and copy constructors and the destructor run in house once
`check_dict_layout` proves the DictionaryPrivate layout (`dict_private_known`). `dict_untyped`
builds what `Dictionary()` in core/variant/dictionary.cpp of 4.7-stable builds: a zeroed
DictionaryPrivate from `static_alloc` with a count of one, the HashMap's starting capacity index
and the `where` pointers of both ContainerTypeValidates, read from an engine Dictionary when the
layout is checked. `dict_ref` adds a reference as `Dictionary::_ref` does. `dict_stored_destroy`
takes one away as `_unref` does and, on the last, destroys the members in the order
`~DictionaryPrivate` does: the value class name, the key class name, then the elements from the
tail, then the elements and hashes arrays and the DictionaryPrivate. A Dictionary with a read-only
proxy, a typed fallback or a script for its keys or values goes to the engine's destructor, which
deletes them and releases the script reference. `load_lifetimes` points the Dictionary entries of
the `make_empty`, `copy_from` and `destroy` tables at the same procedures (`dict_lifetimes`),
keeping the engine's for those fallbacks.

The typed Dictionary constructor runs in house for builtin or OBJECT key and value types with no
scripts (`dict_typed`). It builds what Dictionary(const Dictionary &, uint32_t, const
StringName &, const Variant &, uint32_t, const StringName &, const Variant &) builds: a new
DictionaryPrivate typed as `Dictionary::set_typed` types it, its `where`s the engine's
"TypedDictionary.Key" and "TypedDictionary.Value" (read in `check_dict_layout`, and set even for
NIL), then `Dictionary::assign` of the base. Where each of the key and value types is NIL or the
base's, assign copies the HashMap whole (`dict_stored_assign`). Elsewhere it converts each key
and value, and that runs in house where every one is already of the type or is one of the pairs
the typed Array constructor converts (`dict_converts`): bool, int and float to each other, and
the integer and float forms of Vector2, Vector3, Vector4 and Rect2. Keys or values typed to OBJECT
are taken whole or checked as the typed Array constructor takes and checks them (`object_take`,
`object_fits`), each side on its own. The new Dictionary takes each class name with one more
reference, and the base is assigned to it as `assign` does (`dict_stored_assign`), converting in
place of the engine's HashMap. Keys that convert to the same key, such as 1, 1.0 and true to int,
keep the first one's place and the last one's value, as HashMap::insert overwrites. The engine is
called for a script, for a class name on another type, for keys or values it converts in other
ways, checks or rejects, for a key type the in-house probe does not hash,
and for a copy `dict_stored_assign` leaves to it.

Checked against Godot 4.7-stable by `_check_replaced_dict`, which compares every read from GDScript
and from `Bag.replaced_dict` on empty, emptied, typed and mixed Dictionaries, one of 300 ints
thinned by erasing, keys of every type with NaN, -0, the empty String and StringName, a String
holding a control character, Object keys (RefCounted, RegEx, AStar2D, the Bag extension class,
two freed Objects and a live Object made after them, which can take a freed one's address) in
untyped Dictionaries and in ones typed to RefCounted, RegEx, Object and Bag keys with RefCounted,
Object and Bag values, and pairs of ints, floats, Strings and StringNames whose hashes are
equal, Dictionaries holding values of every type twice over, -0, NaN and a StringName among their
values, and ones with typed values; and on 300 seeded random sets of three Dictionaries.
`_check_replaced_dict_store` compares what `set` and `get_or_add` from `Bag.replaced_dict_store`
return, and the Dictionary they leave, with the engine's: values of thirteen types at every key in
turn of a copy of each of those Dictionaries, on a read-only one, and on 300 seeded random ones.
`_check_replaced_dict_ops` runs sequences of `set`, `get_or_add`, `erase` and `clear` through
`Bag.replaced_dict_ops` and through the engine, comparing every result, the Dictionary left and
that the engine's `has` still finds each key, then erases a seeded shuffle of the keys through the
engine in two halves and compares again. It fills Dictionaries of ints, Strings and StringNames
across every growth step up to 2000 keys, grows, empties, refills and clears at 5, 40 and 300 keys,
runs every key of those Dictionaries, one typed to RefCounted values and a read-only one, and 300
seeded random sequences.
`_check_replaced_dict_copies` runs `duplicate`, deep `duplicate`, `duplicate_deep`, `merged` and
`merge` through `Bag.replaced_dict_copies` and through the engine on each of those Dictionaries, one
typed to a script, one with nested Arrays, Dictionaries, a packed array and an Object, one of 300
keys and a read-only one, each merged with every other and with itself, with and without
overwrite. It compares every copy and the merged Dictionary with the engine's, their key and value
types, that a shallow copy shares nested containers where the engine's does, and, through the
erasing of `_check_replaced_dict_ops`, that each is filed where the engine's probe finds its keys.
`_check_replaced_dict_rest` runs `recursive_equal`, `sort` and `assign` through
`Bag.replaced_dict_rest` and through the engine on each pair of those Dictionaries and of ones of
200 shuffled, ascending and reversed ints, of float keys with NaN, -0 and the infinities, of
Strings differing in case, of mixed key types, of values -0, NaN and a String or StringName in two
key orders, of String keys against StringName keys, of one key moved from the front to the end,
of one value changed, and typed ones, each with itself and its duplicate, and on 200
seeded random Dictionaries against a copy in another order. It compares the answer, the keys
sorted and assigned, and, through the erasing of `_check_replaced_dict_ops`, that the sorted and
assigned Dictionaries are filed where the engine's probe finds their keys.
`_check_replaced_dict_typed` also assigns each of its bases to an empty Dictionary of each of its
pairs of types, to one that held 40 ints before, whose capacity 4.7 keeps and 4.8 drops, and to a
read-only one, comparing them as `_dicts_alike` does and the base left.
`_check_replaced_dict_traits` runs `hash`, the four typed getters and `make_read_only` through
`Bag.replaced_dict_traits` and through the engine on all those Dictionaries, on ones typed to
RefCounted, to a script for keys and for values, and to Node and RID, on one holding a String with
character 0, bools, a RID, NaN and -0, on Dictionaries and mixed Dictionaries and Arrays nested 1,
2, 99, 100, 101 and 102 deep, on a read-only one and on 300 seeded random ones holding random
Arrays, comparing every answer and the read-only state left.
`Bag.dict_copies_counted` reads a Dictionary's reference count around the generated copy
constructor and destructor and the `copy_from` and `destroy` tables, and checks that the last
destroy of each of four deep duplicates, some made read-only, gives up its references on the key
and value class names. test.gd runs it on empty, mixed, typed, RefCounted-typed, script-typed and
read-only Dictionaries and checks that a held RefCounted's count comes back to what it was.
`Bag.replaced_dict_new` makes an empty Dictionary by the generated default constructor and by the
`make_empty` table, and test.gd compares the bytes with the engine's `Dictionary()`, checks it is
untyped and writable, sets 40 keys in both and compares again.
`Bag.replaced_dict_typed` runs the generated typed constructor, and test.gd compares it with the
engine's typed `Dictionary` constructor on empty, untyped, typed, object-holding and script-typed
bases, typed to NIL, to the base's own types, to OBJECT with a class name and with a script, and
to types it converts to: bools, ints and floats among each other with NaN, the infinities and
floats out of the int range, keys that convert to the same key, typed bases of floats, and
vectors and Rect2s. The OBJECT cases take RefCounted, Resources, Images, null, a freed Object and
the Bag extension class as keys or values, from untyped bases and bases typed to Resource and to
OBJECT with no class name, into RefCounted, Resource, Image, Object, Bag and no class name, a
side at a time and both. It also checks bases the engine converts or rejects: Strings, null keys
and values, Objects, ints to Color and ints to StringName. It checks that the two hold the same keys
in the same order, each key and value of the same type and text, in HashMaps of the same
capacity (`Bag.storage_capacity`), typed alike and writable, that erasing a key from both leaves
them alike and the base as it was, and that a held RefCounted's count comes back to what it was.

| Method | Engine call | Replacement |
|---|---|---|
| `Dictionary.size` | 2.27 ns | 0.92 ns |
| `Dictionary.has` on ints | 13.7 ns | 7.0 ns |
| `Dictionary.get` on ints | 17.8 ns | 8.2 ns |
| `Dictionary.has` on Strings | 15.7 ns | 7.3 ns |
| `Dictionary.has` on RefCounted keys typed to RefCounted | 30.9 ns | 8.3 ns |
| `Dictionary.find_key` on ints | 63 ns | 30 ns |
| `Dictionary.set` on ints | 16.1 ns | 8.2 ns |
| `Dictionary.get_or_add` on ints | 17.2 ns | 6.5 ns |
| `Dictionary.set` of 64 new ints, then `clear` | 2239 ns | 1900 ns |
| `Dictionary.erase` on ints, then `set` back | 47.5 ns | 42.8 ns |
| `Dictionary.duplicate` of 64 ints | 1958 ns | 1351 ns |
| `Dictionary.merge` of 16 Strings present | 413 ns | 133 ns |
| `Dictionary.assign` of 64 ints | 1669 ns | 1380 ns |
| `Dictionary.assign` of 16 ints into a `Dictionary[float, float]` | 841 ns | 336 ns |
| `Dictionary.assign` of 16 RefCounted into a `Dictionary[RefCounted, RefCounted]` | 1827 ns | 528 ns |
| `Dictionary.sort` of 64 ints, one out of place | 398 ns | 150 ns |
| `Dictionary.recursive_equal` of 64 ints | 484 ns | 161 ns |
| `Dictionary.keys` of 64 ints | 347 ns | 161 ns |
| `Dictionary.values` of 64 ints | 327 ns | 161 ns |
| `Dictionary.hash` of 64 ints | 239 ns | 200 ns |
| `Dictionary.get_typed_key_class_name`, destroyed | 8.0 ns | 2.5 ns |
| `Dictionary.make_read_only` of a new Dictionary, destroyed | 21.8 ns | 21.6 ns |
| Dictionary copy constructor and destructor | 7.8 ns | 2.6 ns |
| Dictionary default constructor and destructor | 12.8 ns | 11.3 ns |
| Dictionary default constructor, 16 int sets and destructor | 311 ns | 329 ns |
| Typed Dictionary constructor of 16 ints to int keys and values, and destructor | 898 ns | 317 ns |
| Typed Dictionary constructor of 16 ints to float keys and values, and destructor | 1056 ns | 355 ns |

Timings are from `bench/build.sh`: `has`, `get`, `set` and `get_or_add` of 40 in a Dictionary
mapping the ints 0 to 63 to three times themselves, `find_key` of 120 in it, `keys` and `values` of
it, and `has` of "12" in one of the Strings "0" to "15". The add row sets 64 new ints into an
empty Dictionary and clears it. The RefCounted row asks `has` of the 13th of 16 RefCounted keys
in a `Dictionary[RefCounted, int]`, checking the key's class and probing; on 4.8 it takes 18.9 ns
against 8.3 ns. The erase row erases 40 and sets it back; the add and erase rows are mostly the
allocation and freeing of each element.
`hash` runs on 64 int keys `i * 37 % 101` mapped to i. Its two murmur3 steps per entry wait on
each other as `Array.hash`'s do, under the same `HASH_TUNING` and with the same `murmur_c1`
multiplier, which took it from 233 ns to 200 ns; without the tuning the replacement took 270 ns. The class row reads a Dictionary with keys typed to RefCounted, and
`make_read_only` includes making and destroying the Dictionary. On a 4.8 source build the rows take
261 ns against 201 ns, 8.3 ns against 2.4 ns and 20.1 ns against 20.1 ns; the add row 1821 ns
against 1828 ns and the erase row 37.2 ns against 37.4 ns. Adding and erasing reuse the hash and
slot the lookup found; hashing the key again cost the erase row 5.6 ns there. On a 4.8 release build, where the
elements come from libc, the add row takes 1948 ns against 1640 ns and the erase row 38.1 ns
against 34.9 ns. The duplicate row copies that Dictionary of 64 ints, and the merge row merges the
Dictionary of 16 Strings into it, overwriting the values each round. On a 4.8 source build they
take 1869 ns against 1347 ns and 228 ns against 133 ns, and on a 4.8 release build 2009 ns against
1274 ns and 225 ns against 133 ns.
The assign row assigns that Dictionary of 64 ints to its duplicate, the sort row erases 40 and sets
it back last through the in-house `erase` and `set` before each sort, and the equal row compares
that Dictionary with its duplicate, whose keys are in the same order, so no key is probed; probing
each one took 459 ns. On a 4.8 source build they take
1536 ns against 1416 ns, 516 ns against 148 ns and 446 ns against 161 ns, and on a 4.8 release
build 1592 ns against 1217 ns, 455 ns against 147 ns and 450 ns against 161 ns.
The copy row copies a Dictionary of 16 ints and destroys the copy, the default row makes an empty
Dictionary and destroys it, and the next sets the ints 0 to 15 into it through the engine first.
On a 4.8 source build they take 7.1 ns against 2.6 ns, 13.0 ns against 11.1 ns and 320 ns against
333 ns. The 16 sets row is slower because a debug engine frees each element through the
`mem_free2` call, about 1 ns a block more than the engine's inlined free; a release build frees
them through libc. The typed rows type an untyped Dictionary of 16 ints to int keys and values,
which takes each as it is, and to float, which converts each, and destroy the result; the engine
builds its keys and values in two Vectors first and inserts them from there. On 4.8 they take
512 ns against 323 ns and 739 ns against 362 ns.
The typed assign row assigns that untyped Dictionary of 16 ints to a `Dictionary[float, float]`,
converting each key and value. On 4.8 it takes 696 ns against 353 ns. Building the map first and
copying it in, as the 4.7 engine does, took 592 ns on 4.7.
The RefCounted row assigns an untyped Dictionary of 16 RefCounted, each its own key and value, to
a `Dictionary[RefCounted, RefCounted]`, checking each and adding each key with no probe. On 4.8 it
takes 1231 ns against 538 ns. Before the in-house probe took Object keys, probing each one sent
the whole assign back to the engine after the checks, at 2138 ns on 4.7.

## StringName

The generated StringName reads `length`, `is_empty`, `hash`, `find`, `findn`, `rfind`, `rfindn`,
`contains`, `containsn`, `count`, `countn`, `begins_with`, `ends_with`, `casecmp_to`,
`nocasecmp_to`, `replace`, `replacen` and `split` read the interned name in place. A StringName
points at the engine's shared `StringName::_Data`, which keeps the name String at byte 8 and the
hash after it, and is nil for the empty name. The engine binds every one of these but `hash` by
converting the StringName to that String and calling the String method, so each passes the String
it keeps to the String proc of the same name above; the empty name reads as the empty String.
`hash` returns the stored hash, and for the empty name the hash of the empty String, as
`StringName::hash` does. `check_dict_layout` proves both offsets at load; when it fails, the extension logs an engine error and stops at load.

Checked against Godot 4.7-stable by `_check_replaced_ops` and `_check_replaced_strs`, which repeat
each case through `Bag.replaced_name_ops` and `Bag.replaced_name_strs` on the StringName of the
same text, against the engine's StringName methods called from GDScript.

| Method | Engine call | Replacement |
|---|---|---|
| `StringName.length` | 5.43 ns | 0.46 ns |
| `StringName.hash` | 2.40 ns | 0.92 ns |
| `StringName.find` | 73 ns | 10.0 ns |

Timings are from `bench/build.sh`: `length` and `hash` of "player_jump", and `find` of a cached
"lazy" in the 43-character sentence as a StringName.

## String and StringName number reads

The generated `to_int`, `to_float`, `is_valid_int` and `is_valid_float` of String and StringName
read the text in place and parse it with `runes_to_int`, `runes_to_float`, `runes_is_valid_int` and
`runes_is_valid_float` in `godot/access.odin`, which follow the engine's parsers to the same value
and bits. Where the engine prints, `to_int` on a value past the 64-bit range and `to_float` on an
exponent past 511, the read calls the engine instead, so the print is kept; the value is the same
either way. The String reads are gated on `string_layout_known` and the StringName reads on
`dict_layout_known`; when the layout check fails, the extension logs an engine error and stops at
load.

Checked against Godot 4.7-stable by `_check_replaced_numbers`, which runs every case of the
`to_int` and `to_float` checks plus signs, exponents, periods and spacing edge cases through
`Bag.replaced_numbers` on both the String and the StringName of the text, against the engine's
methods called from GDScript, comparing `to_float` by its bits.

| Method | Engine call | Replacement |
|---|---|---|
| `String.to_int` | 7.65 ns | 3.22 ns |
| `String.to_float` | 10.1 ns | 7.57 ns |
| `String.is_valid_float` | 7.79 ns | 6.29 ns |

Timings are from `bench/build.sh` on a cached String: `to_int` of "-12345", the others of
"-123.456e-2".

## Scalar reads

More generated methods answer from storage a load-time check already proved, with the engine call
kept as the fallback when the check fails and wherever the engine prints an error:

- `PackedByteArray.decode_u8`, `decode_s8`, `decode_u16`, `decode_s16`, `decode_u32`, `decode_s32`,
  `decode_u64`, `decode_s64`, `decode_half`, `decode_float` and `decode_double` load the value at
  the offset (`packed_decode` in `godot/packed.odin`). An offset out of range goes to the engine.
  `half_to_float` gives the bits of the engine's `Math::half_to_float` for all 65,536 halves.
- `PackedByteArray.encode_u8`, `encode_s8`, `encode_u16`, `encode_s16`, `encode_u32`, `encode_s32`,
  `encode_u64`, `encode_s64`, `encode_half`, `encode_float` and `encode_double` store the value at
  the offset (`packed_encode` in `godot/packed.odin`) when the offset is in range and the array's
  reference count is 1, copying shared storage first as `set` does. The engine is called for an
  offset out of range, where it prints. `float_to_half` gives the bits of the
  engine's `Math::make_half_float`.
- `PackedByteArray.decode_var`, `decode_var_size` and `has_encoded_var` read a value of type nil,
  bool, int, float, a math type, Color or RID in place (`packed_decode_var` in
  `godot/packed.odin`), and `encode_var` writes one under the same two conditions as the encodes
  (`packed_encode_var`). The header's 64-bit flag gives f64 components, narrowed to f32 on decode,
  for int, float and the real math types; the int vectors, Color and RID ignore it, as the engine
  does. An encoded int carries the flag outside the 32-bit range, a float when f32 cannot hold it
  exactly. A value that does not fit returns -1 with no write, as the engine's. Every other type,
  a negative offset and a payload past the end go to the engine. A decoded type
  that fits in the Variant's 16 bytes is written in place; `check_borrow_layout` proves where each
  such type keeps its words.
- `PackedByteArray.to_int32_array`, `to_int64_array`, `to_float32_array`, `to_float64_array`,
  `to_vector2_array`, `to_vector3_array`, `to_vector4_array` and `to_color_array`, and every numeric
  and vector packed array's `to_byte_array`, copy the bytes into storage `packed_storage` makes
  (`packed_recast` in `godot/packed.odin`). The engine is called where it prints an error: a byte
  count that is no multiple of the element size. `PackedStringArray.to_byte_array` writes the UTF-8
  of each String followed by a 0 byte into one allocation (`strings_utf8_buffered` in
  `godot/access.odin`), where the engine grows the array once a String; the engine is called for a
  character above 0x1FFFFF, as `to_utf8_buffer` is.
- `PackedByteArray.bswap16`, `bswap32` and `bswap64` reverse the bytes of each value in place
  (`packed_bswap` in `godot/packed.odin`) under the same two conditions, and do nothing for an
  empty array or a count of zero, as the engine does. The engine is called for an offset or a
  count out of range.
- String and StringName `unicode_at`, `is_absolute_path`, `is_relative_path`,
  `is_valid_ascii_identifier`, `is_valid_identifier`, `is_valid_hex_number`, `is_valid_filename`,
  `hex_to_int` and `bin_to_int`, and `String.hash`, read the text in place (`godot/access.odin`).
  So do `is_valid_html_color` and `is_valid_ip_address`: `runes_is_ipv6` follows the engine's
  `IPAddress::_parse_ipv6` line by line, without the address it fills.
  The engine is called for `unicode_at` out of range, and for `hex_to_int` and `bin_to_int` where
  it prints: a hexadecimal character that is no digit, and a value past the 64-bit range.
- `Array.is_typed`, `get_typed_builtin` and `is_read_only`, and `Dictionary.is_typed`,
  `is_typed_key`, `is_typed_value`, `get_typed_key_builtin`, `get_typed_value_builtin` and
  `is_read_only`, read the element types and the read-only pointer. `check_array_layout` and
  `check_dict_layout` prove the read-only pointer on a container made read-only.
- `Array.is_same_typed`, and `Dictionary.is_same_typed`, `is_same_typed_key` and
  `is_same_typed_value`, compare the Variant type, the class name and the script of the two
  containers, as the engine's `ContainerType` does. The layout checks prove where the class name
  and the script lie on containers typed to a class and to a `ScriptExtension`, the one Script
  class registered when the checks run; on an engine without that class only these four methods
  go back to the engine. The other container is read from its by-value argument,
  never through its address (see below).
- `Callable.is_null`, `is_custom`, `is_standard` and `get_object_id`, and `Signal.is_null` and
  `get_object_id`, read the two words of the value: a name, then an object id or, on a Callable
  with no name, a custom callable (`godot/callable.odin`). `check_callable_layout` proves both
  layouts on null values, on ones naming a member of an object, and on a custom Callable.
  `get_object_id` of a custom Callable goes to the engine, which asks the custom callable.
- `Callable.get_method` and `Signal.get_name` hand back one more reference on the stored name.
  `Callable.get_bound_arguments_count` and `get_unbound_arguments_count` are 0 on any Callable
  that is not custom, since only a custom Callable binds or unbinds. `Callable.hash` is the
  engine's `hash_fmix32(hash_murmur3_one_64(object id, method hash))`, the method's hash being the
  one its StringName stores (5381 for none). `check_callable_layout` also proves the hash against
  the engine's on a null Callable, a standard one, and one whose object id has its high word set.
  On a custom Callable all four go to the engine, which asks the custom callable. The hash ties
  the engine call: LLVM turns each rotate of the murmur rounds into a second multiply, so the
  eight multiplies in a row cost about what the call does. Reading the multiplier from
  `murmur_c1`, as the Array and Dictionary loops do, keeps the rotate but adds a load to each
  call, which measured slower here (2.63 ns to 2.89 ns). It stays in house all the same, as one
  less trip through the engine.
- `Callable.create` of null or an Object is the standard Callable the engine's constructor makes:
  one more reference on the method name, then the object's instance id, 0 for null, read from
  the word at byte 8 of the Variant, where a Variant keeps an Object's id. `check_callable_layout`
  proves that word and both Callables against the engine's on a new Object.

The rest of Callable and Signal stays with the engine, each for a reason of its own:

- `Callable.callv`, `bindv` and `unbind`, and `Signal.connect`, `disconnect`, `is_connected`,
  `get_connections` and `has_connections`, call a method, make a custom callable, or read and
  write an object's table of connections. All three live inside the engine, and GDExtension
  reaches them only through these calls.
- `Callable.call`, `call_deferred`, `rpc`, `rpc_id` and `bind`, and `Signal.emit`, take their
  arguments as varargs and hand them to engine machinery: a method call, the message queue, the
  multiplayer API, a custom bound Callable and the object's connections. None of that is
  reachable from GDExtension except through these calls.
- `Callable.is_valid` and `get_argument_count` of a standard Callable ask the object whether it
  has the method and how many arguments that method takes. In our code that is a lookup of the
  object and then an Object method call, two engine calls where the builtin is one.
- `Callable.get_object` and `Signal.get_object` look the instance id up in the engine's ObjectDB.
  Our own lookup would be `object_get_instance_from_id`, an engine call in its place, so nothing
  is saved.
- `Callable.get_bound_arguments` of a Callable that is not custom is an empty Array, and an Array
  is made by the engine's constructor, the one call either path needs.
- `Callable.create` of anything but null or an Object makes a custom `VariantCallable`, and with
  an empty method name the engine prints its error.

`String.hash` is djb2 up to the first 0 character, as the engine's. `string_djb2` takes two
characters a step, which is the same sum with half the multiplies in a row; hashing a String key
of a Dictionary uses it too.

An opaque value (String, Array, Dictionary, a packed array, Variant and the like) is an array of
64-bit words to Odin, `struct #align(8) { _opaque: [N]u64 }` (`opaque_struct` in
tools/odin_bindgen.py). It was an array of bytes once, and a copy of one through a local or a phi
was then stored a byte at a time, so the next word-sized read of the copy waited on those stores,
about 1 ns. As words, a copy is a few word stores that the next read takes straight from the store
buffer: `Dictionary.get` went from 16.2 ns to 8.6 ns, `StringName.hash` from 1.13 ns to 0.37 ns,
`Array.duplicate` from 13.1 ns to 7.4 ns and the packed `duplicate` from 7.1 ns to 2.4 ns on the
4.8 release build. A read still has to match the stores it reads: a Variant built as three words
and then read as one 16-byte load of the two value words waits the same way, so `stored_write`
loads those words one at a time. It also stores the type as a whole word with its padding zeroed:
a later read of the element copies that word whole, and an 8-byte load over the 4-byte type store
waited too, so `Array.push_back` then `pop_back` went from 5.3 ns back to 4.1 ns. Every generated wrapper also copies an opaque argument as words
(`transmute([N]uintptr)`), from when the types were bytes: `Array.is_same_typed` forwarded to the
engine went from 2.84 ns to 1.90 ns on 4.8, against 1.71 ns for the bare call. With the layout
change LLVM stopped inlining some small accessors, so the packed `get` and `string_read` are forced
inline with their engine path out of line (`packed_slice_cold`, `string_read_cold`), which keeps
the inlined part small enough for its callers to inline in turn. For the same reason `method_bind`,
`builtin_method` and `utility_function` are never inlined: inlined into a generated wrapper, they
made it too big to inline, and `PhysicsServer3D.body_get_state` of a transform went from 24.8 ns to
31 ns a body until they were kept out of line.

Checked against Godot 4.7-stable and 4.8 by `_check_replaced_scalars`, `_check_replaced_decodes`
(every offset from one before the first byte to one past the last, and every 16-bit pattern),
`_check_replaced_encodes` (shared and unshared storage at every offset from one before the first
byte to one past the last, the limits of every integer width, every half float, floats a half cannot
hold and NaNs), `_check_replaced_bswaps` (shared and unshared storage at every offset with counts of
all, none, some and too many), `_check_replaced_var_decodes` (random payloads of every type with
and without the 64-bit flag, cut short around each size, and the encodings of edge values, at
offsets from one before the start to the end), `_check_replaced_var_encodes` (edge values of every
type, NaN and infinities among them, at every offset of shared and unshared storage, and an empty
array), `_check_replaced_recasts` (random bytes of every count from 0 to 72),
`_check_replaced_byte_arrays` (empty arrays and arrays of one to three elements with NaNs, and
String arrays with empty Strings, multibyte characters and a lone surrogate), `_check_replaced_container_flags`, `_check_replaced_validity` (fixed
colours and addresses, then 12,000 texts made from them by one to three edits) and
`_check_replaced_same_typed` (every pair of containers untyped and typed to builtin types, classes
and scripts) and `_check_replaced_callables` (null, standard and custom Callables, and Signals, of
live and freed objects, down to their hashes, bound counts and names, and `Callable.create` of
null, live, freed and counted Objects and of values of other types), each against the engine's methods called from GDScript.

| Method | Engine call | Replacement |
|---|---|---|
| `PackedByteArray.decode_u32` | 2.64 ns | 1.12 ns |
| `PackedByteArray.decode_half` | 1.88 ns | 0.94 ns |
| `PackedByteArray.encode_u32` | 3.02 ns | 1.36 ns |
| `PackedByteArray.encode_half` | 3.24 ns | 1.14 ns |
| `PackedByteArray.bswap32` | 2.84 ns | 1.85 ns |
| `PackedByteArray.decode_var`, a Vector3 | 14.35 ns | 8.52 ns |
| `PackedByteArray.encode_var`, a Vector3 | 10.79 ns | 5.20 ns |
| `PackedByteArray.to_float32_array`, 64 bytes | 16.6 ns | 15.8 ns |
| `PackedVector3Array.to_byte_array`, 16 vectors | 17.8 ns | 16.3 ns |
| `PackedStringArray.to_byte_array`, 3 Strings | 149 ns | 31.7 ns |
| `PackedByteArray.bswap16`, 4096 bytes | 522 ns | 48.6 ns |
| `String.unicode_at` | 2.46 ns | 1.11 ns |
| `String.hex_to_int` | 9.37 ns | 6.71 ns |
| `String.hash` | 4.51 ns | 3.46 ns |
| `String.is_valid_filename` | 86.1 ns | 5.68 ns |
| `String.is_valid_html_color` | 8.40 ns | 3.16 ns |
| `String.is_valid_ip_address` | 23.9 ns | 20.7 ns |
| `Array.is_typed` | 2.21 ns | 1.29 ns |
| `Array.is_same_typed` | 2.24 ns | 0.72 ns |
| `Dictionary.is_same_typed` | 2.46 ns | 1.26 ns |
| `Callable.is_null` | 2.25 ns | 1.11 ns |
| `Callable.get_object_id` | 2.38 ns | 0.92 ns |
| `Signal.is_null` | 2.57 ns | 0.92 ns |
| `Callable.hash` | 2.60 ns | 2.58 ns |
| `Callable.get_method` | 8.66 ns | 2.44 ns |
| `Callable.get_bound_arguments_count` | 2.22 ns | 0.38 ns |
| `Signal.get_name` | 7.55 ns | 2.44 ns |
| `Callable.create` | 12.4 ns | 2.53 ns |

Timings are from `bench/build.sh` on 4.7-stable: the decodes and encodes at offset 4 of 16 bytes not
shared, `bswap32` of two values at offset 4 of the same, `decode_var` and `encode_var` of a Vector3 at
offset 0 of its own encoding, the reinterprets with the result freed each call, which allocating
and freeing dominate, `to_byte_array` of "alpha", "naïve" and "gamma ray", the String reads of "7fffABCD1234",
`is_valid_html_color` of "#7fffABCD", `is_valid_ip_address` of "2001:db8:85a3::8a2e:370:7334",
`is_typed` of an empty Array, `is_same_typed` of two empty Arrays and of two empty Dictionaries, the
Callable and Signal reads of ones naming a member of an Object, `Callable.create` of an Object with
the Callable destroyed each call. The 4.7-stable build swaps the 4096
bytes one value at a time; a 4.8 build from source swaps several to a pass and takes 49.2 ns against
51.8 ns.

## NodePath

The generated NodePath reads `is_empty`, `is_absolute`, `get_name_count`, `get_subname_count`,
`hash`, `get_name`, `get_subname`, `get_concatenated_names` and `get_concatenated_subnames` read the
path's `NodePath::Data` in place (`godot/node_path.odin`): its name and subname Vectors, its
`absolute` flag, and its hash and concatenated-name caches. The empty path has no data, and reads as
empty, relative, with no names and hash 0, as there. A returned name is copied in place by one more
reference on its interned data (see "StringName copies" below); the path holds its own reference,
so the count cannot reach 0 meanwhile. The engine is called instead where it prints an error, for an
index out of range or a name asked of the empty path, and where it fills a cache, for a hash or
concatenation not computed yet. `check_node_path_layout` proves every offset at load, and runs only
once `check_name_layout` has proven the copy; when either fails, the extension logs an engine error and stops at load.

Checked against Godot 4.7-stable by `_check_replaced_paths`, which runs each read through
`Bag.replaced_paths` on absolute, relative, subname-only, empty and non-ASCII paths, the caches read
both before and after they are filled, against the engine's NodePath methods called from GDScript
on a separate NodePath of the same text. `path_copies_counted` checks that each copy adds exactly one
reference.

| Method | Engine call | Replacement |
|---|---|---|
| `NodePath.get_name_count` | 2.23 ns | 0.93 ns |
| `NodePath.hash` | 2.76 ns | 1.22 ns |
| `NodePath.get_name` | 8.70 ns | 3.22 ns |

Timings are from `bench/build.sh` on "Body/Sprite:position", `hash` with its cache filled and
`get_name(1)` with the copy destroyed.

`slice` and `get_as_property_path` build their result's `NodePath::Data` in place
(`node_path_built`): 64 bytes from `static_alloc`, as `memnew` takes them, with a reference count of
1, fresh name and subname Vectors whose CowData each holds one more reference on its names, the
`absolute` flag, and empty caches, which the engine fills on first use. `slice` clamps its bounds
as 32-bit ints, as the engine does, and calls the engine when begin passes end, where it prints an
error. `get_as_property_path` returns the path itself, by one more reference, when it has no
names, and otherwise joins the names with "/" into one new StringName ahead of the subnames, as
the engine does. `check_node_path_layout` also builds a copy of its test path and checks that it
reads the same and prints the same text. `_check_replaced_path_slices` runs every bound from
two past each end, and bounds past 32 bits, on 17 paths, absolute, relative, subname-only, empty
and non-ASCII among them, and compares each result with the engine's by `==`, by every read and by
its text and hash; the same for each path's property path.

| Method | Engine call | Replacement |
|---|---|---|
| `NodePath.slice` | 60 ns | 32 ns |
| `NodePath.get_as_property_path`, 1 name | 47 ns | 22 ns |
| `NodePath.get_as_property_path`, 2 names | 109 ns | 60 ns |

Timed on Godot 4.7-stable, `slice(1, 4)` of "/root/Main/Sprite:position:x" and the property path
of "Sprite:position" and of "Main/Sprite:position".

## NodePath constructors

The generated `node_path_new_default`, `node_path_new_from_node_path` and `node_path_destroy` work in place
once `check_node_path_layout` has proven the layout (`godot/node_path.odin`), as NodePath's
constructors and destructor do in `core/string/node_path.cpp` of Godot 4.7-stable. The empty path
has no data. `node_path_ref` copies a path by one more reference on its `NodePath::Data`, whose
32-bit `SafeRefCount` sits at byte 0; as with StringName, the copy constructor's conditional
increment is a plain atomic add on a live path. `node_path_release` gives one reference up with an
atomic decrement and, when that was the last, frees the data as `memdelete` does: each name and
subname Vector gives up its CowData storage, which is freed with one reference given up on each of
its names when no other Vector shares it, both concatenation caches give up their names, and the
block goes back to `static_free`. The names themselves go through the StringName destructor, so a
last name reference still reaches the engine's name table.

`load_lifetimes` points the NODE_PATH entries of the `make_empty`, `copy_from` and `destroy` tables
at the same procedures. `check_node_path_layout` also proves that an engine copy and a
`node_path_ref` copy each add one reference and that `node_path_release` takes it away, and that
the last release of a path the engine parsed, and of one `node_path_built` made, gives up one
reference on its first name, its first subname and both filled caches.

Checked against Godot 4.7-stable by `Bag.path_copies_counted`, which reads the reference count
around the generated copy constructor and destructor, a Variant, an Array holding the path and the
copy `Array.get` returns, on the empty path, "/" alone, relative and absolute paths and names
repeated in one path, and then checks that destroying the last reference gives up one reference
for every place the data held each name.

| Method | Engine call | Replacement |
|---|---|---|
| NodePath copy constructor and destructor | 6.2 ns | 2.6 ns |

Timed on Godot 4.7-stable, a copy of "/root/Main/Sprite:position:x" made and destroyed.

`node_path_new_from_string` parses the text in place (`node_path_parsed`), as NodePath(String) of
Godot 4.7-stable does: the empty path for no text, absolute when the text starts with "/", the names
the pieces between "/" up to the first ":", empty pieces skipped, and the subnames the pieces
between ":" after it, one empty piece at the end allowed. It is the empty path again when that
leaves no names, no subnames and a relative path. Otherwise it counts the pieces, then writes new
`NodePath::Data` as `node_path_built` does, of reference count 1 with empty caches and each name
made straight into its Vector's storage. Each name comes from `name_from_chars`, the StringName
cache in front of the engine's constructor, which takes the piece's characters in place and makes a
String of them only when it asks the engine. The engine parses the text instead where it prints an
error, for an empty subname before the end, and where a NUL character in the text would split a
piece at the engine's terminator check. `check_node_path_layout` parses nine texts both ways and
checks that each gives the engine's names, subnames and `absolute` flag, name for name the same
interned data. `_check_parsed_paths` compares the generated constructor with the engine's called
from GDScript on 29 texts, twice each so the second parse finds its names in the cache: repeated
and empty pieces, subnames with no names, names past the cache's 64 characters, non-ASCII, and NUL
characters. Every other test that makes a NodePath from a String now goes through it too.

| Method | Engine call | Replacement |
|---|---|---|
| `NodePath(String)`, 3 names and 2 subnames | 216.6 ns | 93.7 ns |

Timed on Godot 4.7-stable, "/root/Main/Sprite:position:x" parsed and destroyed.

## StringName copies

`name_copy` in `godot/string_name.odin` copies a StringName as the engine's copy constructor does
(`core/string/string_name.cpp` of Godot 4.7-stable): one more reference on its interned
`StringName::_Data`, whose 32-bit `SafeRefCount` sits at byte 0, and no reference for the empty
name, which has no data. The constructor's increment is conditional, failing on a count of 0, but
a copy is made from a live StringName that holds its own reference, so the count is at least 1 and
the increment is a plain atomic add. The copies the bindings make use it: `hold_name`, the
StringName elements `array_get`, `array_front`, `array_back`, `dictionary_get`,
`dictionary_find_key`, `dictionary_keys` and `dictionary_values` return, and the names the NodePath
reads return. `check_name_layout`, run at load, proves that an engine copy and an in-place copy
each add one reference at byte 0 and each destroy takes it away, that a STRING_NAME Variant holds
its StringName at byte 8, and that the empty StringName has no data; when it fails, the extension logs an engine error and stops at load.

The generated `string_name_new_default`, `string_name_new_from_string_name` and `string_name_destroy` work
in place too once the layout is proven: the empty name, a `name_ref` copy, and `name_release`,
which gives a reference up with an atomic compare-and-swap while more than one remains. The last
reference goes to the engine's destructor, which takes the name out of the name table under the
table's lock, as does a count that 64 tries could not change.

`string_name_new_from_string` goes through `name_from_text`, a cache in front of the engine's
constructor. The engine's name table and its lock are static members of the engine binary that the
extension cannot reach, so the cache is the bindings' own: 256 slots in one table for every thread,
each holding a reference to a name and to the String it was made from, keyed by an FNV-1a hash of
the text. A hit is one more reference on the cached name. A miss asks the engine and puts the name
in its slot, and the name the slot held is given up after the cache's lock is let go. The lock is a
try-lock: a thread that finds it taken asks the engine and leaves the cache as it is, so no thread
waits. Texts longer than 64 characters go straight to the engine. A cached name stays in the
engine's table until its slot is taken; `name_cache_close`, at the scene level's deinit, gives up
every name the cache holds. One table, not one per thread, so a thread that ends leaves no
references behind.

The `make_empty`, `copy_from` and `destroy` tables in `godot/variant.odin`, which the bindings call
to make and drop the StringNames they hold, take the same procedures: `load_lifetimes` points the
STRING_NAME entries at them after `report_unproven` at load. The layout checks run on the engine's
entries before that, and the engine's destructor stays saved for the last reference.

Checked against Godot 4.7-stable by `Bag.name_copies_counted`, which reads the reference count
around each copy of the empty name, ASCII and non-ASCII names, and a name the engine already
holds: `name_copy`, the generated copy constructor and destructor, two `hold_name` writes, and the
Array and Dictionary reads above. `Bag.lifetimes` checks the generated constructors' values,
and that two names made from the same String, a cache miss then a hit (or the engine, for a text
past 64 characters), hold the engine's interned data.

| Method | Engine call | Replacement |
|---|---|---|
| StringName copy constructor | 7.1 ns | 2.4 ns |
| `Array.get` of a StringName | 12.7 ns | 5.3 ns |
| StringName from String | 16.0 ns | 8.4 ns |

Timings are from `bench/build.sh` on "player_jump", each copy destroyed: the copy alone, `get`
of the one element of an Array holding it, and a name made from a String of that text, which the
engine already holds, on Godot 4.7-stable.

## String copies

`string_copy` in `godot/access.odin` copies a String as the engine's copy constructor does
(`CowData::_ref` in `core/templates/cowdata.h` of Godot 4.7-stable): one more reference on its
copy-on-write storage, whose 64-bit `SafeNumeric` count sits 32 bytes before the characters, and no
reference for the empty String, which has no storage. As with StringName, the constructor's
conditional increment is a plain atomic add on a live String. The copies the bindings make use it:
the String elements `array_get`, `array_front`, `array_back`, `dictionary_get`,
`dictionary_find_key`, `dictionary_keys` and `dictionary_values` return, `packed_string_array_get`,
each element `packed_of_string` stores, and a `string_replace` or `string_replacen` that replaces
nothing. `check_string_layout`, run at load, also proves that an in-place copy adds one reference
and its destroy takes it away, that a STRING Variant holds its String at byte 8 with one reference
more, and that the empty String copies as empty; when it fails, the extension logs an engine error and stops at load.

The generated `string_new_default`, `string_new_from_string`, `string_new_from_string_name` and
`string_destroy` work in place too once the layout is proven: the empty String, a `string_ref`
copy, a copy of the name's text, and `string_release`. `string_new_from_node_path` writes the
path's text once into storage of its final size (`node_path_text` in `godot/node_path.odin`): "/"
for an absolute path, the names joined by "/", then ":" and the subnames joined by ":" when that
join is not empty, as `NodePath::operator String` of Godot 4.7-stable builds it from
`get_concatenated_names` and `get_concatenated_subnames`. The engine appends each piece and fills
both concatenation caches as it goes; here the caches stay as they were, and the engine fills them
on first use. It needs `node_path_layout_known` too, and `check_node_path_layout` compares its text
with the engine's on the paths it reads, the empty path among them.
`_check_replaced_path_texts` compares it with the engine's constructor called from GDScript on
25 paths, among them empty subnames, subnames with no names, "/" alone and non-ASCII names, and on
each one's property path and every slice of it, which `node_path_built` makes.

`load_lifetimes` points the STRING entries of the `make_empty`, `copy_from` and `destroy` tables at
the empty String, `string_ref` and `string_release` in the same way, so the Strings the bindings
make and drop through the tables need no engine call.

Checked against Godot 4.7-stable by `Bag.string_copies_counted`, which reads the reference count
around each copy of the empty String, short, long and non-ASCII Strings: `string_copy`, the
generated copy constructor and destructor, a
`string_replace` that replaces nothing, `packed_of_string`, `packed_string_array_get`, and the Array
and Dictionary reads above.

| Method | Engine call | Replacement |
|---|---|---|
| String copy constructor | 8.1 ns | 2.4 ns |
| `Array.get` of a String | 14.2 ns | 4.8 ns |
| `String(NodePath)` | 118.5 ns | 21.9 ns |

Timings are from `bench/build.sh` on "player_jump", each copy destroyed: the copy alone, and `get`
of the one element of an Array holding it. `String(NodePath)` is timed on
"/root/Main/Sprite:position:x", its String destroyed.

## String and StringName Variants

`variant` and `variant_into` in `godot/variant.odin` build a STRING or STRING_NAME Variant as the
engine's Variant constructor does (`core/variant/variant.cpp` of Godot 4.7-stable): the type tag in
the first 4 bytes and the String or StringName at byte 8, holding one more reference, taken by
`string_ref` or `name_ref`. An Odin `string` becomes a String whose only reference moves into the
Variant, where it was copied into the Variant and then destroyed. The generated vararg calls, such as
`emit_signal` and `call`, build their arguments this way. `check_string_layout` and
`check_name_layout`, run at load, also prove that a Variant built in place reads to the engine as
its own, the same type and data, and that the engine's destroy gives its reference back; when either
fails, the engine builds the Variant.

Checked against Godot 4.7-stable by `Bag.variants_counted`, which compares each Variant with the
engine's for the empty, short, long and non-ASCII texts as a String, a StringName and an Odin
string: the same type, data and hash, one reference more that the destroy takes away, and the only
reference for the String made from an Odin string.

| Variant from | Engine call | Replacement |
|---|---|---|
| StringName | 5.2 ns | 4.0 ns |
| String | 5.4 ns | 3.0 ns |
| Odin `string` | 23.0 ns | 19.2 ns |

Timings are from `bench/build.sh` on "player_jump", each Variant destroyed; the Odin `string` row
includes making the String.
