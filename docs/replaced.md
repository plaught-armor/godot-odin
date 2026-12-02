# Replaced builtin methods

`tools/odin_bindgen.py` leaves the builtin methods in its `REPLACED` set out of
`godot/gen_builtins.odin`. Each is defined instead in `godot/access.odin` under the same name and
signature, reading the String's storage in place, so callers see no change except speed.

Every replacement is checked in `example/project/test.gd` against the engine's own method, called
from GDScript, which does not go through these bindings. For Strings, `_check_replaced_ops`,
`_check_replaced_strs` and `_check_replaced_matches` run every method in the
[String table](replaced/strings.md) on fixed edge cases and on 3000 seeded random Strings, and
`_check_replaced_wildcards` runs the last five on 20000 seeded random patterns and texts.

When upgrading the engine:

1. Regenerate the bindings and run `example/build.sh`.
2. Once it passes, update the "Checked against" column, and `REPLACED_CHECKED_MAJOR` and
   `REPLACED_CHECKED_MINOR` in `godot/class.odin`.
3. A failure means the engine changed the method's behaviour: make the replacement follow it, or
   drop it from `REPLACED`.

On an engine newer than those constants, the library logs one warning at load; the replacements
still run.

Each page below logs one group of replacements, with its "Checked against" column.

| Page | Holds | Sections |
|---|---|---|
| [strings](replaced/strings.md) | The String method table and how each String replacement reads its storage. | [String methods](replaced/strings.md) |
| [math](replaced/math.md) | Vector, Color, RID, Basis, Transform, Quaternion, Plane, AABB, Rect2, Projection, sine and cosine, the scalar, Variant, identity and string conversion utility functions. | [Vector2, Vector3 and Vector4](replaced/math.md#vector2-vector3-and-vector4), [Vector2i, Vector3i and Vector4i](replaced/math.md#vector2i-vector3i-and-vector4i), [Color](replaced/math.md#color), [RID](replaced/math.md#rid), [Basis](replaced/math.md#basis), [Transform2D and Transform3D](replaced/math.md#transform2d-and-transform3d), [Quaternion](replaced/math.md#quaternion), [Plane](replaced/math.md#plane), [AABB](replaced/math.md#aabb), [Rect2 and Rect2i](replaced/math.md#rect2-and-rect2i), [Projection](replaced/math.md#projection), [Sine and cosine](replaced/math.md#sine-and-cosine), [Scalar utility functions](replaced/math.md#scalar-utility-functions), [Variant utility functions](replaced/math.md#variant-utility-functions), [Identity utility functions](replaced/math.md#identity-utility-functions), [String conversion utility functions](replaced/math.md#string-conversion-utility-functions) |
| [packed-arrays](replaced/packed-arrays.md) | Packed array reads and constructors. | [Packed arrays](replaced/packed-arrays.md#packed-arrays), [Packed array constructors](replaced/packed-arrays.md#packed-array-constructors) |
| [array](replaced/array.md) | Array methods. | [Array](replaced/array.md#array) |
| [dictionary](replaced/dictionary.md) | Dictionary methods. | [Dictionary](replaced/dictionary.md#dictionary) |
| [scalar-reads](replaced/scalar-reads.md) | Scalar reads. | [Scalar reads](replaced/scalar-reads.md#scalar-reads) |
| [names-and-paths](replaced/names-and-paths.md) | StringName, NodePath, String and StringName copies, number reads and Variants. | [StringName](replaced/names-and-paths.md#stringname), [String and StringName number reads](replaced/names-and-paths.md#string-and-stringname-number-reads), [NodePath](replaced/names-and-paths.md#nodepath), [NodePath constructors](replaced/names-and-paths.md#nodepath-constructors), [StringName copies](replaced/names-and-paths.md#stringname-copies), [String copies](replaced/names-and-paths.md#string-copies), [String and StringName Variants](replaced/names-and-paths.md#string-and-stringname-variants) |

## Benching every replacement

`tools/bench_gen.py` writes `bench/src/gen_replaced.odin`: one engine-against-replacement pair for
every method in `REPLACED` and `REPLACED_TYPES` that `bench/project/bench.gd` does not time by hand,
with sample arguments picked by type and argument name. Run it after adding a replacement, then
`bench/build.sh`. A replacement slower than its engine call is a defect to fix or drop.

On Godot 4.7-stable every pair is at or ahead of the engine within run-to-run noise of about 5%,
and the same holds on a locally built 4.8. Where a loop lands in the library can move a row by
1 ns between builds with no change in its code; `PackedVector4Array.rfind` and
`PackedColorArray.rfind` now take four elements to a pass and read 6.4 ns, clear of that noise.

### Bench rules

- **Arguments are reread.** The replacement's loop rereads a pointer to every argument each round
  and loads through it, as the engine call must. A loop-constant argument lets the compiler hoist
  whatever depends on it alone (`Transform3D.interpolate_with` takes 105 ns); rereading the value
  instead of a pointer hides the cost of loading it.
- **The engine column stays in the engine.** A hand-written row's engine column goes through the
  engine for everything inside its timed loop, not only the call it times. Values are made, read
  back and destroyed through the constructors, destructors, `size` and `length` methods and
  Variant conversions the GDExtension interface returns, and a Variant result is read back through
  `variant_booleanize`, not from its bytes. The bindings run many of those in house, so using them
  would credit the engine with in-house speed. Setup done once before the loop is shared by both
  columns and may use the bindings.

### Written for the compiler

- `is_equal_approx` of Basis, Transform2D and Transform3D compares through pointers, so a mismatch
  returns before the rest is loaded: 1.8 ns against the engine's 2.6 ns for Transform3D, where
  comparing loaded values took 2.8 ns.
- `Vector2.cubic_interpolate` uses explicit four-lane vectors with two lanes unused: 1.9 ns against
  2.9 ns. As plain code the compiler emits scalar instructions for two lanes, 3.0 ns.
- `PackedVector3Array.count` compares four elements as three vectors of four floats and counts the
  matches from the twelve-bit mask: 16 ns against the engine's 20 ns on 4.8.
- Branch-dense loops move with code placement, so a change elsewhere in a file can put an
  untouched pair behind. `bsearch` went from 2.9 ns to 4.6 ns for 64 floats when the Vector3 `find`
  was added, with no mispredicted branch and the front end starved. Counting the bound once per
  eight steps removed the sensitive branch; it now takes 2.5 ns.

### General findings

- Normalizing tests the squared length alone when it is finite and not zero, since an infinite or
  NaN component cannot give such a length. That took `Basis.looking_at` from 12.9 ns to 9.9 ns
  (engine 11.8 ns).
- A method that needs both the sine and the cosine of one angle takes them as a pair from
  `m_sincos`, which shares the argument reduction.
