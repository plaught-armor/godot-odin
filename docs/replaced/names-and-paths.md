# StringName, NodePath and copies

Part of the [replaced builtin methods](../replaced.md) log, which holds the check and bench procedure.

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
| `String.is_valid_float` | 6.78 ns | 4.19 ns |

Timings are from `bench/build.sh` on a cached String: `to_int` of "-12345", the others of
"-123.456e-2".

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
| `NodePath.get_name_count` | 2.47 ns | 0.93 ns |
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
| `NodePath.get_as_property_path`, 1 name | 50 ns | 22 ns |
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

The engine column calls the constructor and destructor that `variant_get_ptr_constructor` and
`variant_get_ptr_destructor` return, since the generated ones and the `destroy` table run in house.

| Method | Engine call | Replacement |
|---|---|---|
| StringName copy constructor | 7.6 ns | 3.1 ns |
| `Array.get` of a StringName | 17.0 ns | 5.3 ns |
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
and Dictionary reads above. The engine column calls the engine's own copy constructor and
destructor, as for StringName.

| Method | Engine call | Replacement |
|---|---|---|
| String copy constructor | 8.4 ns | 2.4 ns |
| `Array.get` of a String | 20.5 ns | 4.8 ns |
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
| StringName | 8.1 ns | 4.0 ns |
| String | 11.8 ns | 3.0 ns |
| Odin `string` | 23.0 ns | 19.2 ns |

Timings are from `bench/build.sh` on "player_jump", each Variant destroyed; the Odin `string` row
includes making the String.
