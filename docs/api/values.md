# Variants, strings and packed arrays

Part of the [API outline](../api.md). The doc comment above each proc in the source is the full contract.

Ownership words in the tables:

- **New**: you destroy it (`delete` for Odin memory), or return it.
- **Borrowed**: a view over storage you do not own. Do not destroy it, and do not write through a
  read view. It stays valid until the value it reads changes.
- **Replaces the generated binding**: same name, signature and answers, errors included, read in
  place first. [replaced.md](../replaced.md) logs how and how fast.

Speeds of the helpers are in [Timings](#timings) at the end.

## Variants

| Proc | Use |
|---|---|
| `variant(value) -> Variant` | New. Counted values are copied, an instance goes in as its object. A String or StringName takes its reference in place, and an Odin `string` moves its new String in. Destroy with `gde.variant_destroy`. |
| `variant_into(&out, value)` | The same, written in place. |
| `variant_int(&v)`, `variant_float(&v)`, `variant_bool(&v)` | Reads a Variant, converting between int, float and bool. |
| `from_variant(A, &v) -> A` | Reads any mapped type. |
| `variant_tag(&v) -> gde.VariantType` | The type a Variant holds. |
| `variant_type(A)`, `variant_meta(A)` | The Variant type and the width metadata an Odin type crosses as. |
| `converts(have, want)`, `reshapes(have, want)`, `reshape(&v, want, &out)` | The conversion rules a Variant call follows. |
| `destroy[type]` | Destructors by Variant type, for builtins: `destroy[.STRING](&s)`. |
| `layouts_proven() -> bool` | Whether every layout check at load passed (String, StringName, packed arrays, Array, Dictionary, NodePath). Always true once loaded: a failed check logs an engine error naming it and stops the process at load. |

### Arrays

| Proc | Use |
|---|---|
| `array_at(&a, i) -> ^Variant` | Element `i`, borrowed; nil when `i` is out of range. |
| `array_read(&a) -> []Variant` | The elements as a borrowed slice. Do not destroy them. |
| `array_write(&a) -> []Variant` | The same, writable. Nil for a typed or read-only Array, whose checks a direct write would skip. Every holder of `a` sees the writes, as with `set`. Destroy an element before storing a new one in its place. |
| `array_write_typed(&a, T) -> []Variant` | `array_write` for an Array typed exactly to `T` and writable, else nil. Store only `T` values, since the direct write skips the engine's type check. An `Array[Node]` takes `T` Node, not a subclass; an Array typed to a script class gives nil. `T` may be `^S` of a registered struct `S`; read an element with `from_variant(^S, &v)`. |
| `array_of(xs) -> Array` | New untyped Array from an Odin slice, each element converted as `variant` does, in one resize. |
| `array_typed_of(xs) -> TypedArray(T)` | New Array typed to the slice's element type, as GDScript's `Array[T]`: `[]int` makes `Array[int]`, a slice of an engine class `Array[Node]`, a slice of `^S` for a registered struct `S` the Array of that class. A registered class must register before its first typed Array. The Odin type follows the slice: `[]i32` gives `TypedArray(i32)`, which a method taking `TypedArray(i64)` takes only as `godot.TypedArray(i64){a.untyped}`. |
| `array_get`, `_front`, `_back`, `_find`, `_rfind`, `_count`, `_has`, `_size`, `_is_empty` | Replace the generated bindings. The engine is called only for values it compares itself or converts into a typed Array. |
| `array_name_at(&array, i) -> StringName` | New. Element `i` as a StringName. |

### Dictionaries

| Proc | Use |
|---|---|
| `dict_items(&d) -> (keys, values)` | New. The keys and values as two Arrays in matching order, for reading with `array_read`. |
| `dict_get(&d, key) -> (Variant, bool)` | New. The value `key` maps to, and whether `d` has it; `key` is a `^Variant`, a Variant or any Odin value `variant` converts. One hash lookup, in place where `dictionary_has` looks in place. Unlike `dictionary_get`, it tells a missing key from its default. |
| `dict_get_into(&d, key, &out) -> bool` | The same, writing the value to `out` (which holds nothing). |
| `dict_set(&d, key, value) -> bool` | `d[key] = value`, each side a Variant or any Odin value. False when `d` is read-only, or typed and a side does not fit. |
| `dict_of(keys, values) -> Dictionary` | New untyped Dictionary mapping `keys[i]` to `values[i]` from two Odin slices of the same length. A repeated key keeps its last value. |
| `dict_typed_of(keys, values) -> TypedDictionary(K, V)` | The same, typed as GDScript's `Dictionary[K, V]`. Each side is a builtin, an engine class, or `Variant` for an untyped side. |
| `dictionary_has`, `_has_all`, `_get`, `_size`, `_is_empty` | Replace the generated bindings: looked up in place in the engine's hash map. The engine is called only for keys whose hash it computes itself, or that a typed Dictionary would convert. |
| `dictionary_find_key`, `_keys`, `_values` | Replace the generated bindings: walk the hash map in place. The engine is called for a value `find_key` does not compare itself, and for the keys or values of a typed Dictionary. |
| `TypedArray(T)`, `TypedDictionary(K, V)` | An Array or Dictionary the engine types to `T`, or to `K` and `V`. Each is its container through `using untyped`, so it passes wherever an `Array` or `^Array` (`Dictionary` or `^Dictionary`) is taken; `.untyped` names the container. An untyped container becomes one only by an explicit `godot.TypedArray(godot.Node){a}`, which states, and does not check, that the engine types `a` to `T`. |

### Unset containers

An `Array` or `Dictionary` that nothing has set, such as a local or a struct field left at zero, is
an empty container everywhere, as in GDScript:

- Every proc and method that reads one finds it empty.
- A write to one through its address (`array_append(&a, x)`, `dict_set(&d, k, v)`) makes the
  container in place first. Destroy it as any other.
- Handed to the engine, as an argument, an answer or a Variant, it arrives as a new empty container.

A write to an unset `TypedArray` or `TypedDictionary` makes an untyped one, since the write sees only
the `Array` or `Dictionary` inside. Start a typed local with `array_typed_of` or `dict_typed_of`,
which take an empty slice. A typed field of a registered struct starts typed by itself.

### Comparing

`==` does not compile on a String, NodePath, Array, Dictionary, packed array or Variant, and none of
them can be a map key: Odin would compare the pointers inside, and two Strings of the same text have
two. Use:

- `string_equal(&a, &b)` for two Strings, `string_equal_text(&s, "text")` for a String and Odin text.
- `variant_eval(.EQUAL, &a, &b)` for all others, each side in a Variant. It gives GDScript's `==`.
- A StringName as the map key where you would take a String. StringName, RID, Callable and Signal
  keep `==`, which is the engine's answer.

### Products

`godot.mul(a, b)` is GDScript's `a * b` for the types Odin's `*` does not take, with the engine's bits:

```odin
half := godot.quaternion_from_euler({0, math.PI / 2, 0})
turn := godot.mul(half, half) // half a turn about y
```

| Left | Right |
|---|---|
| Transform2D | Transform2D, Vector2, Rect2, PackedVector2Array, `f64` |
| Vector2, Rect2, PackedVector2Array | Transform2D |
| Transform3D | Transform3D, Vector3, AABB, Plane, PackedVector3Array, `f64` |
| Vector3, AABB, Plane, PackedVector3Array | Transform3D |
| Basis | Basis, Vector3, `f64` |
| Quaternion | Quaternion, Vector3, `f64` |
| Vector3 | Basis, Quaternion |
| `f64` | Quaternion |
| Projection | Projection, Vector4 |
| Vector4 | Projection |

- On the left, a transform, basis, quaternion or projection applies itself to the right side. On the
  right it applies its inverse: `godot.mul(v, t)` takes `v` into the space of `t`. As in GDScript, that
  inverse is right only for a rotation with no scale or skew (a Plane excepted). For the others write
  `godot.mul(godot.transform3d_affine_inverse(&t), v)`.
- A product with a packed array is a new array, which you destroy or return.
- For a whole number write `godot.mul(t, f64(n))`.
- Each pair has a proc of its own, such as `transform3d_mul_vector3`, or `mul_vector3` in the
  `Transform3D` package.

A Quaternion is a struct of `x`, `y`, `z` and `w`. For arithmetic on its components, go through an array:
`transmute(godot.Quaternion)(transmute([4]f32)q * 0.5)`.

### Any Variant, as GDScript

| Proc | Use |
|---|---|
| `variant_get(&v, key) -> (Variant, bool)` / `variant_set(&v, key, value) -> bool` | `v[key]`: a Dictionary's value, an Array's element, an Object's property, a Vector2's `"x"`. A Dictionary, Array or Object shares its storage, so a set reaches every holder. `variant_get`'s answer is new. |
| `variant_eval(op, &a, &b) -> (Variant, bool)` | `a op b` for any `gde.VariantOperator`: `.ADD`, `.EQUAL`, `.IN`. False when the types do not take it. A unary operator ignores `b`. |
| `variant_iter(&v) -> (Variant_Iter, bool)`, `variant_next(&it) -> (Variant, bool)`, `variant_iter_end(&it)` | GDScript's `for`: `for x in godot.variant_next(&it)`. `variant_iter` is false when `v` cannot be walked. As in GDScript, the body may change what is walked: an element it appends is reached, and one it removes is not. It may not free an object that is walked. Destroy each value, and end the iterator either way. |
| `variant_call(&v, method, ..args)`, `variant_call_static(type, method, ..args) -> (Variant, gde.CallError)` | A method by name on any Variant, or a builtin type's static method, such as `Color.html`. |
| `variant_has_method(&v, name)`, `variant_has_member(type, name)`, `variant_has_key(&v, &key) -> (has, valid)` | What a Variant answers to. `has_key` is not valid for a type that takes no keys. |
| `variant_get_named` / `_set_named(&v, name, ...)` | `v.name` for a builtin's member or an object's property. |
| `variant_get_index(&v, i) -> (Variant, valid, in_range)` / `variant_set_index(&v, i, &value) -> (valid, in_range)` | `v[i]`, a negative `i` counted from the end. `in_range` tells an out-of-range `i` from a `v` that takes no index. |
| `variant_duplicate(&v, deep = false)`, `variant_booleanize(&v)`, `variant_stringify(&v) -> String`, `variant_hash(&v, nested = 0)` | `duplicate`, `bool(v)`, `str(v)` and `hash(v)`. |
| `variant_can_convert(from, to, strict = false)` | The engine's `Variant::can_convert`, or `can_convert_strict`. Wider than `converts`, which follows the rules of a bound call. |

## Strings and names

### Making and converting

| Proc | Use |
|---|---|
| `string_of(s: string) -> String` | New engine String. |
| `utf8(s: String / StringName / NodePath, allocator) -> string` | New Odin UTF-8, encoded from the characters read in place. A StringName or NodePath goes through a temporary String first. |
| `string_of_utf16(units, big_endian = false) -> (String, bool)`, `string_of_utf32(chars)`, `string_of_latin1(bytes)` | New String from other encodings. UTF-16 honors a byte order mark and is false for an unpaired surrogate. UTF-32 and Latin-1 end at the first 0. On Linux a `wchar_t` is UTF-32, so there is no separate wide form. |
| `utf16(s, allocator) -> []u16`, `utf32(s, allocator) -> []rune`, `latin1(s, allocator) -> []u8` | New, in other encodings. UTF-16 is little-endian with no byte order mark. UTF-32 is copied from the characters in place. Latin-1 turns a code point past 255 into a space and logs an error, as the engine does. |
| `string_of_runes(chars) -> String` | New String from characters already read, such as a part from `split_next`, copied without the check a String made from outside characters gets. |
| `string_of_int(number, base = 10, capitalize_hex = false) -> String` | The engine's `String.num_int64`: a `-` when negative, then the digits in `base` (2 to 36, asserted), letters past 9 lowercase unless `capitalize_hex`, written straight into the String. `string_num_int64` answers from it. |
| `string_of_uint(number, base = 10, capitalize_hex = false) -> String` | `String.num_uint64`: `string_of_int` for a `u64`, with no sign. `string_num_uint64` answers from it. |
| `string_of_float(number, decimals = -1) -> String` / `string_of_real(number, trailing = true) -> String` | `String.num`, and `String.num_real` (what `str` and printing use for a float). `string_of_float` gives `nan`, `inf` or `-inf`, or the number rounded to `decimals` places as C's `%.*f` rounds, trailing zeros dropped down to one after the `.`. A negative `decimals` asks for the engine's default: 14 places, less the number's power of ten past 10. `string_of_real` writes a whole number in the 64-bit range as `string_of_int` does, adding `.0` when `trailing`. Up to 22 places of a number below about 2^74 are worked in 128-bit integers; anything larger goes through `core:strconv`. `string_num` is `string_of_float`. |

### Constants and names

| Proc | Use |
|---|---|
| `intern("literal") -> StringName` | The StringName for a constant, made on the first call and kept for the life of the process. Each later call is one load, so use it inline: `input_is_action_pressed(input, intern("jump"), false)`. Do not destroy it. Safe from any thread. |
| `intern_path("Body/Sprite") -> NodePath` | The same for a constant NodePath. Pass it to `get_node`. Do not destroy it. |
| `intern_text("literal") -> String` | The same for a constant String, such as an editor description or a label passed as a String parameter. Do not destroy it. |
| `temp_text(s: string) -> String` | A String destroyed when the current call from the engine returns (or the innermost `enter()` scope ends), for passing run-time text such as `fmt.tprintf` output without a `defer destroy`. Only inside a call from the engine; asserts otherwise. Do not destroy it or keep it past the call. |
| `temp_texts_live() -> int` | The number of `temp_text` Strings not yet dropped; 0 between calls. For tests. |
| `static_name("literal") -> StringName` | New StringName the engine keeps for the life of the process, made on each call. `intern` is the cached form. |
| `name_of(s: string) -> StringName` | New StringName from any Odin text (a hash lookup in the engine). For a constant, use `intern`. |
| `path_of(s: string) -> NodePath` | New NodePath, such as `"Body/Sprite"` or `"Body:position"`, parsed each call. For a constant, use `intern_path`. |
| `same_name(a, b) -> bool` | StringName equality. Names are interned, so this is one compare. |
| `name_copy(&n) -> StringName` | New copy, made in place as the engine's copy constructor makes it: one more reference on the interned data. `hold_name` and the Array, Dictionary and NodePath reads copy StringNames this way. |
| `string_copy(&s) -> String` | New copy, made in place: one more reference on the copy-on-write storage. The Array, Dictionary and PackedStringArray reads copy Strings this way. |
| `string_name_length`, `_is_empty`, `_hash`, `_find`, `_findn`, `_rfind`, `_rfindn`, `_contains`, `_containsn`, `_count`, `_countn`, `_begins_with`, `_ends_with`, `_casecmp_to`, `_nocasecmp_to`, `_replace`, `_replacen`, `_split` | Replace the generated bindings: read the interned name in place and pass it to the String proc of the same name. |
| `node_path_is_empty`, `_is_absolute`, `_get_name_count`, `_get_subname_count`, `_hash`, `_get_name`, `_get_subname`, `_get_concatenated_names`, `_get_concatenated_subnames` | Replace the generated bindings: read the path's data in place. A name is copied by one more reference; the engine is called where it prints an error or fills a cache. |
| `text_set(names) -> Text_Set(N)` / `string_which(&s, &set) -> int` | The index of the name `s` holds among a fixed `[N]string`, or -1: for mapping a String to an action or command. Each name keys on its length and first and last characters, so a lookup compares one integer per name and the characters of only the names that key matches. Build the set once; the names must outlive it. |
| `name_set(names) -> Name_Set(N)` / `name_which(name, &set) -> int` / `name_set_destroy(&set)` | The same for a StringName. The set holds its own reference to each name, so a lookup compares one integer per name. Build it once and release it with `name_set_destroy`. |

### Reading and writing in place

| Proc | Use |
|---|---|
| `string_read(&s) -> []rune` | The characters as a borrowed slice. |
| `string_write(&s) -> []rune` | The same, writable. A shared String gets storage of its own first. Only on a String you own. |
| `string_append(&s, x)` | Appends Odin text, a String or a rune in place. Text goes through the engine's UTF-8 parser, as `string_of` does, so the result matches a String built from the same bytes. Only on a String you own. |
| `string_equal(&a, &b) -> bool` | String equality. A String and its copy share storage and answer at once; others reject on length from their headers, then compare four characters at a time. |

### Searching with Odin text

The `_text` procs take Odin text and compare in place, with no String made. Invalid UTF-8 in
`text` reads as U+FFFD. ASCII text compares with no branch per character; other text decodes.

| Proc | Use |
|---|---|
| `string_equal_text(&s, text) -> bool` | Whether `s` holds the characters of `text`. |
| `string_begins_with_text(&s, text) -> bool` / `string_ends_with_text(&s, text) -> bool` | Whether `s` starts or ends with `text`. |
| `string_find_text(&s, text, from = 0) -> i64` / `string_rfind_text(&s, text, from = -1) -> i64` / `string_contains_text(&s, text) -> bool` | The character index of the first `text` at or after `from` (the last at or before it, for `rfind`), or -1, by the engine's rules: a negative `from` counts back from the last place `text` fits, a `from` past that place gives -1, and empty `text` gives -1. The scan tests four characters at a time for the first character of `text`. |
| `string_equal_text_nocase(&s, text) -> bool` / `string_findn_text`, `string_rfindn_text`, `string_containsn_text` | The same ignoring case, folding each character through the engine's Unicode case tables as `nocasecmp_to`, `findn`, `rfindn` and `containsn` do, so `"\u0130stanbul"` matches `"istanbul"`. ASCII folds with arithmetic, four characters a step, other characters by a table search. |
| `string_begins_with_text_nocase(&s, text) -> bool` / `string_ends_with_text_nocase(&s, text) -> bool` | Starts or ends with `text` ignoring case, folding to lower case as `findn` does: the answer of `s.to_lower().begins_with(text.to_lower())`. The engine has no such method. |
| `string_count_text(&s, text, from = 0, to = 0) -> i64` / `string_countn_text` | Non-overlapping count of `text` between characters `from` and `to`, with or without case: the engine's `count` and `countn` on the find scan. `to` 0 means the end; empty `text`, a negative bound, or `from` at or past `to` gives 0. |
| `string_replace_text(&s, what, forwhat) -> String` / `string_replacen_text` | New copy of `s` with every `what` replaced by `forwhat`, as `replace` and `replacen` do. The result is written once into a String made at its final length. |
| `string_split_text(&s, delimiter, allow_empty = true, maxsplit = 0) -> PackedStringArray` | New. The parts between each `delimiter`, as `split` gives them, with the same empty-delimiter, `allow_empty` and `maxsplit` rules. The parts are counted first so the array is sized once, keeping the bounds of up to 64 parts, and each is copied straight from `s`. |
| `string_find`, `string_rfind`, `string_findn`, `string_rfindn`, `string_contains`, `string_containsn`, `string_count`, `string_countn`, `string_begins_with`, `string_ends_with`, `string_casecmp_to`, `string_nocasecmp_to`, `string_replace`, `string_replacen`, `string_split` | Replace the generated bindings: both Strings read in place with no engine call, by the rules of the `_text` forms. |

### Parsing parts in place

| Proc | Use |
|---|---|
| `string_split_parts(&s, delimiter) -> Split_Parts` / `split_next(&parts) -> ([]rune, bool)` | The parts `split` would give with `allow_empty` true, one at a time as borrowed slices: `for part in godot.split_next(&parts)`. No String or array is made, so a parsing loop that never hands its parts to the engine pays only for the search. `parts.chars[parts.from:]` is the rest after the part just read. |
| `runes_strip_edges(chars, left = true, right = true) -> []rune` | Trims whitespace (any character up to 32, as `strip_edges` counts it) from either end, as a slice. |
| `runes_equal_text(chars, text) -> bool` / `runes_equal_text_nocase(chars, text) -> bool` | `string_equal_text` and its case-insensitive form on characters already read. |
| `runes_to_int(chars) -> i64` | The engine's `to_int`: up to the first `.`, every ASCII digit taken and anything else skipped, a `-` before the first nonzero digit flipping the sign, and a value past the 64-bit range clamped. The generated `string_to_int` and `string_name_to_int` use it, and call the engine where it clamps so its error is still printed. |
| `runes_to_float(chars) -> f64` | The engine's `to_float`, to the same bits: leading space, tab and newline skipped, a sign, digits with at most one `.`, then an exponent, stopping at the first character that does not fit. Mantissa digits past 18 are dropped and an exponent past 511 is taken as 511. The generated `string_to_float` and `string_name_to_float` use it, and call the engine for an exponent past 511 so its warning is still printed. |
| `runes_is_valid_int(chars) -> bool` / `runes_is_valid_float(chars) -> bool` | The engine's `is_valid_int` (an optional sign, then at least one ASCII digit and nothing else) and `is_valid_float` (an optional sign, at least one digit before any exponent, at most one `.` and only before the exponent, then `e` or `E` with an optional sign before its digits). The generated `is_valid_int` and `is_valid_float` of String and StringName use them. |

## Packed arrays

| Proc | Use |
|---|---|
| `packed_read(&a) -> []E` | The elements as a borrowed slice. Do not write through it, since the storage may be shared. |
| `packed_write(&a) -> []E` | The same, writable. A shared array gets storage of its own first. Only on an array you own, such as a copy made with `packed_<type>_array_new_from_packed_<type>_array`, never on a borrowed parameter. |
| `packed_of(xs) -> PackedX` | New packed array copied from an Odin slice in one resize and one copy, for any of the ten element types. A String element is copied as a new reference. |
| `packed_<type>_array_get`, `_has`, `_find`, `_rfind`, `_count`, `_bsearch`, `_size`, `_is_empty` | Replace the generated bindings, out-of-range error included, with no engine call. |

## Images and files

| Proc | Use |
|---|---|
| `image_read(img) -> []u8` | An Image's pixel bytes, borrowed, laid out as `image_get_format` says. |
| `image_write(img) -> []u8` | The same, writable. A texture made from `img` sees the writes only once updated from it. |
| `file_read(f, dst) -> int` | Reads up to `len(dst)` bytes of `f` into `dst` and returns how many, without a PackedByteArray. |
| `file_write(f, src)` | Writes `src` to `f`. `file_access_get_error` reports a failed write, but not one of the last 4095 bytes: the C library holds those until the flush or close, and the engine drops their result. To be sure of a file, read its length back after the close, or write it with `core:os`. |

## Timings

About how long each helper takes, against the engine route it saves. Replaced bindings are timed in
[replaced.md](../replaced.md).

| Helper | Helper | Engine route |
|---|---|---|
| `array_at`, a String element | 2.7 ns | 15 ns, `array_get` and its destroy |
| `array_write`, per int element | 1.8 ns | 10.5 ns, `array_set` |
| `array_write_typed`, per int element | 1.7 ns | 10 ns, `set` |
| `array_of`, per int | 0.9 ns | 13 ns, one `push_back` each |
| `array_typed_of`, per int | 1.4 ns | 13 ns, one `push_back` each |
| `dict_items`, summing values, per entry | 15 ns | 26 ns, `keys()` and one `get` per key |
| `dict_get`, int key | 22 ns | the same as `dictionary_get` |
| `dict_get_into` | 20 ns | skips copying the result back |
| `dict_of`, per int entry | 58 ns | 62 ns, one `set` each; the engine's hashing dominates |
| `utf8`, short String | 14 ns | mostly the allocation |
| `intern` | 0.4 ns | 31 ns, `name_of` |
| `intern_path` | 0.2 ns | 110 ns, `path_of` |
| `string_read`, per character | 0.07 ns | 4.4 ns, `unicode_at` |
| `string_equal`, short identifier | 3.1 ns (1 ns for a copy) | 3.7 ns, `==` |
| `string_equal_text`, short ASCII identifier | 1.9 ns | 20 ns, building a String and `==` |
| `string_begins_with_text`, short ASCII part | 1.6 ns | 10.7 ns, `String.begins_with` with its String cached |
| `string_begins_with_text_nocase`, short ASCII part | 2.2 ns | no engine method |
| `string_find_text`, word in a 43-character sentence | 9 ns | 75 to 80 ns, `find` and `rfind` with their String cached |
| `string_equal_text_nocase`, 11-character name | 3.2 ns | 360 ns, `nocasecmp_to` |
| `string_findn_text`, word in a sentence | 14 ns | 700 ns, `findn` |
| `string_count_text`, word in a 43-character sentence | 13 to 24 ns | 85 to 110 ns, `count` |
| `string_replace_text`, word in a sentence | 33 ns | 113 ns, `replace` with its Strings cached |
| `string_split_text`, nine-word sentence on spaces | 225 ns | 336 ns, `split` with its delimiter cached; making the nine Strings is most of both |
| `string_split_parts`, the same nine words | 36 ns | 225 ns, `string_split_text` |
| `string_of_int`, `-1234567` made and destroyed | 17 ns | 24 ns |
| `string_of_float`, `-123.456` made and destroyed | 52 ns | 174 ns |
| `string_which`, 8 `player_*` names | 5 ns | 23 ns, `==` on each in turn |
| `name_which`, 8 names | 0.8 ns | 3.1 ns, `same_name` with `intern` on each; building costs 31 ns a name |
| `packed_read`, per element in a sum loop | 0.05 ns | 2.8 ns, `size` and `get` each round |
| `packed_of`, per element | 0.14 ns | 2 ns, one `set` each |
| `image_write`, per RGBA8 pixel | 0.6 ns | 5 ns, `image_set_pixel` |
| `file_read`, per 4 KiB | 470 ns | 535 ns, `get_buffer` |
