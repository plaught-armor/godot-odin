package codec

import "core:testing"
import "../bits"

// lane_get against its form before the reader moved into a local (D2): the same values, ok,
// bad and pos for a packet cut at every bit offset of the lane. The lane starts after a prefix
// of 0 to 7 bits, and each cut is a whole byte, which together put the end at every bit offset.

@(private = "file")
lane_get_ref :: proc "contextless" (r: ^bits.Reader, blk: []$T, s_ids, c_ids: []u32, $BITS: uint, $STEPS: u64, $OFF, $XOR: u32, $CODE: Lane_Code) -> bool {
	ok := true
	for id in s_ids {
		v, good := abs_dec(bits.get(r, BITS), STEPS, OFF)
		ok &= good
		blk[id] = T(v)
	}
	when CODE == .Raw {
		ok &= raw_get(r, blk, c_ids, BITS, STEPS, OFF)
	} else {
		if len(c_ids) == 0 { return ok }
		if bits.get(r, 1) == 1 {
			for id in c_ids {
				v, good := abs_dec(bits.get(r, BITS), STEPS, OFF)
				ok &= good
				blk[id] = T(v)
			}
			return ok
		}
		plain := bits.get(r, 1) == 1
		k := uint(bits.get(r, 5))
		if k >= BITS { return false }
		m := k
		if !plain {
			m = uint(bits.get(r, 5)) + 1
			if m <= k || m > BITS { return false }
		}
		km := u32(u64(1) << k - 1)
		if plain {
			for id in c_ids {
				v, good := lane_unzz(u32(blk[id]), bits.get(r, k) ~ (XOR & km), STEPS, CODE)
				ok &= good
				blk[id] = T(v)
			}
			return ok
		}
		flags: u64
		for id, i in c_ids {
			if i % 64 == 0 {
				// Up to 32 flags a read, as lane_vals: a cut read gives 0 for all of them.
				n := min(len(c_ids) - i, 64)
				flags = u64(bits.get(r, uint(min(n, 32))))
				if n > 32 { flags |= u64(bits.get(r, uint(n - 32))) << 32 }
			}
			v: u32
			good: bool
			if flags >> uint(i % 64) & 1 == 0 {
				v, good = lane_unzz(u32(blk[id]), bits.get(r, k) ~ (XOR & km), STEPS, CODE)
			} else if m < BITS {
				v, good = lane_unzz(u32(blk[id]), bits.get(r, m) ~ (XOR & (u32(1) << m - 1)), STEPS, CODE)
			} else {
				v, good = abs_dec(bits.get(r, BITS), STEPS, OFF)
			}
			ok &= good
			blk[id] = T(v)
		}
	}
	return ok
}

@(private = "file")
trunc_case :: proc(t: ^testing.T, cur, base: []u32, n_s: int, $STEPS: u64, $BITS: uint, $CODE: Lane_Code) -> bool {
	n := len(cur)
	ids := make([]u32, n, context.temp_allocator)
	for i in 0 ..< n { ids[i] = u32(i) }
	for pre in uint(0) ..< 8 {
		buf: [512]u8
		w := bits.writer(buf[:])
		bits.put(&w, 0x5a & (u32(1) << pre - 1), pre) // put needs the bits above pre zero
		lane_put(&w, cur, base, ids[:n_s], ids[n_s:], BITS, STEPS, 0, 0x15, CODE)
		if !trunc_cuts(t, &w, buf[:], base, ids, n_s, pre, STEPS, BITS, CODE) { return false }
	}
	return true
}

// trunc_cuts reads the lane in w back from every cut of buf, the prefix of pre bits skipped, with
// lane_get and lane_get_ref, and wants the same values, ok, bad and pos from both.
@(private = "file")
trunc_cuts :: proc(t: ^testing.T, w: ^bits.Writer, buf: []u8, base, ids: []u32, n_s: int, pre: uint, $STEPS: u64, $BITS: uint, $CODE: Lane_Code) -> bool {
	n := len(base)
	nb, wok := bits.finish(w)
	if !testing.expect(t, wok) { return false }
	for cut in 0 ..= nb {
		a := make([]u32, n, context.temp_allocator)
		b := make([]u32, n, context.temp_allocator)
		copy(a, base)
		copy(b, base)
		ra := bits.reader(buf[:cut])
		rb := bits.reader(buf[:cut])
		_ = bits.get(&ra, pre)
		_ = bits.get(&rb, pre)
		oka := lane_get(&ra, a, ids[:n_s], ids[n_s:], BITS, STEPS, 0, 0x15, CODE)
		okb := lane_get_ref(&rb, b, ids[:n_s], ids[n_s:], BITS, STEPS, 0, 0x15, CODE)
		same := oka == okb && ra.bad == rb.bad && ra.pos == rb.pos
		for i in 0 ..< n { same &= a[i] == b[i] }
		if !same {
			testing.expectf(t, false, "%v pre %d cut %d: ok %v/%v bad %v/%v pos %d/%d", CODE, pre, cut, oka, okb, ra.bad, rb.bad, ra.pos, rb.pos)
			return false
		}
		if cut == nb && !testing.expect(t, oka && !ra.bad) { return false }
	}
	return true
}

@(test)
lane_get_truncation :: proc(t: ^testing.T) {
	// 96 values: a list bound short by under 64 bits stays inside the slack, so only a longer
	// list shows a wrong bound.
	trunc_all(t, 24)
	trunc_all(t, 96)
	// No encoder writes this mixed list: k = BITS - 1 and every id at m = BITS, n * (1 + BITS) bits,
	// past n * BITS by more than the 64 bits of slack. A hostile packet can, and the bound must
	// still hold.
	n :: 96
	base, ids: [n]u32
	for i in 0 ..< n { ids[i] = u32(i); base[i] = u32(i * 977) }
	for pre in uint(0) ..< 8 {
		buf: [512]u8
		w := bits.writer(buf[:])
		bits.put(&w, 0x5a & (u32(1) << pre - 1), pre)
		bits.put(&w, 0, 1) // not all absolute
		bits.put(&w, 0, 1) // two widths
		bits.put(&w, 19, 5) // k
		bits.put(&w, 19, 5) // m - 1: 20 bits, absolute
		for i in 0 ..< n {
			if i % 64 == 0 { bits.put_wide(&w, ~u64(0) >> uint(64 - min(n - i, 64)), uint(min(n - i, 64))) }
			bits.put(&w, u32(i * 8191 % 819201), 20)
		}
		testing.expect(t, trunc_cuts(t, &w, buf[:], base[:], ids[:], 0, pre, 819201, 20, .Delta))
	}
}

@(private = "file")
trunc_all :: proc(t: ^testing.T, $N: int) {
	n :: N
	cur, base: [n]u32
	// Delta: plain, two widths (one absolute, then a third long deltas), all absolute; with and without spawns first.
	for i in 0 ..< n { base[i] = u32(400000 + 37 * i); cur[i] = base[i] + u32(i % 4) }
	testing.expect(t, trunc_case(t, cur[:], base[:], 0, 819201, 20, .Delta))
	testing.expect(t, trunc_case(t, cur[:], base[:], 5, 819201, 20, .Delta))
	cur[9] = 800000
	testing.expect(t, trunc_case(t, cur[:], base[:], 3, 819201, 20, .Delta))
	for i in 0 ..< n { cur[i] = base[i] + u32(i % 4 if i % 3 != 0 else 900 + i) }
	testing.expect(t, trunc_case(t, cur[:], base[:], 3, 819201, 20, .Delta))
	for i in 0 ..< n { cur[i] = u32(i * 34000 % 819201) }
	testing.expect(t, trunc_case(t, cur[:], base[:], 0, 819201, 20, .Delta))
	// Wrap, and spawns only.
	for i in 0 ..< n { base[i] = 4094; cur[i] = u32(i % 3) }
	testing.expect(t, trunc_case(t, cur[:], base[:], 2, 4096, 12, .Wrap))
	testing.expect(t, trunc_case(t, cur[:], base[:], n, 4096, 12, .Wrap))
	// Raw: the flipped-bit list, and absolute.
	for i in 0 ..< n { base[i] = u32(i * 977) & 0xfff; cur[i] = base[i] ~ (u32(1) << uint(i % 12)) }
	testing.expect(t, trunc_case(t, cur[:], base[:], 4, 4096, 12, .Raw))
	for i in 0 ..< n { cur[i] = u32(i * 2731 + 1234) & 0xfff }
	testing.expect(t, trunc_case(t, cur[:], base[:], 0, 4096, 12, .Raw))
	for i in 0 ..< n { base[i] = u32(i & 1); cur[i] = 1 - base[i] }
	testing.expect(t, trunc_case(t, cur[:], base[:], 0, 2, 1, .Raw))
}

// fits at its edge: a list whose bound ends exactly 64 bits before the end of the packet takes
// the unchecked loop, one bit later the checked one, and both read the values back.
@(test)
lane_get_fits_edge :: proc(t: ^testing.T) {
	n :: 24
	cur, base, got: [n]u32
	ids: [n]u32
	for i in 0 ..< n { ids[i] = u32(i); cur[i] = u32(i * 34000) }
	bound :: n * 20
	for pre in 8 ..= 9 {
		buf: [69]u8 // 552 bits: pre 8 + 480 + 64 fills it exactly
		w := bits.writer(buf[:])
		bits.put(&w, 0, uint(pre))
		lane_put(&w, cur[:], base[:], ids[:], nil, 20, 819201, 0, 0x15, .Delta)
		_, wok := bits.finish(&w)
		testing.expect(t, wok)
		r := bits.reader(buf[:])
		_ = bits.get(&r, uint(pre))
		testing.expect_value(t, bits.fits(&r, bound), pre == 8)
		got = {}
		testing.expect(t, lane_get(&r, got[:], ids[:], nil, 20, 819201, 0, 0x15, .Delta))
		testing.expect(t, !r.bad)
		testing.expect_value(t, r.pos, pre + bound)
		testing.expect_value(t, got, cur)
	}
}

// lane_put in a buffer of every length up to past the lane's size, with bytes after it that must
// stay as they were: a lane that does not fit is refused by finish, one that does is the same bits.
@(test)
lane_put_room :: proc(t: ^testing.T) {
	N :: 150
	LEN :: 600
	base, cur, ids: [N]u32
	for i in 0 ..< N { ids[i] = u32(i); base[i] = 400000 + u32(i * 977) }
	for far in ([?]u32{900, 300000}) { // long deltas, then absolute values
		for i in 0 ..< N { cur[i] = base[i] + (u32(i % 4) if i % 3 != 0 else far + u32(i)) }
		want: [LEN]u8
		w := bits.writer(want[:])
		lane_put(&w, cur[:], base[:], nil, ids[:], 20, 819201, 0, 0x15, .Delta)
		testing.expect(t, want[0] & 3 == 0) // two widths
		size, ok := bits.finish(&w)
		if !testing.expect(t, ok && size + 16 < LEN) { return }
		for n in 0 ..= size + 12 {
			buf: [LEN]u8
			for &b in buf[n:] { b = 0xaa }
			w = bits.writer(buf[:n])
			lane_put(&w, cur[:], base[:], nil, ids[:], 20, 819201, 0, 0x15, .Delta)
			got, fit := bits.finish(&w)
			for b in buf[n:] { if !testing.expectf(t, b == 0xaa, "%d bytes: wrote past them", n) { return } }
			testing.expectf(t, !fit || got == size, "%d bytes: %d written, want %d", n, got, size)
			testing.expectf(t, fit == (n >= size), "%d bytes of %d: fit %v", n, size, fit)
			if fit { testing.expect(t, string(buf[:size]) == string(want[:size])) }
		}
	}
}
