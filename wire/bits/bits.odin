package bits

// Bit-level writer and reader for the snapshot and input codecs, and the integer codes they share:
// zigzag, Elias gamma, exp-Golomb, the per-packet width pick, and sets of ids.
//
// Bits go LSB-first: the first value written sits in the low bits of the first byte. The writer
// gathers bits in a 64-bit accumulator and stores 4 bytes at a time; the reader loads 8 bytes at
// the bit position and shifts. Every value is at most 32 bits wide.
//
// The writer never writes past its buffer: once a store would not fit it sets `over` and keeps
// counting bits, so a caller can report how many bytes the packet needed. The reader never reads
// past its packet: a read that would run off the end returns 0 and sets `bad`, which stays set.
// Decoders check `bad` before they commit anything.

import "base:intrinsics"

Writer :: struct {
	buf:  []u8,
	at:   int, // bytes stored
	acc:  u64,
	n:    uint, // bits held in acc, < 32 between calls
	over: bool,
}

Reader :: struct {
	buf: []u8,
	pos: int, // bit position
	end: int, // len(buf) * 8
	bad: bool,
}

writer :: #force_inline proc "contextless" (buf: []u8) -> Writer {
	return {buf = buf}
}

reader :: #force_inline proc "contextless" (buf: []u8) -> Reader {
	return {buf = buf, end = len(buf) * 8}
}

// put writes the low n bits of v, n <= 32. Bits of v above n must be zero.
put :: #force_inline proc "contextless" (w: ^Writer, v: u32, n: uint) {
	w.acc |= u64(v) << (w.n & 31) // n < 32 between calls; the mask drops the shift-past-64 check
	w.n += n
	if w.n >= 32 {
		if w.at + 4 <= len(w.buf) {
			intrinsics.unaligned_store((^u32le)(&w.buf[w.at]), u32le(w.acc))
		} else {
			w.over = true
		}
		w.at += 4
		w.acc >>= 32
		w.n -= 32
	}
}

// put_wide writes the low n bits of v, n <= 64, with one store. Bits of v above n must be zero.
put_wide :: #force_inline proc "contextless" (w: ^Writer, v: u64, n: uint) #no_bounds_check {
	if w.at + 8 > len(w.buf) {
		// Near the end: through put's checks.
		put(w, u32(v), min(n, 32))
		if n > 32 { put(w, u32(v >> 32), n - 32) }
		return
	}
	// The bits held and v, up to 95 bits: the low 64 stored, whole u32 words kept, the rest held.
	t := u128(w.acc) | u128(v) << (w.n & 31)
	intrinsics.unaligned_store((^u64le)(&w.buf[w.at]), u64le(t))
	total := w.n + n
	adv := total >> 5
	w.at += int(adv) * 4
	w.acc = u64(t >> (adv * 32))
	w.n = total & 31
}

// room reports whether the next bound bits can be written with put_fast: one check stands for a
// whole loop of writes.
room :: #force_inline proc "contextless" (w: ^Writer, bound: int) -> bool {
	return w.at + (int(w.n) + bound) / 8 + 8 <= len(w.buf)
}

// put_fast is put without the end check or the branch on a full word, for writes a room check has
// covered: widths that differ from value to value cost no mispredicted branch.
put_fast :: #force_inline proc "contextless" (w: ^Writer, v: u32, n: uint) #no_bounds_check {
	w.acc |= u64(v) << (w.n & 31)
	intrinsics.unaligned_store((^u64le)(&raw_data(w.buf)[w.at]), u64le(w.acc))
	total := w.n + n
	w.at += int(total >> 5) * 4
	w.acc >>= total & 32
	w.n = total & 31
}

// append writes the first n bits of src, as another writer stored them (finish included). src
// holds at least 3 bytes past them, so the last word reads whole.
append :: proc "contextless" (w: ^Writer, src: []u8, n: int) #no_bounds_check {
	if n <= 0 { return }
	total := int(w.n) + n
	words := (total + 63) / 64
	nw := (n + 63) / 64
	if w.at + words * 8 > len(w.buf) || nw * 8 > len(src) {
		// Near the end of either buffer: 32 bits at a time, through put's checks.
		i := 0
		for ; i + 32 <= n; i += 32 {
			put(w, u32(intrinsics.unaligned_load((^u32le)(&src[i / 8]))), 32)
		}
		if rest := uint(n - i); rest > 0 {
			v := u32(intrinsics.unaligned_load((^u32le)(&src[i / 8])))
			put(w, v & u32((u64(1) << rest) - 1), rest)
		}
		return
	}
	// 64 bits a store: each word of src shifted up by the bits held, the bits shifted out carried
	// into the next. The bits held go first.
	sh := w.n & 31
	dst := ([^]u8)(raw_data(w.buf))[w.at:]
	carry := w.acc & ((u64(1) << sh) - 1)
	for k in 0 ..< nw {
		s := u64(intrinsics.unaligned_load((^u64le)(&src[k * 8])))
		if k == nw - 1 && n % 64 != 0 { s &= (u64(1) << uint(n % 64)) - 1 }
		intrinsics.unaligned_store((^u64le)(&dst[k * 8]), u64le(carry | s << sh))
		carry = s >> (64 - sh) if sh > 0 else 0
	}
	if words > nw { intrinsics.unaligned_store((^u64le)(&dst[nw * 8]), u64le(carry)) }
	// Back to the writer's form: whole u32 words stored, the rest held.
	w.at += total / 32 * 4
	w.n = uint(total % 32)
	w.acc = 0
	if w.n > 0 { w.acc = u64(intrinsics.unaligned_load((^u32le)(&w.buf[w.at]))) & ((u64(1) << w.n) - 1) }
}

// writer_at is a writer over buf that already holds n bits, as a writer would have stored them.
writer_at :: #force_inline proc "contextless" (buf: []u8, n: int) -> Writer {
	w := Writer{buf = buf, at = n / 32 * 4, n = uint(n % 32)}
	if w.n > 0 { w.acc = u64(intrinsics.unaligned_load((^u32le)(&buf[w.at]))) & ((u64(1) << w.n) - 1) }
	return w
}

// move_down moves the n bits at bit from to the start of buf, 64 at a time; the bytes after
// them may change. Each word is read before any store reaches it, so the ranges may overlap.
// buf holds the source's whole 64-bit words plus one byte.
move_down :: proc "contextless" (buf: []u8, from, n: int) #no_bounds_check {
	b, sh := from >> 3, uint(from & 7)
	words := (n + 63) / 64
	assert_contextless(from >= 0 && n >= 0 && b + words * 8 + 1 <= len(buf))
	p := ([^]u8)(raw_data(buf))
	for k in 0 ..< words {
		v := u64(intrinsics.unaligned_load((^u64le)(&p[b + k * 8]))) >> sh
		if sh > 0 { v |= u64(p[b + k * 8 + 8]) << (64 - sh) }
		intrinsics.unaligned_store((^u64le)(&p[k * 8]), u64le(v))
	}
}

// written is the number of bits written so far.
written :: #force_inline proc "contextless" (w: ^Writer) -> int {
	return w.at * 8 + int(w.n)
}

// finish stores the last partial bytes and returns the packet's length in bytes; ok is
// false when the packet did not fit the buffer (bytes is then what it needed).
finish :: proc "contextless" (w: ^Writer) -> (bytes: int, ok: bool) {
	tail := int((w.n + 7) / 8)
	for i in 0 ..< tail {
		if w.at + i < len(w.buf) { w.buf[w.at + i] = u8(w.acc >> (8 * uint(i))) } else { w.over = true }
	}
	w.at += tail
	w.acc, w.n = 0, 0
	return w.at, !w.over
}

@(private)
peek :: #force_inline proc "contextless" (r: ^Reader) -> u64 {
	byte := r.pos >> 3
	v: u64
	if byte + 8 <= len(r.buf) {
		v = u64(intrinsics.unaligned_load((^u64le)(&r.buf[byte])))
	} else {
		for i in 0 ..< 8 {
			if byte + i < len(r.buf) { v |= u64(r.buf[byte + i]) << (8 * uint(i)) }
		}
	}
	return v >> uint(r.pos & 7)
}

// get reads n bits, n <= 32.
get :: #force_inline proc "contextless" (r: ^Reader, n: uint) -> u32 {
	// Eight whole bytes from pos's byte hold at least 57 bits past pos: one branch covers the read
	// and the end check.
	if byte := r.pos >> 3; byte + 8 <= len(r.buf) {
		v := u64(intrinsics.unaligned_load((^u64le)(&r.buf[byte]))) >> uint(r.pos & 7)
		r.pos += int(n)
		return u32(v & ((u64(1) << n) - 1))
	}
	if r.pos + int(n) > r.end {
		r.bad = true
		r.pos = r.end
		return 0
	}
	v := u32(peek(r) & ((u64(1) << n) - 1))
	r.pos += int(n)
	return v
}

// fits reports whether the next bound bits can be read with get_fast: the eight bytes from the
// byte of every position up to pos + bound lie in buf. One check stands for a whole loop of reads.
fits :: #force_inline proc "contextless" (r: ^Reader, bound: int) -> bool {
	return r.pos + bound + 64 <= len(r.buf) * 8
}

// get_fast is get without the end check, for reads a fits check has covered: a read past fits'
// bound loads memory outside buf.
get_fast :: #force_inline proc "contextless" (r: ^Reader, n: uint) -> u32 #no_bounds_check {
	v := u64(intrinsics.unaligned_load((^u64le)(&raw_data(r.buf)[r.pos >> 3]))) >> uint(r.pos & 7)
	r.pos += int(n)
	return u32(v & ((u64(1) << n) - 1))
}

// skip moves past n bits without reading them, any n >= 0.
skip :: proc "contextless" (r: ^Reader, n: int) {
	assert_contextless(n >= 0, "wire: bits: skip: a negative count")
	if n > r.end - r.pos {
		r.bad = true
		r.pos = r.end
		return
	}
	r.pos += n
}

// left is the number of unread bits.
left :: #force_inline proc "contextless" (r: ^Reader) -> int {
	return r.end - r.pos
}

zigzag :: #force_inline proc "contextless" (d: i32) -> u32 {
	return u32(d << 1) ~ u32(d >> 31)
}

unzigzag :: #force_inline proc "contextless" (z: u32) -> i32 {
	return i32(z >> 1) ~ -i32(z & 1)
}

// length is the number of bits v needs: 0 for 0.
length :: #force_inline proc "contextless" (v: u32) -> uint {
	return 32 - uint(intrinsics.count_leading_zeros(v))
}

// gamma_put writes x >= 1 in Elias gamma: length(x) - 1 zeros, a one, then the low bits of x.
gamma_put :: #force_inline proc "contextless" (w: ^Writer, x: u32) {
	nb := length(x)
	put(w, 1 << (nb - 1), nb)
	if nb > 1 { put(w, x & ((1 << (nb - 1)) - 1), nb - 1) }
}

gamma_bits :: #force_inline proc "contextless" (x: u32) -> int {
	return 2 * int(length(x)) - 1
}

// gamma_get reads a gamma code; 0 (and bad set) for a malformed one.
gamma_get :: #force_inline proc "contextless" (r: ^Reader) -> u32 {
	if r.pos >= r.end {
		r.bad = true
		return 0
	}
	p := u32(peek(r))
	if p == 0 {
		r.bad = true
		r.pos = r.end
		return 0
	}
	z := uint(intrinsics.count_trailing_zeros(p))
	r.pos += int(z) + 1
	if r.pos > r.end {
		r.bad = true
		r.pos = r.end
		return 0
	}
	if z == 0 { return 1 }
	return (1 << z) | get(r, z)
}

// Exp-Golomb of order k for g >= 0: gamma(g >> k + 1), then the low k bits of g.
egk_put :: #force_inline proc "contextless" (w: ^Writer, g: u32, k: uint) {
	gamma_put(w, (g >> k) + 1)
	if k > 0 { put(w, g & ((1 << k) - 1), k) }
}

egk_bits :: #force_inline proc "contextless" (g: u32, k: uint) -> int {
	return gamma_bits((g >> k) + 1) + int(k)
}

egk_get :: #force_inline proc "contextless" (r: ^Reader, k: uint) -> u32 {
	hi := gamma_get(r) - 1 // wraps: past the end gamma_get gives 0 and r is bad
	if k == 0 { return hi }
	if hi >= 1 << (32 - k) {
		r.bad = true
		return 0
	}
	return hi << k | get(r, k)
}

// A lane block of n values that are each `full` bits wide goes out in one of three forms, chosen
// by size: 1 bit 1, then every value at full width; or 1 bit 0, 1 mode bit, 5 bits k, then
// - mode 0 (two widths): 5 bits m - 1, then for every 64 values a flag each, then the values: k
//   bits for a flag of 0, whose value fits k bits, m for a 1, where m is the bit length of the
//   longest value, and at most full;
// - mode 1 (plain): every value in exactly k bits, where every value fits k bits.
// hist[b] counts the values of bit length b. width_pick returns k, or -1 for the full-width form,
// and m, or 0 for the plain form; k < m <= full in the form with two widths. On a tie the
// full-width form wins, then the plain form. The plain form only takes a k below full (else the
// full-width form costs no more), so k < 32. The pick never costs more than the full-width form,
// 1 + count * full bits.
width_pick :: proc "contextless" (hist: ^[33]u32, full: uint, count: int) -> (k, m: int) {
	best := 1 + count * int(full)
	k = -1
	top := len(hist) - 1
	for top > 0 && hist[top] == 0 { top -= 1 }
	top = min(top, int(full))
	above := count
	below := 0
	for j in 0 ..< int(full) {
		below += int(hist[j])
		above -= int(hist[j])
		if above == 0 {
			// Every value fits j bits: the plain form at j beats two widths at any k >= j, so the
			// walk ends here.
			cost := 7 + count * j
			if cost < best || (cost == best && k >= 0) {
				k, m = j, 0
			}
			return
		}
		cost := 12 + below * (1 + j) + above * (1 + top)
		if cost < best {
			best = cost
			k, m = j, top
		}
	}
	return
}

// Sets of ids, each id < 2^b after the per-build id map. 1 bit form, then either a bitmap of 2^b
// bits (form 1), or (form 0) gamma(count + 1), and when count > 0, the gaps between sorted ids
// (first id, then id - previous - 1) in one of two gap forms, whichever is cheaper: a 0 bit, 5 bits
// k and each gap in exp-Golomb of order k (any spread), or a 1 bit, 5 bits w and each gap in w
// bits, w the width of the largest gap (evenly spaced ids: every 10th id costs 4 bits a gap, not
// 6; a run of ids costs 0).
//
// The encoder first sets the mapped ids in `scratch` (2^b bits, all clear on entry and on return),
// so the list it writes is sorted by mapped id, and `order` receives the original ids in that
// order: the order the masks and values that follow use.
Id_Map :: struct {
	bits: uint, // b
	mul:  u32, // odd
	inv:  u32, // mul's inverse mod 2^b
	xor:  u32, // < 2^b
}

id_map :: #force_inline proc "contextless" (m: Id_Map, id: u32) -> u32 {
	return ((id ~ m.xor) * m.mul) & ((1 << m.bits) - 1) // wraps: modulo 2^b
}

id_unmap :: #force_inline proc "contextless" (m: Id_Map, w: u32) -> u32 {
	return ((w * m.inv) & ((1 << m.bits) - 1)) ~ m.xor // wraps: modulo 2^b
}

// ids_put writes the set ids (any order, no repeats) and fills order[:len(ids)]. With gaps_only it
// never takes form 1, which held_put then has for itself.
ids_put :: proc "contextless" (out: ^Writer, m: Id_Map, ids: []u32, scratch: []u64, order: []u32, gaps_only := false) {
	// A local copy keeps the writer in registers (see codec.lane_put).
	lw := out^
	w := &lw
	defer out^ = lw
	if len(ids) == 0 {
		// The common empty set, without the passes over scratch: form 0, gamma(1).
		put(w, 0, 1)
		gamma_put(w, 1)
		return
	}
	words := (1 << m.bits + 63) / 64
	count := len(ids)
	space := 1 << m.bits
	if count * SPARSE_IDS <= words {
		ids_put_sparse(w, m, ids, scratch[:count], order)
		return
	}
	if count == space {
		ids_put_all(w, m, order, gaps_only)
		return
	}
	ids_put_scan(w, m, ids, scratch, order, gaps_only)
}

// ids_put for every id of the space (a tick where everything changed): the bits the scan writes,
// without it. Every gap is 0, so the fixed gap form at width 0 wins, unless the bitmap is
// shorter still.
@(private)
ids_put_all :: proc "contextless" (w: ^Writer, m: Id_Map, order: []u32, gaps_only := false) {
	space := 1 << m.bits
	if !gaps_only && gamma_bits(u32(space) + 1) + 6 > space {
		put(w, 1, 1)
		for left := space; left > 0; left -= 32 {
			nb := uint(min(left, 32))
			put(w, u32(u64(1) << nb - 1), nb)
		}
	} else {
		put(w, 0, 1)
		gamma_put(w, u32(space) + 1)
		put(w, 1, 1)
		put(w, 0, 5)
	}
	#no_bounds_check for v in 0 ..< space { order[v] = id_unmap(m, u32(v)) }
}

// ids_put through scratch: the mapped ids set as bits, one walk to size the forms, one to write.
@(private)
ids_put_scan :: proc "contextless" (w: ^Writer, m: Id_Map, ids: []u32, scratch: []u64, order: []u32, gaps_only := false) {
	words := (1 << m.bits + 63) / 64
	count := len(ids)
	space := 1 << m.bits
	for id in ids {
		v := id_map(m, id)
		scratch[v >> 6] |= 1 << (v & 63)
	}
	k: uint
	if count > 0 {
		mean := (space - count) / count
		k = length(u32(max(mean, 1))) - 1
	}
	eg := 0
	widest: u32
	prev := -1
	for wi in 0 ..< words {
		word := scratch[wi]
		for word != 0 {
			v := wi * 64 + int(intrinsics.count_trailing_zeros(word))
			word &= word - 1
			g := u32(v - prev - 1)
			eg += egk_bits(g, k)
			widest |= g
			prev = v
		}
	}
	fixed, kw := gap_form(count, eg, widest, k)
	gap := count * int(kw) if fixed else eg
	bitmap := !gaps_only && gamma_bits(u32(count) + 1) + 6 + gap > space
	put(w, u32(bitmap), 1)
	if !bitmap {
		gamma_put(w, u32(count) + 1)
		put(w, u32(fixed), 1)
		put(w, u32(kw), 5)
	}
	prev = -1
	at := 0
	for wi in 0 ..< words {
		word := scratch[wi]
		scratch[wi] = 0
		if bitmap {
			nb := min(64, space - wi * 64)
			put(w, u32(word), uint(min(nb, 32)))
			if nb > 32 { put(w, u32(word >> 32), uint(nb - 32)) }
		}
		for word != 0 {
			v := wi * 64 + int(intrinsics.count_trailing_zeros(word))
			word &= word - 1
			if !bitmap {
				if fixed { put(w, u32(v - prev - 1), kw) } else { egk_put(w, u32(v - prev - 1), kw) }
			}
			prev = v
			order[at] = id_unmap(m, u32(v))
			at += 1
		}
	}
}

// n flags, bit i of words[i / 64], n > 0. 1 bit, then 1 and the value they all have, or 0 and one
// of two forms, whichever is cheaper: a 0 bit and the n flags, or a 1 bit, the value fewer of them
// have, gamma(the count of those), 5 bits k and the gaps between them (the first's index, then
// index - previous - 1), each in exp-Golomb of order k.
//
// The bits of words past n must be zero; flags_put clears words.
flags_put :: proc "contextless" (w: ^Writer, words: []u64, n: int) {
	nw := (n + 63) / 64
	count := 0
	for word in words[:nw] { count += int(intrinsics.count_ones(word)) }
	if count == 0 || count == n {
		put(w, 1 | u32(count == n) << 1, 2)
		for &word in words[:nw] { word = 0 }
		return
	}
	put(w, 0, 1)
	rare := count * 2 <= n
	flip := u64(0) if rare else ~u64(0)
	if !rare { count = n - count }
	last := ~u64(0) >> (uint(-n) & 63) // the bits of the last word below n
	k := length(u32((n - count) / count)) - 1
	head := 6 + gamma_bits(u32(count))
	// Past a third the gaps cost more than the flags, or save next to nothing: no walk to find out.
	gaps := count * 3 < n
	if gaps {
		cost := head
		prev := -1
		for wi in 0 ..< nw {
			word := (words[wi] ~ flip) & (last if wi == nw - 1 else ~u64(0))
			for word != 0 {
				v := wi * 64 + int(intrinsics.count_trailing_zeros(word))
				word &= word - 1
				cost += egk_bits(u32(v - prev - 1), k)
				prev = v
			}
		}
		gaps = cost < n
	}
	put(w, u32(gaps), 1)
	if gaps {
		put(w, u32(rare), 1)
		gamma_put(w, u32(count))
		put(w, u32(k), 5)
	}
	prev := -1
	for wi in 0 ..< nw {
		word := words[wi]
		words[wi] = 0
		if !gaps {
			nb := min(64, n - wi * 64)
			put(w, u32(word), uint(min(nb, 32)))
			if nb > 32 { put(w, u32(word >> 32), uint(nb - 32)) }
			continue
		}
		word = (word ~ flip) & (last if wi == nw - 1 else ~u64(0))
		for word != 0 {
			v := wi * 64 + int(intrinsics.count_trailing_zeros(word))
			word &= word - 1
			egk_put(w, u32(v - prev - 1), k)
			prev = v
		}
	}
}

// flags_get reads n flags as the set bits of words, all clear on entry, and most, the value of the
// flags whose bit is clear: flag i is bit i of words, not when most is set. The set bits are the
// fewer in the gap form, so a caller that visits them alone does little work. ok is false for a
// code no writer makes or past the end; words is then clear.
flags_get :: proc "contextless" (r: ^Reader, words: []u64, n: int) -> (most, ok: bool) {
	if get(r, 1) == 1 {
		most = get(r, 1) == 1
		return most, !r.bad
	}
	nw := (n + 63) / 64
	if get(r, 1) == 0 {
		for wi in 0 ..< nw {
			nb := min(64, n - wi * 64)
			words[wi] = u64(get(r, uint(min(nb, 32))))
			if nb > 32 { words[wi] |= u64(get(r, uint(nb - 32))) << 32 }
		}
		ok = !r.bad
	} else {
		most = get(r, 1) == 0
		count := gamma_get(r)
		k := uint(get(r, 5))
		ok = !r.bad
		// A gap moves at by 1 or more, so a count over n ends at the first id past n.
		at := -1
		for _ in 0 ..< count {
			if !ok { break }
			at += int(egk_get(r, k)) + 1
			ok = !r.bad && at < n
			if ok { words[at >> 6] |= 1 << uint(at & 63) }
		}
	}
	if !ok { for &word in words[:nw] { word = 0 } }
	return
}

// flags_count passes over what flags_put wrote and counts the set flags alone: those of the first
// split of the n, and those of the rest.
@(require_results)
flags_count :: proc "contextless" (r: ^Reader, n, split: int) -> (first, rest: int, ok: bool) {
	assert_contextless(split >= 0 && split <= n, "wire: bits: flags_count: split past the flags")
	most: bool
	if get(r, 1) == 1 {
		most = get(r, 1) == 1
	} else if get(r, 1) == 0 {
		for at := 0; at < n; at += 32 {
			nb := min(32, n - at)
			word := u64(get(r, uint(nb)))
			low := uint(clamp(split - at, 0, nb))
			first += int(intrinsics.count_ones(word & (1 << low - 1)))
			rest += int(intrinsics.count_ones(word >> low))
		}
	} else {
		most = get(r, 1) == 0
		count := gamma_get(r)
		k := uint(get(r, 5))
		// As in flags_get, a count over n ends at the first position past n.
		at := -1
		for _ in 0 ..< count {
			if r.bad { break }
			at += int(egk_get(r, k)) + 1
			if at >= n { return 0, 0, false }
			first += int(at < split)
			rest += int(at >= split)
		}
	}
	if most { first, rest = split - first, n - split - rest }
	return first, rest, !r.bad
}

// gap_form picks the cheaper gap form for count gaps: exp-Golomb of order k at eg bits, or fixed
// width, the width of widest (the gaps ORed), at count * width bits. Ties keep exp-Golomb. It
// returns whether the fixed form wins and the 5-bit k or width.
@(private)
gap_form :: #force_inline proc "contextless" (count, eg: int, widest: u32, k: uint) -> (fixed: bool, kw: uint) {
	wd := length(widest)
	if count * int(wd) < eg { return true, wd }
	return false, k
}

// The bits of a set of count > 0 ids before its gaps, in the gap form: the form bit,
// gamma(count + 1), the gap form bit and 5 bits of k or w. A bound on a set's size starts here.
ids_head_bits :: #force_inline proc "contextless" (count: int) -> int {
	return 1 + gamma_bits(u32(count) + 1) + 6
}

// A set of at most 1/SPARSE_IDS as many ids as scratch has words is sorted in place, not
// scanned as a bitmap: a culled client's packet lists a few dozen ids of 2^b.
SPARSE_IDS :: 16

// ids_put for a small set: the same bits as the bitmap scan's gap form (a small set never takes
// form 1), from (mapped id << 32 | id) keys sorted in keys, which it clears.
@(private)
ids_put_sparse :: proc "contextless" (w: ^Writer, m: Id_Map, ids: []u32, keys: []u64, order: []u32) {
	count := len(ids)
	for id, i in ids { keys[i] = u64(id_map(m, id)) << 32 | u64(id) }
	sort_few(keys)
	space := 1 << m.bits
	mean := (space - count) / count
	k := length(u32(max(mean, 1))) - 1
	eg := 0
	widest: u32
	prev := -1
	for key in keys {
		v := int(key >> 32)
		g := u32(v - prev - 1)
		eg += egk_bits(g, k)
		widest |= g
		prev = v
	}
	fixed, kw := gap_form(count, eg, widest, k)
	put(w, 0, 1)
	gamma_put(w, u32(count) + 1)
	put(w, u32(fixed), 1)
	put(w, u32(kw), 5)
	prev = -1
	for key, i in keys {
		v := int(key >> 32)
		if fixed { put(w, u32(v - prev - 1), kw) } else { egk_put(w, u32(v - prev - 1), kw) }
		prev = v
		order[i] = u32(key)
		keys[i] = 0
	}
}

// Shell sort, gaps 1, 4, 13, 40, ...: for the few ids of a small set.
@(private)
sort_few :: #force_inline proc "contextless" (keys: []$T) {
	gap := 1
	for gap < len(keys) / 3 { gap = gap * 3 + 1 }
	for ; gap >= 1; gap /= 3 {
		for i in gap ..< len(keys) {
			key := keys[i]
			j := i
			for ; j >= gap && keys[j - gap] > key; j -= gap { keys[j] = keys[j - gap] }
			keys[j] = key
		}
	}
}

// ids_get reads a set into out (original ids, in wire order) and returns how many. It fails on a
// truncated set, more ids than out holds, or an id that maps back to max_n or above.
ids_get :: proc "contextless" (r: ^Reader, m: Id_Map, max_n: int, out: []u32) -> (n: int, ok: bool) {
	space := 1 << m.bits
	if get(r, 1) == 1 {
		for base := 0; base < space; base += 32 {
			nb := min(32, space - base)
			word := get(r, uint(nb))
			for word != 0 {
				v := u32(base) + u32(intrinsics.count_trailing_zeros(word))
				word &= word - 1
				id := id_unmap(m, v)
				if n >= len(out) || int(id) >= max_n { return n, false }
				out[n] = id
				n += 1
			}
		}
		return n, !r.bad
	}
	return ids_gaps_get(r, m, max_n, out)
}

// ids_get past the form bit, of a set in form 0.
@(require_results)
ids_gaps_get :: proc "contextless" (r: ^Reader, m: Id_Map, max_n: int, out: []u32) -> (n: int, ok: bool) {
	space := 1 << m.bits
	c := gamma_get(r)
	if r.bad || c == 0 { return 0, false }
	count := int(c - 1)
	if count > len(out) || count > space { return 0, false }
	if count == 0 { return 0, true }
	fixed := get(r, 1) == 1
	kw := uint(get(r, 5))
	prev := -1
	for i in 0 ..< count {
		v := prev + 1 + int(get(r, kw) if fixed else egk_get(r, kw))
		if r.bad || v >= space { return i, false }
		id := id_unmap(m, u32(v))
		if int(id) >= max_n { return i, false }
		out[i] = id
		prev = v
	}
	return count, true
}

// ids_count passes over what ids_put wrote for a map of map_bits bits and counts the ids alone. False
// for more than max_n of them.
@(require_results)
ids_count :: proc "contextless" (r: ^Reader, map_bits: uint, max_n: int) -> (n: int, ok: bool) {
	assert_contextless(map_bits < 32, "wire: bits: ids_count: a map of 32 bits or more")
	space := 1 << map_bits
	if get(r, 1) == 1 {
		for base := 0; base < space && !r.bad; base += 32 {
			n += int(intrinsics.count_ones(get(r, uint(min(32, space - base)))))
		}
		return n, !r.bad && n <= max_n
	}
	return ids_gaps_count(r, max_n)
}

// ids_count past the form bit, of a set in form 0.
@(require_results)
ids_gaps_count :: proc "contextless" (r: ^Reader, max_n: int) -> (n: int, ok: bool) {
	c := gamma_get(r)
	if r.bad || c == 0 || int(c - 1) > max_n { return 0, false }
	n = int(c - 1)
	if n == 0 { return 0, true }
	fixed := get(r, 1) == 1
	kw := uint(get(r, 5))
	if fixed {
		skip(r, n * int(kw))
	} else {
		for _ in 0 ..< n { egk_get(r, kw) }
	}
	return n, !r.bad
}

// Members picked out of a set that both sides hold, such as the rows of a snapshot's baseline: 1
// bit form, then (form 0) their ids as ids_put writes them, gaps_only, or (form 1) b bits how many
// are held, less one, and a flag for each of those, the lowest first (flags_put). Form 1 costs a
// few bits when all of them are picked, and never more than one each past that, however thin the
// held set lies in the id space.
//
// The count is what a reader that does not hold the set needs to pass over it, and it refuses a
// reader whose set is not the writer's.
//
// held and picked are bitsets, over ids or over any other order both sides agree on.

// Whether form 1 is likely the smaller for count > 0 members picked out of held, of ids of b bits.
// A gap between held members is held / 2^b as long as one between ids, so each saves the log of
// that, against form 1's count and the head of its flags. From a third picked on, a flag each is
// less than the gaps. A guess, so that a set is coded once: where the two are close it can take the
// longer, by a twentieth of the set at most (test_bits_held).
@(require_results)
held_smaller :: proc "contextless" (count, held: int, b: uint) -> bool {
	assert_contextless(count > 0 && count <= held && held <= 1 << b, "wire: bits: held_smaller: more picked than held, or held than ids")
	if count * 3 >= held { return true }
	// log2(held) in 1/65536, a straight line between powers of two.
	l := length(u32(held)) - 1
	log := int(l) << 16 + (held << 16 >> l) - 1 << 16
	return count * (int(b) << 16 - log) > int(b + 3) << 16
}

// held_put writes form 1, its form bit too, for picks: at least one member of held, in any order, no
// repeats, held no more than 2^b. It leaves picks ascending, the order held_get returns. scratch is
// as long as held, all clear on entry and on return.
held_put :: proc "contextless" (w: ^Writer, held: []u64, picks: []u32, b: uint, scratch: []u64) {
	assert_contextless(len(picks) > 0 && len(scratch) >= len(held), "wire: bits: held_put: none picked, or scratch too small")
	n: int
	if len(picks) * SPARSE_IDS <= len(held) {
		sort_few(picks)
		n = held_rank(held, picks, scratch)
	} else {
		n = held_squeeze(held, picks, scratch)
	}
	assert_contextless(n <= 1 << b, "wire: bits: held_put: more held than ids")
	put(w, 1, 1)
	put(w, u32(n - 1), b)
	flags_put(w, scratch, n)
}

// A flag for each held member, set in flags for the picked ones, and how many are held: for a few
// picks, ascending, by counting the held below each.
@(private)
held_rank :: proc "contextless" (held: []u64, picks: []u32, flags: []u64) -> (n: int) {
	wi, prev := 0, -1
	#no_bounds_check for id in picks {
		to := int(id >> 6)
		bit := u64(1) << (id & 63)
		assert_contextless(to < len(held) && held[to] & bit != 0, "wire: bits: held_put: a member picked that is not held")
		assert_contextless(int(id) > prev, "wire: bits: held_put: a member picked twice")
		prev = int(id)
		for ; wi < to; wi += 1 { n += int(intrinsics.count_ones(held[wi])) }
		at := n + int(intrinsics.count_ones(held[to] & (bit - 1)))
		flags[at >> 6] |= 1 << uint(at & 63)
	}
	#no_bounds_check for ; wi < len(held); wi += 1 { n += int(intrinsics.count_ones(held[wi])) }
	return
}

// held_rank for any number of picks, a word of the set at a time; it puts them in order.
@(private)
held_squeeze :: proc "contextless" (held: []u64, picks: []u32, flags: []u64) -> (n: int) {
	for id in picks { flags[id >> 6] |= 1 << (id & 63) }
	k := 0
	#no_bounds_check for h, i in held {
		p := flags[i]
		assert_contextless(p &~ h == 0, "wire: bits: held_put: a member picked that is not held")
		flags[i] = 0
		out, nh := squeeze(p, h)
		if nh == 0 { continue }
		for ; p != 0; p &= p - 1 {
			picks[k] = u32(i << 6) + u32(intrinsics.count_trailing_zeros(p))
			k += 1
		}
		// The flags of the words before fill at most the words before, so what is written here was
		// read already.
		at, off := n >> 6, uint(n & 63)
		flags[at] |= out << off
		if off + nh > 64 { flags[at + 1] |= out >> (64 - off) }
		n += int(nh)
	}
	assert_contextless(k == len(picks), "wire: bits: held_put: a member picked twice, or past the set")
	return
}

// held_get reads a set in form 1, past the form bit, into out, ascending, and returns how many. It
// fails on a truncated set, a count that is not held's, or none picked. flags is scratch as long as
// held, all clear on entry and on return.
@(require_results)
held_get :: proc "contextless" (r: ^Reader, held, flags: []u64, b: uint, out: []u32) -> (n: int, ok: bool) {
	assert_contextless(len(flags) >= len(held), "wire: bits: held_get: scratch too small")
	count := 0
	for h in held { count += int(intrinsics.count_ones(h)) }
	if int(get(r, b)) + 1 != count || r.bad || count > len(out) { return 0, false }
	most := flags_get(r, flags, count) or_return
	flip := ~u64(0) if most else 0
	at := 0
	#no_bounds_check for h, i in held {
		if h == 0 { continue }
		word, off := at >> 6, uint(at & 63)
		nh := uint(intrinsics.count_ones(h))
		f := flags[word] >> off
		if off + nh > 64 { f |= flags[word + 1] << (64 - off) }
		at += int(nh)
		for p := spread(f ~ flip, h); p != 0; p &= p - 1 {
			out[n] = u32(i << 6) + u32(intrinsics.count_trailing_zeros(p))
			n += 1
		}
	}
	for &word in flags[:(count + 63) / 64] { word = 0 }
	return n, n > 0
}

// held_count passes over what held_put wrote, past the form bit, and counts the members picked,
// with no set of its own. False for none, or more than max_n held.
@(require_results)
held_count :: proc "contextless" (r: ^Reader, b: uint, max_n: int) -> (n: int, ok: bool) {
	held := int(get(r, b)) + 1
	if r.bad || held > max_n { return 0, false }
	_, n = flags_count(r, held, 0) or_return
	return n, n > 0
}

// The bits of x at the set bits of mask, moved together from bit 0 up, and how many mask has. A run
// of set bits at a time: ids are handed out in order, so a word has few.
@(private)
squeeze :: #force_inline proc "contextless" (x, mask: u64) -> (out: u64, n: uint) {
	if mask == ~u64(0) { return x, 64 }
	for left := mask; left != 0; {
		from := uint(intrinsics.count_trailing_zeros(left))
		run := uint(intrinsics.count_trailing_zeros(~(left >> from))) // under 64: mask has a clear bit
		ones := u64(1) << run - 1
		out |= (x >> from & ones) << n
		n += run
		left &~= ones << from
	}
	return
}

// squeeze backwards: the low bits of x, moved to the set bits of mask.
@(private)
spread :: #force_inline proc "contextless" (x, mask: u64) -> (out: u64) {
	if mask == ~u64(0) { return x }
	n: uint
	for left := mask; left != 0; {
		from := uint(intrinsics.count_trailing_zeros(left))
		run := uint(intrinsics.count_trailing_zeros(~(left >> from)))
		ones := u64(1) << run - 1
		out |= (x >> n & ones) << from
		n += run
		left &~= ones << from
	}
	return
}

// Smallest-three quaternions: the largest of x, y, z, w (by magnitude) is left out, its sign made
// positive by negating the whole quaternion, and the other three, each in [-1/sqrt 2, 1/sqrt 2],
// go out in `bits` bits each, 3 to 23. index is the left-out component, 0 to 3 in x, y, z, w order.
QUAT_RANGE :: 0.70710678118654752

quat_pack :: proc "contextless" (q: [4]f32, bits: uint) -> (index: u32, c: [3]u32) {
	a := [4]f32{abs(q.x), abs(q.y), abs(q.z), abs(q.w)}
	index = 0
	for i in 1 ..< 4 { if a[i] > a[index] { index = u32(i) } }
	s: f32 = -1 if q[index] < 0 else 1
	steps := f32(u32(1) << bits - 1)
	j := 0
	for i in 0 ..< 4 {
		if u32(i) == index { continue }
		v := clamp(q[i] * s, -QUAT_RANGE, QUAT_RANGE)
		c[j] = u32((v + QUAT_RANGE) / (2 * QUAT_RANGE) * steps + 0.5)
		j += 1
	}
	return
}

// quat_unpack rebuilds a unit quaternion; ok is false when the three sent components square-sum past
// 1, which no part left out could make a length of 1. quat_pack never sends such a one from 3 bits
// up: it leaves out the largest, so the other three sum to 3/4 at most, 0.847 with 3 bits' rounding.
quat_unpack :: proc "contextless" (index: u32, c: [3]u32, bits: uint) -> (q: [4]f32, ok: bool) {
	steps := f32(u32(1) << bits - 1)
	sum: f32
	j := 0
	for i in 0 ..< 4 {
		if u32(i) == index { continue }
		v := f32(c[j]) / steps * (2 * QUAT_RANGE) - QUAT_RANGE
		q[i] = v
		sum += v * v
		j += 1
	}
	if index > 3 || sum > 1 { return {}, false }
	q[index] = intrinsics.sqrt(1 - sum)
	return q, true
}
