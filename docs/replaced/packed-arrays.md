# Packed arrays

Part of the [replaced builtin methods](../replaced.md) log, which holds the check and bench procedure.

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
  CRC and the reserved flags. The CRC-32 and size trailer are checked too. CRC-32 folds 128 bytes
  per step with 256-bit carry-less multiplies when the CPU has VPCLMULQDQ and AVX2, or 64 bytes
  per step with PCLMULQDQ, using the constants of Linux's crc32-pclmul, and uses slice-by-8
  tables otherwise.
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
The elements after the index move by `small_move`: up to 128 bytes it loads the first and last
1, 2, 4, 8 or 16 bytes, or up to four 16-byte blocks from each end, before it stores any, so an
overlapping move is safe; only longer moves call `memmove`. With the libc call for every move the
`insert` row below took 6.7 to 8.9 ns; it now takes 4.8 ns.
`erase` finds the value with `packed_find`, so a NaN matches nothing and -0 matches 0 as in the
engine, and a value no element equals gives false in place whoever holds the storage. The engine is
called for an index out of range, where it prints; shared storage is copied first as above.

`clear` of all ten (`packed_stored_clear`) does what CowData's `_unref` does: it empties the array,
takes one off the reference count, and frees the storage when that was the last reference, each
String in it released first. `sort` of the five number types (`packed_stored_sort`) sorts in place
when the storage is not shared, or once copied as `set` copies it, and no float is -0 unless one is
a NaN. With neither, two elements neither of which sorts before the other have the same bits, so
any correct sort gives the engine's order. Up to 16 elements are sorted by insertion, except 9 to 16 numbers, which go through a sorting network: Batcher's 63 compare-exchanges as min and max, on 16 slots filled past the elements with the type's largest value (infinity for floats). Insertion's branches mispredict on random numbers, and 16 int32s took 32.8 ns against the engine's 31.2 on 4.8. Bytes from 64 are sorted by counting.
4-byte integers from 256, 4-byte floats from 512, and 8-byte numbers from 8192, are sorted by
radix: one stable pass per byte of a 4-byte key and per 11 bits of an 8-byte one, six passes, on
keys that order as the numbers do, skipping a pass where every key holds the same digit. The floats
go to radix later because the top byte of their keys, the sign and most of the exponent, takes few
values in most arrays, and each element of that pass that adds to the count it last added to waits
on that store: 256 floats in ±4096 took 1218 ns by radix and 1124 by quicksort. 4-byte numbers from
160, and 8-byte ones from 128, up to those sizes are sorted by a quicksort whose partition has no branch on the compare,
with a heapsort past twice log2 of the size in depth and insertion for parts of 24 or fewer, 16
for Strings, whose compares cost more than the partition's moves. Every other size calls the engine, whose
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
the same bits; from 768 the radix sorts them by the first component's key alone, in three 11-bit
passes, and each run that shares it is sorted again by the quicksort, which took 1024 Vector2s on
4.8 from 8.9 µs to 7.3 µs. A Vector3, Vector4 or Color gets one u64 in a scratch block: its first component's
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
are the exception: `find` and `count` compare four of them as four four-float vectors, pack the
four lane masks to bytes for one movemask, and fold each element's nibble to one bit, while
`rfind` compares element by element, four to a pass so the loop's own test runs once for four;
its matches in the bench sit near the end, where the early return wins. Vector3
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
| `PackedVector4Array.find` | 17.2 ns | 11.0 ns |
| `PackedVector4Array.rfind` | 8.9 ns | 6.4 ns |
| `PackedVector3Array.find` | 17.6 ns | 10.8 ns |
| `PackedVector3Array.count` | 25.5 ns | 15.6 ns |
| `PackedVector4Array.count` | 24.5 ns | 16.7 ns |
| `PackedVector4Array.bsearch` | 7.2 ns | 3.7 ns |
| `PackedInt64Array.set` | 2.60 ns | 1.53 ns |
| `PackedVector3Array.set` | 3.88 ns | 0.77 ns |
| `PackedInt64Array.fill` of 16 | 5.6 ns | 1.5 ns |
| `PackedInt64Array.reverse` of 16 | 5.4 ns | 4.0 ns |
| `PackedByteArray.fill` of 256 | 102 ns | 1.7 ns |
| `PackedStringArray.bsearch` | 11.7 ns | 8.7 ns |
| `PackedInt64Array.slice` of 32 | 23.8 ns | 16.6 ns |
| `PackedStringArray.slice` of 12 of 16 | 41.2 ns | 37.2 ns |
| `PackedInt64Array.push_back` | 8.6 ns | 1.8 ns |
| `PackedInt64Array.resize` | 6.8 ns | 3.3 ns |
| `PackedInt64Array.append_array` of 8 | 15.3 ns | 3.5 ns |
| `PackedInt32Array.insert` then `remove_at`, at 32 of 64 | 9.0 ns | 4.8 ns |
| `PackedInt32Array.erase`, none of 64 equal | 15.2 ns | 3.7 ns |
| `PackedInt32Array.push_back` onto shared storage of 64 | 25.1 ns | 24.1 ns |
| `PackedStringArray.set`, `push_back` and `remove_at`, 64 Strings | 16.3 ns | 5.4 ns |
| `PackedStringArray.push_back` onto shared storage of 64 | 250 ns | 196 ns |
| `PackedInt32Array.sort` of 16 | 34.4 ns | 25.0 ns |
| `PackedInt32Array.sort` of 256 | 1451 ns | 848 ns |
| `PackedInt32Array.sort` of 4096 | 33.1 µs | 10.9 µs |
| `PackedFloat32Array.sort` of 256 | 1399 ns | 1186 ns |
| `PackedFloat32Array.sort` of 4096 | 33.6 µs | 16.4 µs |
| `PackedFloat64Array.sort` of 256 | 1345 ns | 1116 ns |
| `PackedInt64Array.sort` of 4096 | 38.6 µs | 24.2 µs |
| `PackedFloat64Array.sort` of 4096 | 34.8 µs | 28.1 µs |
| `PackedInt64Array.sort` of 16384 | 578 µs | 101 µs |
| `PackedByteArray.sort` of 4096 | 28.3 µs | 1.13 µs |
| `PackedStringArray.sort` of 16 | 286 ns | 106 ns |
| `PackedStringArray.sort` of 64 | 1609 ns | 599 ns |
| `PackedStringArray.sort` of 1024 | 32.7 µs | 17.1 µs |
| `PackedVector2Array.sort` of 256 | 2010 ns | 1703 ns |
| `PackedVector2Array.sort` of 1024 | 10.4 µs | 7.4 µs |
| `PackedVector3Array.sort` of 1024 | 11.1 µs | 7.1 µs |
| `PackedColorArray.sort` of 1024 | 11.2 µs | 7.4 µs |
| `PackedVector4Array.sort` of 1024 | 11.0 µs | 7.3 µs |
| `PackedVector3Array.sort` of 8192 | 357 µs | 52 µs |
| `PackedColorArray.sort` of 8192 | 383 µs | 56 µs |
| `PackedVector4Array.sort` of 8192 | 392 µs | 56 µs |
| `PackedInt32Array.clear` of 16 | 12.5 ns | 10.2 ns |
| `PackedInt64Array.duplicate` of 64, destroyed | 6.4 ns | 2.4 ns |
| `PackedByteArray.decompress` of 300 bytes deflated | 1452 ns | 828 ns |
| `PackedByteArray.decompress` of 200 KB deflated | 143.9 µs | 76.3 µs |
| `PackedByteArray.decompress` of 200 KB gzipped | 158.8 µs | 76.7 µs |
| `PackedByteArray.decompress` of 200 KB FastLZ | 149.8 µs | 61.2 µs |
| `PackedByteArray.decompress_dynamic` of 200 KB deflated | 158.0 µs | 78.0 µs |

Timings are from `bench/build.sh`: `get` of element 40 and `find` of 40 in an array of 0 to 63, and
`find` of "12" in a PackedStringArray of "0" to "15". The rows from `PackedByteArray.count` down
search 64 ascending elements for element 40, `rfind` from the end. `set` stores at index 4 of 16 in
an array that shares its storage with no other, as do the `fill` and `reverse` rows. `slice` takes
elements 8 to 40 of 64 and destroys the result. The last three rows write an array of 32 to 64
elements in storage for 64: `resize` goes between 32 and 40 elements, and the other two include a
`resize` back to 32 each time the storage fills. The `insert` row inserts 7 at 32 of 64 elements and
removes it again, in storage the first engine `insert` grows to 128. The `erase` row looks for 7 among 64 zeros. The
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
compressed once by the engine, and destroy each result. The GZip trailer's CRC-32 folds 128
bytes per step with VPCLMULQDQ (64 with PCLMULQDQ, which on Zen 4 is bound by the multiply's
throughput, so more xmm lanes gained nothing; the ymm form took 5 µs off), and the Deflate trailer's Adler-32 takes 32 bytes per step with
SSSE3, as Chromium's adler32_simd does; that took 40 µs off the 200 KB Deflate rows. The decompress rows were last measured
pinned on 4.7, on a day the engine rows ran about 20% slower than before. At 300 bytes, building the dynamic block's Huffman
tables is most of the decode: the code lengths are counted as the block header is read, or into
four histograms for the fixed and code-length tables, so a run of one
length does not chain its increments through one counter, and each root code fills one entry of
the table, which doubles as the code length grows, in place of a stride loop per code. The
header's code lengths refill the bit reader only when fewer than 14 bits are left, and test for
reading past the end once after the last length; that took about 35 ns off. FastLZ
copies a literal run as two 16-byte words and a match at least 8 back, or ending before the
output it starts, eight bytes at a time, where the buffers have room past it, in place of a libc
memcpy call per run or match. Most matches in the 200 KB text are 8 bytes or less, so the first
word is stored before the loop test, and the decode loop is built once per level, so it tests
no level; that took 9 µs off. Copying matches 16 bytes at a time instead ran 29 µs slower: most
matches read output written a few stores before, and a wider load spans more of those stores,
so fewer loads take their bytes from the store buffer. A
length or distance table entry carries its code and extra bits as one shift, as libdeflate's
do, and the extra value comes from the bits saved before it, off the chain of dependent steps
from one symbol to the next; the 200 KB rows are almost all matches, so that took 13 µs off.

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
