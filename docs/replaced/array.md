# Array

Part of the [replaced builtin methods](../replaced.md) log, which holds the check and bench procedure.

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
The engine column makes, reads back and destroys its values through the engine, as the
[bench procedure](../replaced.md#benching-every-replacement) describes.

| Method | Engine call | Replacement |
|---|---|---|
| `Array.size` | 2.3 ns | 1.5 ns |
| `Array.get` | 8.6 ns | 2.5 ns |
| `Array.pick_random` of 64 ints | 7.2 ns | 5.8 ns |
| `Array.find` on ints | 107 ns | 23 ns |
| `Array.find` on Strings | 65 ns | 17 ns |
| `Array.set` | 11.5 ns | 3.2 ns |
| `Array.set` of a RefCounted into an `Array[RefCounted]` | 14.6 ns | 11.9 ns |
| `Array.fill` of 64 ints | 148 ns | 52 ns |
| `Array.reverse` of 64 ints | 49 ns | 19 ns |
| `Array.push_back` then `pop_back` on 64 ints | 15.6 ns | 4.2 ns |
| `Array.insert` then `remove_at` at 32 of 64 ints | 32.6 ns | 26.2 ns |
| `Array.push_back` of 64 ints from empty, then `clear` | 644 ns | 377 ns |
| `Array.push_back` onto a shallow `duplicate` of 64 ints | 198 ns | 111 ns |
| `Array.push_back` onto a shallow `duplicate` of an `Array[int]` of 64 | 200 ns | 68 ns |
| `Array.duplicate` of 64 ints | 21.4 ns | 11.7 ns |
| `Array.slice` of every other one of 64 ints | 204 ns | 55 ns |
| `Array.resize` of an `Array[int]` from empty to 64, then `clear` | 86 ns | 69 ns |
| `Array.append_array` of an `Array[int]` of 64 onto one of 1, then `clear` | 217 ns | 42 ns |
| `Array.assign` of an Array of 64 | 6.0 ns | 3.2 ns |
| `Array.assign` of 16 ints into an `Array[float]` | 150.7 ns | 51.5 ns |
| `Array.assign` of 16 RefCounted into an `Array[RefCounted]` | 48.0 ns | 17.2 ns |
| `Array.min` of 64 ints | 229 ns | 37 ns |
| `Array.assign` then `sort` of 64 ints | 2863 ns | 346 ns |
| `Array.assign` then `sort` of 64 Strings | 4691 ns | 1017 ns |
| `Array.bsearch` in 64 sorted ints | 38.2 ns | 5.0 ns |
| `Array.hash` of 64 ints | 148 ns | 109 ns |
| `Array.get_typed_class_name`, destroyed | 9.2 ns | 3.1 ns |
| `Array.make_read_only` of a new Array, destroyed | 23.1 ns | 18.0 ns |
| `Array.duplicate_deep` of 64 ints, destroyed | 444 ns | 203 ns |

Timings are from `bench/build.sh`: `get` of element 40 and `find` of 40 in an Array of the ints 0
to 63, `find` of "12" in an Array of the Strings "0" to "15", and `set` of element 40 of the ints
to 40. On a 4.8 source build the `set` call takes 8.3 ns. Storing a String or StringName over that
int and then the int back takes 12.0 ns against 18.0 ns for the two engine calls, and on a 4.8
source build 9.4 ns against 17.4 ns: the first store is in place, and the second releases the
String through the engine's Variant destructor and stores the int in place. The RefCounted row sets
element 40 of an `Array[RefCounted]` of 64 to each of two held RefCounted in turn; on a 4.8 source
build it takes 14.0 ns against 14.7 ns. The replacement is the slower one: one engine Variant copy
and one engine Variant destructor call, which take the new reference and give up the old, are most
of its time, and the engine makes the same two steps inside its one call. `RefCounted::reference`
and `unreference` run the script instance's, the extension's and the instance bindings' callbacks,
so they stay the engine's. A 16-byte load of the copy's two value words stalled on the engine's
8-byte stores of them and took half of `array_set`'s own time, and an `object_cast_to` per set
another; with both gone the replacement went from 17.9 ns to 15.8 ns. The copy and its
release sit out of line (`array_stored_replace`): inlined into `array_set`, they made LLVM keep the
value in memory, copied as one 16-byte load that waited on the caller's stores, and the int `set`
went from 2.9 ns to 6.7 ns. The by-value copy of the new value on entry did the same: read as one
16-byte load over the caller's 8-byte stores, it held the int `set` at 7.0 ns, and the String and
StringName pairs at 15 ns. `array_stored_set` and the find, count, replace and insert paths take it
through `variant_reload`, which reads the tag and each word apart. `fill` and `reverse` run
on the 64 ints; `fill` of an int after a String was stored as the last element takes 57 ns against
167 ns.
The 64 pushes from empty grow the storage ten times, each through `mem_realloc2` at CowData's
capacities; the allocator alone, `mem_realloc2` through the same ten capacities and then
`mem_free2`, takes 145 ns of the 377, and glibc's `realloc` is a third of the samples under
`perf`. On a 4.8 source build the engine calls take 547 ns and the replacement 433 ns. On a 4.8
release build, where the storage comes straight from libc's `realloc`, they take 498 ns against
399 ns, and the shared `push_back` row takes 190 ns against 108 ns. `array_fork` copies the
elements as one block and then takes a reference for each String, StringName and RefCounted, so
forking an Array of ints is one copy; copying and referencing each element in turn took the shared
row to 145 ns on the release build.
The shared `push_back` row includes the `duplicate`, whose result shares the 64 ints' storage, the
push that copies it into storage for 94, the capacity the 64 pushes grew it to, and the
duplicate's destruction; on a 4.8 source build it takes 218 ns against 110 ns. The `Array[int]`
row copies the 64 ints' storage as its bytes; on a 4.8 source build it takes 216 ns against 43
ns, and on a 4.8 release build 192 ns against 45 ns.
`duplicate` and `slice` include destroying the new Array. On a 4.8 source build the `slice` call
takes 219 ns, and the `resize` and `clear` calls 73 ns against 59 ns.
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
