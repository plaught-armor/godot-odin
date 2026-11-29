# Scalar reads

Part of the [replaced builtin methods](../replaced.md) log, which holds the check and bench procedure.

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
