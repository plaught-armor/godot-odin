package godot

import "base:intrinsics"
import "core:simd/x86"
import gde "../gdextension"

// Packed array reads computed in place, under the names and signatures the bindings generated
// before: `get`, `has`, `find`, `rfind`, `count` and `bsearch` of the ten packed array types, read
// from the elements `packed_read` hands out with no engine call once `check_packed_layout` proved
// the storage at load. The generated `size` and `is_empty` read the size from the same header then
// (tools/odin_bindgen.py IN_PLACE). Each answers as Vector<T> does in Godot 4.7-stable
// (core/templates/vector.h, span.h, core/variant/variant_call.cpp): the value is converted to the
// element type first, as the ptrcall does (an integer truncated to a byte or 32 bits, a float
// rounded to single precision), elements compare with the element type's `==`, so a NaN is never
// found, and `bsearch` orders with its `<`. tools/odin_bindgen.py REPLACED leaves these names out of
// godot/gen_builtins.odin.

// True when a packed array is the engine's Vector<T> as `packed_stored` reads it: a pointer to the
// elements in its second 64-bit word, null when empty, after the copy-on-write header of 64-bit
// reference count, capacity and size, the size an element count 16 bytes before the elements.
// `check_packed_layout` decides it at load; without it the reads ask the engine for the size and
// the elements.
@(private)
packed_layout_known: bool

// True on Godot 4.8 or later, whose CowData::append makes an array with no storage share the
// storage it appends, where 4.7 copies it into new storage. Written once at load by
// `check_packed_layout`.
@(private)
packed_48: bool

// The word of a packed array that holds its element pointer: Vector<T> keeps an empty write
// proxy, padded to 8 bytes, before its CowData.
@(private)
PACKED_DATA_WORD :: 1

// Where the size sits before a packed array's elements.
@(private)
PACKED_SIZE_OFFSET :: 16

// Where a packed array sits in the PackedArrayRef that a Variant's data word points at: after the
// vtable pointer of its virtual destructor and the reference count, padded to 8 bytes.
@(private)
PACKED_REF_ARRAY_OFFSET :: 16

// The packed array that Variant `v` of a packed type holds, read through its data word, where
// `internal` would ask the engine. Only when `packed_layout_known`.
@(private)
variant_packed :: #force_inline proc "contextless" (v: ^Variant) -> rawptr {
	return rawptr(uintptr(v._opaque[VARIANT_DATA_WORD]) + PACKED_REF_ARRAY_OFFSET)
}

// Where a packed array's elements sit after the start of its storage: the reference count, capacity
// and size, each 64 bits, padded to 16 bytes.
@(private)
PACKED_DATA_OFFSET :: 32
// Elements `packed_find` and `packed_rfind` test per block before looking for which one matched.
@(private)
PACKED_BLOCK :: 8

#assert(size_of(PackedByteArray) == 2 * size_of(rawptr))

// The elements of packed array `a` read from its storage, as `check_packed_layout` proved it. Only
// when `packed_layout_known`.
@(private)
packed_stored :: #force_inline proc "contextless" ($E: typeid, a: rawptr) -> []E {
	p := ([^]rawptr)(a)[PACKED_DATA_WORD]
	if p == nil { return nil }
	return ([^]E)(p)[:(^i64)(uintptr(p) - PACKED_SIZE_OFFSET)^]
}

// Gives the byte array `a`, which must be all zero bits, storage for `n` bytes, `n` above 0, and
// returns it with nothing written. With `packed_layout_known` it allocates and fills the header
// itself, the reference count 1 and the capacity and size the engine's `resize` from empty would
// set, sparing two engine calls; the engine frees such storage as its own. Otherwise it asks the
// engine for an array of that size.
@(private)
packed_byte_storage :: #force_inline proc "contextless" (a: ^PackedByteArray, n: int) -> [^]u8 {
	if !packed_layout_known {
		a^ = packed_byte_array_new()
		packed_byte_array_resize(a, i64(n))
		return ([^]u8)(gde.packed_byte_array_operator_index(a, 0))
	}
	return packed_storage(u8, a, n)
}

// Gives the packed array `a` of `E`, which must be all zero bits, storage for `n` elements, `n`
// above 0, and returns it with nothing written. Only when `packed_layout_known`: it allocates
// and fills the header itself, the reference count 1 and the capacity and size the engine's
// `resize` from empty would set, and the engine frees such storage as its own.
@(private)
packed_storage :: #force_inline proc "contextless" ($E: typeid, a: rawptr, n: int) -> [^]E {
	capacity := max(2, n)
	base := ([^]i64)(static_alloc(uint(PACKED_DATA_OFFSET + capacity * size_of(E))))
	base[0], base[1], base[2] = 1, i64(capacity), i64(n)
	data := rawptr(uintptr(base) + PACKED_DATA_OFFSET)
	([^]rawptr)(a)[PACKED_DATA_WORD] = data
	return ([^]E)(data)
}

// The bytes of packed array `a` of `E` as a new packed array `out` of `F`, which must be all zero
// bits: the engine's `PackedByteArray.to_*_array` and every `to_byte_array`. Only when
// `packed_layout_known`. False with nothing made where the engine prints an error: a byte count
// that is no multiple of `F`'s size. An empty `a` leaves `out` empty, as the engine does.
@(private)
packed_recast :: #force_inline proc "contextless" ($E, $F: typeid, a: rawptr, out: rawptr) -> bool {
	xs := packed_stored(E, a)
	n := len(xs) * size_of(E)
	if n % size_of(F) != 0 { return false }
	if n == 0 { return true }
	intrinsics.mem_copy_non_overlapping(packed_storage(F, out, n / size_of(F)), raw_data(xs), n)
	return true
}

// Vector::slice: the elements of `self` from `begin` up to `end`, each counted from the end when
// negative and held to the size. Plain values are copied as bytes; a String is copied as String's
// copy constructor copies it, one more reference on its storage. False when the layout is not
// proven and when `begin` lies after `end`, where the engine prints an error.
@(private)
packed_sliced :: #force_inline proc "contextless" ($A: typeid, $E: typeid, self: ^A, begin, end: i64) -> (out: A, ok: bool) {
	if !packed_layout_known { return {}, false }
	when E == String { if !string_layout_known { return {}, false } }
	xs := packed_stored(E, self)
	size := i64(len(xs))
	first, last := clamp(begin, -size, size), clamp(end, -size, size)
	if first < 0 { first += size }
	if last < 0 { last += size }
	if first > last { return {}, false }
	if first == last { return {}, true }
	w := packed_storage(E, &out, int(last - first))
	when E == String {
		#no_bounds_check for i in 0 ..< int(last - first) { w[i] = string_ref(&xs[int(first) + i]) }
	} else {
		intrinsics.mem_copy_non_overlapping(w, &xs[first], int(last - first) * size_of(E))
	}
	return out, true
}

// The bytes of `self` as characters, one each, up to the first byte of 0: the engine's
// `get_string_from_ascii`, which takes the bytes above 0x7F as they are.
@(private)
bytes_ascii_text :: #force_inline proc "contextless" (self: ^PackedByteArray) -> (out: String, ok: bool) {
	bytes := packed_read_byte(self)
	n := len(bytes)
	for b, i in bytes {
		if b == 0 {
			n = i
			break
		}
	}
	if n == 0 { return {}, true }
	w := string_storage(&out, n + 1)
	for i in 0 ..< n { w[i] = rune(bytes[i]) }
	w[n] = 0
	return out, true
}

// The bytes of `self` read as UTF-8: the engine's `get_string_from_utf8`. False where the engine
// prints an error or the bytes are unusual, and the caller then asks the engine: bytes that are
// not UTF-8, a byte of 0, and a byte order mark at the front, which the engine drops.
@(private)
bytes_utf8_text :: #force_inline proc "contextless" (self: ^PackedByteArray) -> (out: String, ok: bool) {
	return utf8_text(packed_read_byte(self))
}

// `bytes` read as UTF-8, as `bytes_utf8_text` reads a PackedByteArray and the engine's
// String::utf8 reads text: false for bytes that are not UTF-8, a byte of 0, and a byte order mark
// at the front.
@(private)
utf8_text :: #force_inline proc "contextless" (bytes: []u8) -> (out: String, ok: bool) {
	return utf8_text_until(bytes, false)
}

// `bytes` read as UTF-8, as `utf8_text` reads them, but when `nul_ends` the text ends at the first
// byte of 0, as String::append_utf8 ends it, instead of failing there.
@(private)
utf8_text_until :: #force_inline proc "contextless" (bytes: []u8, $nul_ends: bool) -> (out: String, ok: bool) {
	if len(bytes) == 0 { return {}, true }
	if len(bytes) >= 3 && bytes[0] == 0xef && bytes[1] == 0xbb && bytes[2] == 0xbf { return {}, false }
	// A character is never more than one for each byte.
	w := string_storage(&out, len(bytes) + 1)
	at := 0
	valid := true
	#no_bounds_check for i := 0; i < len(bytes) && valid; {
		// Eight ASCII characters at a time, none of them 0.
		if i + 8 <= len(bytes) {
			x := u64((^u64le)(&bytes[i])^)
			if (x | (x - 0x0101010101010101) & ~x) & 0x8080808080808080 == 0 {
				for k in 0 ..< 8 { w[at + k] = rune(x >> uint(k * 8) & 0xff) }
				at += 8
				i += 8
				continue
			}
		}
		b := u32(bytes[i])
		if b < 0x80 {
			when nul_ends {
				if b == 0 { break }
			} else {
				valid = b != 0
			}
			w[at] = rune(b)
			at += 1
			i += 1
			continue
		}
		size := 2 if b >= 0xc0 && b < 0xe0 else 3 if b >= 0xe0 && b < 0xf0 else 4 if b >= 0xf0 && b < 0xf8 else 0
		if size == 0 || i + size > len(bytes) {
			valid = false
			break
		}
		value := b & (0x7f >> uint(size - 1))
		for k in 1 ..< size {
			next := u32(bytes[i + k])
			valid &&= next & 0xc0 == 0x80
			value = value << 6 | next & 0x3f
		}
		// The least value each length may spell: a smaller one is spelled too long.
		least := [5]u32{0, 0, 0x80, 0x800, 0x10000}
		valid &&= value >= least[size] && value <= 0x10ffff && value & 0xfffff800 != 0xd800
		w[at] = rune(value)
		at += 1
		i += size
	}
	if !valid {
		destroy[.STRING](&out)
		return {}, false
	}
	w[at] = 0
	if at < len(bytes) { string_storage_trim(&out, at + 1) }
	return out, true
}

// The bytes of `self` read as UTF-16, low byte first, an odd last byte left out: the engine's
// `get_string_from_utf16`. False where the engine prints an error or the bytes are unusual, and
// the caller then asks the engine: half of a surrogate pair alone, a unit of 0, and a byte order
// mark at the front.
@(private)
bytes_utf16_text :: #force_inline proc "contextless" (self: ^PackedByteArray) -> (out: String, ok: bool) {
	bytes := packed_read_byte(self)
	n := len(bytes) / 2
	if n == 0 { return {}, true }
	// The storage of a packed array is aligned for any type.
	units := ([^]u16)(raw_data(bytes))[:n]
	if units[0] == 0xfeff || units[0] == 0xfffe { return {}, false }
	w := string_storage(&out, n + 1)
	at := 0
	valid := true
	#no_bounds_check for i := 0; i < n && valid; i += 1 {
		c := u32(units[i])
		if c & 0xfc00 == 0xd800 {
			valid = i + 1 < n && units[i + 1] & 0xfc00 == 0xdc00
			if valid {
				c = 0x10000 + (c & 0x3ff) << 10 + u32(units[i + 1]) & 0x3ff
				i += 1
			}
		} else if c & 0xfc00 == 0xdc00 || c == 0 {
			valid = false
		}
		w[at] = rune(c)
		at += 1
	}
	if !valid {
		destroy[.STRING](&out)
		return {}, false
	}
	w[at] = 0
	if at < n { string_storage_trim(&out, at + 1) }
	return out, true
}

// The bytes of `self` read as characters of four bytes, up to three last bytes left out: the
// engine's `get_string_from_utf32`, and its `get_string_from_wchar` where a wide character is 32
// bits. False where the engine prints an error, and the caller then asks the engine: a character
// that is 0, half of a surrogate pair or above 0x10FFFF.
@(private)
bytes_utf32_text :: #force_inline proc "contextless" (self: ^PackedByteArray) -> (out: String, ok: bool) {
	bytes := packed_read_byte(self)
	n := len(bytes) / size_of(rune)
	if n == 0 { return {}, true }
	// The storage of a packed array is aligned for any type.
	chars := ([^]rune)(raw_data(bytes))[:n]
	for c in chars {
		if u := u32(c); u == 0 || u > 0x10ffff || u & 0xfffff800 == 0xd800 { return {}, false }
	}
	w := string_storage(&out, n + 1)
	copy(w[:n], chars)
	w[n] = 0
	return out, true
}

// Each byte of `self` as two hexadecimal digits, the letters in lower case: the engine's
// `hex_encode`.
@(private)
bytes_hex_text :: #force_inline proc "contextless" (self: ^PackedByteArray) -> (out: String, ok: bool) {
	bytes := packed_read_byte(self)
	if len(bytes) == 0 { return {}, true }
	w := string_storage(&out, 2 * len(bytes) + 1)
	hex_put(w, bytes)
	w[2 * len(bytes)] = 0
	return out, true
}

// Writes each byte of `bytes` to `w` as two hexadecimal digits, the letters in lower case, as the
// engine's `hex_encode_buffer` does. `w` holds at least twice as many characters.
@(private)
hex_put :: #force_inline proc "contextless" (w: [^]rune, bytes: []u8) {
	digits := "0123456789abcdef"
	#no_bounds_check for b, i in bytes {
		w[2 * i], w[2 * i + 1] = rune(digits[b >> 4]), rune(digits[b & 0xf])
	}
}

// The element count of packed array `a`, read from its storage's header. Only when
// `packed_layout_known`; the generated `size` and `is_empty` use it then, and ask the engine
// otherwise.
packed_stored_size :: #force_inline proc "contextless" (a: rawptr) -> i64 {
	p := ([^]rawptr)(a)[PACKED_DATA_WORD]
	if p == nil { return 0 }
	return (^i64)(uintptr(p) - PACKED_SIZE_OFFSET)^
}

// The capacity of the storage of packed array `a`, in elements, read from its header: 0 for none.
// Only when `packed_layout_known`.
packed_stored_capacity :: #force_inline proc "contextless" (a: rawptr) -> i64 {
	p := ([^]rawptr)(a)[PACKED_DATA_WORD]
	if p == nil { return 0 }
	return ([^]i64)(uintptr(p) - PACKED_DATA_OFFSET)[1]
}

// Vector::set where it only stores: element `index` of packed array `a` becomes `v` when `index`
// is in range, storage that other arrays share forked first (`packed_own`). False with nothing
// written otherwise: out of range, where the engine prints, and a failed allocation. A String
// element takes a reference to `v` and gives up the old one's, in that order, so `v` may be read
// from `a` itself. Only when `packed_layout_known`, and `string_layout_known` for a String; the
// generated `set` tries it first (tools/odin_bindgen.py IN_PLACE).
packed_stored_set :: #force_inline proc "contextless" (a: rawptr, index: i64, v: $E) -> bool {
	if u64(index) >= u64(packed_stored_size(a)) { return false }
	slot, _, ok := packed_own(E, a, 0)
	if !ok { return false }
	v := v
	x := &([^]E)(slot^)[index]
	when E == String {
		old := x^
		x^ = string_ref(&v)
		string_release(&old)
	} else {
		x^ = v
	}
	return true
}

// Vector::fill where it only stores: every element of packed array `a` becomes `v`, storage that
// other arrays share forked first (`packed_own`). False with nothing written when the allocator
// fails. A String element is stored as `packed_stored_set` stores it. Only when
// `packed_layout_known`, and `string_layout_known` for a String; the generated `fill` tries it
// first (tools/odin_bindgen.py IN_PLACE).
packed_stored_fill :: #force_inline proc "contextless" (a: rawptr, v: $E) -> bool {
	slot, h, ok := packed_own(E, a, 0)
	if !ok { return false }
	if h == nil { return true }
	v := v
	#no_bounds_check for &x in ([^]E)(slot^)[:h[2]] {
		when E == String {
			old := x
			x = string_ref(&v)
			string_release(&old)
		} else {
			x = v
		}
	}
	return true
}

// Vector::reverse where it only swaps: the `E` elements of packed array `a` in the opposite order,
// storage that other arrays share forked first (`packed_own`). False with nothing written when
// the allocator fails.
// A String element moves as its one pointer, as the engine's swap moves it. Only when
// `packed_layout_known`; the generated `reverse` tries it first (tools/odin_bindgen.py IN_PLACE).
packed_stored_reverse :: #force_inline proc "contextless" ($E: typeid, a: rawptr) -> bool {
	slot, h, ok := packed_own(E, a, 0)
	if !ok { return false }
	if h == nil { return true }
	xs := ([^]E)(slot^)[:h[2]]
	#no_bounds_check for i in 0 ..< len(xs) / 2 {
		xs[i], xs[len(xs) - 1 - i] = xs[len(xs) - 1 - i], xs[i]
	}
	return true
}

// The slot of packed array `a` that holds its storage, and the storage's header, nil when `a` has
// none, for a write that changes the size by `delta`. Storage that other arrays share is first
// forked (`cow_fork`), as CowData forks it, to the capacity CowData gives it: next_capacity of the
// size it will have when that grows past the capacity, and the capacity it has otherwise, a
// shrink then left to `cow_shrink`. Then `a` alone holds it. Not ok, with nothing changed, when
// the allocator fails, and for a String element before `string_layout_known`, whose copy the
// engine makes then. Only when `packed_layout_known`.
@(private)
packed_own :: #force_inline proc "contextless" ($E: typeid, a: rawptr, delta: i64) -> (slot: ^rawptr, h: [^]i64, ok: bool) {
	slot = &([^]rawptr)(a)[PACKED_DATA_WORD]
	if slot^ == nil { return slot, nil, true }
	h = ([^]i64)(uintptr(slot^) - PACKED_DATA_OFFSET)
	if intrinsics.atomic_load(&h[0]) == 1 { return slot, h, true }
	when E == String { if !string_layout_known { return slot, h, false } }
	h = cow_fork(E, slot, h, cow_capacity(h[1], h[2] + max(delta, 0)))
	return slot, h, h != nil
}

// CowData::next_capacity: the capacity of storage of capacity `c` that is to hold `n` elements.
@(private)
cow_capacity :: #force_inline proc "contextless" (c, n: i64) -> i64 {
	return c if n <= c else max(cow_grow(c), n)
}

// CowData's fork of storage other arrays share, as its _copy_on_write and the shared branches of
// its writes make it: the storage at `slot`, with header `h`, replaced by new storage of
// `capacity`, at least its size, holding a copy of each of its `E` elements: copied as is, a String
// with one more reference by `string_ref`. Then this array's reference to the old storage is given
// up, which frees it when that was the last, its Strings released first. Only for a String after
// `string_layout_known`; `array_fork` copies Variants. The new header; nil with nothing changed
// when the allocator fails.
@(private)
cow_fork :: proc "contextless" ($E: typeid, slot: ^rawptr, h: [^]i64, capacity: i64) -> [^]i64 {
	old := ([^]E)(slot^)
	slot^ = nil
	n := cow_realloc(slot, capacity, size_of(E))
	if n == nil {
		slot^ = old
		return nil
	}
	size := h[2]
	intrinsics.mem_copy_non_overlapping(slot^, old, int(size) * size_of(E))
	n[2] = size
	when E == String { #no_bounds_check for i in 0 ..< size { string_ref(&old[i]) } }
	if intrinsics.atomic_sub(&h[0], 1) != 1 { return n }
	when E == String { #no_bounds_check for i in 0 ..< size { string_release(&old[i]) } }
	static_free(h)
	return n
}

// CowData::grow_capacity: the capacity that storage of capacity `c` grows to.
@(private)
cow_grow :: #force_inline proc "contextless" (c: i64) -> i64 {
	return max(2, c + ((1 + c) >> 1))
}

// CowData::_alloc_exact for no storage at `slot`, and _realloc_exact for storage there that its
// array alone holds: storage for `capacity` elements of `elem` bytes from the allocator CowData
// uses, with no padding, its header the reference count 1, `capacity` and the size, which a new
// storage has 0 of and a resized one keeps. The new header, with the slot pointing at the data;
// nil with nothing changed when the allocator fails or the bytes would not fit 1 << 40.
@(private)
cow_realloc :: proc "contextless" (slot: ^rawptr, capacity: i64, elem: int) -> [^]i64 {
	if capacity <= 0 || capacity > (1 << 40) / i64(elem) { return nil }
	bytes := uint(PACKED_DATA_OFFSET + int(capacity) * elem)
	old := slot^
	h: [^]i64
	if old == nil {
		h = ([^]i64)(static_alloc(bytes))
		if h == nil { return nil }
		h[0], h[2] = 1, 0
	} else {
		h = ([^]i64)(static_realloc(rawptr(uintptr(old) - PACKED_DATA_OFFSET), bytes))
		if h == nil { return nil }
	}
	h[1] = capacity
	slot^ = rawptr(uintptr(h) + PACKED_DATA_OFFSET)
	return h
}

// CowData::_insert_uninitialized's room: storage at `slot`, with header `h` or none, that its
// array alone holds, given room for `count` more elements of `elem` bytes. Kept when it has the
// room; otherwise made or grown to CowData::next_capacity of the size it will have, which is at
// least 2. The header, nil as for `cow_realloc`.
@(private)
cow_reserve :: #force_inline proc "contextless" (slot: ^rawptr, h: [^]i64, count: i64, elem: int) -> [^]i64 {
	if h != nil && h[1] - h[2] >= count { return h }
	capacity, size: i64 = 0, 0
	if h != nil { capacity, size = h[1], h[2] }
	return cow_realloc(slot, max(cow_grow(capacity), size + count), elem)
}

// CowData's shrink to the size `n` already set in header `h` of storage at `slot`, which its
// array alone holds and whose elements past `n` are released: freed when `n` is 0, as `_unref`
// frees it, and shrunk to CowData::smaller_capacity when `n` is under a quarter of the capacity.
// A failed shrink keeps the larger storage, where the engine crashes.
@(private)
cow_shrink :: #force_inline proc "contextless" (slot: ^rawptr, h: [^]i64, n: i64, elem: int) {
	if n == 0 {
		slot^ = nil
		static_free(h)
	} else if n < h[1] >> 2 {
		cow_realloc(slot, cow_grow(n), elem)
	}
}

// The writes below change the size of packed array `a` as CowData does: they fork storage that
// other arrays share (`packed_own`), and allocate, grow, shrink and free it by the capacities
// CowData picks, through the allocator it uses (`cow_reserve`, `cow_shrink`). Each returns false
// with nothing written for a failed allocation, and the generated method then calls the engine.
// A String stored takes a reference by `string_ref`, once the room for it is made, and one taken
// out gives its reference up by `string_release`. Only when `packed_layout_known`, and
// `string_layout_known` for a String (tools/odin_bindgen.py IN_PLACE).

// Vector::push_back: `v` after the last element.
packed_stored_push :: #force_inline proc "contextless" (a: rawptr, v: $E) -> bool {
	slot, h, ok := packed_own(E, a, 1)
	if !ok { return false }
	h = cow_reserve(slot, h, 1, size_of(E))
	if h == nil { return false }
	v := v
	when E == String { v = string_ref(&v) }
	#no_bounds_check ([^]E)(slot^)[h[2]] = v
	h[2] += 1
	return true
}

// Vector::resize_initialized, which the packed arrays' `resize` is: the size becomes `size`, each
// new element `fresh`, the value the engine constructs. A negative `size`, where the engine prints
// its error, is left to it; the same size is nothing to do, and a size of 0 gives up the storage
// as `packed_stored_clear` does, whoever holds it.
packed_stored_resize :: #force_inline proc "contextless" (a: rawptr, size: i64, fresh: $E) -> bool {
	if size < 0 { return false }
	n := packed_stored_size(a)
	if size == n { return true }
	if size == 0 {
		packed_stored_clear(E, a)
		return true
	}
	slot, h, ok := packed_own(E, a, size - n)
	if !ok { return false }
	if size < n {
		when E == String { #no_bounds_check for &x in ([^]E)(slot^)[size:n] { string_release(&x) } }
		h[2] = size
		cow_shrink(slot, h, size, size_of(E))
		return true
	}
	h = cow_reserve(slot, h, size - n, size_of(E))
	if h == nil { return false }
	xs := ([^]E)(slot^)
	#no_bounds_check for i in n ..< size { xs[i] = fresh }
	h[2] = size
	return true
}

// Vector::insert: `v` before element `index`, where `index` may be the size, to put it last. Then
// the generated `insert` returns OK. An out-of-range `index`, where the engine prints and returns
// ERR_INVALID_PARAMETER, is left to the engine.
packed_stored_insert :: #force_inline proc "contextless" (a: rawptr, index: i64, v: $E) -> bool {
	n := packed_stored_size(a)
	if u64(index) > u64(n) { return false }
	slot, h, ok := packed_own(E, a, 1)
	if !ok { return false }
	h = cow_reserve(slot, h, 1, size_of(E))
	if h == nil { return false }
	xs := ([^]E)(slot^)
	v := v
	when E == String { v = string_ref(&v) }
	#no_bounds_check {
		if index < n { small_move(&xs[index + 1], &xs[index], int(n - index) * size_of(E)) }
		xs[index] = v
	}
	h[2] = n + 1
	return true
}

// Vector::remove_at: element `index` taken out, as `packed_removed` takes it. An out-of-range
// `index`, where the engine prints, is left to the engine.
packed_stored_remove_at :: #force_inline proc "contextless" ($E: typeid, a: rawptr, index: i64) -> bool {
	if u64(index) >= u64(packed_stored_size(a)) { return false }
	return packed_removed(E, a, index)
}

// Vector::erase, which is Span::find then remove_at: the first element equal to `v` under its
// type's `==`, as `packed_find` finds it, taken out: found and done. Not found and done when none
// is, whoever holds the storage; found and not done, with nothing written, when the engine must
// remove it.
packed_stored_erase :: #force_inline proc "contextless" (a: rawptr, v: $E) -> (found: bool, done: bool) {
	v := v
	at := packed_find(packed_stored(E, a), &v, 0)
	if at < 0 { return false, true }
	return true, packed_removed(E, a, at)
}

// A move of `bytes` from `src` to `dst`, which may overlap, made inline up to 128 bytes: every load
// comes before any store, and two blocks from either end cover the length, as glibc's memmove
// covers a short one. A longer move calls memmove. Inline, a 128-byte move skips the call and
// memmove's size dispatch.
@(private)
small_move :: #force_inline proc "contextless" (dst, src: rawptr, bytes: int) {
	V :: #simd[16]u8
	s, d, n := uintptr(src), uintptr(dst), uintptr(bytes)
	switch {
	case bytes > 128:
		intrinsics.mem_copy(dst, src, bytes)
	case bytes > 64:
		a0 := intrinsics.unaligned_load((^V)(s))
		a1 := intrinsics.unaligned_load((^V)(s + 16))
		a2 := intrinsics.unaligned_load((^V)(s + 32))
		a3 := intrinsics.unaligned_load((^V)(s + 48))
		b0 := intrinsics.unaligned_load((^V)(s + n - 64))
		b1 := intrinsics.unaligned_load((^V)(s + n - 48))
		b2 := intrinsics.unaligned_load((^V)(s + n - 32))
		b3 := intrinsics.unaligned_load((^V)(s + n - 16))
		intrinsics.unaligned_store((^V)(d), a0)
		intrinsics.unaligned_store((^V)(d + 16), a1)
		intrinsics.unaligned_store((^V)(d + 32), a2)
		intrinsics.unaligned_store((^V)(d + 48), a3)
		intrinsics.unaligned_store((^V)(d + n - 64), b0)
		intrinsics.unaligned_store((^V)(d + n - 48), b1)
		intrinsics.unaligned_store((^V)(d + n - 32), b2)
		intrinsics.unaligned_store((^V)(d + n - 16), b3)
	case bytes > 32:
		a0 := intrinsics.unaligned_load((^V)(s))
		a1 := intrinsics.unaligned_load((^V)(s + 16))
		b0 := intrinsics.unaligned_load((^V)(s + n - 32))
		b1 := intrinsics.unaligned_load((^V)(s + n - 16))
		intrinsics.unaligned_store((^V)(d), a0)
		intrinsics.unaligned_store((^V)(d + 16), a1)
		intrinsics.unaligned_store((^V)(d + n - 32), b0)
		intrinsics.unaligned_store((^V)(d + n - 16), b1)
	case bytes > 16:
		a := intrinsics.unaligned_load((^V)(s))
		b := intrinsics.unaligned_load((^V)(s + n - 16))
		intrinsics.unaligned_store((^V)(d), a)
		intrinsics.unaligned_store((^V)(d + n - 16), b)
	case bytes >= 8:
		a := intrinsics.unaligned_load((^u64)(s))
		b := intrinsics.unaligned_load((^u64)(s + n - 8))
		intrinsics.unaligned_store((^u64)(d), a)
		intrinsics.unaligned_store((^u64)(d + n - 8), b)
	case bytes >= 4:
		a := intrinsics.unaligned_load((^u32)(s))
		b := intrinsics.unaligned_load((^u32)(s + n - 4))
		intrinsics.unaligned_store((^u32)(d), a)
		intrinsics.unaligned_store((^u32)(d + n - 4), b)
	case bytes >= 2:
		a := intrinsics.unaligned_load((^u16)(s))
		b := intrinsics.unaligned_load((^u16)(s + n - 2))
		intrinsics.unaligned_store((^u16)(d), a)
		intrinsics.unaligned_store((^u16)(d + n - 2), b)
	case bytes == 1:
		(^u8)(d)^ = (^u8)(s)^
	}
}

// Element `index` of packed array `a`, which is in range, taken out as CowData::_remove takes it:
// the last one gives up the storage as `packed_stored_clear` does; otherwise shared storage is
// forked (`packed_own`), the elements after `index` move down, and the storage shrinks as
// `cow_shrink` shrinks it. False with nothing written when the allocator fails.
@(private)
packed_removed :: #force_inline proc "contextless" ($E: typeid, a: rawptr, index: i64) -> bool {
	if packed_stored_size(a) == 1 {
		packed_stored_clear(E, a)
		return true
	}
	slot, h, ok := packed_own(E, a, -1)
	if !ok { return false }
	n := h[2] - 1
	xs := ([^]E)(slot^)
	when E == String { string_release(&xs[index]) }
	if index < n { #no_bounds_check { small_move(&xs[index], &xs[index + 1], int(n - index) * size_of(E)) } }
	h[2] = n
	cow_shrink(slot, h, n, size_of(E))
	return true
}

// Vector::duplicate, which returns `*this`: a packed array that shares the storage of `self`, one
// more reference counted on it as CowData's copy counts it, and empty when `self` is. Only when
// `packed_layout_known`.
// The copy is built as two words and transmuted: written through the opaque bytes, it is stored a
// byte at a time and the caller's word load of it stalls on store forwarding.
packed_stored_duplicate :: #force_inline proc "contextless" ($A: typeid, self: ^A) -> A {
	#assert(size_of(A) == 2 * size_of(rawptr))
	words: [2]rawptr
	p := ([^]rawptr)(self)[PACKED_DATA_WORD]
	if p != nil { intrinsics.atomic_add(&([^]i64)(uintptr(p) - PACKED_DATA_OFFSET)[0], 1) }
	words[PACKED_DATA_WORD] = p
	return transmute(A)words
}

// Vector::append_array: the `E` elements of the storage `other`, which may be that of `a`
// itself, after the last element of `a`. Nothing to append is done whoever holds `a`. An `a` with
// no storage takes a reference to `other` from 4.8 on, as CowData::append shares it, and new
// storage on 4.7, as its resize makes it.
packed_stored_append :: #force_inline proc "contextless" ($E: typeid, a: rawptr, other: rawptr) -> bool {
	if other == nil { return true }
	count := (^i64)(uintptr(other) - PACKED_SIZE_OFFSET)^
	if count == 0 { return true }
	slot := &([^]rawptr)(a)[PACKED_DATA_WORD]
	if slot^ == nil && packed_48 {
		intrinsics.atomic_add(&([^]i64)(uintptr(other) - PACKED_DATA_OFFSET)[0], 1)
		slot^ = other
		return true
	}
	self := slot^ == other
	_, h, ok := packed_own(E, a, count)
	if !ok { return false }
	h = cow_reserve(slot, h, count, size_of(E))
	if h == nil { return false }
	from := slot^ if self else other
	xs := ([^]E)(slot^)[h[2]:]
	#no_bounds_check { intrinsics.mem_copy_non_overlapping(&xs[0], from, int(count) * size_of(E)) }
	when E == String { #no_bounds_check for &x in xs[:count] { string_ref(&x) } }
	h[2] += count
	return true
}

// Vector::clear, which is CowData::_unref: `a` gives up its reference to its `E` elements and is
// left empty, and the storage is freed when that was the last reference, each String in it
// released first. Only when `packed_layout_known`, and `string_layout_known` for a String
// (tools/odin_bindgen.py IN_PLACE).
packed_stored_clear :: #force_inline proc "contextless" ($E: typeid, a: rawptr) {
	slot := &([^]rawptr)(a)[PACKED_DATA_WORD]
	p := slot^
	if p == nil { return }
	slot^ = nil
	h := ([^]i64)(uintptr(p) - PACKED_DATA_OFFSET)
	if intrinsics.atomic_sub(&h[0], 1) != 1 { return }
	when E == String { #no_bounds_check for &x in ([^]E)(p)[:h[2]] { string_release(&x) } }
	static_free(h)
}

// A copy of packed array `a`, which you destroy, made as Vector's copy constructor does
// (CowData::_ref in core/templates/cowdata.h of Godot 4.7-stable): one more reference on its
// copy-on-write storage, none for an empty array, and an empty write proxy. `a` is a live array
// holding its own reference, so the count is at least 1 and cannot reach 0 meanwhile, which is why
// the constructor's conditional increment is a plain one here. Only when `packed_layout_known`
// (tools/odin_bindgen.py LIFETIME_IN_PLACE).
@(private)
packed_ref :: #force_inline proc "contextless" (a: ^$A) -> (out: A) where size_of(A) == 2 * size_of(rawptr) {
	p := ([^]rawptr)(a)[PACKED_DATA_WORD]
	if p != nil { intrinsics.atomic_add_explicit((^i64)(uintptr(p) - PACKED_DATA_OFFSET), 1, .Acq_Rel) }
	([^]rawptr)(&out)[PACKED_DATA_WORD] = p
	return
}

// The packed array constructor from an Array (VariantConstructorFromArray::ptr_construct in
// core/variant/variant_construct.h of Godot 4.7-stable): storage for as many `E` elements as `from`
// holds, each converted as Variant's conversion operator converts it (`packed_converted`), and no
// storage for an empty Array. False with nothing made where an element converts by an engine call
// of its own, left to the engine's constructor. Only when `packed_layout_known` and
// `array_layout_known`, and `string_layout_known` for a String (tools/odin_bindgen.py
// LIFETIME_IN_PLACE).
@(private)
packed_from_array :: proc "contextless" ($A, $E: typeid, from: ^Array) -> (out: A, ok: bool) {
	xs := array_stored(from)
	if len(xs) == 0 { return {}, true }
	w := packed_storage(E, &out, len(xs))
	for &v, k in xs {
		if w[k], ok = packed_converted(E, &v); ok { continue }
		// Only the first `k` elements were written, for the clear to release.
		(^i64)(uintptr(w) - PACKED_SIZE_OFFSET)^ = i64(k)
		packed_stored_clear(E, &out)
		return {}, false
	}
	return out, true
}

// The `E` that Variant `v` converts to, as Variant's `operator E` does in core/variant/variant.h
// and variant.cpp of Godot 4.7-stable. A number from nil, a bool, an int or a float, cast as C++
// casts it, and 0 from any other type. A vector from a float or int vector, the components it has
// cast to float, the ones it lacks 0, and the zero vector from any other type. A Color from a
// Color, from an int as `Color::hex` of its low 32 bits, and opaque black from any other type. A
// String from a String, one more reference on its storage. False where the engine converts by a
// call of its own: a String to a number or a Color, and anything else to a String. False too for a
// float outside an integer element's range, or NaN, where the C++ cast is undefined.
@(private)
packed_converted :: #force_inline proc "contextless" ($E: typeid, v: ^Variant) -> (out: E, ok: bool) {
	tag := variant_tag(v)
	when E == String {
		if tag != .STRING { return {}, false }
		return string_ref((^String)(uintptr(v) + VARIANT_DATA_OFFSET)), true
	} else when intrinsics.type_is_integer(E) || intrinsics.type_is_float(E) {
		#partial switch tag {
		case .BOOL: return E(variant_value(u8, v) != 0 ? 1 : 0), true
		case .INT: return E(variant_value(i64, v)), true
		case .FLOAT:
			x := variant_value(f64, v)
			when E == u8 { if !(x > -1 && x < 256) { return 0, false } }
			when E == i32 { if !(x > -2147483649.0 && x < 2147483648.0) { return 0, false } }
			when E == i64 { if !(x >= -9223372036854775808.0 && x < 9223372036854775808.0) { return 0, false } }
			return E(x), true
		case .STRING: return 0, false
		}
		return 0, true
	} else when E == Color {
		#partial switch tag {
		case .COLOR: return variant_value(Color, v), true
		case .INT: return color_hex(variant_value(i64, v)), true
		case .STRING: return {}, false
		}
		return {0, 0, 0, 1}, true
	} else {
		#partial switch tag {
		case .VECTOR2: return packed_vector(E, variant_value(Vector2, v)), true
		case .VECTOR2I: return packed_vector(E, variant_value(Vector2i, v)), true
		case .VECTOR3: return packed_vector(E, variant_value(Vector3, v)), true
		case .VECTOR3I: return packed_vector(E, variant_value(Vector3i, v)), true
		case .VECTOR4: return packed_vector(E, variant_value(Vector4, v)), true
		case .VECTOR4I: return packed_vector(E, variant_value(Vector4i, v)), true
		}
		return {}, true
	}
}

// Float vector `E` of the components of vector `x` it has room for, each cast to float, the rest 0.
@(private)
packed_vector :: #force_inline proc "contextless" ($E: typeid, x: $X) -> (out: E) {
	#unroll for k in 0 ..< min(len(E), len(X)) { out[k] = f32(x[k]) }
	return
}

// Elements up to which `packed_stored_sort` inserts each in turn.
@(private)
SORT_INSERT_MAX :: 16

// Elements up to which `packed_quick_sort` inserts each in turn, for all but Strings.
@(private)
SORT_QUICK_LEAF :: 24

// Elements from which `packed_stored_sort` sorts bytes by counting and other numbers by quicksort,
// or by radix from SORT_RADIX_MIN_4, SORT_RADIX_MIN_F32 or SORT_RADIX_MIN_8. Between these and
// SORT_INSERT_MAX the engine's introsort is faster.
@(private)
SORT_COUNT_MIN :: 64
@(private)
SORT_QUICK_MIN_4 :: 160
@(private)
SORT_QUICK_MIN_8 :: 128

// Elements from which `sort_keys` sorts 4-byte integers, 4-byte floats and 8-byte numbers by radix
// instead of quicksort, and from which `sort_vector_lead` sorts its keys by radix. The floats wait
// longer: their keys' top byte takes few values, and each element of a radix pass that adds to the
// count it last added to waits on that store.
@(private)
SORT_RADIX_MIN_4 :: 256
@(private)
SORT_RADIX_MIN_F32 :: 512
@(private)
SORT_RADIX_MIN_8 :: 8192
@(private)
SORT_RADIX_MIN_LEAD :: 768

// Elements from which `packed_stored_sort` sorts a Vector2 array, and a Vector3, Vector4 or Color
// one. Below these the engine's introsort is faster.
@(private)
SORT_VECTOR_MIN_2 :: 256
@(private)
SORT_VECTOR_MIN_WIDE :: 384

// Vector::sort, which orders by the element type's `<` with an introsort: the elements of `a`, one
// number, String, vector or Color each, sorted in place, storage that other arrays share forked
// first (`packed_own`). False with nothing written when the allocator fails, when its size lies
// where the engine sorts faster, when a float or component is -0 and none is a NaN, and when a
// String holds a character 0 or the String layout is not proven. Without those, two elements that
// neither sorts before are the same value, so every correct sort gives the engine's order; with -0
// the order follows the engine's steps. An array that holds a NaN is sorted here at every size, by
// `nan_less`: the engine's `<` cannot order a NaN, and on a release build its introsort, which
// checks its bounds only in debug builds, then writes past the array. Short arrays are sorted by a sorting network or insertion, long ones of bytes by counting, Strings and numbers
// short of their radix minimum by `packed_quick_sort`, and the rest by radix: one stable pass
// per byte from the lowest, on keys that order as the numbers do, skipping a pass where every key
// has the same byte. Strings are sorted at every size, as `array_stored_sort` sorts them. Vectors
// and Colors are sorted only from SORT_VECTOR_MIN_2 or SORT_VECTOR_MIN_WIDE elements: a Vector2 as
// one integer key each (`sort_vector_keys`), a Vector3, Vector4 or Color by its first component's
// key and then by `elem_less` where those tie (`sort_vector_lead`). Only when `packed_layout_known`
// (tools/odin_bindgen.py IN_PLACE).
packed_stored_sort :: proc "contextless" ($E: typeid, a: rawptr) -> bool where intrinsics.type_is_numeric(E) || E == String || intrinsics.type_is_array(E) {
	OWN_MIN :: SORT_INSERT_MAX when E == String else SORT_COUNT_MIN when E == u8 else SORT_QUICK_MIN_8 when size_of(E) == 8 else SORT_QUICK_MIN_4
	p := ([^]rawptr)(a)[PACKED_DATA_WORD]
	if p == nil { return true }
	h := ([^]i64)(uintptr(p) - PACKED_DATA_OFFSET)
	n := h[2]
	if n >= 1 << 32 { return false }
	when intrinsics.type_is_float(E) || intrinsics.type_is_array(E) {
		nan, minus_zero := false, false
		#no_bounds_check for x in ([^]E)(p)[:n] {
			when intrinsics.type_is_array(E) {
				for f in x {
					nan |= f != f
					minus_zero |= transmute(u32)f == 1 << 31
				}
			} else {
				U :: u64 when size_of(E) == 8 else u32
				nan |= x != x
				minus_zero |= transmute(U)x == U(1) << (8 * size_of(E) - 1)
			}
		}
		if nan {
			slot, _, ok := packed_own(E, a, 0)
			if !ok { return false }
			return sort_keys(([^]Nan_Sorted(E))(slot^)[:n])
		}
		if minus_zero { return false }
	}
	when intrinsics.type_is_array(E) {
		if n < (SORT_VECTOR_MIN_2 when len(E) == 2 else SORT_VECTOR_MIN_WIDE) { return false }
	} else {
		if n > SORT_INSERT_MAX && n < OWN_MIN { return false }
	}
	when E == String {
		if !string_layout_known { return false }
		#no_bounds_check for &s in ([^]String)(p)[:n] {
			for c in string_read(&s) { if c == 0 { return false } }
		}
	}
	slot, _, ok := packed_own(E, a, 0)
	if !ok { return false }
	when intrinsics.type_is_array(E) && size_of(E) == 8 {
		return sort_vector_keys(E, slot^, int(n))
	} else when intrinsics.type_is_array(E) {
		return sort_vector_lead(E, slot^, int(n))
	} else {
		return sort_keys(([^]E)(slot^)[:n])
	}
}

// Sorts the `n` Vector2s at `p`, no component a NaN or -0, as integers: each component becomes a
// key that orders as the float does, the first in the top bits, so the whole element orders as its
// `<` does and is one u64, rewritten in place and back after. From SORT_RADIX_MIN_LEAD the keys
// are sorted by radix on the first component alone, then each run of one first component by
// `sort_keys`.
@(private)
sort_vector_keys :: proc "contextless" ($E: typeid, p: rawptr, n: int) -> bool {
	K :: u64
	key :: sort_float_key
	unkey :: #force_inline proc "contextless" (k: u32) -> f32 {
		return transmute(f32)(k & ~u32(1 << 31) if k >> 31 != 0 else ~k)
	}
	xs := ([^]E)(p)[:n]
	ks := ([^]K)(p)[:n]
	#no_bounds_check for i in 0 ..< n {
		v := xs[i]
		k: K
		#unroll for c in 0 ..< len(E) { k = k << 32 | K(key(v[c])) }
		ks[i] = k
	}
	ok := true
	if n < SORT_RADIX_MIN_LEAD {
		ok = sort_keys(ks)
	} else if packed_radix_sort(ks, 4) {
		// The radix orders by the first component's key and leaves the second's in place, so
		// each run of one first component is sorted again. Each pass moves `i` past at least one
		// key.
		i := 0
		#no_bounds_check for i < n {
			lead := ks[i] >> 32
			j := i + 1
			for j < n && ks[j] >> 32 == lead { j += 1 }
			if j - i > 1 { sort_keys(ks[i:j]) }
			i = j
		}
	} else {
		ok = false
	}
	#no_bounds_check for i in 0 ..< n {
		k := ks[i]
		v: E
		#unroll for c in 0 ..< len(E) { v[len(E) - 1 - c] = unkey(u32(k >> (32 * uint(c)))) }
		xs[i] = v
	}
	return ok
}

// The key of `f`, no NaN or -0, as an unsigned value in the same order: the sign bit set and, when
// it was set already, every bit flipped.
@(private)
sort_float_key :: #force_inline proc "contextless" (f: f32) -> u32 {
	u := transmute(u32)f
	return ~u if u >> 31 != 0 else u | 1 << 31
}

// Sorts the `n` Vector3s, Vector4s or Colors at `p`, no component a NaN or -0: one u64 each of the
// first component's key above the element's index, sorted by `sort_keys`, gives the order by the
// first component, ties in their place; the elements are copied back in that order and each run of
// one first component is sorted again by `elem_less`. False with nothing written when the scratch
// storage cannot be had.
@(private)
sort_vector_lead :: proc "contextless" ($E: typeid, p: rawptr, n: int) -> bool {
	xs := ([^]E)(p)[:n]
	block := static_alloc(uint(n * (8 + size_of(E))))
	if block == nil { return false }
	ks := ([^]u64)(block)[:n]
	held := ([^]E)(uintptr(block) + uintptr(n * 8))[:n]
	#no_bounds_check for i in 0 ..< n {
		v := xs[i]
		held[i] = v
		ks[i] = u64(sort_float_key(v[0])) << 32 | u64(i)
	}
	// The elements are in index order, so a stable radix of the key bytes alone gives that order.
	if !(sort_keys(ks) if n < SORT_RADIX_MIN_LEAD else packed_radix_sort(ks, 4)) {
		static_free(block)
		return false
	}
	#no_bounds_check for i in 0 ..< n { xs[i] = held[u32(ks[i])] }
	// Each pass moves `i` past at least one element.
	i := 0
	#no_bounds_check for i < n {
		lead := ks[i] >> 32
		j := i + 1
		for j < n && ks[j] >> 32 == lead { j += 1 }
		if j - i > 1 { sort_keys(xs[i:j]) }
		i = j
	}
	static_free(block)
	return true
}

// Sorts `xs`, fewer than 1 << 32 numbers with no float a NaN or -0, `Nan_Sorted` floats or
// vectors, or Strings with no character 0, so two elements that neither sorts before are the same
// value: by `packed_network_sort` or insertion when short, by counting for long ones of bytes, by `packed_quick_sort` for
// Strings, vectors, `Nan_Sorted`, `Mixed_Number` and numbers short of their radix minimum, and by radix
// otherwise. False with `xs` as it was when the radix scratch
// storage cannot be had. `packed_stored_sort` and `array_stored_sort` sort with it.
@(private)
sort_keys :: proc "contextless" (xs: []$E) -> bool {
	n := len(xs)
	if n <= SORT_INSERT_MAX {
		when intrinsics.type_is_numeric(E) && !intrinsics.type_is_array(E) {
			if n >= SORT_NETWORK_MIN {
				packed_network_sort(xs)
				return true
			}
		}
		packed_insertion_sort(xs)
		return true
	}
	// The introsort depth bound for a quick sort of `n` elements.
	depth :: #force_inline proc "contextless" (n: int) -> int {
		return 2 * (64 - int(intrinsics.count_leading_zeros(u64(n))))
	}
	when E == String || E == Mixed_Number || intrinsics.type_is_array(E) || intrinsics.type_is_specialization_of(E, Nan_Sorted) {
		packed_quick_sort(xs, depth(n))
		return true
	} else when E == u8 {
		counts: [256]int
		#no_bounds_check for x in xs { counts[x] += 1 }
		at := 0
		#no_bounds_check for c, v in counts {
			for k in at ..< at + c { xs[k] = u8(v) }
			at += c
		}
		return true
	} else {
		when size_of(E) == 8 || size_of(E) == 4 {
			if n < (SORT_RADIX_MIN_8 when size_of(E) == 8 else SORT_RADIX_MIN_F32 when intrinsics.type_is_float(E) else SORT_RADIX_MIN_4) {
				packed_quick_sort(xs, depth(n))
				return true
			}
		}
		return packed_radix_sort(xs, 0)
	}
}

// The `<` of `sort_keys`, by value so the numbers stay in registers: a number's own, a String's
// `string_less`.
@(private)
sort_less :: #force_inline proc "contextless" (a, b: $E) -> bool {
	when E == String {
		a, b := a, b
		return string_less(&a, &b)
	} else when intrinsics.type_is_array(E) {
		a, b := a, b
		return elem_less(&a, &b)
	} else when intrinsics.type_is_specialization_of(E, Nan_Sorted) {
		return nan_less(a.v, b.v)
	} else when E == Mixed_Number {
		return mixed_less(a, b)
	} else {
		return a < b
	}
}

// An element of an Array of ints and floats that holds a NaN: its Variant tag and its 8 bytes,
// which `sort_keys` sorts by `mixed_less`.
@(private)
Mixed_Number :: struct {
	tag: u64,
	v:   u64,
}

// The order `array_stored_sort` gives ints and floats mixed with a NaN: by value as doubles in the
// `nan_less` order, then an int before a float of the same double, then two ints by their own
// value, which can differ past 2^53. Only elements of the same type and bits tie.
@(private)
mixed_less :: #force_inline proc "contextless" (a, b: Mixed_Number) -> bool {
	INT :: u64(gde.VariantType.INT)
	x := f64(i64(a.v)) if a.tag == INT else transmute(f64)a.v
	y := f64(i64(b.v)) if b.tag == INT else transmute(f64)b.v
	if transmute(u64)x != transmute(u64)y { return nan_float_less(x, y) }
	if a.tag != b.tag { return a.tag == INT }
	return a.tag == INT && i64(a.v) < i64(b.v)
}

// A float, vector or Color of an array that holds a NaN, which `sort_keys` sorts by `nan_less`.
@(private)
Nan_Sorted :: struct($E: typeid) {
	v: E,
}

// The order `packed_stored_sort` gives an array that holds a NaN: component by component, the
// first whose bits differ decides. A NaN sorts after every number, NaNs by their bits as unsigned
// integers, and numbers by value with -0 before 0, so only elements of the same bits tie.
@(private)
nan_less :: #force_inline proc "contextless" (a, b: $E) -> bool {
	when intrinsics.type_is_array(E) {
		#unroll for i in 0 ..< len(E) {
			if transmute(u32)a[i] != transmute(u32)b[i] { return nan_float_less(a[i], b[i]) }
		}
		return false
	} else {
		return nan_float_less(a, b)
	}
}

// `nan_less` of two floats: a NaN after every number and NaNs by their bits; numbers by the key of
// `packed_radix_sort`, the sign bit set when positive and every bit flipped when negative.
@(private)
nan_float_less :: #force_inline proc "contextless" (a, b: $F) -> bool {
	U :: u64 when size_of(F) == 8 else u32
	SIGN :: U(1) << (8 * size_of(F) - 1)
	x, y := transmute(U)a, transmute(U)b
	if a != a || b != b { return b != b && (a == a || x < y) }
	kx := ~x if x & SIGN != 0 else x | SIGN
	ky := ~y if y & SIGN != 0 else y | SIGN
	return kx < ky
}

// Batcher's odd-even merge network for 16 inputs: 63 compare-exchanges in 10 layers, each pair
// (a, b) leaving the smaller in a. Checked on every one of the 2^16 inputs of zeros and ones.
@(private)
SORT_NETWORK_16 :: [63][2]u8{
	{0, 1}, {2, 3}, {4, 5}, {6, 7}, {8, 9}, {10, 11}, {12, 13}, {14, 15},
	{0, 2}, {1, 3}, {4, 6}, {5, 7}, {8, 10}, {9, 11}, {12, 14}, {13, 15},
	{1, 2}, {5, 6}, {9, 10}, {13, 14},
	{0, 4}, {1, 5}, {2, 6}, {3, 7}, {8, 12}, {9, 13}, {10, 14}, {11, 15},
	{2, 4}, {3, 5}, {10, 12}, {11, 13},
	{1, 2}, {3, 4}, {5, 6}, {9, 10}, {11, 12}, {13, 14},
	{0, 8}, {1, 9}, {2, 10}, {3, 11}, {4, 12}, {5, 13}, {6, 14}, {7, 15},
	{4, 8}, {5, 9}, {6, 10}, {7, 11},
	{2, 4}, {3, 5}, {6, 8}, {7, 9}, {10, 12}, {11, 13},
	{1, 2}, {3, 4}, {5, 6}, {7, 8}, {9, 10}, {11, 12}, {13, 14},
}

// Elements from which `sort_keys` sorts up to SORT_INSERT_MAX numbers by `packed_network_sort`
// instead of by insertion, whose branches on random input mispredict.
@(private)
SORT_NETWORK_MIN :: 9

// Sorts `xs`, at most 16 numbers with no float a NaN or -0, with no branch on the values: the
// elements and, after them, the largest value of `E` (infinity for floats) fill 16 slots that
// SORT_NETWORK_16 sorts with min and max; the filler ends up last, so the first `len(xs)` slots are
// `xs` sorted. Two elements that neither sorts before are the same value, so the order is the one
// every correct sort gives.
@(private)
packed_network_sort :: #force_inline proc "contextless" (xs: []$E) where intrinsics.type_is_numeric(E), !intrinsics.type_is_array(E) {
	top := max(E)
	when intrinsics.type_is_float(E) && size_of(E) == 8 {
		top = transmute(E)u64(0x7ff0_0000_0000_0000)
	} else when intrinsics.type_is_float(E) {
		top = transmute(E)u32(0x7f80_0000)
	}
	v: [16]E = top
	n := len(xs)
	#no_bounds_check for i in 0 ..< n { v[i] = xs[i] }
	net := SORT_NETWORK_16
	#unroll for k in 0 ..< len(net) {
		a, b := v[net[k][0]], v[net[k][1]]
		v[net[k][0]], v[net[k][1]] = min(a, b), max(a, b)
	}
	#no_bounds_check for i in 0 ..< n { xs[i] = v[i] }
}

// Sorts `xs` by inserting each element in turn, for `sort_keys`.
@(private)
packed_insertion_sort :: #force_inline proc "contextless" (xs: []$E) {
	#no_bounds_check for i in 1 ..< len(xs) {
		v := xs[i]
		j := i
		for j > 0 && sort_less(v, xs[j - 1]) {
			xs[j] = xs[j - 1]
			j -= 1
		}
		xs[j] = v
	}
}

// The quicksort of `sort_keys` on `xs`, no float a NaN or -0 and no String with a character 0:
// the median of three as the pivot, then a partition with no branch on the comparison, which moves
// each element to the end of the run below the pivot and advances that end only when the element
// is below. The first element after the pivot is held out, leaving a hole: each step fills the hole
// with the element at the run's end and puts the new element there, so the hole moves to where the
// new one was, one load fewer than a swap; the held element goes in last. When none is below, the rest is partitioned again on not above the pivot, which takes every
// element equal to it, the same value, out of further passes. The smaller part recurses and the larger loops, so the stack holds
// at most log2 of the size frames; past `depth` partitions a part is heap sorted, and a part of
// SORT_INSERT_MAX or fewer is sorted by insertion.
@(private)
packed_quick_sort :: proc "contextless" (xs: []$E, depth: int) {
	// Insertion's comparisons of Strings cost more than a partition's moves; numbers the reverse.
	LEAF :: SORT_INSERT_MAX when E == String else SORT_QUICK_LEAF
	xs, depth := xs, depth
	// Each pass leaves fewer elements in `xs`, at least the pivot gone.
	#no_bounds_check for len(xs) > LEAF {
		if depth == 0 {
			packed_heap_sort(xs)
			return
		}
		depth -= 1
		n := len(xs)
		a, b, c := xs[0], xs[n / 2], xs[n - 1]
		mid := n / 2 if sort_less(a, b) == sort_less(b, c) else 0 if sort_less(b, a) == sort_less(a, c) else n - 1
		xs[0], xs[mid] = xs[mid], xs[0]
		pivot := xs[0]
		gap := xs[1]
		hole := 1
		m := 1
		for i in 2 ..< n {
			x := xs[i]
			below := sort_less(x, pivot)
			xs[hole] = xs[m]
			xs[m] = x
			hole = i
			m += int(below)
		}
		{
			below := sort_less(gap, pivot)
			xs[hole] = xs[m]
			xs[m] = gap
			m += int(below)
		}
		if m == 1 {
			for i in 1 ..< n {
				x := xs[i]
				same := !sort_less(pivot, x)
				xs[i] = xs[m]
				xs[m] = x
				m += int(same)
			}
			xs = xs[m:]
			continue
		}
		xs[0], xs[m - 1] = xs[m - 1], xs[0]
		lower, upper := xs[:m - 1], xs[m:]
		if len(lower) < len(upper) {
			packed_quick_sort(lower, depth)
			xs = upper
		} else {
			packed_quick_sort(upper, depth)
			xs = lower
		}
	}
	packed_insertion_sort(xs)
}

// Sorts `xs` with a binary max-heap, for the parts of `packed_quick_sort` past its depth.
@(private)
packed_heap_sort :: proc "contextless" (xs: []$E) {
	sift :: #force_inline proc "contextless" (xs: []E, root: int, end: int) {
		r := root
		#no_bounds_check for {
			child := 2 * r + 1
			if child >= end { return }
			if child + 1 < end && sort_less(xs[child], xs[child + 1]) { child += 1 }
			if !sort_less(xs[r], xs[child]) { return }
			xs[r], xs[child] = xs[child], xs[r]
			r = child
		}
	}
	n := len(xs)
	for i := n / 2 - 1; i >= 0; i -= 1 { sift(xs, i, n) }
	#no_bounds_check for end := n - 1; end > 0; end -= 1 {
		xs[0], xs[end] = xs[end], xs[0]
		sift(xs, 0, end)
	}
}

// The radix passes of `sort_keys` on `xs`, no float a NaN or -0, from byte FROM up: the bytes
// below it are left in the order `xs` has them. A pass takes 8 bits of a 4-byte key and 11 of an
// 8-byte one, so 4, 6, or with FROM 4, 3 passes. False with nothing written when the scratch
// storage cannot be had.
@(private)
packed_radix_sort :: proc "contextless" (xs: []$E, $FROM: int) -> bool {
	K :: size_of(E)
	U :: u64 when K == 8 else u32
	S :: i64 when K == 8 else i32
	SIGN :: U(1) << (8 * K - 1)
	// The number as an unsigned value in the same order: a float's sign bit set and, when it was
	// set already, every bit flipped; a signed integer's sign bit flipped; an unsigned one as it is.
	key :: #force_inline proc "contextless" (x: E) -> U {
		when intrinsics.type_is_float(E) {
			b := transmute(U)x
			return b ~ (U(S(b) >> (8 * K - 1)) | SIGN)
		} else when intrinsics.type_is_unsigned(E) {
			return U(x)
		} else {
			return U(x) ~ SIGN
		}
	}
	D :: 11 when K == 8 else 8
	LO :: 8 * FROM
	P :: (8 * K - LO + D - 1) / D
	M :: U(1) << D - 1
	digit :: #force_inline proc "contextless" (k: U, q: int) -> uint {
		return uint(k >> uint(LO + D * q) & M)
	}
	counts: [P][1 << D]u32
	#no_bounds_check for x in xs {
		k := key(x)
		#unroll for q in 0 ..< P { counts[q][digit(k, q)] += 1 }
	}
	scratch := ([^]E)(static_alloc(uint(len(xs) * K)))
	if scratch == nil { return false }
	src, dst := xs, scratch[:len(xs)]
	#no_bounds_check for q in 0 ..< P {
		hist := &counts[q]
		if hist[digit(key(src[0]), q)] == u32(len(xs)) { continue }
		sum: u32
		for &c in hist { c, sum = sum, sum + c }
		for x in src {
			d := digit(key(x), q)
			dst[hist[d]] = x
			hist[d] += 1
		}
		src, dst = dst, src
	}
	if raw_data(src) != raw_data(xs) {
		intrinsics.mem_copy_non_overlapping(raw_data(xs), raw_data(src), len(xs) * K)
	}
	static_free(scratch)
	return true
}

// Whether `packed_ref` and `packed_stored_clear` count references as the engine does, for
// `check_packed_layout`: on byte array `a`, which two arrays share, a `packed_ref` copy adds one
// reference and holds the same storage, and clearing it takes the reference away and leaves it
// empty; the last clear of a String array gives up the reference its String held.
@(private)
packed_lifetimes_hold :: proc "contextless" (a: ^PackedByteArray) -> bool {
	p := ([^]rawptr)(a)[PACKED_DATA_WORD]
	h := ([^]i64)(uintptr(p) - PACKED_DATA_OFFSET)
	r := packed_ref(a)
	shared := ([^]rawptr)(&r)[PACKED_DATA_WORD] == p && ([^]rawptr)(&r)[0] == nil && h[0] == 3
	packed_stored_clear(u8, &r)
	cleared := ([^]rawptr)(&r)[PACKED_DATA_WORD] == nil && h[0] == 2
	s := string_of("check_packed_layout")
	defer destroy[.STRING](&s)
	held := ([^]i64)(uintptr((^rawptr)(&s)^) - STRING_DATA_OFFSET)
	before := held[0]
	x := packed_string_array_new()
	packed_string_array_push_back(&x, s)
	pushed := held[0] == before + 1
	packed_stored_clear(String, &x)
	return shared && cleared && pushed && held[0] == before
}

// Whether a Variant made from packed array `a` of `type` holds it where `variant_packed` reads it,
// sharing its storage, for `check_packed_layout`.
@(private)
packed_in_variant :: proc "contextless" (a: rawptr, type: gde.VariantType) -> bool {
	v: Variant
	from_type[type](&v, a)
	defer gde.variant_destroy(&v)
	p := internal[type](&v)
	return p == variant_packed(&v) && ([^]rawptr)(p)[PACKED_DATA_WORD] == ([^]rawptr)(a)[PACKED_DATA_WORD]
}

// Sets `packed_layout_known` from packed arrays of known size: one shared by two references, one
// grown by a push so its capacity differs from its size, and one emptied by a resize. A Variant
// made from two of them must hold them where `variant_packed` reads.
check_packed_layout :: proc "contextless" () {
	// The header before the elements: the reference count, the capacity, then the size.
	holds :: proc "contextless" (a: rawptr, data: rawptr, n: i64, refs: i64) -> bool {
		p := ([^]rawptr)(a)[PACKED_DATA_WORD]
		if p == nil || p != data { return false }
		h := ([^]i64)(uintptr(p) - PACKED_DATA_OFFSET)
		return h[0] == refs && h[1] >= n && h[2] == n && uintptr(p) - PACKED_SIZE_OFFSET == uintptr(&h[2])
	}
	a := packed_byte_array_new()
	packed_byte_array_resize(&a, 3)
	b := packed_byte_array_new_from_packed_byte_array(a)
	c := packed_vector3_array_new()
	packed_vector3_array_resize(&c, 37)
	packed_vector3_array_push_back(&c, Vector3{})
	// A second push must fit the capacity the first one grew to, and leave it as it was.
	capacity := packed_stored_size(&c) == 38 ? ([^]i64)(uintptr(([^]rawptr)(&c)[PACKED_DATA_WORD]) - PACKED_DATA_OFFSET)[1] : 0
	packed_vector3_array_push_back(&c, Vector3{})
	e := packed_int64_array_new()
	packed_int64_array_resize(&e, 2)
	packed_int64_array_resize(&e, 0)
	v: gde.GodotVersion2
	gde.get_godot_version2(&v)
	packed_48 = v.major > 4 || (v.major == 4 && v.minor >= 8)
	packed_layout_known =
		holds(&a, gde.packed_byte_array_operator_index_const(&a, 0), 3, 2) &&
		holds(&b, gde.packed_byte_array_operator_index_const(&b, 0), 3, 2) &&
		holds(&c, gde.packed_vector3_array_operator_index_const(&c, 0), 39, 1) && capacity > 39 &&
		([^]i64)(uintptr(([^]rawptr)(&c)[PACKED_DATA_WORD]) - PACKED_DATA_OFFSET)[1] == capacity &&
		([^]rawptr)(&e)[PACKED_DATA_WORD] == nil
	packed_layout_known = packed_layout_known && packed_lifetimes_hold(&a) &&
		packed_in_variant(&a, .PACKED_BYTE_ARRAY) && packed_in_variant(&c, .PACKED_VECTOR3_ARRAY)
	destroy[.PACKED_INT64_ARRAY](&e)
	destroy[.PACKED_VECTOR3_ARRAY](&c)
	destroy[.PACKED_BYTE_ARRAY](&b)
	destroy[.PACKED_BYTE_ARRAY](&a)
}

// Element `index` of `xs`, or the engine's out-of-bounds error and false, as `get` reports it.
@(private)
packed_at :: #force_inline proc "contextless" (xs: []$E, index: i64) -> (E, bool) {
	if index < 0 || index >= i64(len(xs)) {
		packed_index_error(index, i64(len(xs)))
		return {}, false
	}
	return xs[index], true
}

// Logs ERR_FAIL_INDEX_V's message for `get` at `index` of an array of `n` elements.
@(private)
packed_index_error :: proc "contextless" (index, n: i64) {
	buf: [128]u8
	k := copy(buf[:], "Index p_index = ")
	k += decimal_into(buf[k:], index)
	k += copy(buf[k:], " is out of bounds (p_instance->size() = ")
	k += decimal_into(buf[k:], n)
	k += copy(buf[k:], ").")
	buf[k] = 0
	raw_error(cstring(&buf[0]), "", #file, #line, 1)
}

// Writes `v` in decimal at the start of `buf`, which holds 20 bytes or more, and returns the count.
@(private)
decimal_into :: proc "contextless" (buf: []u8, v: i64) -> int {
	digits: [20]u8
	m := u64(v) if v >= 0 else u64(0) - u64(v)
	d := len(digits)
	for _ in 0 ..< len(digits) {
		d -= 1
		digits[d] = u8('0' + m % 10)
		m /= 10
		if m == 0 { break }
	}
	k := 0
	if v < 0 { buf[0] = '-'; k = 1 }
	return k + copy(buf[k:], digits[d:])
}

// Whether two elements are equal under their type's `==`: per component for the vectors and Color,
// so -0 equals 0 and a NaN equals nothing.
@(private)
elem_eq :: #force_inline proc "contextless" (a, b: ^$E) -> bool {
	when E == String {
		// string_equal's in-place test, inlined so a search checks the layout once, not per element.
		if !string_layout_known { return string_equal(a, b) }
		pa, pb := (^rawptr)(a)^, (^rawptr)(b)^
		if pa == pb { return true }
		n := string_stored_length(a)
		return n == string_stored_length(b) && runes_equal(([^]rune)(pa), ([^]rune)(pb), int(n))
	} else when E == Vector4 || E == Color {
		// Four floats compared as one vector: the same `==` per component, in one instruction.
		return intrinsics.simd_reduce_and(intrinsics.simd_lanes_eq(elem_lanes(a), elem_lanes(b))) != 0
	} else when intrinsics.type_is_array(E) {
		// Every component compared and the answers combined, so a search has no branch per component.
		eq := true
		#unroll for i in 0 ..< len(E) { eq &= a[i] == b[i] }
		return eq
	} else {
		return a^ == b^
	}
}

// The components of a float vector element as four lanes, the ones it lacks zero.
@(private)
elem_lanes :: #force_inline proc "contextless" (a: ^$E) -> #simd[4]f32 {
	when size_of(E) == size_of([4]f32) {
		return intrinsics.unaligned_load((^#simd[4]f32)(a))
	} else {
		// Copied out, so no read goes past the last element of an array.
		wide: [4]f32
		#unroll for i in 0 ..< len(E) { wide[i] = a[i] }
		return intrinsics.unaligned_load((^#simd[4]f32)(&wide))
	}
}

// Whether `a` sorts before `b` under their type's `<`: the vectors and Color compare a component
// only when the ones before it are `==`, and Strings by character code up to the first difference
// or terminator.
@(private)
elem_less :: #force_inline proc "contextless" (a, b: ^$E) -> bool {
	when E == String {
		return string_less(a, b)
	} else when intrinsics.type_is_array(E) {
		when len(E) > 2 {
			// All components compared at once: the first that differs decides, and it is the lowest
			// set bit of `differ`. A NaN differs and is not less, so it decides false, as the
			// engine's chain of `==` and `<` does.
			x, y := elem_lanes(a), elem_lanes(b)
			differ := transmute(u8)intrinsics.simd_extract_msbs(intrinsics.simd_lanes_ne(x, y))
			less := transmute(u8)intrinsics.simd_extract_msbs(intrinsics.simd_lanes_lt(x, y))
			return (less & differ & (0 - differ)) != 0
		} else {
			// Two components with no branch: the first is less, or equal with the second less. A
			// NaN is neither, so it ends the comparison as false.
			return (a[0] < b[0]) | ((a[0] == b[0]) & (a[1] < b[1]))
		}
	} else {
		return a^ < b^
	}
}

// String's `<`: the characters compared as unsigned codes until one differs or `a` ends, its end
// read as the terminator 0, as str_compare reads it.
@(private)
string_less :: #force_inline proc "contextless" (a, b: ^String) -> bool {
	x, y := string_read(a), string_read(b)
	n := min(len(x), len(y))
	#no_bounds_check for i in 0 ..< n {
		l, r := u32(x[i]), u32(y[i])
		if l == 0 || l != r { return l < r }
	}
	// Equal so far: `a` is less only when it ends here and `b` goes on with a character.
	#no_bounds_check return len(x) == n && n < len(y) && y[n] != 0
}

// Four Vector3 elements are twelve floats, read as three vectors and compared with the value's
// components in the order they fall there. `v3_needles` gives those three orders and
// `v3_group_hits` the answer for the four elements at `floats`: bits 0, 3, 6 and 9, one per
// element, set where all three of its components equal the value's.
@(private)
v3_needles :: #force_inline proc "contextless" (v: ^Vector3) -> [3]#simd[4]f32 {
	x, y, z := v[0], v[1], v[2]
	return {
		intrinsics.unaligned_load((^#simd[4]f32)(&[4]f32{x, y, z, x})),
		intrinsics.unaligned_load((^#simd[4]f32)(&[4]f32{y, z, x, y})),
		intrinsics.unaligned_load((^#simd[4]f32)(&[4]f32{z, x, y, z})),
	}
}
@(private)
v3_group_hits :: #force_inline proc "contextless" (floats: [^]f32, needles: [3]#simd[4]f32) -> u32 {
	a := u32(transmute(u8)intrinsics.simd_extract_msbs(intrinsics.simd_lanes_eq(intrinsics.unaligned_load((^#simd[4]f32)(&floats[0])), needles[0])))
	b := u32(transmute(u8)intrinsics.simd_extract_msbs(intrinsics.simd_lanes_eq(intrinsics.unaligned_load((^#simd[4]f32)(&floats[4])), needles[1])))
	c := u32(transmute(u8)intrinsics.simd_extract_msbs(intrinsics.simd_lanes_eq(intrinsics.unaligned_load((^#simd[4]f32)(&floats[8])), needles[2])))
	m := a | b << 4 | c << 8
	return m & (m >> 1) & (m >> 2) & 0b001001001001
}

// The four Vector4s or Colors at `p` against `needle`, one bit each, set where all four lanes
// equal. The four lane masks are packed to bytes and read by one movemask, a nibble per element.
@(private, enable_target_feature="sse2")
q4_group_hits :: #force_inline proc "contextless" (p: ^$E, needle: #simd[4]f32) -> u32 {
	q := ([^]E)(p)
	m0 := transmute(x86.__m128i)intrinsics.simd_lanes_eq(elem_lanes(&q[0]), needle)
	m1 := transmute(x86.__m128i)intrinsics.simd_lanes_eq(elem_lanes(&q[1]), needle)
	m2 := transmute(x86.__m128i)intrinsics.simd_lanes_eq(elem_lanes(&q[2]), needle)
	m3 := transmute(x86.__m128i)intrinsics.simd_lanes_eq(elem_lanes(&q[3]), needle)
	m := u32(x86._mm_movemask_epi8(x86._mm_packs_epi16(x86._mm_packs_epi32(m0, m1), x86._mm_packs_epi32(m2, m3))))
	return m & (m >> 1) & (m >> 2) & (m >> 3) & 0x1111
}

// Vector::find: the first `v` at or after `from`, a negative `from` counting back from the end, or
// -1, also for a `from` outside the array.
@(private, enable_target_feature="sse2")
packed_find :: proc "contextless" (xs: []$E, v: ^E, from: i64) -> i64 {
	n := i64(len(xs))
	from := from + n if from < 0 else from
	if from < 0 || from >= n { return -1 }
	start := from
	when E == Vector3 {
		// Four at a time by `v3_group_hits`; the lowest set bit is the first match.
		needles := v3_needles(v)
		floats := ([^]f32)(raw_data(xs))
		#no_bounds_check for _ in 0 ..< (n - from) / 4 {
			hits := v3_group_hits(floats[start * 3:], needles)
			if hits != 0 { return start + i64(intrinsics.count_trailing_zeros(hits) / 3) }
			start += 4
		}
	} else when E == String {
		// The needle's storage and length read once, not once per element as `elem_eq` reads them.
		if string_layout_known {
			pv := (^rawptr)(v)^
			nv := string_stored_length(v)
			#no_bounds_check for i in start ..< n {
				px := (^rawptr)(&xs[i])^
				if px == pv { return i }
				if string_stored_length(&xs[i]) == nv && runes_equal(([^]rune)(px), ([^]rune)(pv), int(nv)) { return i }
			}
			return -1
		}
	} else when E == Vector4 || E == Color {
		// Four at a time by `q4_group_hits`; the lowest set bit is the first match.
		needle := elem_lanes(v)
		#no_bounds_check for _ in 0 ..< (n - from) / 4 {
			hits := q4_group_hits(&xs[start], needle)
			if hits != 0 { return start + i64(intrinsics.count_trailing_zeros(hits) / 4) }
			start += 4
		}
	} else {
		// Whole blocks of PACKED_BLOCK tested with no branch per element, so the compares vectorize;
		// the block holding the first `v` is then searched one by one.
		#no_bounds_check for _ in 0 ..< (n - from) / PACKED_BLOCK {
			hit := false
			#unroll for k in 0 ..< PACKED_BLOCK { hit |= elem_eq(&xs[start + i64(k)], v) }
			if hit { break }
			start += PACKED_BLOCK
		}
	}
	#no_bounds_check for i in start ..< n { if elem_eq(&xs[i], v) { return i } }
	return -1
}

// Vector::rfind: the last `v` at or before `from`, `from` read as in `packed_find`.
@(private)
packed_rfind :: proc "contextless" (xs: []$E, v: ^E, from: i64) -> i64 {
	n := i64(len(xs))
	from := from + n if from < 0 else from
	if from < 0 || from >= n { return -1 }
	last := from
	when E == Vector3 {
		// Four at a time ending at `last`; the highest set bit is the last match.
		needles := v3_needles(v)
		floats := ([^]f32)(raw_data(xs))
		#no_bounds_check for _ in 0 ..< (from + 1) / 4 {
			hits := v3_group_hits(floats[(last - 3) * 3:], needles)
			if hits != 0 { return last - 3 + i64((31 - intrinsics.count_leading_zeros(hits)) / 3) }
			last -= 4
		}
	} else when E == Vector4 || E == Color {
		// Four to a pass going down from `last`, each one vector compare that returns on a match,
		// so the loop's own test runs once for four elements.
		#no_bounds_check for _ in 0 ..< (from + 1) / 4 {
			#unroll for k in 0 ..< 4 { if elem_eq(&xs[last - i64(k)], v) { return last - i64(k) } }
			last -= 4
		}
	} else when E != String {
		// Blocks ending at `last`, tested as in `packed_find`, going down.
		#no_bounds_check for _ in 0 ..< (from + 1) / PACKED_BLOCK {
			hit := false
			#unroll for k in 0 ..< PACKED_BLOCK { hit |= elem_eq(&xs[last - i64(k)], v) }
			if hit { break }
			last -= PACKED_BLOCK
		}
	}
	#no_bounds_check for i := last; i >= 0; i -= 1 {
		if elem_eq(&xs[i], v) { return i }
	}
	return -1
}

// Vector::count: how many elements equal `v`.
@(private, enable_target_feature="sse2")
packed_count :: proc "contextless" (xs: []$E, v: ^E) -> (c: i64) {
	when size_of(E) == 1 {
		// Bytes are counted 255 at a time into a byte, so the compares stay sixteen to an
		// instruction and are not widened to the 64-bit total one by one.
		CHUNK :: 255
		rest := xs
		for _ in 0 ..= len(xs) / CHUNK {
			part := rest[:min(len(rest), CHUNK)]
			hits: u8
			for &x in part { hits += u8(elem_eq(&x, v)) }
			c += i64(hits)
			rest = rest[len(part):]
		}
	} else when E == Vector3 {
		// Four at a time by `v3_group_hits`, whose set bits are the matches.
		needles := v3_needles(v)
		floats := ([^]f32)(raw_data(xs))
		groups := len(xs) / 4
		#no_bounds_check for g in 0 ..< groups {
			c += i64(intrinsics.count_ones(v3_group_hits(floats[g * 12:], needles)))
		}
		for &e in xs[groups * 4:] { c += i64(elem_eq(&e, v)) }
	} else when E == Vector4 || E == Color {
		// Four at a time by `q4_group_hits`, whose set bits are the matches.
		needle := elem_lanes(v)
		groups := len(xs) / 4
		#no_bounds_check for g in 0 ..< groups {
			c += i64(intrinsics.count_ones(q4_group_hits(&xs[g * 4], needle)))
		}
		for &e in xs[groups * 4:] { c += i64(elem_eq(&e, v)) }
	} else {
		for &x in xs { if elem_eq(&x, v) { c += 1 } }
	}
	return
}

// Span::bisect: where `v` goes in sorted `xs`, before the elements equal to it when `before`, after
// them otherwise.
@(private)
packed_bsearch :: proc "contextless" (xs: []$E, v: ^E, before: bool) -> i64 {
	lo, hi := 0, len(xs)
	// Each step halves hi - lo, so 64 steps cover any length. The bound is counted once per eight
	// unrolled steps and not once per step: a counter test on every step is a third branch in a
	// two-branch loop and cost 4.2 to 4.6 ns for 64 elements where the engine's unbounded loop
	// takes 3.0 to 3.3 ns. Eight rounds of eight steps take 2.8 to 3.6 ns, the spread being where
	// the loop lands in its 64-byte lines. One loop per `before`, so the choice is made once.
	if before {
		rounds_before: for _ in 0 ..< 8 {
			#unroll for _ in 0 ..< 8 {
				if lo >= hi { break rounds_before }
				mid := int(uint(lo + hi) >> 1)
				#no_bounds_check if elem_less(&xs[mid], v) { lo = mid + 1 } else { hi = mid }
			}
		}
	} else {
		rounds_after: for _ in 0 ..< 8 {
			#unroll for _ in 0 ..< 8 {
				if lo >= hi { break rounds_after }
				mid := int(uint(lo + hi) >> 1)
				#no_bounds_check if !elem_less(v, &xs[mid]) { lo = mid + 1 } else { hi = mid }
			}
		}
	}
	return i64(lo)
}

packed_byte_array_get :: proc "contextless" (self: ^PackedByteArray, index: i64) -> i64 { v, _ := packed_at(packed_read(self), index); return i64(v) }
packed_byte_array_has :: proc "contextless" (self: ^PackedByteArray, value: i64) -> bool { v := u8(value); return packed_find(packed_read(self), &v, 0) != -1 }
packed_byte_array_find :: proc "contextless" (self: ^PackedByteArray, value: i64, from: i64 = 0) -> i64 { v := u8(value); return packed_find(packed_read(self), &v, from) }
packed_byte_array_rfind :: proc "contextless" (self: ^PackedByteArray, value: i64, from: i64 = -1) -> i64 { v := u8(value); return packed_rfind(packed_read(self), &v, from) }
packed_byte_array_count :: proc "contextless" (self: ^PackedByteArray, value: i64) -> i64 { v := u8(value); return packed_count(packed_read(self), &v) }
packed_byte_array_bsearch :: proc "contextless" (self: ^PackedByteArray, value: i64, before: bool = true) -> i64 { v := u8(value); return packed_bsearch(packed_read(self), &v, before) }

packed_int32_array_get :: proc "contextless" (self: ^PackedInt32Array, index: i64) -> i64 { v, _ := packed_at(packed_read(self), index); return i64(v) }
packed_int32_array_has :: proc "contextless" (self: ^PackedInt32Array, value: i64) -> bool { v := i32(value); return packed_find(packed_read(self), &v, 0) != -1 }
packed_int32_array_find :: proc "contextless" (self: ^PackedInt32Array, value: i64, from: i64 = 0) -> i64 { v := i32(value); return packed_find(packed_read(self), &v, from) }
packed_int32_array_rfind :: proc "contextless" (self: ^PackedInt32Array, value: i64, from: i64 = -1) -> i64 { v := i32(value); return packed_rfind(packed_read(self), &v, from) }
packed_int32_array_count :: proc "contextless" (self: ^PackedInt32Array, value: i64) -> i64 { v := i32(value); return packed_count(packed_read(self), &v) }
packed_int32_array_bsearch :: proc "contextless" (self: ^PackedInt32Array, value: i64, before: bool = true) -> i64 { v := i32(value); return packed_bsearch(packed_read(self), &v, before) }

packed_int64_array_get :: proc "contextless" (self: ^PackedInt64Array, index: i64) -> i64 { v, _ := packed_at(packed_read(self), index); return v }
packed_int64_array_has :: proc "contextless" (self: ^PackedInt64Array, value: i64) -> bool { v := value; return packed_find(packed_read(self), &v, 0) != -1 }
packed_int64_array_find :: proc "contextless" (self: ^PackedInt64Array, value: i64, from: i64 = 0) -> i64 { v := value; return packed_find(packed_read(self), &v, from) }
packed_int64_array_rfind :: proc "contextless" (self: ^PackedInt64Array, value: i64, from: i64 = -1) -> i64 { v := value; return packed_rfind(packed_read(self), &v, from) }
packed_int64_array_count :: proc "contextless" (self: ^PackedInt64Array, value: i64) -> i64 { v := value; return packed_count(packed_read(self), &v) }
packed_int64_array_bsearch :: proc "contextless" (self: ^PackedInt64Array, value: i64, before: bool = true) -> i64 { v := value; return packed_bsearch(packed_read(self), &v, before) }

packed_float32_array_get :: proc "contextless" (self: ^PackedFloat32Array, index: i64) -> f64 { v, _ := packed_at(packed_read(self), index); return f64(v) }
packed_float32_array_has :: proc "contextless" (self: ^PackedFloat32Array, value: f64) -> bool { v := f32(value); return packed_find(packed_read(self), &v, 0) != -1 }
packed_float32_array_find :: proc "contextless" (self: ^PackedFloat32Array, value: f64, from: i64 = 0) -> i64 { v := f32(value); return packed_find(packed_read(self), &v, from) }
packed_float32_array_rfind :: proc "contextless" (self: ^PackedFloat32Array, value: f64, from: i64 = -1) -> i64 { v := f32(value); return packed_rfind(packed_read(self), &v, from) }
packed_float32_array_count :: proc "contextless" (self: ^PackedFloat32Array, value: f64) -> i64 { v := f32(value); return packed_count(packed_read(self), &v) }
packed_float32_array_bsearch :: proc "contextless" (self: ^PackedFloat32Array, value: f64, before: bool = true) -> i64 { v := f32(value); return packed_bsearch(packed_read(self), &v, before) }

packed_float64_array_get :: proc "contextless" (self: ^PackedFloat64Array, index: i64) -> f64 { v, _ := packed_at(packed_read(self), index); return v }
packed_float64_array_has :: proc "contextless" (self: ^PackedFloat64Array, value: f64) -> bool { v := value; return packed_find(packed_read(self), &v, 0) != -1 }
packed_float64_array_find :: proc "contextless" (self: ^PackedFloat64Array, value: f64, from: i64 = 0) -> i64 { v := value; return packed_find(packed_read(self), &v, from) }
packed_float64_array_rfind :: proc "contextless" (self: ^PackedFloat64Array, value: f64, from: i64 = -1) -> i64 { v := value; return packed_rfind(packed_read(self), &v, from) }
packed_float64_array_count :: proc "contextless" (self: ^PackedFloat64Array, value: f64) -> i64 { v := value; return packed_count(packed_read(self), &v) }
packed_float64_array_bsearch :: proc "contextless" (self: ^PackedFloat64Array, value: f64, before: bool = true) -> i64 { v := value; return packed_bsearch(packed_read(self), &v, before) }

// Owns what it answers: destroy it. Out of bounds, an empty String.
packed_string_array_get :: proc "contextless" (self: ^PackedStringArray, index: i64) -> String {
	v, ok := packed_at(packed_read(self), index)
	if !ok { return {} }
	return string_copy(&v)
}
packed_string_array_has :: proc "contextless" (self: ^PackedStringArray, value: String) -> bool { v := value; return packed_find(packed_read(self), &v, 0) != -1 }
packed_string_array_find :: proc "contextless" (self: ^PackedStringArray, value: String, from: i64 = 0) -> i64 { v := value; return packed_find(packed_read(self), &v, from) }
packed_string_array_rfind :: proc "contextless" (self: ^PackedStringArray, value: String, from: i64 = -1) -> i64 { v := value; return packed_rfind(packed_read(self), &v, from) }
packed_string_array_count :: proc "contextless" (self: ^PackedStringArray, value: String) -> i64 { v := value; return packed_count(packed_read(self), &v) }
packed_string_array_bsearch :: proc "contextless" (self: ^PackedStringArray, value: String, before: bool = true) -> i64 { v := value; return packed_bsearch(packed_read(self), &v, before) }

packed_vector2_array_get :: proc "contextless" (self: ^PackedVector2Array, index: i64) -> Vector2 { v, _ := packed_at(packed_read(self), index); return v }
packed_vector2_array_has :: proc "contextless" (self: ^PackedVector2Array, value: Vector2) -> bool { v := value; return packed_find(packed_read(self), &v, 0) != -1 }
packed_vector2_array_find :: proc "contextless" (self: ^PackedVector2Array, value: Vector2, from: i64 = 0) -> i64 { v := value; return packed_find(packed_read(self), &v, from) }
packed_vector2_array_rfind :: proc "contextless" (self: ^PackedVector2Array, value: Vector2, from: i64 = -1) -> i64 { v := value; return packed_rfind(packed_read(self), &v, from) }
packed_vector2_array_count :: proc "contextless" (self: ^PackedVector2Array, value: Vector2) -> i64 { v := value; return packed_count(packed_read(self), &v) }
packed_vector2_array_bsearch :: proc "contextless" (self: ^PackedVector2Array, value: Vector2, before: bool = true) -> i64 { v := value; return packed_bsearch(packed_read(self), &v, before) }

packed_vector3_array_get :: proc "contextless" (self: ^PackedVector3Array, index: i64) -> Vector3 { v, _ := packed_at(packed_read(self), index); return v }
packed_vector3_array_has :: proc "contextless" (self: ^PackedVector3Array, value: Vector3) -> bool { v := value; return packed_find(packed_read(self), &v, 0) != -1 }
packed_vector3_array_find :: proc "contextless" (self: ^PackedVector3Array, value: Vector3, from: i64 = 0) -> i64 { v := value; return packed_find(packed_read(self), &v, from) }
packed_vector3_array_rfind :: proc "contextless" (self: ^PackedVector3Array, value: Vector3, from: i64 = -1) -> i64 { v := value; return packed_rfind(packed_read(self), &v, from) }
packed_vector3_array_count :: proc "contextless" (self: ^PackedVector3Array, value: Vector3) -> i64 { v := value; return packed_count(packed_read(self), &v) }
packed_vector3_array_bsearch :: proc "contextless" (self: ^PackedVector3Array, value: Vector3, before: bool = true) -> i64 { v := value; return packed_bsearch(packed_read(self), &v, before) }

packed_vector4_array_get :: proc "contextless" (self: ^PackedVector4Array, index: i64) -> Vector4 { v, _ := packed_at(packed_read(self), index); return v }
packed_vector4_array_has :: proc "contextless" (self: ^PackedVector4Array, value: Vector4) -> bool { v := value; return packed_find(packed_read(self), &v, 0) != -1 }
packed_vector4_array_find :: proc "contextless" (self: ^PackedVector4Array, value: Vector4, from: i64 = 0) -> i64 { v := value; return packed_find(packed_read(self), &v, from) }
packed_vector4_array_rfind :: proc "contextless" (self: ^PackedVector4Array, value: Vector4, from: i64 = -1) -> i64 { v := value; return packed_rfind(packed_read(self), &v, from) }
packed_vector4_array_count :: proc "contextless" (self: ^PackedVector4Array, value: Vector4) -> i64 { v := value; return packed_count(packed_read(self), &v) }
packed_vector4_array_bsearch :: proc "contextless" (self: ^PackedVector4Array, value: Vector4, before: bool = true) -> i64 { v := value; return packed_bsearch(packed_read(self), &v, before) }

// Out of range, the engine returns Color(), which is opaque black, not zero.
packed_color_array_get :: proc "contextless" (self: ^PackedColorArray, index: i64) -> Color {
	v, ok := packed_at(packed_read(self), index)
	return v if ok else Color{0, 0, 0, 1}
}
packed_color_array_has :: proc "contextless" (self: ^PackedColorArray, value: Color) -> bool { v := value; return packed_find(packed_read(self), &v, 0) != -1 }
packed_color_array_find :: proc "contextless" (self: ^PackedColorArray, value: Color, from: i64 = 0) -> i64 { v := value; return packed_find(packed_read(self), &v, from) }
packed_color_array_rfind :: proc "contextless" (self: ^PackedColorArray, value: Color, from: i64 = -1) -> i64 { v := value; return packed_rfind(packed_read(self), &v, from) }
packed_color_array_count :: proc "contextless" (self: ^PackedColorArray, value: Color) -> i64 { v := value; return packed_count(packed_read(self), &v) }
packed_color_array_bsearch :: proc "contextless" (self: ^PackedColorArray, value: Color, before: bool = true) -> i64 { v := value; return packed_bsearch(packed_read(self), &v, before) }

// The `decode_*` reads take the bytes as stored, least significant first, which is the engine's
// order on every target.
#assert(ODIN_ENDIAN == .Little)

// The `T` at byte `offset` of `a`, as the generated `decode_*` of PackedByteArray read it, or false
// when the layout is unknown or the value does not fit inside the array: the engine is called then
// and prints its error.
packed_decode :: #force_inline proc "contextless" ($T: typeid, a: ^PackedByteArray, offset: i64) -> (T, bool) {
	if !packed_layout_known { return {}, false }
	xs := packed_stored(u8, a)
	if offset < 0 || offset > i64(len(xs)) - size_of(T) { return {}, false }
	return intrinsics.unaligned_load((^T)(&xs[offset])), true
}

// Stores `v` at byte `offset` of `a`, as the generated `encode_*` of PackedByteArray write it, or
// answers false and stores nothing: the engine is called then. That is when the layout is unknown,
// when the value does not fit inside the array, where the engine prints its error, and when the
// allocator fails to fork storage that other arrays share (`packed_own`).
packed_encode :: #force_inline proc "contextless" (a: ^PackedByteArray, offset: i64, v: $T) -> bool {
	if !packed_layout_known { return false }
	if offset < 0 || offset > packed_stored_size(a) - size_of(T) { return false }
	slot, _, ok := packed_own(u8, a, 0)
	if !ok { return false }
	intrinsics.unaligned_store((^T)(uintptr(slot^) + uintptr(offset)), v)
	return true
}

// The 4-byte words after the header with which `encode_var` writes a Variant of each type, and
// `decode_var` reads one when the header's 64-bit flag is clear, for the types the generated codec
// methods of PackedByteArray handle themselves: those held in a Variant with nothing to count or
// free. -1 for the rest, which the engine codes. RID's one word pair is its 64-bit id.
@(private)
CODEC_WORDS := [gde.VariantType]i8 {
	.NIL = 0, .BOOL = 1, .INT = 1, .FLOAT = 1,
	.VECTOR2 = 2, .VECTOR2I = 2, .RECT2 = 4, .RECT2I = 4, .VECTOR3 = 3, .VECTOR3I = 3,
	.TRANSFORM2D = 6, .VECTOR4 = 4, .VECTOR4I = 4, .PLANE = 4, .QUATERNION = 4, .AABB = 6,
	.BASIS = 9, .TRANSFORM3D = 12, .PROJECTION = 16, .COLOR = 4,
	.STRING = -1, .STRING_NAME = -1, .NODE_PATH = -1, .RID = 2, .OBJECT = -1, .CALLABLE = -1,
	.SIGNAL = -1, .DICTIONARY = -1, .ARRAY = -1, .PACKED_BYTE_ARRAY = -1, .PACKED_INT32_ARRAY = -1,
	.PACKED_INT64_ARRAY = -1, .PACKED_FLOAT32_ARRAY = -1, .PACKED_FLOAT64_ARRAY = -1,
	.PACKED_STRING_ARRAY = -1, .PACKED_VECTOR2_ARRAY = -1, .PACKED_VECTOR3_ARRAY = -1,
	.PACKED_COLOR_ARRAY = -1, .PACKED_VECTOR4_ARRAY = -1, .VARIANT_MAX = -1,
}

// The types whose `decode_var` reads 8-byte words in place of 4-byte ones when the header's 64-bit
// flag is set: the int, the float and every type of real_t components, each narrowed to the f32 a
// single-precision build stores. The rest ignore the flag (core/io/marshalls.cpp).
@(private)
CODEC_WIDE :: bit_set[gde.VariantType]{
	.INT, .FLOAT, .VECTOR2, .RECT2, .VECTOR3, .TRANSFORM2D, .VECTOR4, .PLANE, .QUATERNION, .AABB,
	.BASIS, .TRANSFORM3D, .PROJECTION,
}

// The types of CODEC_WORDS beyond the scalars that a Variant holds inline at byte 8, as
// `check_borrow_layout` proves at load, so the codec reads and writes them in place; the rest go
// through the engine's conversions.
@(private)
CODEC_INLINE :: bit_set[gde.VariantType]{
	.VECTOR2, .VECTOR2I, .RECT2, .RECT2I, .VECTOR3, .VECTOR3I, .VECTOR4, .VECTOR4I, .PLANE,
	.QUATERNION, .COLOR, .RID,
}

@(private) CODEC_FLAG_64 :: u32(1) << 16

// Where the encoding of the Variant at byte `offset` of `a` starts, its type, whether it takes the
// 64-bit flag, its word count and the bytes it takes with its header, for a type in `CODEC_WORDS`
// whose encoding fits. A size of 0 when the engine is to be called: the layout is unknown, the type
// is another, or the encoding is in error, where the engine prints it.
@(private)
packed_var_encoding :: proc "contextless" (a: ^PackedByteArray, offset: i64) -> (p: uintptr, t: gde.VariantType, wide: bool, words: i64, size: i64) {
	if !packed_layout_known { return }
	xs := packed_stored(u8, a)
	n := i64(len(xs))
	// The engine passes the bytes left as an int.
	if offset < 0 || n - offset < 4 || n > i64(max(i32)) { return }
	p = uintptr(raw_data(xs)) + uintptr(offset)
	header := intrinsics.unaligned_load((^u32)(p))
	if header & 0xFF >= u32(gde.VariantType.VARIANT_MAX) { return }
	t = gde.VariantType(header & 0xFF)
	words = i64(CODEC_WORDS[t])
	wide = header & CODEC_FLAG_64 != 0 && t in CODEC_WIDE
	bytes := words * (8 if wide else 4)
	if words < 0 || bytes > n - offset - 4 { return }
	return p + 4, t, wide, words, 4 + bytes
}

// The bytes the encoding of the Variant at byte `offset` of `a` takes, as `decode_var_size` and
// `has_encoded_var` of PackedByteArray read it, without building the Variant; 0 as in
// `packed_var_encoding`.
packed_decode_var_size :: proc "contextless" (a: ^PackedByteArray, offset: i64) -> i64 {
	_, _, _, _, size := packed_var_encoding(a, offset)
	return size
}

// The Variant at byte `offset` of `a` and the bytes its encoding takes, as `decode_var` of
// PackedByteArray decodes it; a size of 0 as in `packed_var_encoding`. A Transform2D, AABB, Basis,
// Transform3D or Projection takes the engine's storage, so the caller owns the Variant. The
// components come in memory order, which in a single-precision build is the order the engine
// writes them: Transform2D and Projection by columns, Basis and Transform3D's basis by rows.
packed_decode_var :: proc "contextless" (a: ^PackedByteArray, offset: i64) -> (out: Variant, size: i64) {
	p, t, wide, words, n := packed_var_encoding(a, offset)
	if n == 0 { return }
	bytes := n - 4
	#partial switch t {
	case .NIL:
	case .BOOL:
		scalar_into(&out, .BOOL, u8(intrinsics.unaligned_load((^u32)(p)) != 0))
	case .INT:
		v := intrinsics.unaligned_load((^i64)(p)) if wide else i64(intrinsics.unaligned_load((^i32)(p)))
		scalar_into(&out, .INT, v)
	case .FLOAT:
		v := intrinsics.unaligned_load((^f64)(p)) if wide else f64(intrinsics.unaligned_load((^f32)(p)))
		scalar_into(&out, .FLOAT, v)
	case:
		buf: [16]u32
		if wide {
			#no_bounds_check for i in 0 ..< words {
				buf[i] = transmute(u32)f32(intrinsics.unaligned_load((^f64)(p + uintptr(i) * 8)))
			}
		} else {
			intrinsics.mem_copy_non_overlapping(&buf, rawptr(p), bytes)
		}
		if t in CODEC_INLINE {
			w := (^[3]u64)(&out)
			w[0] = u64(u32(t))
			w[1] = u64(buf[0]) | u64(buf[1]) << 32
			w[2] = u64(buf[2]) | u64(buf[3]) << 32
		} else {
			from_type[t](&out, &buf)
		}
	}
	return out, n
}

// Writes `value` at byte `offset` of `a` as `encode_var` of PackedByteArray does, for a type in
// `CODEC_WORDS`, and answers the bytes written, or -1 when they do not fit, where the engine writes
// nothing and prints nothing. False when the engine is to be called: the layout is unknown, the
// type is another, the offset is negative, where the engine prints its error, or the allocator
// fails to fork storage that other arrays share (`packed_own`). An int outside the i32 range and a
// float an f32 does not hold exactly, a NaN among them, take the 64-bit flag and 8 bytes, as in the
// engine; the real_t components of a single-precision build go in memory order.
packed_encode_var :: proc "contextless" (a: ^PackedByteArray, offset: i64, value: ^Variant) -> (written: i64, ok: bool) {
	if !packed_layout_known || offset < 0 { return }
	t := variant_tag(value)
	words := i64(CODEC_WORDS[t])
	if words < 0 { return }
	buf: [17]u32
	buf[0] = u32(t)
	#partial switch t {
	case .NIL:
	case .BOOL:
		buf[1] = u32(variant_value(u8, value) != 0)
	case .INT:
		v := variant_value(i64, value)
		if v == i64(i32(v)) {
			buf[1] = u32(v)
		} else {
			buf[0] |= CODEC_FLAG_64
			intrinsics.unaligned_store((^i64)(&buf[1]), v)
			words = 2
		}
	case .FLOAT:
		v := variant_value(f64, value)
		if f64(f32(v)) == v {
			buf[1] = transmute(u32)f32(v)
		} else {
			buf[0] |= CODEC_FLAG_64
			intrinsics.unaligned_store((^f64)(&buf[1]), v)
			words = 2
		}
	case:
		if t in CODEC_INLINE {
			// All 16 bytes, fixed, which the copy below cuts to the words.
			intrinsics.mem_copy_non_overlapping(&buf[1], rawptr(uintptr(value) + 8), 16)
		} else {
			to_type[t](&buf[1], value)
		}
	}
	bytes := 4 + words * 4
	p := ([^]rawptr)(a)[PACKED_DATA_WORD]
	// An empty array has no storage to copy, and no encoding fits it.
	if p == nil { return -1, true }
	if offset > packed_stored_size(a) - bytes { return -1, true }
	slot, _, owned := packed_own(u8, a, 0)
	if !owned { return }
	intrinsics.mem_copy_non_overlapping(rawptr(uintptr(slot^) + uintptr(offset)), &buf, bytes)
	return bytes, true
}

// Reverses the bytes of each of `count` values of type `T` from byte `offset` of `a`, as the
// generated `bswap16`, `bswap32` and `bswap64` of PackedByteArray do, a negative `count` standing
// for every whole value from `offset` on. True when done, which for an empty array or a `count` of
// zero is nothing, as in the engine. False with nothing changed when the engine is to be called:
// the layout is unknown, the offset or the count is out of range, where the engine prints its
// error, or the allocator fails to fork storage that other arrays share (`packed_own`).
packed_bswap :: proc "contextless" ($T: typeid, a: ^PackedByteArray, offset, count: i64) -> bool {
	if !packed_layout_known { return false }
	p := ([^]rawptr)(a)[PACKED_DATA_WORD]
	if p == nil || count == 0 { return true }
	h := ([^]i64)(uintptr(p) - PACKED_DATA_OFFSET)
	size := h[2]
	if size == 0 { return true }
	if offset < 0 || offset > size - size_of(T) { return false }
	most := (size - offset) / size_of(T)
	n := count < 0 ? most : count
	if n > most { return false }
	slot, _, ok := packed_own(u8, a, 0)
	if !ok { return false }
	w := ([^]T)(uintptr(slot^) + uintptr(offset))
	#no_bounds_check for i in 0 ..< n {
		intrinsics.unaligned_store(&w[i], intrinsics.byte_swap(intrinsics.unaligned_load(&w[i])))
	}
	return true
}

// The 16-bit half float for `f`, as Math::make_half_float of the engine gives it: the significand
// cut to ten bits, not rounded, zero for a magnitude of 2^-15 or less, infinity for one of 65536 or
// more, and a NaN with all ten significand bits set.
float_to_half :: proc "contextless" (f: f32) -> u16 {
	x := transmute(u32)f
	sign := u16(x >> 31) << 15
	sig := x & 0x007fffff
	exp := x & 0x7f800000
	if exp >= 0x47800000 {
		return sign | 0x7c00 | (exp == 0x7f800000 && sig != 0 ? 0x03ff : 0)
	}
	if exp <= 0x38000000 { return 0 }
	return sign | u16((exp - 0x38000000) >> 13) | u16(sig >> 13)
}

// The float a 16-bit half float `h` stands for, as Math::half_to_float of the engine gives it: a
// NaN keeps its ten significand bits at the top of the float's.
half_to_float :: proc "contextless" (h: u16) -> f32 {
	sign := u32(h & 0x8000) << 16
	sig := u32(h & 0x03ff)
	switch h & 0x7c00 {
	case 0x0000:
		// Zero or subnormal: the significand counts units of 2^-24, exactly.
		return transmute(f32)(sign | transmute(u32)(f32(sig) * 0h33800000))
	case 0x7c00:
		return transmute(f32)(sign | 0x7f800000 | sig << 13)
	}
	return transmute(f32)(sign | (u32(h & 0x7fff) + 0x1c000) << 13)
}
