package godot

import "base:intrinsics"
import "core:simd/x86"
import "core:sys/info"

// PackedByteArray.decompress and decompress_dynamic for FastLZ, Deflate and GZip, decoded here
// instead of by the engine's FastLZ and zlib. Each decoder only claims a result zlib or FastLZ
// would give: where the engine would fail, print, or return bytes it never wrote, the decoder
// says so and the engine call runs instead. Zstandard and Brotli stay with the engine.

// The engine's Compression::Mode values.
@(private) COMPRESSION_FASTLZ :: 0
@(private) COMPRESSION_DEFLATE :: 1
@(private) COMPRESSION_GZIP :: 3

// The engine's decompress refuses an output above INT32_MAX for every mode handled here, and
// FastLZ and zlib take sizes as C `int`.
@(private) DECOMPRESS_MAX :: 0x7fffffff

// How many decompress and decompress_dynamic calls decoded here, in a debug build.
decompressed_in_house: i64

// PackedByteArray.decompress of `self` into at most `buffer_size` bytes, for FastLZ, Deflate and
// GZip. Only when `packed_layout_known`. False where the engine prints an error or returns bytes
// it never wrote: a size or input it refuses, a stream zlib rejects or that does not fit, and a
// FastLZ block decoded short into fewer than 16 bytes, which the engine pads from its stack.
@(private)
packed_decompressed :: proc "contextless" (self: ^PackedByteArray, buffer_size, mode: i64) -> (out: PackedByteArray, ok: bool) {
	src := packed_stored(u8, self)
	if buffer_size <= 0 || buffer_size > DECOMPRESS_MAX || len(src) == 0 || len(src) > DECOMPRESS_MAX { return {}, false }
	switch mode {
	case COMPRESSION_FASTLZ:
		if buffer_size < 16 {
			// Compression::decompress decodes into 16 bytes on its stack and copies `buffer_size`.
			tmp: [16]u8
			n := fastlz_decoded(src, tmp[:])
			if n < int(buffer_size) { return {}, false }
			copy(packed_storage(u8, &out, int(buffer_size))[:buffer_size], tmp[:buffer_size])
			when ODIN_DEBUG { intrinsics.atomic_add_explicit(&decompressed_in_house, 1, .Relaxed) }
			return out, true
		}
		o := inflate_out_fixed(int(buffer_size))
		n := fastlz_decoded(src, o.data[:o.cap])
		when ODIN_DEBUG { intrinsics.atomic_add_explicit(&decompressed_in_house, 1, .Relaxed) }
		return inflate_out_finish(&o, n), true
	case COMPRESSION_DEFLATE, COMPRESSION_GZIP:
		o := inflate_out_fixed(int(buffer_size))
		n, good := wrapped_inflated(src, &o, mode == COMPRESSION_GZIP)
		if !good {
			inflate_out_free(&o)
			return {}, false
		}
		when ODIN_DEBUG { intrinsics.atomic_add_explicit(&decompressed_in_house, 1, .Relaxed) }
		return inflate_out_finish(&o, n), true
	}
	return {}, false
}

// PackedByteArray.decompress_dynamic of `self` for Deflate and GZip: the whole stream, which
// must come to at most `max_output_size` bytes when that is 0 or more. Only when
// `packed_layout_known`. False where the engine prints an error: empty input, a stream zlib
// rejects, and output past the limit.
@(private)
packed_decompressed_dynamic :: proc "contextless" (self: ^PackedByteArray, max_output_size, mode: i64) -> (out: PackedByteArray, ok: bool) {
	src := packed_stored(u8, self)
	if len(src) == 0 || len(src) > DECOMPRESS_MAX || (mode != COMPRESSION_DEFLATE && mode != COMPRESSION_GZIP) { return {}, false }
	limit := max(int)
	if max_output_size > -1 { limit = int(max_output_size) }
	o := inflate_out_growing(len(src), limit)
	n, good := wrapped_inflated(src, &o, mode == COMPRESSION_GZIP)
	if !good || n > limit {
		inflate_out_free(&o)
		return {}, false
	}
	when ODIN_DEBUG { intrinsics.atomic_add_explicit(&decompressed_in_house, 1, .Relaxed) }
	return inflate_out_finish(&o, n), true
}

// ---- FastLZ ----

// fastlz_decompress of block `src` into `dst` as Godot builds it, with FASTLZ_SAFE: the bytes
// written, or 0 where it returns 0 (an unknown level, or a read or write out of bounds), with
// the same bytes written before it stopped.
@(private)
fastlz_decoded :: proc "contextless" (src, dst: []u8) -> int #no_bounds_check {
	switch src[0] >> 5 {
	case 0: return fastlz_level(src, dst, 0)
	case 1: return fastlz_level(src, dst, 1)
	}
	return 0
}

// The decode of `fastlz_decoded` for one level, so the loop tests no level.
@(private)
fastlz_level :: proc "contextless" (src, dst: []u8, $level: u8) -> int #no_bounds_check {
	n := len(src)
	limit := len(dst)
	ip, op := 1, 0
	ctrl := int(src[0] & 31)
	for {
		if ctrl >= 32 {
			length := (ctrl >> 5) - 1
			ofs := (ctrl & 31) << 8
			ref := op - ofs - 1
			when level == 0 {
				if length == 6 {
					if ip > n - 2 { return 0 }
					length += int(src[ip])
					ip += 1
				}
				ref -= int(src[ip])
				ip += 1
			} else {
				if length == 6 {
					for {
						if ip > n - 2 { return 0 }
						code := src[ip]
						ip += 1
						length += int(code)
						if code != 255 { break }
					}
				}
				code := src[ip]
				ip += 1
				ref -= int(code)
				if code == 255 && ofs == 31 << 8 {
					if ip >= n - 2 { return 0 }
					ofs = int(src[ip]) << 8 + int(src[ip + 1])
					ip += 2
					ref = op - ofs - 8191 - 1
				}
			}
			length += 3
			if op + length > limit || ref < 0 { return 0 }
			if (op - ref >= 8 || op - ref >= length) && op + length + 8 <= limit {
				// Eight bytes at a time, not a call for a copy of a few bytes. At least 8 back, each
				// word read is already written; else the match ends before `op`, so the bytes it
				// needs are. Bytes past the match are written over later or dropped with the rest
				// past the bytes returned.
				w := dst[op:]
				m := dst[ref:]
				intrinsics.unaligned_store((^u64)(&w[0]), intrinsics.unaligned_load((^u64)(&m[0])))
				for i := 8; i < length; i += 8 {
					intrinsics.unaligned_store((^u64)(&w[i]), intrinsics.unaligned_load((^u64)(&m[i])))
				}
			} else {
				match_copy(raw_data(dst), op, op - ref, length)
			}
			op += length
		} else {
			ctrl += 1
			if op + ctrl > limit || ip + ctrl > n { return 0 }
			if op + 32 <= limit && ip + 32 <= n {
				// A run is at most 32 literals: two 16-byte words, past the run where it is shorter.
				w := (^#simd[16]u8)(&dst[op])
				l := (^#simd[16]u8)(&src[ip])
				intrinsics.unaligned_store(w, intrinsics.unaligned_load(l))
				intrinsics.unaligned_store((^#simd[16]u8)(&dst[op + 16]), intrinsics.unaligned_load((^#simd[16]u8)(&src[ip + 16])))
			} else {
				intrinsics.mem_copy_non_overlapping(&dst[op], &src[ip], ctrl)
			}
			ip += ctrl
			op += ctrl
		}
		when level == 0 {
			if ip > n - 2 { break }
		} else {
			if ip >= n { break }
		}
		ctrl = int(src[ip])
		ip += 1
	}
	return op
}

// Copies `length` bytes to `out[op:]` from `dist` bytes back, front to back, so a copy that
// overlaps what it writes repeats the bytes, as LZ77 means. `dist` is at least 1 and at most `op`.
@(private)
match_copy :: #force_inline proc "contextless" (out: [^]u8, op, dist, length: int) #no_bounds_check {
	w := out[op:]
	r := out[op - dist:]
	if dist >= length {
		intrinsics.mem_copy_non_overlapping(w, r, length)
	} else if dist == 1 {
		v := r[0]
		for i in 0 ..< length { w[i] = v }
	} else {
		for i in 0 ..< length { w[i] = r[i] }
	}
}

// ---- Output ----

// Where an inflate or FastLZ decode writes: the data of packed storage `base` laid out as
// `packed_storage` lays it out, `cap` bytes, which grows up to `limit` when `grow`.
@(private)
Inflate_Out :: struct {
	base:  [^]i64,
	data:  [^]u8,
	cap:   int,
	limit: int,
	grow:  bool,
}

@(private)
inflate_out_alloc :: #force_inline proc "contextless" (o: ^Inflate_Out, n: int) {
	o.base = ([^]i64)(static_alloc(uint(PACKED_DATA_OFFSET + n)))
	o.data = ([^]u8)(uintptr(o.base) + PACKED_DATA_OFFSET)
	o.cap = n
}

// Storage for exactly `n` bytes, the most the stream may give.
@(private)
inflate_out_fixed :: proc "contextless" (n: int) -> (o: Inflate_Out) {
	inflate_out_alloc(&o, n)
	o.limit = n
	return
}

// Storage that grows as the stream needs, up to `limit` bytes, starting from a guess at four
// times the `n` compressed bytes.
@(private)
inflate_out_growing :: proc "contextless" (n, limit: int) -> (o: Inflate_Out) {
	inflate_out_alloc(&o, clamp(4 * n, 64, max(limit, 64)))
	o.limit = limit
	o.grow = true
	return
}

// Grows `o` to hold at least `need` bytes. False when that passes the limit or cannot grow.
@(private)
inflate_out_reserve :: proc "contextless" (o: ^Inflate_Out, need: int) -> bool {
	if !o.grow || need > o.limit { return false }
	n := max(need, min(2 * o.cap, o.limit))
	p := ([^]i64)(static_realloc(o.base, uint(PACKED_DATA_OFFSET + n)))
	if p == nil { return false }
	o.base = p
	o.data = ([^]u8)(uintptr(p) + PACKED_DATA_OFFSET)
	o.cap = n
	return true
}

@(private)
inflate_out_free :: #force_inline proc "contextless" (o: ^Inflate_Out) {
	static_free(o.base)
}

// The first `n` bytes of `o` as a packed array: none when `n` is 0, as the engine's resize to 0
// leaves it, else its storage shrunk to fit with the header `packed_storage` writes.
@(private)
inflate_out_finish :: proc "contextless" (o: ^Inflate_Out, n: int) -> (out: PackedByteArray) {
	if n == 0 {
		static_free(o.base)
		return
	}
	base := o.base
	if n != o.cap {
		if p := ([^]i64)(static_realloc(base, uint(PACKED_DATA_OFFSET + max(2, n)))); p != nil { base = p }
	}
	base[0], base[1], base[2] = 1, i64(max(2, n)), i64(n)
	([^]rawptr)(&out)[PACKED_DATA_WORD] = rawptr(uintptr(base) + PACKED_DATA_OFFSET)
	return
}

// ---- Deflate ----

// A Huffman decode table entry: bits 0-7 the bits it consumes, its code and the extra bits after
// it together, 8-11 the code's own bits (or a subtable's index bits), 12-15 its kind, 16-31 its
// value (a literal, a length or distance base, or a subtable's offset). Consuming code and extra
// bits in one shift keeps the extra value off the decode's chain of dependent steps, as
// libdeflate does.
@(private) H_LIT :: 0
@(private) H_LEN :: 1
@(private) H_END :: 2
@(private) H_SUB :: 3
@(private) H_BAD :: 4

@(private) LITLEN_BITS :: 9
@(private) DIST_BITS :: 6
// The most entries a table of 288 or 32 codes up to 15 bits needs with those root bits, as
// zlib's `enough` counts them.
@(private) LITLEN_ENOUGH :: 852
@(private) DIST_ENOUGH :: 592

@(private, rodata) length_base := [29]u16{3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31, 35, 43, 51, 59, 67, 83, 99, 115, 131, 163, 195, 227, 258}
@(private, rodata) length_extra := [29]u8{0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2, 3, 3, 3, 3, 4, 4, 4, 4, 5, 5, 5, 5, 0}
@(private, rodata) dist_base := [30]u16{1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97, 129, 193, 257, 385, 513, 769, 1025, 1537, 2049, 3073, 4097, 6145, 8193, 12289, 16385, 24577}
@(private, rodata) dist_extra := [30]u8{0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7, 8, 8, 9, 9, 10, 10, 11, 11, 12, 12, 13, 13}
@(private, rodata) codelen_order := [19]u8{16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15}

// The fixed Huffman tables of block type 1 and the CRC-32 tables, filled by `load_compression`.
@(private) fixed_litlen: [LITLEN_ENOUGH]u32
@(private) fixed_dist: [DIST_ENOUGH]u32
@(private) crc_table: [8][256]u32

// Fills the fixed Huffman and CRC-32 tables. Called once at load.
@(private)
load_compression :: proc "contextless" () {
	lens: [288]u8
	for i in 0 ..< 144 { lens[i] = 8 }
	for i in 144 ..< 256 { lens[i] = 9 }
	for i in 256 ..< 280 { lens[i] = 7 }
	for i in 280 ..< 288 { lens[i] = 8 }
	huffman_built(fixed_litlen[:], lens[:], LITLEN_BITS, .Litlen)
	for i in 0 ..< 32 { lens[i] = 5 }
	huffman_built(fixed_dist[:], lens[:32], DIST_BITS, .Dist)
	for i in 0 ..< 256 {
		c := u32(i)
		for _ in 0 ..< 8 { c = (c >> 1) ~ (0xedb88320 * (c & 1)) }
		crc_table[0][i] = c
	}
	for i in 0 ..< 256 {
		for t in 1 ..< 8 { crc_table[t][i] = (crc_table[t - 1][i] >> 8) ~ crc_table[0][crc_table[t - 1][i] & 0xff] }
	}
}

// The alphabets a Huffman table decodes.
@(private)
Alphabet :: enum u8 { Litlen, Dist, Codelen }

// The decode table entry of symbol `sym` of `alphabet` consuming `bits`. A code length carries
// its symbol as the value.
@(private)
huffman_entry :: #force_inline proc "contextless" (sym: int, bits: u32, $alphabet: Alphabet) -> u32 {
	when alphabet == .Codelen {
		return bits | u32(sym) << 16
	} else when alphabet == .Litlen {
		switch {
		case sym < 256: return bits | H_LIT << 12 | u32(sym) << 16
		case sym == 256: return bits | H_END << 12
		case sym < 286: return (bits + u32(length_extra[sym - 257])) | bits << 8 | H_LEN << 12 | u32(length_base[sym - 257]) << 16
		}
		return bits | H_BAD << 12
	} else {
		if sym < 30 { return (bits + u32(dist_extra[sym])) | bits << 8 | u32(dist_base[sym]) << 16 }
		return bits | H_BAD << 12
	}
}

// Builds into `table` the decode table of the canonical Huffman code with code lengths `lens`,
// `root` index bits and subtables for longer codes, for symbols of `alphabet`. False
// where zlib's inflate_table fails or a stream using it could not decode: an over-subscribed code,
// an incomplete one other than a single code of length 1, no codes at all for the code lengths,
// or a table too large. A missing code's entries are H_BAD.
@(private)
huffman_built :: proc "contextless" (table: []u32, lens: []u8, root: u32, $alphabet: Alphabet) -> bool {
	return huffman_counted(table, lens, length_counts(lens), root, alphabet)
}

// How many of `lens` hold each length from 1 to 15; the count of 0 is left 0.
@(private)
length_counts :: proc "contextless" (lens: []u8) -> (count: [16]u16) #no_bounds_check {
	// Four histograms, summed after: runs of one length would otherwise chain every increment
	// through the same counter in memory.
	counts: [4][16]u16
	n := len(lens) &~ 3
	for q := 0; q < n; q += 4 {
		counts[0][lens[q]] += 1
		counts[1][lens[q + 1]] += 1
		counts[2][lens[q + 2]] += 1
		counts[3][lens[q + 3]] += 1
	}
	for q in n ..< len(lens) { counts[0][lens[q]] += 1 }
	for l in 1 ..= 15 { count[l] = counts[0][l] + counts[1][l] + counts[2][l] + counts[3][l] }
	return
}

// huffman_built given `count`, the length_counts of `lens`.
@(private)
huffman_counted :: proc "contextless" (table: []u32, lens: []u8, count: [16]u16, root: u32, $alphabet: Alphabet) -> bool #no_bounds_check {
	left := 1
	most := 0
	for l in 1 ..= 15 {
		left = left << 1 - int(count[l])
		if left < 0 { return false }
		if count[l] != 0 { most = l }
	}
	size := 1 << root
	if left > 0 {
		// zlib accepts no codes at all, or one code of length 1, except for the code lengths.
		if alphabet == .Codelen || most > 1 { return false }
		bad := u32(1) | H_BAD << 12
		for i in 0 ..< size { table[i] = bad }
		if most == 0 { return true }
	}
	// Symbols sorted by length, then by symbol, as canonical codes are assigned.
	offs: [16]u16
	for l in 1 ..< 15 { offs[l + 1] = offs[l] + count[l] }
	sorted: [288]u16 = ---
	for l, s in lens {
		if l != 0 {
			sorted[offs[l]] = u16(s)
			offs[l] += 1
		}
	}
	total := int(offs[15])
	// Each code's bits as the stream gives them, lowest first: the codeword reversed.
	codes: [288]u32 = ---
	code: u32 = 0
	prev := 0
	for i in 0 ..< total {
		l := int(lens[sorted[i]])
		code <<= u32(l - prev)
		prev = l
		codes[i] = reverse_bits(code, u32(l))
		code += 1
	}
	// Root codes come first, by length. A code of length l fills one entry below 1 << l, and the
	// filled part doubles into the next as the length grows, repeating each entry at every 1 << l
	// as the stride fill would, without its loop of a varying count per code. Entries a longer code
	// owns hold copies until that code overwrites them. The fill starts at two entries, so a lone
	// code of length 1 keeps its H_BAD neighbour.
	filled := 2
	i := 0
	for ; i < total; i += 1 {
		l := u32(lens[sorted[i]])
		if l > root { break }
		for filled < 1 << l {
			copy(table[filled:filled * 2], table[:filled])
			filled *= 2
		}
		table[codes[i]] = huffman_entry(int(sorted[i]), l, alphabet)
	}
	for filled < size {
		copy(table[filled:filled * 2], table[:filled])
		filled *= 2
	}
	next := size
	mask := u32(size - 1)
	for i < total {
		// A run of codes sharing their first `root` bits: one subtable, as wide as the longest.
		prefix := codes[i] & mask
		j := i
		for j < total && codes[j] & mask == prefix { j += 1 }
		sub := u32(lens[sorted[j - 1]]) - root
		width := int(1) << sub
		if next + width > len(table) { return false }
		table[prefix] = root | sub << 8 | H_SUB << 12 | u32(next) << 16
		for ; i < j; i += 1 {
			sl := u32(lens[sorted[i]]) - root
			e := huffman_entry(int(sorted[i]), sl, alphabet)
			for k := codes[i] >> root; k < 1 << sub; k += 1 << sl { table[next + int(k)] = e }
		}
		next += width
	}
	return true
}

@(private)
reverse_bits :: #force_inline proc "contextless" (code, l: u32) -> u32 {
	return intrinsics.reverse_bits(code) >> (32 - l)
}

// The bit reader of an inflate: `bits` holds `count` unread bits, lowest first, and `pos` is the
// next byte of `src` to load. Past the end it loads zero bytes, counted in `over`; an inflate
// that consumed any of them read a truncated stream.
@(private)
Inflate_Bits :: struct {
	src:   []u8,
	pos:   int,
	bits:  u64,
	count: u32,
	over:  int,
}

// Tops `b` up to at least 56 bits.
@(private)
bits_refill :: #force_inline proc "contextless" (b: ^Inflate_Bits) #no_bounds_check {
	if b.pos + 8 <= len(b.src) {
		b.bits |= intrinsics.unaligned_load((^u64)(&b.src[b.pos])) << b.count
		b.pos += int(63 - b.count) >> 3
		b.count |= 56
		return
	}
	for b.count <= 56 {
		if b.pos < len(b.src) {
			b.bits |= u64(b.src[b.pos]) << b.count
			b.pos += 1
		} else {
			b.over += 1
		}
		b.count += 8
	}
}

@(private)
bits_take :: #force_inline proc "contextless" (b: ^Inflate_Bits, n: u32) -> u32 {
	v := u32(b.bits & (1 << n - 1))
	b.bits >>= n
	b.count -= n
	return v
}

// The byte of `src` the reader has reached, its unread bits returned, after dropping the bits
// left in the current byte. -1 when the reader consumed bytes past the end.
@(private)
bits_byte_pos :: #force_inline proc "contextless" (b: ^Inflate_Bits) -> int {
	b.bits >>= b.count & 7
	b.count &~= 7
	unread := int(b.count >> 3)
	if b.over > unread { return -1 }
	return b.pos - unread + b.over
}

// Restarts the reader at byte `pos` of `src`.
@(private)
bits_seek :: #force_inline proc "contextless" (b: ^Inflate_Bits, pos: int) {
	b.pos, b.bits, b.count, b.over = pos, 0, 0, 0
}

// The entry of `table` for the bits at the front of `b`, with `root` index bits, following a
// subtable; its code and extra bits consumed, and `v` the bits before that. `b` holds at least
// 15 bits and the extra bits.
@(private)
huffman_decoded :: #force_inline proc "contextless" (b: ^Inflate_Bits, table: [^]u32, root: u32) -> (e: u32, v: u64) #no_bounds_check {
	e = table[b.bits & (1 << root - 1)]
	if (e >> 12) & 15 == H_SUB {
		b.bits >>= root
		b.count -= root
		e = table[(e >> 16) + u32(b.bits & (1 << ((e >> 8) & 15) - 1))]
	}
	v = b.bits
	n := e & 63 // at most 28; the mask lets the shift skip its width check
	b.bits >>= n
	b.count -= n
	return
}

// The extra value of length or distance entry `e` decoded from bits `v`: the extra bits after
// its code.
@(private)
huffman_extra :: #force_inline proc "contextless" (e: u32, v: u64) -> int {
	return int((v & (1 << (e & 63) - 1)) >> ((e >> 8) & 15))
}

// Inflates the raw Deflate stream of `b` into `o` from byte `op` on, as zlib's inflate does: the
// bytes written then, false where zlib fails (a bad block, code or distance, output past
// `o.limit`, or a truncated stream). `b` ends on the byte after the last block.
@(private)
inflated :: proc "contextless" (b: ^Inflate_Bits, o: ^Inflate_Out) -> (n: int, ok: bool) #no_bounds_check {
	op := 0
	litlen_dyn: [LITLEN_ENOUGH]u32 = ---
	dist_dyn: [DIST_ENOUGH]u32 = ---
	for {
		bits_refill(b)
		if b.over > 8 { return 0, false }
		final := bits_take(b, 1)
		kind := bits_take(b, 2)
		litlen, dist: [^]u32
		switch kind {
		case 0:
			at := bits_byte_pos(b)
			if at < 0 || at + 4 > len(b.src) { return 0, false }
			s := b.src[at:]
			length := int(s[0]) | int(s[1]) << 8
			if length != int(~(u16(s[2]) | u16(s[3]) << 8)) { return 0, false }
			at += 4
			if at + length > len(b.src) { return 0, false }
			if op + length > o.cap && !inflate_out_reserve(o, op + length) { return 0, false }
			intrinsics.mem_copy_non_overlapping(o.data[op:], &b.src[at], length)
			op += length
			bits_seek(b, at + length)
			if final == 1 { return op, true }
			continue
		case 1:
			litlen, dist = &fixed_litlen[0], &fixed_dist[0]
		case 2:
			if !dynamic_tables(b, litlen_dyn[:], dist_dyn[:]) { return 0, false }
			litlen, dist = &litlen_dyn[0], &dist_dyn[0]
		case:
			return 0, false
		}
		out := o.data
		decode: for {
			// One refill covers a length and distance: 15 + 5 + 15 + 13 bits.
			bits_refill(b)
			if b.over > 8 { return 0, false }
			e, v := huffman_decoded(b, litlen, LITLEN_BITS)
			switch (e >> 12) & 15 {
			case H_LIT:
				if op >= o.cap {
					if !inflate_out_reserve(o, op + 1) { return 0, false }
					out = o.data
				}
				out[op] = u8(e >> 16)
				op += 1
			case H_LEN:
				length := int(e >> 16) + huffman_extra(e, v)
				d, dv := huffman_decoded(b, dist, DIST_BITS)
				if (d >> 12) & 15 == H_BAD { return 0, false }
				distance := int(d >> 16) + huffman_extra(d, dv)
				if distance > op { return 0, false }
				if op + length > o.cap {
					if !inflate_out_reserve(o, op + length) { return 0, false }
					out = o.data
				}
				if distance >= 8 && op + length + 8 <= o.cap {
					// Eight bytes at a time; at least 8 back, so each word read is already written.
					w := out[op:]
					r := out[op - distance:]
					for i := 0; i < length; i += 8 {
						intrinsics.unaligned_store((^u64)(&w[i]), intrinsics.unaligned_load((^u64)(&r[i])))
					}
				} else {
					match_copy(out, op, distance, length)
				}
				op += length
			case H_END:
				break decode
			case:
				return 0, false
			}
		}
		if final == 1 { return op, true }
	}
}

// Reads the code lengths of a dynamic block from `b` and builds its literal/length and distance
// tables, failing where zlib does: too many codes, a bad code-length code, a repeat with no
// length before it or past the end, no end-of-block code, or a bad code.
@(private)
dynamic_tables :: proc "contextless" (b: ^Inflate_Bits, litlen, dist: []u32) -> bool #no_bounds_check {
	bits_refill(b)
	nlen := int(bits_take(b, 5)) + 257
	ndist := int(bits_take(b, 5)) + 1
	ncode := int(bits_take(b, 4)) + 4
	if nlen > 286 || ndist > 30 { return false }
	lens: [320]u8
	for i in 0 ..< ncode {
		if b.count < 3 { bits_refill(b) }
		lens[codelen_order[i]] = u8(bits_take(b, 3))
	}
	codes: [128]u32 = ---
	if !huffman_built(codes[:], lens[:19], 7, .Codelen) { return false }
	intrinsics.mem_zero(&lens[0], 19)
	total := nlen + ndist
	// The lengths of both codes, counted as they are read; the litlen counts are these less the
	// counts of the few dist lengths.
	count: [16]u16
	for i := 0; i < total; {
		// A code and its extra bits take at most 14. Reading past the end only adds to `b.over`,
		// which fails the block after the loop.
		if b.count < 14 { bits_refill(b) }
		e := codes[b.bits & 127]
		sym := e >> 16
		bits_take(b, e & 0xff)
		switch {
		case sym < 16:
			lens[i] = u8(sym)
			count[sym] += 1
			i += 1
		case:
			rep: int
			v: u8
			switch sym {
			case 16:
				if i == 0 { return false }
				v = lens[i - 1]
				rep = 3 + int(bits_take(b, 2))
			case 17:
				rep = 3 + int(bits_take(b, 3))
			case:
				rep = 11 + int(bits_take(b, 7))
			}
			if i + rep > total { return false }
			for k in 0 ..< rep { lens[i + k] = v }
			count[v] += u16(rep)
			i += rep
		}
	}
	if b.over > 8 || lens[256] == 0 { return false }
	dist_count := length_counts(lens[nlen:total])
	for l in 1 ..= 15 { count[l] -= dist_count[l] }
	return huffman_counted(litlen, lens[:nlen], count, LITLEN_BITS, .Litlen) && huffman_counted(dist, lens[nlen:total], dist_count, DIST_BITS, .Dist)
}

// Inflates zlib (or with `gzip`, GZip) stream `src` into `o`, the header and trailer checked as
// zlib's inflate with window bits 15 (or 31) checks them: the bytes written, false where zlib
// fails. Bytes after the stream are ignored, as zlib stops at its end.
@(private)
wrapped_inflated :: proc "contextless" (src: []u8, o: ^Inflate_Out, gzip: bool) -> (n: int, ok: bool) #no_bounds_check {
	at := 0
	if gzip {
		if len(src) < 10 || src[0] != 0x1f || src[1] != 0x8b || src[2] != 8 || src[3] & 0xe0 != 0 { return 0, false }
		flags := src[3]
		at = 10
		if flags & 4 != 0 {
			if at + 2 > len(src) { return 0, false }
			at += 2 + (int(src[at]) | int(src[at + 1]) << 8)
		}
		for bit: u8 = 8; bit <= 16; bit <<= 1 {
			if flags & bit == 0 { continue }
			for {
				if at >= len(src) { return 0, false }
				at += 1
				if src[at - 1] == 0 { break }
			}
		}
		if flags & 2 != 0 {
			if at + 2 > len(src) { return 0, false }
			if crc32_of(src[:at]) & 0xffff != u32(src[at]) | u32(src[at + 1]) << 8 { return 0, false }
			at += 2
		}
		if at > len(src) { return 0, false }
	} else {
		if len(src) < 2 { return 0, false }
		cmf, flg := u32(src[0]), u32(src[1])
		if (cmf << 8 | flg) % 31 != 0 || cmf & 15 != 8 || cmf >> 4 > 7 || flg & 0x20 != 0 { return 0, false }
		at = 2
	}
	b := Inflate_Bits{src = src}
	bits_seek(&b, at)
	n = inflated(&b, o) or_return
	at = bits_byte_pos(&b)
	if at < 0 { return 0, false }
	out := o.data[:n]
	if gzip {
		if at + 8 > len(src) { return 0, false }
		t := src[at:]
		crc := u32(t[0]) | u32(t[1]) << 8 | u32(t[2]) << 16 | u32(t[3]) << 24
		size := u32(t[4]) | u32(t[5]) << 8 | u32(t[6]) << 16 | u32(t[7]) << 24
		if crc != crc32_of(out) || size != u32(n) { return 0, false }
	} else {
		if at + 4 > len(src) { return 0, false }
		t := src[at:]
		if u32(t[0]) << 24 | u32(t[1]) << 16 | u32(t[2]) << 8 | u32(t[3]) != adler32_of(out) { return 0, false }
	}
	return n, true
}

// The CRC-32 of `xs`, as zlib's crc32 gives it: folded 128 bytes per step with 256-bit
// carry-less multiplies, or 64 with 128-bit ones, where the CPU has them, else eight bytes per step from tables.
@(private)
crc32_of :: proc "contextless" (xs: []u8) -> u32 {
	c := ~u32(0)
	i := 0
	if len(xs) >= 128 && crc_wide {
		i, c = crc32_folded_wide(xs)
	} else if len(xs) >= 64 && info.cpu_features() >= CRC_FEATURES {
		i, c = crc32_folded(xs)
	}
	return ~crc32_tabled(xs[i:], c)
}

@(private) CRC_FEATURES :: info.CPU_Features{.pclmulqdq, .sse2}

// Whether the CPU has 256-bit carry-less multiplies (VPCLMULQDQ) and the OS saves the ymm
// registers. sys/info does not report VPCLMULQDQ, so CPUID leaf 7 is read here, once at load.
@(private) crc_wide: bool

@(private, init)
crc_wide_probe :: proc "contextless" () {
	if !(info.cpu_features() >= info.CPU_Features{.pclmulqdq, .avx2}) { return }
	_, _, ecx7, _ := intrinsics.x86_cpuid(7, 0)
	crc_wide = ecx7 & (1 << 10) != 0
}

// crc32_folded with 256-bit carry-less multiplies: four ymm lanes folded 1024 bits ahead, then
// into one folded 256 bits ahead, then its two halves into one xmm lane folded 128 bits ahead.
// `xs` is at least 128 bytes.
@(private, enable_target_feature = "sse2,pclmul,avx,avx2,vpclmulqdq")
crc32_folded_wide :: proc "contextless" (xs: []u8) -> (i: int, c: u32) #no_bounds_check {
	K8 :: x86.__m256i{0x1e88ef372, 0x14a7fe880, 0x1e88ef372, 0x14a7fe880}
	K2 :: x86.__m256i{0xf1da05aa, 0x15a546366, 0xf1da05aa, 0x15a546366}
	K1 :: x86.__m128i{0x1751997d0, 0xccaa009e}
	p := raw_data(xs)
	at :: wide_loaded
	y0 := at(p, 0) ~ x86.__m256i{0xffffffff, 0, 0, 0}
	y1, y2, y3 := at(p, 32), at(p, 64), at(p, 96)
	for i = 128; i + 128 <= len(xs); i += 128 {
		y0 = x86._mm256_clmulepi64_epi128(y0, K8, 0x00) ~ x86._mm256_clmulepi64_epi128(y0, K8, 0x11) ~ at(p, i)
		y1 = x86._mm256_clmulepi64_epi128(y1, K8, 0x00) ~ x86._mm256_clmulepi64_epi128(y1, K8, 0x11) ~ at(p, i + 32)
		y2 = x86._mm256_clmulepi64_epi128(y2, K8, 0x00) ~ x86._mm256_clmulepi64_epi128(y2, K8, 0x11) ~ at(p, i + 64)
		y3 = x86._mm256_clmulepi64_epi128(y3, K8, 0x00) ~ x86._mm256_clmulepi64_epi128(y3, K8, 0x11) ~ at(p, i + 96)
	}
	y0 = x86._mm256_clmulepi64_epi128(y0, K2, 0x00) ~ x86._mm256_clmulepi64_epi128(y0, K2, 0x11) ~ y1
	y0 = x86._mm256_clmulepi64_epi128(y0, K2, 0x00) ~ x86._mm256_clmulepi64_epi128(y0, K2, 0x11) ~ y2
	y0 = x86._mm256_clmulepi64_epi128(y0, K2, 0x00) ~ x86._mm256_clmulepi64_epi128(y0, K2, 0x11) ~ y3
	for ; i + 32 <= len(xs); i += 32 {
		y0 = x86._mm256_clmulepi64_epi128(y0, K2, 0x00) ~ x86._mm256_clmulepi64_epi128(y0, K2, 0x11) ~ at(p, i)
	}
	halves := transmute([2]x86.__m128i)y0
	x0 := x86._mm_clmulepi64_si128(halves[0], K1, 0x00) ~ x86._mm_clmulepi64_si128(halves[0], K1, 0x11) ~ halves[1]
	for ; i + 16 <= len(xs); i += 16 {
		x0 = x86._mm_clmulepi64_si128(x0, K1, 0x00) ~ x86._mm_clmulepi64_si128(x0, K1, 0x11) ~ intrinsics.unaligned_load((^x86.__m128i)(&p[i]))
	}
	rest := transmute([16]u8)x0
	return i, crc32_tabled(rest[:], 0)
}

// The 32 bytes at `p[i:]`. A 256-bit value returns in a ymm register only where AVX is enabled,
// so this lives at file scope with the caller's features rather than nested in it.
@(private, enable_target_feature = "avx2")
wide_loaded :: #force_inline proc "contextless" (p: [^]u8, i: int) -> x86.__m256i {
	return intrinsics.unaligned_load((^x86.__m256i)(&p[i]))
}

// Advances CRC-32 state `c` over `xs` from tables, eight bytes per step.
@(private)
crc32_tabled :: proc "contextless" (xs: []u8, c: u32) -> u32 #no_bounds_check {
	c := c
	i := 0
	t := &crc_table
	for ; i + 8 <= len(xs); i += 8 {
		w := intrinsics.unaligned_load((^u64)(&xs[i]))
		lo := u32(w) ~ c
		hi := u32(w >> 32)
		c = t[7][lo & 0xff] ~ t[6][(lo >> 8) & 0xff] ~ t[5][(lo >> 16) & 0xff] ~ t[4][lo >> 24] ~ t[3][hi & 0xff] ~ t[2][(hi >> 8) & 0xff] ~ t[1][(hi >> 16) & 0xff] ~ t[0][hi >> 24]
	}
	for ; i < len(xs); i += 1 { c = t[0][(c ~ u32(xs[i])) & 0xff] ~ (c >> 8) }
	return c
}

// The CRC-32 state after the whole 16-byte blocks of `xs`, at least 64 bytes, from its initial
// state: four lanes folded 512 bits ahead, then into one folded 128 bits ahead, as Linux's
// crc32-pclmul does. A folded 128 bits are congruent to the bytes they replace, so the table
// finishes them from state 0. Returns the bytes consumed and the state.
@(private, enable_target_feature = "sse2,pclmul")
crc32_folded :: proc "contextless" (xs: []u8) -> (i: int, c: u32) #no_bounds_check {
	K4 :: x86.__m128i{0x154442bd4, 0x1c6e41596}
	K1 :: x86.__m128i{0x1751997d0, 0xccaa009e}
	p := raw_data(xs)
	at :: #force_inline proc "contextless" (p: [^]u8, i: int) -> x86.__m128i {
		return intrinsics.unaligned_load((^x86.__m128i)(&p[i]))
	}
	x0 := at(p, 0) ~ x86.__m128i{0xffffffff, 0}
	x1, x2, x3 := at(p, 16), at(p, 32), at(p, 48)
	for i = 64; i + 64 <= len(xs); i += 64 {
		x0 = x86._mm_clmulepi64_si128(x0, K4, 0x00) ~ x86._mm_clmulepi64_si128(x0, K4, 0x11) ~ at(p, i)
		x1 = x86._mm_clmulepi64_si128(x1, K4, 0x00) ~ x86._mm_clmulepi64_si128(x1, K4, 0x11) ~ at(p, i + 16)
		x2 = x86._mm_clmulepi64_si128(x2, K4, 0x00) ~ x86._mm_clmulepi64_si128(x2, K4, 0x11) ~ at(p, i + 32)
		x3 = x86._mm_clmulepi64_si128(x3, K4, 0x00) ~ x86._mm_clmulepi64_si128(x3, K4, 0x11) ~ at(p, i + 48)
	}
	x0 = x86._mm_clmulepi64_si128(x0, K1, 0x00) ~ x86._mm_clmulepi64_si128(x0, K1, 0x11) ~ x1
	x0 = x86._mm_clmulepi64_si128(x0, K1, 0x00) ~ x86._mm_clmulepi64_si128(x0, K1, 0x11) ~ x2
	x0 = x86._mm_clmulepi64_si128(x0, K1, 0x00) ~ x86._mm_clmulepi64_si128(x0, K1, 0x11) ~ x3
	for ; i + 16 <= len(xs); i += 16 {
		x0 = x86._mm_clmulepi64_si128(x0, K1, 0x00) ~ x86._mm_clmulepi64_si128(x0, K1, 0x11) ~ at(p, i)
	}
	rest := transmute([16]u8)x0
	return i, crc32_tabled(rest[:], 0)
}

// The Adler-32 of `xs`, as zlib's adler32 gives it: the sums reduced every 5552 bytes, the most
// that cannot overflow 32 bits. With SSSE3 the whole 32-byte blocks go 32 bytes per step, the
// rest a byte at a time.
@(private)
adler32_of :: proc "contextless" (xs: []u8) -> u32 #no_bounds_check {
	a, b: u32 = 1, 0
	i := 0
	if len(xs) >= 32 && info.cpu_features() >= ADLER_FEATURES { i, a, b = adler32_blocks(xs) }
	for i < len(xs) {
		end := min(i + 5552, len(xs))
		for ; i + 4 <= end; i += 4 {
			a += u32(xs[i]); b += a
			a += u32(xs[i + 1]); b += a
			a += u32(xs[i + 2]); b += a
			a += u32(xs[i + 3]); b += a
		}
		for ; i < end; i += 1 {
			a += u32(xs[i]); b += a
		}
		a %= 65521
		b %= 65521
	}
	return b << 16 | a
}

@(private) ADLER_FEATURES :: info.CPU_Features{.ssse3, .sse2}

// The sum of the four 32-bit lanes of `v`.
@(private, enable_target_feature = "sse2")
lanes_summed :: #force_inline proc "contextless" (v: x86.__m128i) -> u32 {
	s := x86._mm_add_epi32(v, x86._mm_shuffle_epi32(v, 0b01_00_11_10))
	s = x86._mm_add_epi32(s, x86._mm_shuffle_epi32(s, 0b10_11_00_01))
	return u32(x86._mm_cvtsi128_si32(s))
}

// The Adler-32 sums, from 1 and 0, after the whole 32-byte blocks of `xs`, and the bytes
// consumed, as Chromium's adler32_simd takes them: per block the byte sum by SAD into the first
// sum, the bytes weighted 32 down to 1 into the second, and the first sum before the block,
// times 32, into the second. At most 173 blocks, 5536 bytes, go between reductions.
@(private, enable_target_feature = "sse2,ssse3")
adler32_blocks :: proc "contextless" (xs: []u8) -> (i: int, a, b: u32) #no_bounds_check {
	TAP1 :: [16]i8{32, 31, 30, 29, 28, 27, 26, 25, 24, 23, 22, 21, 20, 19, 18, 17}
	TAP2 :: [16]i8{16, 15, 14, 13, 12, 11, 10, 9, 8, 7, 6, 5, 4, 3, 2, 1}
	ONES :: [8]i16{1, 1, 1, 1, 1, 1, 1, 1}
	tap1 := transmute(x86.__m128i)TAP1
	tap2 := transmute(x86.__m128i)TAP2
	ones := transmute(x86.__m128i)ONES
	zero := x86._mm_setzero_si128()
	p := raw_data(xs)
	a, b = 1, 0
	blocks := len(xs) / 32
	for blocks > 0 {
		n := min(blocks, 5552 / 32)
		blocks -= n
		ps := transmute(x86.__m128i)[4]u32{0, 0, 0, a * u32(n)}
		s2 := transmute(x86.__m128i)[4]u32{0, 0, 0, b}
		s1 := zero
		for _ in 0 ..< n {
			x1 := intrinsics.unaligned_load((^x86.__m128i)(&p[i]))
			x2 := intrinsics.unaligned_load((^x86.__m128i)(&p[i + 16]))
			ps = x86._mm_add_epi32(ps, s1)
			s1 = x86._mm_add_epi32(s1, x86._mm_add_epi32(x86._mm_sad_epu8(x1, zero), x86._mm_sad_epu8(x2, zero)))
			s2 = x86._mm_add_epi32(s2, x86._mm_madd_epi16(x86._mm_maddubs_epi16(x1, tap1), ones))
			s2 = x86._mm_add_epi32(s2, x86._mm_madd_epi16(x86._mm_maddubs_epi16(x2, tap2), ones))
			i += 32
		}
		s2 = x86._mm_add_epi32(s2, x86._mm_slli_epi32(ps, 5))
		a = (a + lanes_summed(s1)) % 65521
		b = lanes_summed(s2) % 65521
	}
	return
}
