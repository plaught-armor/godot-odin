# Dictionary

Part of the [replaced builtin methods](../replaced.md) log, which holds the check and bench procedure.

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
A slot holding the key's own hash is compared at once: its entry shares the key's first slot, so
that stop test cannot pass, and the second `fastmod` is left out on every hit.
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
Rows that make or destroy a Dictionary or StringName in the engine column use the engine's own
constructor and destructor, since the generated ones and the `destroy` table run in house.

| Method | Engine call | Replacement |
|---|---|---|
| `Dictionary.size` | 2.27 ns | 0.92 ns |
| `Dictionary.has` on ints | 13.7 ns | 5.9 ns |
| `Dictionary.get` on ints | 17.8 ns | 8.0 ns |
| `Dictionary.has` on Strings | 15.7 ns | 6.8 ns |
| `Dictionary.has` on RefCounted keys typed to RefCounted | 30.9 ns | 7.1 ns |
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
| `Dictionary.get_typed_key_class_name`, destroyed | 9.0 ns | 3.1 ns |
| `Dictionary.make_read_only` of a new Dictionary, destroyed | 23.3 ns | 17.4 ns |
| Dictionary copy constructor and destructor | 7.8 ns | 2.6 ns |
| Dictionary default constructor and destructor | 12.8 ns | 11.3 ns |
| Dictionary default constructor, 16 int sets and destructor | 483 ns | 309 ns |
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
against 1828 ns and the erase row 33.8 ns against 40.6 ns. Adding and erasing reuse the hash and
slot the lookup found; hashing the key again cost the erase row 5.6 ns there. An add also files
the new element from the slot where the lookup's probe stopped, unless the tables grew in between,
so it does not walk the same slots again; that took the erase row from 37.0 ns to 33.8 ns. On a 4.8 release build, where the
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
Dictionary and destroys it, and the next sets the ints 0 to 15 into it and reads its size, each
column through its own `set` and `size`. On a 4.8 source build they take 7.1 ns against 2.6 ns,
13.0 ns against 11.1 ns and 421 ns against 304 ns. Most of the 16 sets row is allocating and
freeing the elements, which both columns do through the engine's allocator. The typed rows type an untyped Dictionary of 16 ints to int keys and values,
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
