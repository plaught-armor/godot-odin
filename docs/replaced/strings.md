# String methods

Part of the [replaced builtin methods](../replaced.md) log, which holds the check and bench procedure.

| Method | Replacement | Checked against | Engine call | Replacement |
|---|---|---|---|---|
| `String.find` | `string_find` | Godot 4.7-stable | 73 ns | 8.9 ns |
| `String.rfind` | `string_rfind` | Godot 4.7-stable | 77 ns | 7.6 ns |
| `String.findn` | `string_findn` | Godot 4.7-stable | 682 ns | 14 ns |
| `String.rfindn` | `string_rfindn` | Godot 4.7-stable | 604 ns | 13 ns |
| `String.contains` | `string_contains` | Godot 4.7-stable | 74 ns | 9.0 ns |
| `String.containsn` | `string_containsn` | Godot 4.7-stable | 682 ns | 13 ns |
| `String.count` | `string_count` | Godot 4.7-stable | 82 ns | 13 ns |
| `String.countn` | `string_countn` | Godot 4.7-stable | 674 ns | 17 ns |
| `String.begins_with` | `string_begins_with` | Godot 4.7-stable | 4.3 ns | 2.6 ns |
| `String.ends_with` | `string_ends_with` | Godot 4.7-stable | 4.1 ns | 2.6 ns |
| `String.casecmp_to` | `string_casecmp_to` | Godot 4.7-stable | 17 ns | 7.5 ns |
| `String.nocasecmp_to` | `string_nocasecmp_to` | Godot 4.7-stable | 333 ns | 13 ns |
| `String.replace` | `string_replace` | Godot 4.7-stable | 111 ns | 35 ns |
| `String.replacen` | `string_replacen` | Godot 4.7-stable | 693 ns | 43 ns |
| `String.split` | `string_split` | Godot 4.7-stable | 238 ns | 129 ns |
| `String.get_slice_count` | `string_get_slice_count` | Godot 4.7-stable | 13 ns | 10.1 ns |
| `String.match` | `string_match` | Godot 4.7-stable | 33 ns | 25 ns |
| `String.matchn` | `string_matchn` | Godot 4.7-stable | 371 ns | 32 ns |
| `String.is_subsequence_of` | `string_is_subsequence_of` | Godot 4.7-stable | 12 ns | 8.4 ns |
| `String.is_subsequence_ofn` | `string_is_subsequence_ofn` | Godot 4.7-stable | 390 ns | 15 ns |
| `String.substr` | `string_substr` | Godot 4.7-stable | 18.8 ns | 10.8 ns |
| `String.left` | `string_left` | Godot 4.7-stable | 18.8 ns | 10.9 ns |
| `String.right` | `string_right` | Godot 4.7-stable | 18.6 ns | 10.6 ns |
| `String.to_upper` | `string_to_upper` | Godot 4.7-stable | 329 ns | 22 ns |
| `String.to_lower` | `string_to_lower` | Godot 4.7-stable | 377 ns | 26 ns |
| `String.get_slice` | `string_get_slice` | Godot 4.7-stable | 34 ns | 25 ns |
| `String.trim_prefix` | `string_trim_prefix` | Godot 4.7-stable | 25 ns | 13 ns |
| `String.trim_suffix` | `string_trim_suffix` | Godot 4.7-stable | 26 ns | 14 ns |
| `String.strip_edges` | `string_strip_edges` | Godot 4.7-stable | 22 ns | 13 ns |
| `String.lstrip` | `string_lstrip` | Godot 4.7-stable | 30 ns | 15 ns |
| `String.rstrip` | `string_rstrip` | Godot 4.7-stable | 30 ns | 15 ns |
| `String.capitalize` | `string_capitalize` | Godot 4.7-stable | 2377 ns | 89 ns |
| `String.to_camel_case` | `string_to_camel_case` | Godot 4.7-stable | 2350 ns | 85 ns |
| `String.to_pascal_case` | `string_to_pascal_case` | Godot 4.7-stable | 2375 ns | 94 ns |
| `String.to_snake_case` | `string_to_snake_case` | Godot 4.7-stable | 1386 ns | 85 ns |
| `String.to_kebab_case` | `string_to_kebab_case` | Godot 4.7-stable | 1386 ns | 74 ns |
| `String.get_extension` | `string_get_extension` | Godot 4.7-stable | 31 ns | 11 ns |
| `String.get_basename` | `string_get_basename` | Godot 4.7-stable | 33 ns | 11 ns |
| `String.get_file` | `string_get_file` | Godot 4.7-stable | 30 ns | 13 ns |
| `String.get_base_dir` | `string_get_base_dir` | Godot 4.7-stable | 85 ns | 18 ns |
| `String.naturalcasecmp_to` | `string_naturalcasecmp_to` | Godot 4.7-stable | 18 ns | 14 ns |
| `String.naturalnocasecmp_to` | `string_naturalnocasecmp_to` | Godot 4.7-stable | 682 ns | 14 ns |
| `String.filecasecmp_to` | `string_filecasecmp_to` | Godot 4.7-stable | 17 ns | 13 ns |
| `String.filenocasecmp_to` | `string_filenocasecmp_to` | Godot 4.7-stable | 656 ns | 13 ns |
| `String.path_join` | `string_path_join` | Godot 4.7-stable | 48 ns | 11 ns |
| `String.simplify_path` | `string_simplify_path` | Godot 4.7-stable | 396 ns | 46 ns |
| `String.repeat` | `string_repeat` | Godot 4.7-stable | 27 ns | 17 ns |
| `String.reverse` | `string_reverse` | Godot 4.7-stable | 20 ns | 11 ns |
| `String.insert` | `string_insert` | Godot 4.7-stable | 22 ns | 12 ns |
| `String.erase` | `string_erase` | Godot 4.7-stable | 54 ns | 12 ns |
| `String.replace_char` | `string_replace_char` | Godot 4.7-stable | 26 ns | 14 ns |
| `String.remove_char` | `string_remove_char` | Godot 4.7-stable | 26.0 ns | 13.3 ns |
| `String.replace_chars` | `string_replace_chars` | Godot 4.7-stable | 48 ns | 31 ns |
| `String.remove_chars` | `string_remove_chars` | Godot 4.7-stable | 37.7 ns | 19.1 ns |
| `String.lpad` | `string_lpad` | Godot 4.7-stable | 57 ns | 13 ns |
| `String.rpad` | `string_rpad` | Godot 4.7-stable | 54 ns | 14 ns |
| `String.pad_zeros` | `string_pad_zeros` | Godot 4.7-stable | 63 ns | 11 ns |
| `String.pad_decimals` | `string_pad_decimals` | Godot 4.7-stable | 67 ns | 12 ns |
| `String.indent` | `string_indent` | Godot 4.7-stable | 200 ns | 50 ns |
| `String.dedent` | `string_dedent` | Godot 4.7-stable | 173 ns | 30 ns |
| `String.strip_escapes` | `string_strip_escapes` | Godot 4.7-stable | 226 ns | 17 ns |
| `String.get_slicec` | `string_get_slicec` | Godot 4.7-stable | 25 ns | 19 ns |
| `String.bigrams` | `string_bigrams` | Godot 4.7-stable | 279 ns | 192 ns |
| `String.similarity` | `string_similarity` | Godot 4.7-stable | 77 ns | 34 ns |
| `String.rsplit` | `string_rsplit` | Godot 4.7-stable | 251 ns | 128 ns |
| `String.split_floats` | `string_split_floats` | Godot 4.7-stable | 119 ns | 57 ns |
| `String.join` | `string_join` | Godot 4.7-stable | 57 ns | 29 ns |
| `String.validate_node_name` | `string_validate_node_name` | Godot 4.7-stable | 45 ns | 15 ns |
| `String.validate_filename` | `string_validate_filename` | Godot 4.7-stable | 267 ns | 22 ns |
| `String.is_valid_unicode_identifier` | `runes_is_valid_unicode_identifier` | Godot 4.7-stable | 57 ns | 30 ns |
| `String.num_int64` | `string_of_int` | Godot 4.7-stable | 21 ns | 15 ns |
| `String.num_uint64` | `string_of_uint` | Godot 4.7-stable | 58 ns | 38 ns |
| `String.num` | `string_of_float` | Godot 4.7-stable | 177 ns | 53 ns |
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
| `String.hex_decode` | `string_hex_decode` | Godot 4.7-stable | 24 ns | 17 ns |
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
(1040 characters: 440 ns to 177 ns and 1043 ns to 332 ns). Both remove four characters a pass:
each lane of the four is compared with every character of the set, the mask of matches picks a
byte shuffle from a table of 16 that packs the kept lanes to the front, and all four lanes are
stored with the write position moved past the kept ones only, so the storage needs room for three
characters past the result, which the longer String's storage has. `_check_replaced_char_sets`
checks both, as String and as StringName, on every pair of 9 fixed Strings and 11 sets, on longer
Strings, on every length up to 12 with the removed characters at each phase of four, on the
refused NUL replacement and on 20000 seeded random rounds.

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
allocation for each pair in either, and `string_similarity` on the path against that file name.
The engine searches the text once for each pair of `self`; `string_similarity` puts the pairs of
a text of up to 255 pairs in a hashed set on the stack and looks each pair up in it (G48: 83 ns
to 34 ns), and searches as the engine does past that.
`_check_replaced_texts` checks all six, as String and as StringName, on 18 fixed Strings with 4
prefixes, 4 delimiters and 5 parts, on each pair of them for similarity, on numbers past 32 bits,
on 20000 seeded random rounds and on similarity to texts of 255 to 400 characters, either side of
the set's limit.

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
routine runs twice. Each character's class (upper or lower case letter, digit, gap or other)
comes from a table for ASCII, and whether a word ends before it from a second table indexed by
the classes around it, so the loop does not branch on either; the two tables took the sentence
from 146 to 86 ns for snake case and from 173 to 96 ns for `capitalize` on 4.8. Whether a character is an upper or a lower case letter comes from the engine's range
tables, which differ between 4.7 and 4.8 as the case tables do and sit in the same generated
files. The timings are of the sentence. `_check_replaced_recases` checks all five, as String and
as StringName, on fixed cases, on every character from 1 to 0x1FFFF but the surrogates after a
lower case letter and after a digit, on 3000 seeded random Strings, and on texts either side of
128 characters. A zero character inside
a String is outside the check, as for `to_lower`, which the engine's methods end with.
