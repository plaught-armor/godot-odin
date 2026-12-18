# Vector, matrix and color types

Part of the [replaced builtin methods](../replaced.md) log, which holds the check and bench procedure.

Every section here follows one pattern. `tools/odin_bindgen.py` leaves the methods out of the
generated bindings: whole types through `REPLACED_TYPES`, single methods through `REPLACED` and
`REPLACED_CONSTRUCTORS`. A file under `godot/` defines them under the same names and signatures,
copying the engine's operation order, precision steps and libm calls, so results match bit for bit
unless a section says otherwise. The one general exception is anything built on a sine or cosine
(see [Sine and cosine](#sine-and-cosine)). A check in `example/project/test.gd` calls every method
from GDScript and from the matching `Bag` proc, on edge cases and seeded random cases, and compares
the float bits. A NaN result may carry a different sign or payload than the engine's, since which
NaN survives depends on operand order in the compiled code, so the checks take any NaN for a NaN.

The editor and debug builds of the engine compile with `MATH_CHECKS`, which print errors and take
fallbacks on bad input; a release build leaves them out. `load_variants` reads `OS.is_debug_build`
into `math_checks`, and the replacements make the same checks only when it is true, so they print
nothing the engine would not.

When writing tests, note that GDScript pools equal constants: a literal `-0.0` in a script that also
uses `0.0` becomes `+0.0`. Build a negative zero at run time, as the tests do.

## Vector2, Vector3 and Vector4

`godot/vector.odin` defines all 140 methods and constructors as plain `f32` arithmetic. Checked
against Godot 4.7-stable, 4.8-stable and 4.9-dev by `_check_replaced_vectors` on signed zeros,
units, halves, infinities, NaNs, tiny and huge values, unnormalized normals, zero and normal
lengths, and 2000 random cases.

| Method | Engine call | Replacement |
|---|---|---|
| `Vector3.length` | 2.2 ns | 0.9 ns |
| `Vector3.normalized` | 3.0 ns | 1.5 ns |
| `Vector3.dot` | 2.2 ns | 0.6 ns |
| `Vector3.lerp` | 2.8 ns | 0.6 ns |

Error messages, such as for a `slide` or `reflect` normal that is not normalized, are fixed text;
the engine's also prints the vector. Two engine behaviours are copied on purpose: `Vector3.rotated`
with an unnormalized axis reports the error and transforms by the identity Basis, so an infinite
component yields NaN, and `snapped` and `snappedf` divide in double precision.

## Vector2i, Vector3i and Vector4i

`godot/vectori.odin` defines every method and constructor with the engine's `int32` semantics:
components wrap, `int` arguments truncate to `int32`, and `length`, `distance_to` and `aspect` take
the engine's precision steps (`int64` squares, a `double` square root, `float` division for
`aspect`). Float to `int32` conversion, in the constructors from float vectors and in `snapped`,
follows the x86-64 engine build: NaN or a value outside the `int32` range becomes `-2147483648`.
Odin's own conversion saturates or wraps instead, so `i_of_double` checks the range first.

Checked against Godot 4.7-stable, 4.8-stable and 4.9-dev by `_check_replaced_vectorsi` on zero,
`int32` limits, wrapping sums, out-of-range `int` scalars, infinite, NaN and out-of-range float
sources, and 2000 random cases.

| Method | Engine call | Replacement |
|---|---|---|
| `Vector3i.length` | 2.4 ns | 1.6 ns |
| `Vector3i.distance_squared_to` | 2.4 ns | 0.9 ns |
| `Vector3i.snapped` | 6.4 ns | 0.4 ns |

## Color

`godot/color.odin` defines every method and constructor, including those that read or write text
(`html`, `html_is_valid`, `from_string`, `to_html`, the String constructors) and `from_ok_hsl`. They
call the same `powf`, `fmodf` and `floorf`. Checked against Godot 4.7-stable, 4.8-stable and 4.9-dev
by `_check_replaced_colors` on signed zeros, values outside 0 to 1 and past `int32` once scaled,
infinities, NaNs, the sRGB thresholds, channels half a step from a byte, transparent colors and 2000
random cases; and by `_check_replaced_color_texts` for the text methods and `from_ok_hsl`, on edge
codes and names and 500 random Strings and OkHSL inputs.

| Method | Engine call | Replacement |
|---|---|---|
| `Color.to_rgba32` | 6.6 ns | 1.1 ns |
| `Color.lerp` | 2.2 ns | 0.6 ns |
| `Color.linear_to_srgb` | 13.5 ns | 10.4 ns |
| `Color.from_hsv` | 11.3 ns | 2.2 ns |
| `Color.to_html` | 22.4 ns | 10.5 ns |
| `Color.from_string` | 163 ns | 76 ns |
| `Color.from_ok_hsl` | 110 ns | 96 ns |

- **Packings.** The `to_*32` and `to_*64` packings round each channel half away from zero as
  `roundf` does, but inline: within the `int32` range the fraction `x - trunc(x)` is exact, and the
  result matches `roundf` on all 2^32 floats. Like the engine's x86-64 build they convert through a
  32-bit integer and keep the low byte or word, so a channel outside 0 to 1 wraps instead of
  clamping, and NaN, an infinity or anything past the `int32` range packs as 0.
- **`linear_to_srgb`** keeps most of its cost in the engine's `powf`.
- **`srgb_to_linear`** depends on the last bit of the double constant `1.0 / (1.0 + 0.055)`; the
  edge cases include 17700158, the least float where a one-bit change shows.
- **`html`** reads each digit through a `char`, as the engine's `_parse_col4` does, so only a
  character's low byte counts: U+0130 reads as `0`, though `html_is_valid`, which tests whole
  characters, rejects it. A valid first digit of a pair before an invalid second still gives a
  positive value. Only a negative component, or a digit count other than 3, 4, 6 or 8 after an
  optional `#`, is an error.
- **Color names** are looked up as the engine does, without the characters `" -_'."` and
  upper-cased by the engine's case table, so U+0131 and U+017F match `I` and `S`. The table is the
  engine's `color_names.inc` with `_` removed, sorted for a binary search. The benched name is
  `"Dark Olive Green"`.
- **Errors.** `Invalid color code: ...` and, from the String constructors, `Invalid color name: ...`
  are printed by the same methods, encoded to UTF-8 as the engine encodes them, and the result is
  then `Color()`. The check counts every message on both sides.
- **`from_ok_hsl`** follows `thirdparty/misc/ok_color.h` operation for operation, with glibc's
  `powf`. The constants the engine folds in single precision (`2 * pi`,
  `(1 + 0.206) / (1 + 0.03)`) are written by their bits. `fmin` and `fmax` follow the engine's
  inlined form, which returns the second argument when the first is NaN. The cube root is the C
  library's `cbrtf`, correctly rounded in current glibc (checked on 2.44), as an engine built on the
  host calls too. The 4.7-stable binary links its own, FreeBSD's as musl carries it (two Newton
  steps in double): within one unit in the last place, and about 20 cycles slower. The whole call is
  one dependent chain of about 530 cycles (nine divisions, the cube root, `powf`) in both, so its
  cost stays near the engine's.

## RID

`godot/rid.odin`: an RID is one 64-bit id, so `is_valid` tests it against zero, `get_id` returns
it, and the constructors give zero or a copy. `_check_replaced_color_texts` checks them on zero,
one, -1, the extremes of `int64` and random ids. Not benched; each is a load and at most a compare.

## Basis

`godot/basis.odin` defines the `Basis` entries in `REPLACED` and `REPLACED_CONSTRUCTORS`: the
constructors (empty, from a Basis, a Quaternion, an axis and angle, three columns), `inverse`,
`transposed`, `orthonormalized`, `determinant`, `rotated`, `scaled`, `scaled_local`, `get_scale`,
`get_euler`, `tdotx`, `tdoty`, `tdotz`, `slerp`, `is_conformal`, `is_equal_approx`, `is_finite`,
`is_orthonormal`, `get_rotation_quaternion`, `looking_at`, `from_scale` and `from_euler`. They follow
`core/math/basis.cpp` and `quaternion.cpp`, including the matrix product order in `from_euler`, the
branches and thresholds in the six `get_euler` orders, and the one double step in
`Quaternion::slerp`. `Vector3.rotated` builds its rotation with the same `b_axis_angle` helper.

Checked against Godot 4.7-stable, 4.8-stable and 4.9-dev by `_check_replaced_bases` on the identity,
zero and singular bases, single-axis rotations that take the `get_euler` shortcuts, gimbal-locked
and half-turn rotations, scaled and reflected rotations, signed zeros, huge entries, infinities and
NaNs, zero, parallel and unnormalized vectors, every Euler order and invalid ones, and 1500 random
cases.

| Method | Engine call | Replacement |
|---|---|---|
| `Basis.inverse` | 6.2 ns | 1.7 ns |
| `Basis.rotated` | 13.3 ns | 3.5 ns |
| `Basis.get_euler` | 15 ns | 12.7 ns |
| `Basis.slerp` | 60 ns | 45 ns |

`get_euler` and `slerp` keep most of their cost in libm (`atan2f`, `asinf`, `acosf`, `sin`).

With math checks on, `inverse` of a singular basis prints an error and returns the basis unchanged,
`Basis(axis, angle)` with an unnormalized axis gives the identity, `slerp` between bases that are not
rotations prints an error and falls back as the engine does, and `looking_at` with a zero target or
up gives the identity. In every build, an invalid Euler order prints an error and returns the
identity or a zero vector.

The `Basis.x`, `y` and `z` fields in Odin are rows, as the engine stores them; GDScript's `.x`,
`.y` and `.z` are columns.

## Transform2D and Transform3D

`godot/transform.odin` defines every method and constructor of both types, following
`core/math/transform_2d.cpp` and `transform_3d.cpp`. That includes `Math::acos`'s clamp in
`get_skew` and the two `fmodf` calls of `Math::lerp_angle`. The Transform3D methods reuse the Basis
helpers. The Transform2D fields `x`, `y` and `origin` are the engine's columns; the Transform3D
basis keeps the engine's rows, as `Basis` does.

Checked against Godot 4.7-stable, 4.8-stable and 4.9-dev by `_check_replaced_transforms` on the
identity, zero and singular bases, exact rotations, skewed, scaled and flipped bases, signed zeros
including a determinant of -0, huge entries, infinities and NaNs in the basis and the origin,
columns whose normalized dot rounds past 1 and -1 so the acos clamp applies, skews exactly PI apart,
targets at or near the origin, colinear up vectors, and 1500 random cases of each type.

| Method | Engine call | Replacement |
|---|---|---|
| `Transform2D.affine_inverse` | 3.5 ns | 0.8 ns |
| `Transform2D.interpolate_with` | 69 ns | 27 ns |
| `Transform3D.affine_inverse` | 8.9 ns | 2.2 ns |
| `Transform3D.interpolate_with` | 134 ns | 105 ns |

`Transform3D.interpolate_with` spends most of its time in two serial chains of square roots and
divisions, one per basis, as each is orthonormalized and turned into a quaternion, and in the
slerp's `acosf` and sines. Both chains are inlined so they run side by side, which also speeds up
`Basis.slerp`.

With math checks on, `affine_inverse` of a singular Transform2D prints an error and returns the
transform unchanged; of a singular Transform3D it prints an error, keeps the basis and still carries
the origin through it. `Transform3D.looking_at` with a target approximately at the origin prints an
error and returns the identity.

## Quaternion

`godot/quaternion.odin` defines every method and constructor, following `core/math/quaternion.cpp`
and `quaternion.h`.

- Godot 4.8 changed three methods (engine commit 2413ef6ba9): `log` returns twice the x, y and z of
  a quaternion near the identity, and the two spherical cubic interpolations take one cubic in the
  space of the ends' normalized slerp instead of slerping between a cubic around each end. The
  library reads the engine's version once at load and runs the 4.8 code on 4.8 or later.
- The engine's `CMP_EPSILON` is a double literal, so `get_axis`'s `1 - CMP_EPSILON` and `exp`'s
  `theta < CMP_EPSILON` compare in double here too. Division by a length multiplies by its
  reciprocal, as the engine's `operator/` does.
- The spherical cubic first replaces each quaternion by the rotation of its own basis, then makes
  the engine's sign flips, including the `<= 0` test that applies only after the second flip.

Checked against Godot 4.7-stable, 4.8-stable and 4.9-dev by `_check_replaced_quaternions` on the
identity, zero, unnormalized and opposite quaternions, signed zeros, huge components, infinities and
NaNs, `w` a float either side of `1 - CMP_EPSILON`, a vector part either side of `CMP_EPSILON`, dots
a float either side of `slerpni`'s 0.9999 and the shortest arc's `ALMOST_ONE`, parallel and opposite
arcs along each axis, every Euler order and invalid ones, and 1500 random cases.

| Method | Engine call | Replacement |
|---|---|---|
| `Quaternion.inverse` | 2.8 ns | 1.0 ns |
| `Quaternion.slerp` | 19.1 ns | 18.9 ns |
| `Quaternion.get_euler` | 21 ns | 19 ns |
| `Quaternion.log` | 8.8 ns | 4.4 ns |
| `Quaternion.exp` | 10.6 ns | 6.3 ns |
| `Quaternion.spherical_cubic_interpolate` | 339 ns | 249 ns |
| `Quaternion.spherical_cubic_interpolate_in_time` | 335 ns | 252 ns |

On the 4.8 build, where the 4.8 code runs, `log` reads 6.8 ns against 4.7 ns, the spherical cubic
342 ns against 243 ns, and the one in time 344 ns against 247 ns.

`slerp`, `get_euler` and the spherical cubic keep most of their cost in sines, cosines and libm
(`acosf`, `atan2f`, `asinf`, and `sin` in double for `slerp`); the gain is the call overhead and the
inlined Basis round trips.

With math checks on, `inverse`, `slerpni`, `exp`'s axis and both quaternion arguments of the
spherical cubic print an error and give the identity when not normalized, `get_euler` gives a zero
vector, `Quaternion(axis, angle)` with an unnormalized axis gives the identity, the shortest arc from
or to a zero vector prints an error and gives the identity, and an arc that cannot be normalized
prints the engine's warning.

## Plane

`godot/plane.odin` defines every method and constructor, following `core/math/plane.cpp` and
`plane.h`.

- `normalized` divides the normal and the distance by the normal's length, as the engine does,
  rather than multiplying by a reciprocal. With math checks on it warns about a non-finite plane.
- The three-point constructor takes the clockwise cross product and normalizes it as
  `Vector3::normalize` does, with its warning for a normal that cannot be normalized.
- The ray and segment tests compare against `CMP_EPSILON` and `1 + CMP_EPSILON` in single precision,
  and a NaN distance passes them, as in the engine.
- The intersection methods return a Variant holding the Vector3 found, written in place in the
  layout `check_borrow_layout` proves at load, or a nil Variant. This also skips the engine's
  Variant construction and assignment of the result.

Checked against Godot 4.7-stable, 4.8-stable and 4.9-dev by `_check_replaced_planes` on zero,
unnormalized and axis planes, signed zeros, huge and tiny components, infinities and NaNs, collinear
and coincident points, a ray start and a segment crossing a float either side of `CMP_EPSILON`,
`-CMP_EPSILON` and `1 + CMP_EPSILON`, denominators a float either side of `is_zero_approx`'s bound,
a `has_point` tolerance equal to the distance and a float either side, and 1500 random cases.

| Method | Engine call | Replacement |
|---|---|---|
| `Plane.distance_to` | 2.5 ns | 0.6 ns |
| `Plane.intersects_ray` | 8.3 ns | 1.3 ns |
| `Plane.intersect_3` | 10.5 ns | 2.1 ns |
| `Plane.normalized` | 13.2 ns | 1.5 ns |

## AABB

`godot/aabb.odin` defines every method and constructor, following `core/math/aabb.cpp` and
`aabb.h` with the same comparisons, so ties and NaNs fall the same way:

- The longest and shortest axis keep the first of equal sizes.
- The ray test treats only an exact zero direction component as parallel, lets a later axis win a
  tie in entry distance, and sets the entry point exactly onto the face it crosses. It returns its
  start when it begins inside the box, as the engine's bind does.
- `get_endpoint` reads its index as the engine's 32-bit `int`, and prints the engine's error for an
  index outside 0 to 7.
- The segment and ray tests return a Variant written in place, as the Plane intersections do.
- With math checks on, a negative size prints the engine's error, once for a two-box method,
  whichever box is negative.

Checked against Godot 4.7-stable, 4.8-stable and 4.9-dev by `_check_replaced_aabbs` on empty, flat,
negative-size, signed-zero, huge and tiny, infinite and NaN boxes, touching and nested pairs, every
endpoint index and ones out of range, segments and rays along each axis from just outside each face,
ray directions with a component as small as 1e-38, 1500 random cases with points often on a face,
and 500 rays aimed at a box corner, where the axes' entry distances tie.

| Method | Engine call | Replacement |
|---|---|---|
| `AABB.merge` | 3.9 ns | 0.9 ns |
| `AABB.intersects` | 2.9 ns | 1.8 ns |
| `AABB.intersects_plane` | 7.5 ns | 3.0 ns |
| `AABB.intersects_ray` | 12.7 ns | 4.8 ns |

## Rect2 and Rect2i

`godot/rect2.odin` defines every method and constructor of both types, following
`core/math/rect2.h`, `rect2.cpp`, `rect2i.h` and `rect2i.cpp` with the same comparisons.

- `Rect2` matches bit for bit, NaN and signed zero included: a point with a NaN coordinate counts
  as inside, and `grow_individual` adds left and right together before adding them to the width.
- `Rect2i` arithmetic wraps on 32-bit overflow, as the engine's `int` does on x86-64, and
  `get_center` halves the size with truncation toward zero.
- Integer arguments keep only their low 32 bits, as the engine's `int` and `uint32_t` parameters
  do, so a `grow_side` side outside 0 to 3 grows nothing.
- `Rect2i(Rect2)` converts each component as `cvttss2si` does: toward zero, and `INT32_MIN` for
  NaN or a value outside the `int32` range.
- With math checks on, a negative size prints the engine's error, once for a two-rect method,
  whichever rect is negative. `intersection` prints it through its intersection test, as the
  engine's does.

Checked against Godot 4.7-stable, 4.8-stable and 4.9-dev by `_check_replaced_rect2s` and
`_check_replaced_rect2is` on empty, flat, negative-size, signed-zero, huge, infinite and NaN rects,
`int32` limits that overflow, touching and nested pairs, every side and ones out of range, and 1500
random cases for each type, with points often on an edge.

| Method | Engine call | Replacement |
|---|---|---|
| `Rect2.has_point` | 2.5 ns | 1.0 ns |
| `Rect2.intersection` | 3.2 ns | 0.9 ns |
| `Rect2.merge` | 2.6 ns | 0.7 ns |
| `Rect2i.intersection` | 3.2 ns | 0.8 ns |

## Projection

`godot/projection.odin` defines every method, constructor and static `create_*` function,
following `core/math/projection.cpp` and `projection.h`. Results match bit for bit except
`create_perspective`, which takes a sine and cosine.

- Where a double literal in the engine's code widens an expression to double (`/ 2.0`, `* 0.5`,
  `1.0 /`, the double overload of `Math::deg_to_rad`), the replacement computes that step in double
  too. It calls the same libm functions: `atan2f` on floats, `tan` and `atan` on doubles.
- Products such as `-2 * far * near` keep the engine's order, since the first product can overflow
  on its own.
- Plane and eye indices keep only their low 32 bits: a plane outside the enum gives the zero plane,
  and an eye other than 1 or 2 gives the mono projection, or the identity from `create_for_hmd`.
- `get_pixels_per_meter` truncates to `int` as `cvttss2si` does.
- `inverse` runs the engine's Gauss-Jordan elimination with the same pivot swaps and skipped zero
  entries. Each row is held as two four-lane values swapped by value rather than through row
  pointers, so the rows stay in registers.
- A refused frustum (`p_right <= p_left`, `p_top <= p_bottom`, `p_far <= p_near`) or a zero pivot in
  `inverse` (`0.0 == r0[0]` to `0.0 == r3[3]`) prints the engine's error. The result is then what
  the engine returns: the matrix as it stood before the frustum was set, or the matrix itself for a
  singular inverse.

Checked against Godot 4.7-stable, 4.8-stable and 4.9-dev by `_check_replaced_projections` on the
identity, the zero matrix, perspective, orthogonal and asymmetric frustums, a permutation that needs
every pivot swap, matrices singular at each pivot, signed-zero, infinite, NaN and huge entries,
refused frustums, zero aspects and depth ranges, far planes and sizes that overflow in one order of
operations but not another, subnormal sizes, every plane and eye and ones out of range, pixel widths
beyond a C `int`, and 1500 random cases. One random case in five takes most entries from 0, -0, ±1
and ±2, so pivot candidates tie in magnitude.

| Method | Engine call | Replacement |
|---|---|---|
| `Projection.inverse` | 30.5 ns | 12.1 ns |
| `Projection.determinant` | 10.1 ns | 7.5 ns |
| `Projection.get_projection_plane` | 13.8 ns | 2.1 ns |
| `Projection.create_perspective` | 11.1 ns | 5.6 ns |

## Sine and cosine

`godot/trig.odin` computes the sine and cosine of an `f32` correctly rounded: each result is the
float nearest the exact value, checked against MPFR over all 2^32 inputs for both. It follows
CORE-MATH's `sincosf`: the angle is reduced to a multiple of pi/16 plus a remainder in double
precision, a 32-entry sine table and two cubic polynomials in the squared remainder give the pair,
and a separate path handles tiny, huge, infinite and NaN inputs and the four inputs the main path
rounds wrongly. Below pi/4, fdlibm's six-coefficient `sin` and `cos` kernels in double answer
instead, with no reduction and no table. glibc takes the same shortcut; without it, methods fed
small angles ran behind the engine.

The engine calls the C library's `sinf` and `cosf`, which glibc does not round correctly for every
input. So the replacements built on a sine or cosine promise the result of the engine's formula on
correctly rounded sines and cosines, not the engine's bits. Those are `Vector2.from_angle`,
`rotated` and `slerp` of Vector2 and Vector3, the axis-angle and Euler constructors of Basis and
Quaternion, `rotated`, `rotated_local`, `slerp` and `interpolate_with` of Basis, Transform2D and
Transform3D, the Transform2D rotation constructors and `looking_at`, `Quaternion.exp`, `slerp`,
`slerpni` and both spherical cubics, `Projection.create_perspective` and `Color.from_ok_hsl`.

The checks wrap the engine's result of each such call in `_trig`, which accepts up to 16 units in
the last place of the result's largest finite component; the largest seen is 4. `_check_sine_cosine`
checks the pair itself on 4000 seeded angles from 2^-30 to 2^40 and near multiples of pi/2, bit for
bit against GDScript's double `sin` and `cos` rounded to single.

The pair takes 2.7 ns below pi/4 and 4.1 ns above, against 3.8 ns and 4.1 ns for separate calls of
glibc's `sinf` and `cosf`. The methods built on it are at or ahead of the engine, since they take the
pair in one call and skip the call overhead: `Quaternion.from_euler` 7.5 ns against 9.0 ns,
`Basis.from_euler` 11.2 ns against 14.1 ns, `Vector2.from_angle` 2.0 ns against 3.5 ns,
`Vector2.slerp` 12.9 ns against 13.3 ns on 4.7-stable and 14.5 ns on a locally built 4.8.

Three choices in the code are for speed, and each was rechecked against MPFR over all 2^32 inputs:

- The products of the remainder with the table values start beside the polynomials instead of after
  them, which shortens the chain of dependent operations.
- The path below pi/4, above.
- That path computes both polynomials in one two-lane vector, sine in lane 0 and cosine in lane 1,
  because the compiler left to itself emits scalar code for both.

Chain length matters most where the angle comes from `atan2f`, as in `Vector2.slerp`: each call is
one long dependent chain, the processor overlaps fewer than two calls, and every pending operation
costs time.

## Scalar utility functions

`UTILITY_IN_HOUSE` in `tools/odin_bindgen.py` names the 67 scalar `@GlobalScope` math functions
that take and return `float`, `int` and `bool`: the trigonometric and hyperbolic functions and their
inverses, roots, powers, logs and modulos, the `f` and `i` forms of rounding, `abs`, `sign`,
`snapped`, `min`, `max` and `clamp`, the NaN, infinity and approximate-equality tests, and the
interpolation, easing, angle, decibel and wrapping helpers. Each generated `utility_<name>` in
`godot/gen_utility.odin` returns `scalar_<name>` from `godot/utility.odin` instead of calling the
engine.

Each follows `VariantUtilityFunctions` and `Math::`: the same double operations in the same order,
the same domain clamps on `asin`, `acos`, `acosh` and `atanh`, and the same C library calls, which
the engine takes from the host's `libm`. A double converted to an integer, as in `floori` or
`snappedi`, follows `cvttsd2si`, which gives the lowest int64 for NaN or a value out of range;
`step_decimals` truncates to 32 bits first, as the engine's `(int)` cast does. Folded constants,
such as pi / 180 and the decibel factors, are written by their bits. `posmod` by zero logs the
engine's error and returns 0.

Deliberate differences:

- `posmod` and `wrapi` of the lowest int64 by -1 return 0. The engine's integer division traps
  there and the process dies.
- 4.7's `abs` clears the sign of a NaN and 4.8's keeps it; these clear it on both.

Checked against Godot 4.7-stable, 4.8-stable and 4.9-dev by `_check_replaced_utilities` on signed
zeros, NaN, infinities, the domain bounds, huge and subnormal floats, the int64 limits, 400 random
floats and 101 random ints.

`bench/project/bench.gd` times 21 of them, one of each shape; every pair is ahead on both engines.
The plain C library calls gain only the call overhead. `wrapi` divides once where the engine divides
twice: the engine's second remainder only adds the range back to a remainder of the wrong sign.

| Function | Engine call | Replacement |
|---|---|---|
| `sin` | 6.3 ns | 5.7 ns |
| `asin` | 4.8 ns | 2.9 ns |
| `fposmod` | 5.0 ns | 2.2 ns |
| `floori` | 2.4 ns | 0.8 ns |
| `ease` | 8.6 ns | 6.0 ns |
| `cubic_interpolate_angle` | 31.5 ns | 8.2 ns |
| `rotate_toward` | 16.2 ns | 2.5 ns |
| `wrapi` | 2.6 ns | 1.4 ns |
| `clampf` | 2.3 ns | 0.6 ns |

## Variant utility functions

`UTILITY_VARIANT_IN_HOUSE` in `tools/odin_bindgen.py` names the 11 `@GlobalScope` math functions
that take and return a Variant: `abs`, `sign`, `floor`, `ceil`, `round`, `snapped`, `lerp`, `wrap`,
`max`, `min` and `clamp`. Each generated `utility_<name>` returns `variant_utility_<name>` from
`godot/utility_variant.odin`, which switches on the argument types as `VariantUtilityFunctions`
does and computes each case with the code on the rest of this page. Each matches the engine's
ptrcall path, which drops the call error, so a rejected argument does not fail the call.

- `abs`, `sign`, `floor`, `ceil` and `round` take an int, a float or any vector type. An int keeps
  its type through `sign`, and `floor`, `ceil` and `round` return it unchanged. Any other type
  returns the engine's error String, `"Argument \"x\" must be \"int\", \"float\", ..."`.
- `snapped` takes the same types for `x` and an int, a float or the matching vector for `step`. A
  numeric `x` with any other `step` returns the engine's `"step"` error String; a vector `x` with a
  mismatched `step` returns nil.
- `lerp` takes an int or a float, any real vector, Color, Quaternion (by `slerp`), Basis (by
  `slerp`), Transform2D or Transform3D (by `interpolate_with`) for `from`. Other types return the
  `"from"` error String, and a `to` of another type returns nil. The weight is read as the engine's
  `operator double` reads it: nil is 0, a bool or an int its value, a String its `to_float`, any
  other type 0.
- `wrap` of three ints truncates each to 32 bits before `wrapi`, since the engine reads them through
  `Variant::operator int`; any other mix goes through `wrapf`.
- `max` and `min` take only ints and floats and return nil otherwise. They keep the engine's
  comparisons, `kept < y` for `max` and `y < kept` for `min`, so a NaN never replaces the kept value
  and a NaN first argument stays.
- `clamp` compares ints, floats and Strings in house through `array_less`. Any other pair goes
  through the engine's `<` and `>` operators, as the engine's `clamp` does, and a pair the engine
  refuses to compare returns nil.

Checked against Godot 4.7-stable, 4.8-stable and 4.9-dev by `_check_variant_utilities` over ints,
floats with NaN, infinities and signed zeros, every vector type, Colors, Quaternions, Bases,
Transforms and other Variant types, comparing results by type and by `var_to_bytes`. Six are
benched; every pair is ahead on both engines, and the vararg `max` gains most.

| Function | Engine call | Replacement |
|---|---|---|
| `floor` of a float | 8.6 ns | 0.9 ns |
| `lerp` of a Vector3 | 11.1 ns | 3.4 ns |
| `clamp` of ints | 21.8 ns | 2.7 ns |
| `max` of three floats | 81.2 ns | 2.9 ns |
| `wrap` of ints | 14.8 ns | 2.6 ns |
| `snapped` of a Vector2 | 11.3 ns | 2.5 ns |

## Identity utility functions

`UTILITY_VARIANT_IN_HOUSE` also names the eight functions that name or identify a value. Their
`variant_utility_<name>` lives in `godot/utility_identity.odin`.

- `typeof` returns the Variant's type tag.
- `type_string` and `error_string` read only the low 32 bits of their argument, as the ptrcall's
  enum does, so `1 << 40` names type `Nil` and error `OK`. The names come from tables keyed by
  `Variant::Type` and `Error`. `type_string` makes each name's String on its first call and keeps
  it, as `intern` keeps its names, so each later call adds a reference. A type out of range goes to
  the engine, which logs its error (worded differently in 4.7 and 4.8) and returns
  `"<invalid type>"`. An error code out of range returns `"(invalid error code)"`.
- `rid_from_int64` wraps the int as the RID's id.
- `is_instance_id_valid`, `instance_from_id` and `is_instance_valid` look the id up through the
  interface's `object_get_instance_from_id`, which owns ObjectDB. `is_instance_valid` needs an
  Object Variant with a nonzero id. A freed object's id gives null. The engine logs
  `get_instance (./core/object/object.h)` for id `-1`; the errors-main goldens hold it.
- `is_same` follows `Variant::identity_compare`. The types must match. An Object compares instance
  ids, and an Array, a Dictionary or a packed array compares its storage. AABB, Transform2D, Basis,
  Transform3D and Projection compare their components under `Math::is_same`. Every other type
  compares as `hash_compare` does, so a NaN equals a NaN; Callable, Signal and NodePath go through
  the interface's `variant_hash_compare`.

Checked against Godot 4.7-stable, 4.8-stable and 4.9-dev by `_check_variant_utilities`: `typeof`,
`is_instance_valid` and `is_same` over every pair of a pool (every Variant type, a live node, a
RefCounted, a freed object, shared and duplicated containers, NaN heap types, Callables, a Signal,
NodePaths and RIDs); `type_string` and `error_string` over every value in range and values past 32
bits; the id functions over live, freed, zero and negative ids.

| Function | Engine call | Replacement |
|---|---|---|
| `typeof` of a Vector3 | 1.7 ns | 0.1 ns |
| `is_same` of two Vector3 | 4.0 ns | 3.1 ns |
| `is_instance_valid` of an object | 3.5 ns | 2.2 ns |
| `type_string` | 22.8 ns | 2.4 ns |

## String conversion utility functions

`str`, `type_convert`, `var_to_str` and `str_to_var` are in `UTILITY_VARIANT_IN_HOUSE` too. All are
checked against Godot 4.7-stable and a locally built 4.8 by `_check_variant_utilities`.

### str

`variant_utility_str` in `godot/variant_text.odin` writes the text `Variant::stringify` gives,
joining its arguments with no separator; `variant_stringify` and every other caller of a Variant's
text use it too. Characters go into a 256-character stack buffer, which moves to the heap when it
fills, and are copied once into the String.

- A float, and each element of a packed float array of either width, goes through
  `String::num_real` of a double. A whole number in the 64-bit range is written as an int with
  ".0" after it. Any other number gets 14 places, less its power of ten when it is past 10.
- The components of Vector2, Vector3, Vector4, Plane, Quaternion and the types built from them go
  through `String::num_real` of a float. The whole-number check is made in floats. The place count
  is 6, less `floor(log10f(|x|))` past 10, and a count below zero means `String::num`'s default.
  Plane's `D` and Quaternion's components have no ".0".
- Color's components go through `String::num` with 4 places.
- Basis and Transform3D are written as columns, reading each column across the stored rows.
- Inside an Array, a Dictionary or a packed array, a String, a StringName (`&`) or a NodePath (`^`)
  is C-escaped and quoted, following `stringify_variant_clean`.
- A Dictionary follows its insertion order through the HashMap's links.
- Arrays are reread at each element, as the engine's `p_vec[i]` does, so an element whose text
  resizes the Array reads it as the engine does.
- Past 100 nested Arrays or Dictionaries, the engine's `ERR_FAIL_COND_V_MSG` error is logged with
  its 4.7 or 4.8 condition text and line, and the text is `"[...]"` or `"{ ... }"`.
- The engine's `variant_stringify` still writes an Object (its `to_string` may be a script
  override), a Callable, a Signal, and a Dictionary while `dict_layout_known` is unproven, one
  value at a time. A NodePath's text comes from `string_new_from_node_path`, which writes it in
  house when its layouts are proven.

The check covers every type; twenty reals in every float-built type, including whole numbers,
fractions, values past 10 and past 1e15, the 64-bit limits, tiny values, NaN and both infinities;
Strings, StringNames and NodePaths holding every C escape; empty, nested and mixed containers; an
Array nested 121 deep, and an Array and a Dictionary that each hold themselves; live and freed
objects, a Callable and a Signal; and one call with several arguments. The six recursion errors this
adds, three from each side, are held in the errors-main goldens.

| Function | Engine call | Replacement |
|---|---|---|
| `str` of a float | 142.8 ns | 38.6 ns |
| `str` of a Vector3 | 419.7 ns | 57.1 ns |
| `str` of `[1, "a", 2.5]` | 469.5 ns | 61.6 ns |

### type_convert

`variant_utility_type_convert` in `godot/utility_convert.odin` returns what the target type's
`Variant::operator T()` in `core/variant/variant.cpp` makes of the value:

- A value of the target type comes back as a copy, which keeps a typed Array's type. A freed
  Object is the exception: `Variant(Object *)` reads the id that `~Object` cleared, so the result
  is an OBJECT with no id.
- `bool` is the negation of `Variant::is_zero`, which `variant_is_zero` computes in house. A type's
  default under `==` is zero, so -0 is zero and NaN is not. Empty Strings and containers, null
  Callables and Signals, and freed or null Objects are zero too.
- `int` and `float` take bools, ints, floats and Strings, through `String::to_int` and
  `String::to_float`. A float truncates as x86-64 does. Every other type gives 0.
- The six vector types convert among themselves component by component, with 0 for missing
  components. Rect2 and Rect2i convert to each other.
- Basis, Quaternion, Transform2D, Transform3D and Projection follow the engine's table. A
  Quaternion of a Basis that is not a rotation logs the engine's error, as `Basis::get_quaternion`
  does in a debug build.
- A Color comes from a String through `color_new_from_string`, or from an int through `Color::hex`
  of its low 32 bits. A StringName or NodePath comes from a String.
- An Array comes from a packed array, element by element. A packed array comes from an Array or
  another packed array through its constructor from an Array, which converts each element.
- Any other source gives the target type's default; an Object target gives a null Object, not nil.
- A type out of range returns the value as it is. Only the low 32 bits of the type count.

Three cases stay with the engine: `TYPE_MAX`, whose error 4.7 and 4.8 word differently; an RID from
an Object, which calls the object's `get_rid`; and a conversion whose layouts are not proven.

The check converts the values of the other checks, and 74 more, to every type and to four types out
of range: zeros, NaNs, reals past the int range, numeric and color Strings, typed Arrays, every
packed array, and live, freed and null objects. Left out are a Quaternion of a non-rotation Basis,
since it logs, and an RID of a freed Object, which the engine cannot convert without reading freed
memory. The Strings that are not colors log "Invalid color name" from both sides, and the errors-main
goldens count those errors.

| Function | Engine call | Replacement |
|---|---|---|
| `type_convert` of a float to int | 9.7 ns | 5.5 ns |
| `type_convert` of a Vector2i to Vector3 | 10.7 ns | 5.9 ns |
| `type_convert` of a PackedInt32Array to Array | 57.3 ns | 37.2 ns |

### var_to_str

`variant_utility_var_to_str` in `godot/utility_var_text.odin` writes what
`VariantWriter::write_to_string` gives with no pretty print and in compat mode, which 4.7 and 4.8
write alike for every value it handles:

- A real goes through `rtos_fix`: 0 for either zero, `inf_neg` for negative infinity, and
  otherwise `String::num_scientific` of a float when the double holds a float exactly, else of the
  double. `num_scientific` shares its grisu2 digits with `string_num_scientific`. A float gets
  ".0" unless its text has a '.' or an 'e', or is `inf` or `nan`. `inf_neg` does get it, as the
  engine's own check lets it.
- A String is quoted with only `\` and `"` escaped. A StringName is `&` and a NodePath is
  `NodePath(` around the C-escaped text, as are a PackedStringArray's elements.
- The math types write their reals in memory order. A PackedByteArray writes its bytes as ints, the
  compat form, not base64.
- Arrays are `[a, b]`. Dictionaries are `{}` or one `key: value` per line, sorted by
  `StringLikeVariantOrder`: Strings and StringNames by their characters, any other pair by type and
  then value. A typed container wraps this in `Array[T](...)` or `Dictionary[K, V](...)`.
- A null or freed Object writes `null`. An RID writes `RID()` or `RID(id)`, a Callable
  `Callable()`, and a Signal `Signal()`.

The engine's `var_to_str` takes the whole value for a live Object, whose properties and Resource
paths it reads; a container typed by a script; a Dictionary whose keys do not sort strictly, such
as a NaN or a key of another type; nesting past 100, which logs; and any value whose layouts are
not proven.

The check covers the `str` values that do not hold themselves, plus Arrays nested 100 deep, typed
Arrays and Dictionaries, Dictionaries with mixed, NaN and nested keys, escaped Strings, StringNames
and NodePaths, reals at the edges of float and double, both infinities, NaN, and PackedByteArrays
of one to four bytes.

| Function | Engine call | Replacement |
|---|---|---|
| `var_to_str` of a float | 65.4 ns | 35.0 ns |
| `var_to_str` of a Vector3 | 295.7 ns | 74.2 ns |
| `var_to_str` of `{"b": 2.5, "a": 1}` | 563.1 ns | 102.7 ns |

### str_to_var

`variant_utility_str_to_var` in `godot/utility_var_parse.odin` reads the text as
`VariantParser::parse` reads a `StreamString`, which 4.7 and 4.8 parse alike. Only the first value
is read; text after it is ignored.

- Tokens follow `get_token`. Anything up to `' '` is whitespace, and `;` starts a comment that runs
  to the end of the line. `#` and its hex digits are a Color through `Color::html`, so a `#` color
  at the very end of the text reads as the end of the text and gives null, as the engine's does.
- `"` starts a String, and `&"` or `@"` a StringName. The escapes are `\b \t \n \f \r \uXXXX
  \UXXXXXX`, and UTF-16 surrogate escapes pair. Any other character after `\` is itself.
- A number is an int unless it has a `.` or an exponent. An int wraps only when the last digit
  passes `INT64_MAX`, as `String::to_int` does. A float goes through `runes_parse_float`.
- The words are `true`, `false`, `null`, `nil`, `inf`, `-inf`, `inf_neg` and `nan`.
- The constructors of the math types, Color, NodePath, RID, Signal, Callable and every packed array
  are read under their current and old names. Their numbers are converted to the element type as a
  Variant converts. A PackedByteArray takes base64 or a list of numbers. Constructors and byte
  lists refuse a trailing comma; a PackedStringArray, an Array and a Dictionary accept one.
- In a Dictionary, a later key equal to an earlier one sets its value.

The engine's `str_to_var` reads the whole text again for:

- any text it fails to parse, since it decides the partial value;
- a string character whose append logs an error: 0, a lone surrogate, or one past U+10FFFF;
- an int with a digit past `INT64_MAX / 10`, and a float whose exponent the engine clips with a
  warning;
- a `#` color that `Color::html` refuses;
- base64 that the engine's `ascii()` changes or that mbedtls refuses;
- a float outside the range of an int32, a byte or an RID, which the engine casts as C++ leaves
  undefined;
- a NodePath that `node_path_parsed` leaves to the engine;
- Object, Resource, SubResource, ExtResource and typed Array and Dictionary constructors;
- nesting past 256;
- any text whose layouts are not proven.

The check reads back what `var_to_str` wrote for its own values, except Objects, which the engine
would create anew, and about 200 texts written by hand: whitespace, comments, the int limits, floats
with and without exponents; every word, and every escape with paired, lone and doubled surrogates;
unterminated Strings and `#` colors at the end of the text and before a space; Arrays and
Dictionaries with trailing commas, repeated and String-against-StringName keys, and nesting 250 and
300 deep; every constructor and old name, with wrong counts, ints that wrap and floats out of range;
every packed array, with base64 that is padded, spaced, split by line ends, empty and invalid; text
after the value, and embedded NULs.

| Function | Engine call | Replacement |
|---|---|---|
| `str_to_var` of `"-2.375"` | 51.2 ns | 20.2 ns |
| `str_to_var` of `"Vector3(1.5, -2, 0.25)"` | 224.8 ns | 74.2 ns |
| `str_to_var` of what `var_to_str` writes for `{"b": 2.5, "a": 1}` | 255.2 ns | 134.5 ns |

## Hash utility function

`hash` is in `UTILITY_VARIANT_IN_HOUSE`. Its `variant_utility_hash` in `godot/variant_hash.odin`
gives what `Variant::recursive_hash` gives, through `variant_hash`, the same hash the container
hash loops use. It covers every type except Object.

- The real math types and Color run the murmur3 chain from the seed over their components in memory
  order, then fmix32. Each float hashes -0 as 0 and every NaN as the quiet NaN. The integer vectors
  and Rect2i hash their components as u32.
- Packed byte, int32 and int64 arrays go through `hash_murmur3_buffer` over their bytes. An empty
  one gives `hash_murmur3_one_64(0)`, which has no fmix32.
- A packed float32 array chains its floats, and a packed float64 array its doubles, both with
  fmix32. Each empty one hashes a single zero.
- Packed String, vector and Color arrays chain their elements and get fmix32 only when not empty.
- A Signal hashes its object ID from its name's hash.
- A Callable uses its stored hash. A custom Callable goes to the engine, since it hashes itself.
- A NodePath returns its cached hash. When the cache is empty, `node_path_fill_hash` computes the
  djb2 of its names joined with `/` and its subnames joined with `:`, as
  `NodePath::_update_hash_cache` does, hashes the pair, inverts the result for a relative path, and
  stores it in the cache as the engine does.

`_check_variant_utilities` compares `hash` with the engine's on every value of the conversion and
text checks; -0, NaN and NaN with a payload in each real type; each empty packed array; Strings with
a NUL, custom Callables and Signals; Arrays and Dictionaries that hold math types; byte arrays of 0
to 9 bytes, to reach every tail length; and eleven fresh NodePaths, whose cache is empty (empty,
absolute, relative and `..` paths, subnames, non-ASCII names). The engine then hashes each NodePath
again from the cache the replacement filled.

| Value hashed | Engine call | Replacement |
|---|---|---|
| Vector3 | 4.0 ns | 3.4 ns |
| PackedByteArray of 64 bytes | 13.3 ns | 11.7 ns |
| Array of 8 Vector2 | 32.3 ns | 30.7 ns |

The 64-byte row ties at the murmur3 floor: the hash is bound by its serial chain on `h`, in both.

- `murmur3_buffer` hashes four blocks per pass. One block per pass ran behind 4.8 (12.9 ns against
  12.1 ns), and eight per pass was slower than four.
- `variant_hash` takes the packed byte and int arrays first, inline; one more out-of-line call level
  cost about 2.7 ns.
- A lone Vector2 or Vector3 goes through `vector_variant_hash`, which folds -0 and NaN with integer
  selects on the float bits. Its words sit in general registers, where `murmur3_one_float`'s float
  compares cost a move to a vector register and two branches per component (4.9 ns for the
  Vector3). Array elements keep the compares: on floats loaded from memory, LLVM's SLP pass moves
  the selects to vector registers, and the Array of 8 Vector2 took 35 ns.
- `variant_utility_hash` stays out of line under `HASH_TUNING`. Inlined, the caller's tuning
  rotates by `shld`, and the Vector3 took 4.3 ns.

## Binary serialization utility functions

`var_to_bytes` and `var_to_bytes_with_objects` are in `UTILITY_VARIANT_IN_HOUSE`. Their
`variant_utility_var_to_bytes*` in `godot/variant_bytes.odin` write what `encode_variant` writes.
`bytes_put` walks the value twice: once to count its bytes and once to write them into a
PackedByteArray of exactly that size, as `VariantUtilityFunctions::var_to_bytes` does.

- Each value starts with a little-endian u32 header: its type, with bit 16 set for an int outside
  int32 and for a float that a float32 does not hold exactly, NaN included. Those take 8 bytes.
- Strings and StringNames are their UTF-8 byte count, the bytes, and zeros up to a multiple of 4.
  Each String of a PackedStringArray also gets a 0 byte, which is counted.
- A NodePath is its name count with the top bit set, its subname count, 1 when absolute, then the
  names and subnames as text. A Signal is its name and its object ID. A Callable is a header alone.
- The math types and the packed arrays are copied as they sit in memory. Byte arrays are padded.
- A typed Array or Dictionary marks the kind of each element type in the header and writes it
  after: the builtin type, or the class name, which is `EncodedObjectAsID` unless Objects are in
  full.
- Dictionary entries follow insertion order. A null Object is written as nil.

The engine takes the whole value for a live Object, a container type with a script when Objects are
in full, a character above U+1FFFFF (which its UTF-8 encoder replaces with an error), nesting past
1024, and any value whose layouts are not proven.

`_check_variant_utilities` compares both functions with the engine's on every hashed value, on ints
and floats on each side of the 32-bit limits, on null and live Objects, on NodePaths, and on Arrays
and Dictionaries typed with a builtin type, a class and a script.

| Function | Engine call | Replacement |
|---|---|---|
| `var_to_bytes` of a Vector3 | 26.9 ns | 11.7 ns |
| `var_to_bytes` of a String of 33 ASCII characters | 115.9 ns | 70.3 ns |
| `var_to_bytes` of `{"b": 2.5, "a": 1}` | 193.9 ns | 39.2 ns |

`bytes_to_var` and `bytes_to_var_with_objects` live in the same file and read back what
`decode_variant` reads. `unbytes_put` builds each value straight into its place: an element goes
into the Array's own storage, sized from the count up front.

- A header with bit 16 set holds doubles for the math types and packed vector arrays. They become
  32-bit reals. Colors are always 32-bit.
- Text ends at its first 0 byte, as `String::append_utf8` ends it. `utf8_text_until` reads eight
  ASCII bytes at a time, and `get_string_from_utf8` shares it.
- A packed byte array counts its padding even past the end of the buffer, so the next value in a
  container reads from there and fails, as the engine's does.
- A NodePath with no names, no subnames and a relative path is the empty NodePath.
- Bytes after the value are ignored.

The engine takes the whole buffer for:

- any buffer it rejects, where it prints its error;
- text that is not strict UTF-8 or that starts with a byte order mark;
- an Object other than a null one, which it builds as an `EncodedObjectAsID` or instantiates;
- a typed container of Objects with elements, or typed with a script when Objects are in full;
- an element, key or value of a typed container that is not exactly its type, which the engine
  converts or rejects;
- a NodePath in the obsolete format, and nesting past 1024;
- any value whose layouts are not proven.

`_check_variant_utilities` decodes every encoded value that holds no live Object, through both
functions for the bytes without Objects and through `bytes_to_var_with_objects` for those with
them, plus text after a byte order mark, an int in an `Array[float]` and bytes after the value.

| Function | Engine call | Replacement |
|---|---|---|
| `bytes_to_var` of a Vector3 | 22.1 ns | 10.0 ns |
| `bytes_to_var` of a String of 33 ASCII characters | 57.2 ns | 20.8 ns |
| `bytes_to_var` of `{"b": 2.5, "a": 1}` | 189.2 ns | 99.8 ns |

## Dynamic Variant operations

`variant_get_index`, `variant_set_index`, `variant_booleanize`, `variant_can_convert` and
`variant_has_member` in `godot/variant.odin` answer in house first. The index work lives in
`godot/variant_index.odin` and follows `core/variant/variant_setget.cpp`:

- The vectors, Quaternion and Color take indices from 0 to their component count, with no
  negatives. A set checks the index, then that the value is an int or a float. An int component
  takes a float as C casts it on x86, so NaN and out-of-range floats become the lowest integer.
- Packed numeric arrays count a negative index from the end and check the index before the type.
  The packed Vector, Color and String arrays check the type first.
- An Array counts a negative index from the end. A read-only Array refuses a set as out of range.
- A String reads a one-character String. A set takes a String: an empty one removes the character,
  any other sets it to its first character.
- A Dictionary reads and writes the entry with the int key.
- Transform2D, Basis and Projection read a column. The engine's setter for these does not stop
  after its type check fails: it stores the value's raw bytes as a column and reports success. The
  replacement does the same, bit for bit.
- A type that takes no index is not valid and not out of range.

`variant_booleanize` is `!variant_is_zero`. `variant_can_convert` reads `CAN_CONVERT` and
`CAN_CONVERT_STRICT`, tables of the engine's `Variant::can_convert` and `can_convert_strict`.
`variant_has_member` matches the member against the builtin type's member list, held as static
StringNames made at load; the engine interns every StringName, so a match is a pointer compare.

The engine takes the whole operation for a Dictionary key its lookup leaves to the engine, a value
or an add `dict_stored_set` leaves to it, an Array value `array_value_fits` leaves to it, a failed
allocation, any type outside the Variant types, and any value whose layouts are not proven.

`_check_variant_utilities` compares every get and set with the engine's on every indexed type, on
types that take no index, on indices from -6 to 5 and past any size, and with values of every type,
each set on its own copy. It compares `booleanize` on those values and on zeros, empty values,
identity matrices, null and live Objects, and empty Callables and Signals; `can_convert`, strict and
not, on every pair of types; and `has_member` of every type over every member name, near misses, an
empty name and a non-ASCII one.

| Function | Engine call | Replacement |
|---|---|---|
| `variant_get_index` of [3] of a PackedFloat32Array of 8 | 11.08 ns | 1.92 ns |
| `variant_get_index` of [-2] of an Array of 8 floats | 13.49 ns | 2.42 ns |
| `variant_set_index` of [3] of the PackedFloat32Array | 4.05 ns | 1.73 ns |
| `variant_booleanize` of a String | 5.48 ns | 1.90 ns |
| `variant_can_convert` strict, String to int | 3.56 ns | 0.56 ns |
| `variant_has_member` of Vector2 for `y` | 2.07 ns | 0.94 ns |

### Named members

`variant_get_named` and `variant_set_named` also answer in house first, following
`variant_setget.cpp`:

- The vectors and Quaternion have x, y, z and w; Plane has x, y, z, d and normal; Rect2, Rect2i and
  AABB have position, size and end; Transform2D has x, y and origin; Basis has x, y and z, each a
  column; Transform3D has basis and origin; Projection has x, y, z and w, each a column.
- Getting end gives position + size. Setting end keeps the position and sets size = end - position.
- A number member takes an int or a float, converted as C converts it to the member's type, so an
  int member takes a float as C casts it on x86. Any other member takes only its own type.
- Color has r, g, b and a; r8, g8, b8 and a8; and h, s and v. r8 to a8 read
  `int32_t(CLAMP(roundf(x * 255), 0, 255))`, so NaN reads as the lowest integer, and set
  `CLAMP(value, 0, 255) / 255`. h, s and v follow the engine's MIN and MAX templates, so a NaN
  component picks the same branch. A set of h, s or v reads the other two back and calls `set_hsv`
  with them.
- A Dictionary reads the value at the name as a StringName key, which finds a String key with the
  same text. A missing key is not valid. A set stores at that key through `dict_stored_set`.
- A type with no members, or an unknown name, refuses a set.

The engine still answers an Object's property; `ok_hsl_h`, `ok_hsl_s` and `ok_hsl_l` of a Color,
which need its OK HSL conversion; a get of a name that is not a member, which the engine answers
with a Callable when the name is a method; and a Dictionary key or value that `dict_lookup` or
`dict_stored_set` leaves to the engine.

`_check_variant_utilities` gets every member name on every type with members, on Colors that take
each hue, saturation and byte branch, on NaN and -0.0 components, on Dictionaries keyed by String
and StringName, on types with no members and on an Object. It sets each of those to ints, floats,
out-of-range values, NaN and a value of each member type, each set on its own deep copy, and
compares the results as bytes; a Dictionary compares its values with NaN unequal to itself.

| Function | Engine call | Replacement |
|---|---|---|
| `variant_get_named` of Vector2 for `y` | 9.90 ns | 2.51 ns |
| `variant_set_named` of Color for `r8` to 200 | 4.43 ns | 3.28 ns |
| `variant_get_named` of a Dictionary of 8 String keys for `y` | 24.01 ns | 8.44 ns |

`member_set` handles a Color before it reads the data word as a heap pointer for the heap types.
Otherwise LLVM hoists that 8-byte read above the type switch, where it waits on the previous set's
4-byte channel store; the Color row took 4.96 ns that way.

### Keys and copies

`variant_has_key` and `variant_duplicate` also answer in house first, following `Variant::has_key`
and `Variant::duplicate`:

- `has_key` of a Dictionary looks the key up through `dict_stored_has`, which checks a typed key
  the way `Dictionary::has` does and finds a String key with a StringName of the same text. A type
  other than Dictionary and Object is not keyed: `has` and `valid` are both false.
- `duplicate` of an Array or Dictionary copies it through `array_stored_duplicate` or
  `dict_stored_duplicate`, shallow or deep. A shallow copy shares each nested container with the
  original.
- `duplicate` of any type that holds no container gives a copy of the Variant itself.

The engine still answers `has_key` of an Object and a Dictionary key `dict_stored_has` leaves to
it; `duplicate` of an Object, which duplicates a Resource and returns any other Object itself;
`duplicate` of a packed array, whose Variant holds a reference only the engine can make; and an
Array or Dictionary the stored duplicates leave to the engine, such as an Array typed by a script.

`_check_variant_utilities` asks `has_key` of Dictionaries keyed by String, StringName, ints and
floats, a typed Dictionary, an Object and types that are not keyed, for present and missing keys. It
duplicates a value of each kind, shallow and deep, and compares each copy with the engine's as
bytes, and on whether the copy, and each container element of an Array copy, shares storage with
the original.

| Function | Engine call | Replacement |
|---|---|---|
| `variant_has_key` of a Dictionary of 8 String keys for `y` | 10.53 ns | 7.97 ns |
| `variant_duplicate` of an Array of 8 floats | 28.08 ns | 11.45 ns |
| `variant_duplicate` of a Dictionary of 8 String keys | 330.03 ns | 156.93 ns |
| `variant_duplicate` of a String | 14.67 ns | 4.02 ns |

### Operators

`variant_eval` computes `a op b` in house when both operands are null, bool, int or float, from the
engine's operator table in `variant_op.cpp`:

- Two ints add, subtract and multiply with wrapping, divide and take the modulo truncated, shift
  and combine bitwise. The minimum int divided by -1 gives the minimum, and its modulo gives 0, as
  4.8's engine gives them; 4.7's engine traps on both.
- An int with a float, or two floats, compute in doubles. A power is the double `pow`, and two ints
  truncate it as `cvttsd2si` does. These pairs take `+ - * /` ahead of the operator switch: the
  tags INT and FLOAT are 2 and 3, so one test per operand admits both.
- Two ints compare as ints, an int and a float as doubles, and two bools as ints. Null equals only
  null and orders against nothing. A bool neither compares nor orders against a number. Two bools
  take `<=` and `>=` only from 4.8 on.
- `and`, `or`, `xor` and `not` read each operand's truth: null is false, and a number is true when
  it is not zero, so NaN is true. Null with null takes `or` only.
- A unary operator takes a nil second operand; any other second operand is invalid, as in the
  engine.
- Any pair or operator the table does not register answers false, with a nil result.

A vector, Vector2 through Vector4i, is computed in house with a vector of its own type, a scalar or
null:

- Two vectors of one type add, subtract, multiply and divide by component, and two int vectors take
  the modulo. Int components wrap, and divide and take the modulo as the engine's
  `division_no_overflow` and `modulo_no_overflow` do: the minimum i32 divided by -1 gives the
  minimum, and its modulo gives 0. 4.7's engine traps on both.
- A float vector multiplies by an int or a float on either side and divides by one on the right,
  the scalar converted to an f32 first. An int vector takes an int truncated to its low 32 bits; it
  takes a float by turning into its float vector, with the float converted to an f32.
- Two vectors of one type compare by component in order: the first unequal pair, with NaN unequal
  to everything, orders them strictly, and the last pair takes the operator itself.
- `-` negates each component, `+` keeps the vector, and `not` is true when every component is zero,
  a negative zero included.
- A vector never equals null.

A String or StringName is computed in house with the other, with null, and with any other type:

- `+` joins the texts of two Strings, two StringNames or one of each into a String. An empty side
  gives a copy of the other, sharing its storage, as `String::operator+` does.
- `==` and `!=` compare the texts across both types, and `in` finds the left text in the right
  one, an empty left text found nowhere, as `String::find` answers.
- `<`, `<=`, `>` and `>=` take two Strings, compared by character code, or two StringNames,
  compared by the address of their interned data as `StringName::operator<` does. A String with a
  StringName does not order.
- `not` is true for the empty String and the empty StringName.
- A String or StringName never equals null, and with a type the table does not pair it with, an
  int or a vector, it is invalid.
- `in` a Dictionary looks the key up, `in` an Array finds an equal element, and `in` a
  PackedStringArray finds an equal text, each in place, with the String or StringName as it is.

The engine still answers:

- an int divided by zero, or its modulo by zero, and a shift of a negative int, by a negative count
  or by 64 or more, each of which the engine reports as an error String;
- an int vector divided by a zero component, int or float, or its modulo by one, which the engine
  reports as an error String;
- `%` with a String or StringName on the left, which formats;
- `in` an Object, which asks the Object, and an Array or Dictionary lookup the in-place readers
  decline;
- any pair with an operand of another type, such as an Array, two vectors of different types, or
  `in` a scalar or vector.

`_check_variant_utilities` runs every operator on every pair of 25 operands: null, both bools, ints
at the edges of the range, of each sign and zero, floats with NaN, infinities and a negative zero,
and a String, a Vector2 and an Array. It also runs them on every pair of 16 vectors of each type,
with zero, negative zero, NaN, infinite and wrapping components, and on each vector with 19 scalars
on either side; and on every pair of 10 Strings and StringNames, empty, sharing prefixes and outside
the BMP, and on each with null, scalars, a vector, an Array, a Dictionary, a PackedStringArray and
an Object on either side. It compares each answer with the engine's on the flag, the type and the
bytes.

| Function | Engine call | Replacement |
|---|---|---|
| `variant_eval` of int 7 + int 35 | 7.32 ns | 1.96 ns |
| `variant_eval` of float 2.5 * int 4 | 7.90 ns | 2.72 ns |
| `variant_eval` of float 0.7 < float 2.3 | 7.21 ns | 3.54 ns |
| `variant_eval` of int 4 == float 4.0 | 7.25 ns | 3.89 ns |
| `variant_eval` of Vector2 + Vector2 | 8.02 ns | 3.34 ns |
| `variant_eval` of Vector3 * float 0.5 | 8.35 ns | 3.54 ns |
| `variant_eval` of Vector2i < Vector2i | 7.26 ns | 3.55 ns |
| `variant_eval` of String + String | 41.73 ns | 21.26 ns |
| `variant_eval` of String == StringName | 10.29 ns | 6.45 ns |
| `variant_eval` of "b" in String | 13.19 ns | 9.25 ns |
