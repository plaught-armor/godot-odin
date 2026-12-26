package bits

import "base:intrinsics"
import "core:math"
import "core:math/rand"
import "core:slice"
import "core:testing"

@(test)
test_bits_round_trip :: proc(t: ^testing.T) {
	r := rand.create(1)
	g := rand.default_random_generator(&r)
	N :: 5000
	vals: [N]u32
	widths: [N]uint
	buf: [N * 5]u8
	w := writer(buf[:])
	for i in 0 ..< N {
		widths[i] = uint(rand.uint32(g) % 33)
		vals[i] = rand.uint32(g) & u32((u64(1) << widths[i]) - 1)
		switch i % 3 {
		case 0: put(&w, vals[i], widths[i])
		case 1: gamma_put(&w, vals[i] | 1)
		case 2: egk_put(&w, vals[i] >> 2, widths[i] % 8)
		}
	}
	n, ok := finish(&w)
	testing.expect(t, ok)
	rd := reader(buf[:n])
	for i in 0 ..< N {
		got: u32
		want := vals[i]
		switch i % 3 {
		case 0: got = get(&rd, widths[i])
		case 1: got, want = gamma_get(&rd), vals[i] | 1
		case 2: got, want = egk_get(&rd, widths[i] % 8), vals[i] >> 2
		}
		if got != want {
			testing.expectf(t, false, "value %d: got %d want %d", i, got, want)
			break
		}
	}
	testing.expect(t, !rd.bad)
	testing.expect(t, left(&rd) < 8)
	// running off the end sets bad and returns 0
	_ = get(&rd, 9)
	testing.expect(t, rd.bad)
}

@(test)
test_bits_writer_over :: proc(t: ^testing.T) {
	buf: [5]u8
	w := writer(buf[:])
	for _ in 0 ..< 3 { put(&w, 0xffff, 16) }
	n, ok := finish(&w)
	testing.expect(t, !ok)
	testing.expect_value(t, n, 6)
	testing.expect_value(t, buf[3], 0xff) // what fit was stored
}

@(test)
test_bits_zigzag :: proc(t: ^testing.T) {
	for d in ([?]i32{0, 1, -1, 2, -2, max(i32), min(i32)}) {
		testing.expect_value(t, unzigzag(zigzag(d)), d)
	}
	testing.expect_value(t, zigzag(-1), 1)
	testing.expect_value(t, zigzag(1), 2)
}

@(test)
test_bits_width_pick :: proc(t: ^testing.T) {
	hist: [33]u32
	hist[3] = 100 // 100 small values, 2 outliers at 20 bits
	hist[20] = 2
	k, m := width_pick(&hist, 20, 102)
	testing.expect_value(t, k, 3)
	testing.expect_value(t, m, 20)
	hist = {}
	hist[20] = 10 // all wide: the full-width form wins
	k, m = width_pick(&hist, 20, 10)
	testing.expect_value(t, k, -1)
	hist = {}
	hist[0] = 50 // all zero deltas: the plain form, 0 bits each
	k, m = width_pick(&hist, 20, 50)
	testing.expect_value(t, k, 0)
	testing.expect_value(t, m, 0)
	hist = {}
	hist[2] = 30 // uniform motion: plain at 3 bits, no flag bit
	hist[3] = 30
	k, m = width_pick(&hist, 20, 60)
	testing.expect_value(t, k, 3)
	testing.expect_value(t, m, 0)
	hist = {}
	hist[5] = 1 // one value: plain 7 + 5 = 12 bits beats full 20
	k, m = width_pick(&hist, 20, 1)
	testing.expect_value(t, k, 5)
	testing.expect_value(t, m, 0)
	hist = {}
	hist[7] = 1 // 7 + 7 = 14 ties 1 + 13: the full-width form wins the tie
	k, m = width_pick(&hist, 13, 1)
	testing.expect_value(t, k, -1)
	hist = {}
	hist[6] = 1 // 7 + 6 = 13 under 1 + 13: plain
	k, m = width_pick(&hist, 13, 1)
	testing.expect_value(t, k, 6)
	testing.expect_value(t, m, 0)
	hist = {}
	hist[0] = 9 // two widths at 0: 12 + 9 + 2 = 23; plain at 1: 7 + 10 = 17
	hist[1] = 1
	k, m = width_pick(&hist, 13, 10)
	testing.expect_value(t, k, 1)
	testing.expect_value(t, m, 0)
	hist = {}
	hist[12] = 3 // the widest bucket is full: plain never picked
	k, m = width_pick(&hist, 12, 3)
	testing.expect_value(t, k, -1)
	hist = {}
	hist[3] = 50 // two groups: 12 + 50 * 4 + 50 * 10 = 712, plain at 9 bits 907
	hist[9] = 50
	k, m = width_pick(&hist, 20, 100)
	testing.expect_value(t, k, 3)
	testing.expect_value(t, m, 9)
	hist = {}
	hist[0] = 3 // two widths at 0: 12 + 3 + 4 = 19 ties plain at 3: 7 + 12, and plain wins
	hist[3] = 1
	k, m = width_pick(&hist, 13, 4)
	testing.expect_value(t, k, 3)
	testing.expect_value(t, m, 0)
	hist = {}
	hist[2] = 90 // a delta longer than full: m stops at full
	hist[7] = 9
	hist[13] = 1
	k, m = width_pick(&hist, 12, 100)
	testing.expect_value(t, k, 2)
	testing.expect_value(t, m, 12)
	hist = {}
	hist[1] = 90 // m = 32, the most the header's 5 bits hold
	hist[32] = 1
	k, m = width_pick(&hist, 32, 91)
	testing.expect_value(t, k, 1)
	testing.expect_value(t, m, 32)
}

@(test)
test_bits_id_sets :: proc(t: ^testing.T) {
	r := rand.create(2)
	g := rand.default_random_generator(&r)
	maps := [?]Id_Map{{bits = 10, mul = 1, inv = 1}, {bits = 10, mul = 0x2f5, inv = id_inverse(0x2f5, 10), xor = 0x1a3}}
	scratch: [16]u64
	ids, order, got: [1024]u32
	buf: [512]u8
	for m in maps {
		for i in 0 ..< 1024 {
			testing.expect_value(t, id_unmap(m, id_map(m, u32(i))), u32(i))
		}
		for count in ([?]int{0, 1, 5, 100, 1000}) {
			MAX :: 1000
			perm: [MAX]u32
			for i in 0 ..< MAX { perm[i] = u32(i) }
			rand.shuffle(perm[:], g)
			copy(ids[:count], perm[:count])
			w := writer(buf[:])
			ids_put(&w, m, ids[:count], scratch[:], order[:])
			for s in scratch { testing.expect_value(t, s, 0) }
			n, ok := finish(&w)
			testing.expect(t, ok)
			if count == 0 { testing.expect(t, n <= 1) }
			if count == 1000 { testing.expect(t, n <= 130) } // the bitmap form
			rd := reader(buf[:n])
			c, ok2 := ids_get(&rd, m, MAX, got[:])
			testing.expect(t, ok2)
			testing.expect_value(t, c, count)
			for i in 0 ..< c { testing.expect_value(t, got[i], order[i]) }
			// truncated: fails, never reads past
			if n > 1 {
				rd = reader(buf[:n / 2])
				_, ok3 := ids_get(&rd, m, MAX, got[:])
				testing.expect(t, !ok3)
			}
			// an out tighter than the set fails
			if count > 1 {
				rd = reader(buf[:n])
				_, ok4 := ids_get(&rd, m, MAX, got[:count - 1])
				testing.expect(t, !ok4)
			}
		}
	}
	// an id that maps back past max_n is refused
	w := writer(buf[:])
	big := [1]u32{1023}
	ids_put(&w, maps[0], big[:], scratch[:], order[:])
	n, _ := finish(&w)
	rd := reader(buf[:n])
	_, ok := ids_get(&rd, maps[0], 1000, got[:])
	testing.expect(t, !ok)
}

@(test)
test_bits_quat :: proc(t: ^testing.T) {
	r := rand.create(3)
	g := rand.default_random_generator(&r)
	for _ in 0 ..< 10000 {
		q := [4]f32{rand.float32_range(-1, 1, g), rand.float32_range(-1, 1, g), rand.float32_range(-1, 1, g), rand.float32_range(-1, 1, g)}
		l := math.sqrt(q.x * q.x + q.y * q.y + q.z * q.z + q.w * q.w)
		if l < 0.01 { continue }
		q /= l
		i, c := quat_pack(q, 10)
		u, ok := quat_unpack(i, c, 10)
		testing.expect(t, ok)
		dot := abs(q.x * u.x + q.y * u.y + q.z * u.z + q.w * u.w)
		if dot < 0.9999 {
			testing.expectf(t, false, "quat %v came back %v (dot %v)", q, u, dot)
			break
		}
	}
	// three components past the unit sphere are refused
	big := u32(1 << 10 - 1)
	_, ok := quat_unpack(0, {big, big, big}, 10)
	testing.expect(t, !ok)
}

// At every width a quat tag takes, 3 to 23 bits: each unit quaternion comes back near itself, half
// turns between two axes and four equal parts included, and each component fits its bits.
@(test)
test_bits_quat_widths :: proc(t: ^testing.T) {
	r := rand.create(5)
	g := rand.default_random_generator(&r)
	h := f32(QUAT_RANGE)
	fixed := [?][4]f32{{1, 0, 0, 0}, {0, 0, 0, -1}, {0, h, 0, h}, {h, 0, 0, -h}, {-h, h, 0, 0}, {0, 0, h, h}, {0.5, 0.5, 0.5, 0.5}, {-0.5, 0.5, -0.5, 0.5}}
	for width in uint(3) ..= 23 {
		q_step := 2 * QUAT_RANGE / f64(u32(1) << width - 1)
		for i in 0 ..< 20000 {
			q: [4]f32
			if i < len(fixed) {
				q = fixed[i]
			} else {
				for &x in q { x = rand.float32_range(-1, 1, g) }
				l := math.sqrt(q.x * q.x + q.y * q.y + q.z * q.z + q.w * q.w)
				if l < 0.01 { continue }
				q /= l
			}
			index, c := quat_pack(q, width)
			u, ok := quat_unpack(index, c, width)
			// Each sent part is off by half a step at most, and the part left out, at least 0.5, by
			// under twice the three together.
			d, d2: f64
			for x, j in q { d += f64(x) * f64(u[j]) }
			s: f64 = -1 if d < 0 else 1
			for x, j in q { d2 += (f64(x) - s * f64(u[j])) * (f64(x) - s * f64(u[j])) }
			if !testing.expectf(t, ok && c[0] | c[1] | c[2] < 1 << width && math.sqrt(d2) <= 3.5 * q_step + 1e-6, "%d bits: %v packs to %d %v and comes back %v, %v", width, q, index, c, u, ok) { return }
		}
	}
}

// Whatever quat_unpack takes has length 1: every triple at 3 to 6 bits, random ones at 10 and 23.
@(test)
test_bits_quat_length :: proc(t: ^testing.T) {
	check :: proc(t: ^testing.T, c: [3]u32, width: uint, taken, refused: ^int) -> bool {
		steps := f64(u32(1) << width - 1)
		sum: f64
		for k in c {
			v := f64(k) / steps * (2 * QUAT_RANGE) - QUAT_RANGE
			sum += v * v
		}
		q, ok := quat_unpack(c[0] & 3, c, width)
		n2: f64
		for x in q { n2 += f64(x) * f64(x) }
		if ok { taken^ += 1 } else { refused^ += 1 }
		good := abs(n2 - 1) < 1e-6 && sum < 1 + 1e-6 if ok else sum > 1 - 1e-6
		return testing.expectf(t, good, "%d bits: %v, squares %v, taken %v with length squared %v", width, c, sum, ok, n2)
	}
	for width in uint(3) ..= 6 {
		taken, refused := 0, 0
		n := u32(1) << width
		for a in 0 ..< n { for b in 0 ..< n { for c in 0 ..< n { if !check(t, {a, b, c}, width, &taken, &refused) { return } } } }
		testing.expect(t, taken > 0 && refused > 0)
	}
	r := rand.create(6)
	g := rand.default_random_generator(&r)
	for width in ([2]uint{10, 23}) {
		taken, refused := 0, 0
		for _ in 0 ..< 200000 {
			c: [3]u32
			for &k in c { k = rand.uint32(g) & (1 << width - 1) }
			if !check(t, c, width, &taken, &refused) { return }
		}
		testing.expect(t, taken > 0 && refused > 0)
	}
}

// id_inverse is the inverse of an odd mul modulo 2^bits (Newton's iteration).
@(private = "file")
id_inverse :: proc(mul: u32, bits: uint) -> u32 {
	x := mul
	for _ in 0 ..< 5 { x *= 2 - mul * x } // wraps: modulo 2^32
	return x & ((1 << bits) - 1)
}

// append matches putting the same bits one value at a time, at every offset the writer can hold,
// on the fast path and near the end of the buffer, where it takes the slow one.
@(test)
test_bits_append :: proc(t: ^testing.T) {
	r := rand.create(3)
	g := rand.default_random_generator(&r)
	for round in 0 ..< 400 {
		// The bits to append, from their own writer.
		src_buf: [96 + 8]u8
		sw := writer(src_buf[:96])
		vals: [64]u32
		widths: [64]uint
		count := 1 + int(rand.uint32(g) % 24)
		for i in 0 ..< count {
			widths[i] = uint(1 + rand.uint32(g) % 32)
			vals[i] = rand.uint32(g) & u32((u64(1) << widths[i]) - 1)
			put(&sw, vals[i], widths[i])
		}
		n := written(&sw)
		finish(&sw)
		lead := uint(rand.uint32(g) % 40)
		lead_v := rand.uint32(g) & u32((u64(1) << (lead & 31)) - 1)
		// A tight buffer on odd rounds, so the slow path runs too.
		size := 128 if round % 2 == 0 else (int(lead) + n + 7) / 8 + 1
		a_buf, b_buf: [128]u8
		a, b := writer(a_buf[:size]), writer(b_buf[:size])
		put(&a, lead_v, lead & 31)
		put(&b, lead_v, lead & 31)
		if lead >= 32 {
			put(&a, 0x5a & u32((u64(1) << (lead - 31)) - 1), lead - 31)
			put(&b, 0x5a & u32((u64(1) << (lead - 31)) - 1), lead - 31)
		}
		for &x in a_buf[size:] { x = GUARD }
		append(&a, src_buf[:], n)
		for i in 0 ..< count { put(&b, vals[i], widths[i]) }
		testing.expectf(t, written(&a) == written(&b), "round %d: %d bits, want %d", round, written(&a), written(&b))
		put(&a, 0x3, 2)
		put(&b, 0x3, 2)
		an, _ := finish(&a)
		bn, _ := finish(&b)
		testing.expectf(t, an == bn && string(a_buf[:an]) == string(b_buf[:bn]), "round %d: bytes differ", round)
		testing.expectf(t, guard_holds(a_buf[size:]), "round %d: written past the buffer", round)
	}
}

// What a test fills the bytes past a buffer's end with, to see that nothing is written there.
@(private = "file")
GUARD :: 0xa5

@(private = "file")
guard_holds :: proc(past: []u8) -> bool {
	for x in past { if x != GUARD { return false } }
	return true
}

// put_wide writes what put does in two parts, for every width at every number of bits held, with
// room for its 8 byte store and in a buffer that ends right after the bits.
@(test)
test_bits_put_wide :: proc(t: ^testing.T) {
	r := rand.create(5)
	g := rand.default_random_generator(&r)
	for held in 0 ..< uint(32) {
		for n in 0 ..= uint(64) {
			for tight in ([2]bool{false, true}) {
				size := (int(held + n) + 7) / 8 if tight else 32
				a_buf, b_buf: [32]u8
				for &x in a_buf[size:] { x = GUARD }
				a, b := writer(a_buf[:size]), writer(b_buf[:size])
				lead := rand.uint32(g) & ((1 << held) - 1)
				v := rand.uint64(g) & (max(u64) if n == 64 else (1 << n) - 1)
				put(&a, lead, held)
				put(&b, lead, held)
				put_wide(&a, v, n)
				put(&b, u32(v), min(n, 32))
				if n > 32 { put(&b, u32(v >> 32), n - 32) }
				testing.expectf(t, written(&a) == written(&b), "%d bits after %d: %d written", n, held, written(&a))
				if !tight { // and what follows it lands in its place
					put(&a, 0x5, 3)
					put(&b, 0x5, 3)
				}
				an, a_ok := finish(&a)
				bn, b_ok := finish(&b)
				testing.expectf(t, a_ok && b_ok && an == bn && slice.equal(a_buf[:an], b_buf[:bn]), "%d bits after %d, tight %v: bytes differ", n, held, tight)
				testing.expectf(t, guard_holds(a_buf[size:]), "%d bits after %d, tight %v: written past the buffer", n, held, tight)
			}
		}
	}
}

// A gamma code that starts at the end, has no 1 bit, or whose 1 bit is past the end reads as 0 and
// marks the reader.
@(test)
test_bits_gamma_bad :: proc(t: ^testing.T) {
	zeros: [16]u8
	last := [16]u8{0 = 0x40} // its first 1 is bit 6
	Case :: struct { buf: []u8, pos, end: int, what: string }
	for c in ([?]Case{{zeros[:], 128, 128, "at the end"}, {zeros[:], 0, 128, "no 1 bit"}, {last[:], 0, 6, "1 bit past the end"}}) {
		rd := reader(c.buf)
		rd.pos, rd.end = c.pos, c.end
		got := gamma_get(&rd)
		testing.expectf(t, got == 0 && rd.bad && rd.pos == rd.end, "%s: %d, bad %v, at %d of %d", c.what, got, rd.bad, rd.pos, rd.end)
	}
	rd := reader(last[:]) // the same code whole: 6 zeros, the 1, 6 bits of zeros
	testing.expect_value(t, gamma_get(&rd), 64)
	testing.expect(t, !rd.bad)
}

@(test)
test_bits_move_down :: proc(t: ^testing.T) {
	r := rand.create(3)
	g := rand.default_random_generator(&r)
	for round in 0 ..< 200 {
		from := int(rand.uint32(g) % 2000) + 1
		n := int(rand.uint32(g) % 3000)
		buf: [1024]u8
		w := writer(buf[:])
		// The bits before from are junk; the message after them is known.
		for i := 0; i < from; i += 1 { put(&w, rand.uint32(g) & 1, 1) }
		vals := make([]u32, n)
		defer delete(vals)
		for i in 0 ..< n {
			vals[i] = rand.uint32(g) & 1
			put(&w, vals[i], 1)
		}
		_, ok := finish(&w)
		testing.expect(t, ok)
		move_down(buf[:], from, n)
		// The moved bits continue as a writer would.
		w = writer_at(buf[:], n)
		put(&w, 0x2d, 7)
		size, ok2 := finish(&w)
		testing.expect(t, ok2)
		testing.expect_value(t, size, (n + 7 + 7) / 8)
		rd := reader(buf[:size])
		for i in 0 ..< n {
			if get(&rd, 1) != vals[i] {
				testing.expectf(t, false, "round %d (from %d, n %d): bit %d differs", round, from, n, i)
				return
			}
		}
		testing.expect_value(t, get(&rd, 7), 0x2d)
		testing.expect(t, !rd.bad)
	}
}

// A small set of a large id space takes the sorted path (ids_put_sparse): the same bits as a
// gap form written from the ids sorted by mapped id, read back in that order.
@(test)
test_bits_id_sets_sparse :: proc(t: ^testing.T) {
	B :: 17
	MAX :: 1 << B
	r := rand.create(3)
	g := rand.default_random_generator(&r)
	m := Id_Map{bits = B, mul = 0x2f5, inv = id_inverse(0x2f5, B), xor = 0x1a3}
	scratch := make([]u64, MAX / 64)
	defer delete(scratch)
	ids, order, got, want: [128]u32
	buf, ref: [1024]u8
	for count in ([?]int{1, 2, 7, 64, 128}) {
		for i in 0 ..< count {
			again: for {
				id := u32(rand.uint32(g) % MAX)
				for j in 0 ..< i { if ids[j] == id { continue again } }
				ids[i] = id
				break
			}
		}
		w := writer(buf[:])
		ids_put(&w, m, ids[:count], scratch, order[:])
		for s in scratch { testing.expect_value(t, s, 0) }
		n, ok := finish(&w)
		testing.expect(t, ok)
		// The reference: sort by mapped id, then form 0, gamma(count + 1), the gap form bit, k or
		// the width, the gaps.
		copy(want[:count], ids[:count])
		// Insertion sort by mapped id.
		for i in 1 ..< count {
			id := want[i]
			j := i
			for ; j > 0 && id_map(m, want[j - 1]) > id_map(m, id); j -= 1 { want[j] = want[j - 1] }
			want[j] = id
		}
		k := length(u32(max((MAX - count) / count, 1))) - 1
		eg, wd := 0, uint(0)
		prev := -1
		for id in want[:count] {
			v := int(id_map(m, id))
			eg += egk_bits(u32(v - prev - 1), k)
			wd = max(wd, length(u32(v - prev - 1)))
			prev = v
		}
		fixed := count * int(wd) < eg
		rw := writer(ref[:])
		put(&rw, 0, 1)
		gamma_put(&rw, u32(count) + 1)
		put(&rw, u32(fixed), 1)
		put(&rw, u32(wd if fixed else k), 5)
		prev = -1
		for id in want[:count] {
			v := int(id_map(m, id))
			if fixed { put(&rw, u32(v - prev - 1), wd) } else { egk_put(&rw, u32(v - prev - 1), k) }
			prev = v
		}
		rn, rok := finish(&rw)
		testing.expect(t, rok)
		testing.expect_value(t, n, rn)
		testing.expect(t, slice.equal(buf[:n], ref[:rn]))
		testing.expect(t, slice.equal(order[:count], want[:count]))
		rd := reader(buf[:n])
		c, ok2 := ids_get(&rd, m, MAX, got[:])
		testing.expect(t, ok2)
		testing.expect_value(t, c, count)
		testing.expect(t, slice.equal(got[:c], order[:count]))
	}
}

// A dense set whose exp-Golomb gaps cost more than the bitmap while the fixed form loses too (one
// wide gap): every other id to 2998, then 4095, at k 0. The choice must weigh the form it would
// take, so the bitmap goes out.
@(test)
test_bits_id_sets_bitmap_over_eg :: proc(t: ^testing.T) {
	B :: 12
	MAX :: 1 << B
	m := Id_Map{bits = B, mul = 1, inv = 1}
	scratch := make([]u64, MAX / 64)
	defer delete(scratch)
	ids, order, got: [MAX]u32
	buf: [1024]u8
	n := 0
	for i in 0 ..< 1500 {
		ids[n] = u32(2 * i)
		n += 1
	}
	ids[n] = MAX - 1
	n += 1
	w := writer(buf[:])
	ids_put(&w, m, ids[:n], scratch, order[:])
	at := written(&w)
	size, ok := finish(&w)
	testing.expect(t, ok)
	testing.expect_value(t, at, 1 + MAX)
	rd := reader(buf[:size])
	k, ok2 := ids_get(&rd, m, MAX, got[:])
	testing.expect(t, ok2)
	testing.expect_value(t, k, n)
	testing.expect(t, slice.equal(got[:k], ids[:n]))
}

// A hostile fixed form: w 31 and count the whole space. Each 31-bit gap runs past the space at
// once, so the read fails cleanly in range.
@(test)
test_bits_id_sets_fixed_hostile :: proc(t: ^testing.T) {
	B :: 12
	MAX :: 1 << B
	m := Id_Map{bits = B, mul = 1, inv = 1}
	got: [MAX]u32
	buf: [64]u8
	for fill in ([2]u8{0x00, 0xff}) {
		for &b in buf { b = fill }
		w := writer(buf[:])
		put(&w, 0, 1)
		gamma_put(&w, u32(MAX) + 1)
		put(&w, 1, 1)
		put(&w, 31, 5)
		_, ok := finish(&w)
		testing.expect(t, ok)
		rd := reader(buf[:])
		k, ok2 := ids_get(&rd, m, MAX, got[:])
		testing.expect(t, !ok2)
		testing.expect(t, rd.pos <= rd.end + 64)
		for id in got[:k] { testing.expect(t, id < MAX) }
	}
}

// The fixed-width gap form: evenly spaced ids (every 10th) take w = 4 bits a gap, a run from 0
// takes 0, and a sparse set (the sorted path) of equal gaps takes it too; each set reads back,
// and every flipped bit reads back in range or fails.
@(test)
test_bits_id_sets_fixed :: proc(t: ^testing.T) {
	B :: 12
	MAX :: 1 << B
	m := Id_Map{bits = B, mul = 1, inv = 1}
	scratch := make([]u64, MAX / 64)
	defer delete(scratch)
	ids, order, got: [MAX]u32
	buf, bad: [1024]u8
	Case :: struct { first, step, count: int, width: uint }
	for c in ([?]Case{{0, 10, 409, 4}, {0, 1, 100, 0}, {0, 1000, 3, 10}}) {
		for i in 0 ..< c.count { ids[i] = u32(c.first + i * c.step) }
		w := writer(buf[:])
		ids_put(&w, m, ids[:c.count], scratch, order[:])
		at := written(&w)
		n, ok := finish(&w)
		testing.expect(t, ok)
		testing.expect_value(t, at, 1 + gamma_bits(u32(c.count) + 1) + 6 + c.count * int(c.width))
		rd := reader(buf[:n])
		testing.expect_value(t, get(&rd, 1), 0)
		testing.expect_value(t, gamma_get(&rd), u32(c.count) + 1)
		testing.expect_value(t, get(&rd, 1), 1)
		testing.expect_value(t, uint(get(&rd, 5)), c.width)
		rd = reader(buf[:n])
		k, ok2 := ids_get(&rd, m, MAX, got[:])
		testing.expect(t, ok2)
		testing.expect_value(t, k, c.count)
		testing.expect(t, slice.equal(got[:k], ids[:c.count]))
		testing.expect(t, slice.equal(order[:c.count], ids[:c.count]))
		for bit in 0 ..< at {
			copy(bad[:n], buf[:n])
			bad[bit >> 3] ~= 1 << uint(bit & 7)
			rb := reader(bad[:n])
			fk, _ := ids_get(&rb, m, MAX, got[:])
			testing.expect(t, fk <= MAX && rb.pos <= rb.end + 64)
			for id in got[:fk] { testing.expect(t, id < MAX) }
		}
	}
}

// Every id of the space (ids_put_all) gives the bits and the order the scan gives, for each id
// space from 1 id to 2^12, the bitmap form on the smallest.
@(test)
test_bits_id_sets_all :: proc(t: ^testing.T) {
	scratch := make([]u64, (1 << 12) / 64 + 1)
	defer delete(scratch)
	ids := make([]u32, 1 << 12)
	defer delete(ids)
	order, ref_order := make([]u32, 1 << 12), make([]u32, 1 << 12)
	defer delete(order)
	defer delete(ref_order)
	buf, ref: [1024]u8
	for b in uint(0) ..= 12 {
		space := 1 << b
		m := Id_Map{bits = b, mul = 0x2f5 & (1 << b - 1) | 1, xor = 0x1a3 & (1 << b - 1)}
		m.inv = id_inverse(m.mul, b)
		for i in 0 ..< space { ids[i] = u32(space - 1 - i) }
		w, rw := writer(buf[:]), writer(ref[:])
		ids_put(&w, m, ids[:space], scratch, order)
		ids_put_scan(&rw, m, ids[:space], scratch, ref_order)
		for s in scratch { testing.expect_value(t, s, 0) }
		n, ok := finish(&w)
		rn, rok := finish(&rw)
		testing.expect(t, ok && rok)
		testing.expectf(t, n == rn && slice.equal(buf[:n], ref[:rn]), "2^%d ids: %d bytes, the scan %d", b, n, rn)
		testing.expectf(t, slice.equal(order[:space], ref_order[:space]), "2^%d ids: order differs", b)
	}
}

// ids_head_bits is the whole size of a gap-form set whose gaps are all 0 (ids 0 .. count - 1
// under the identity map take the fixed form at width 0), so it is exact, not a bound.
@(test)
test_bits_ids_head :: proc(t: ^testing.T) {
	m := Id_Map{bits = 12, mul = 1, inv = 1}
	scratch := make([]u64, (1 << 12) / 64 + 1)
	defer delete(scratch)
	ids, order := make([]u32, 300), make([]u32, 300)
	defer delete(ids)
	defer delete(order)
	buf: [256]u8
	for count in 1 ..= 300 {
		for i in 0 ..< count { ids[i] = u32(i) }
		w := writer(buf[:])
		ids_put(&w, m, ids[:count], scratch, order)
		testing.expectf(t, written(&w) == ids_head_bits(count), "%d ids: %d bits, ids_head_bits %d", count, written(&w), ids_head_bits(count))
	}
}

// Each id set form forced by its set (empty, the sorted sparse path, the bitmap, Elias-gamma
// gaps, fixed-width gaps, every id), then every single bit flip, 3000 random double flips and
// every truncation of it: ids_get stays total, each id read is in the space, and a set it
// accepts has no repeats.
@(test)
test_bits_id_sets_flip_forms :: proc(t: ^testing.T) {
	B :: 12
	MAX :: 1 << B
	r := rand.create(0x51f)
	g := rand.default_random_generator(&r)
	m := Id_Map{bits = B, mul = 0x2f5, xor = 0x1a3}
	m.inv = id_inverse(m.mul, B)
	scratch := make([]u64, MAX / 64)
	defer delete(scratch)
	ids, order, got: [MAX]u32
	buf, bad: [1024]u8
	// form: 0 the gap form, 1 the bitmap; gap: the gap form's bit (EG 0, fixed 1), or -1 for none.
	Case :: struct { count, step, form, gap: int }
	for c in ([?]Case{{0, 0, 0, -1}, {3, 0, 0, -1}, {2048, 0, 1, -1}, {200, 0, 0, 0}, {409, 10, 0, 1}, {MAX, 1, 0, 1}}) {
		if c.step > 0 {
			// Evenly spaced on the wire: the map scatters them in id order.
			for i in 0 ..< c.count { ids[i] = id_unmap(m, u32(MAX - 1 - i * c.step)) }
		} else {
			// A random set: the first count of a shuffled space.
			for i in 0 ..< MAX { got[i] = u32(i) }
			rand.shuffle(got[:], g)
			copy(ids[:c.count], got[:c.count])
		}
		w := writer(buf[:])
		ids_put(&w, m, ids[:c.count], scratch, order[:])
		at := written(&w)
		n, ok := finish(&w)
		testing.expect(t, ok)
		rd := reader(buf[:n])
		testing.expectf(t, int(get(&rd, 1)) == c.form, "%d ids: form", c.count)
		if c.gap >= 0 {
			_ = gamma_get(&rd)
			testing.expectf(t, int(get(&rd, 1)) == c.gap, "%d ids: gap form", c.count)
		}
		rd = reader(buf[:n])
		k, ok2 := ids_get(&rd, m, MAX, got[:])
		testing.expect(t, ok2 && k == c.count && slice.equal(got[:k], order[:c.count]))
		check :: proc(t: ^testing.T, data: []u8, m: Id_Map, got: []u32) {
			rb := reader(data)
			fk, fok := ids_get(&rb, m, MAX, got)
			testing.expect(t, fk <= MAX && rb.pos <= rb.end + 64)
			seen: [MAX / 64]u64
			for id in got[:fk] {
				testing.expect(t, id < MAX)
				if !fok || id >= MAX { continue }
				testing.expect(t, seen[id >> 6] & (1 << (id & 63)) == 0)
				seen[id >> 6] |= 1 << (id & 63)
			}
		}
		for bit in 0 ..< at {
			copy(bad[:n], buf[:n])
			bad[bit >> 3] ~= 1 << uint(bit & 7)
			check(t, bad[:n], m, got[:])
		}
		for _ in 0 ..< 3000 {
			copy(bad[:n], buf[:n])
			for _ in 0 ..< 2 { bit := rand.int_max(at, g); bad[bit >> 3] ~= 1 << uint(bit & 7) }
			check(t, bad[:n], m, got[:])
		}
		for cut in 0 ..< n { check(t, buf[:cut], m, got[:]) }
	}
}

// The flags of a plane read back at every density around the words' edges, in the form a plain
// recount says is the smallest; every cut to fewer bytes is refused; the scratch is
// clear after each.
@(test)
test_bits_flags :: proc(t: ^testing.T) {
	MAX :: 300
	words, back: [(MAX + 63) / 64]u64
	flags: [MAX]bool
	buf: [MAX]u8
	forms: [3]int // all the same, raw, gaps
	state := rand.create(11)
	context.random_generator = rand.default_random_generator(&state)
	for n in ([?]int{1, 2, 5, 31, 32, 33, 63, 64, 65, 100, 127, 128, 129, 192, 299, MAX}) {
		for percent in ([?]int{0, 1, 3, 10, 25, 32, 40, 50, 60, 75, 90, 98, 100}) {
			for _ in 0 ..< 8 {
				ones := 0
				for &f, i in flags[:n] {
					f = rand.int_max(100) < percent
					ones += int(f)
					words[i / 64] |= u64(f) << uint(i % 64)
				}
				// The size by a walk over the flags.
				want := 2
				if ones != 0 && ones != n {
					rare := ones * 2 <= n
					count := ones if rare else n - ones
					k: uint
					for (n - count) / count >> (k + 1) != 0 { k += 1 }
					gaps := 1 + gamma_bits(u32(count)) + 5
					prev := -1
					for f, i in flags[:n] {
						if f != rare { continue }
						gaps += egk_bits(u32(i - prev - 1), k)
						prev = i
					}
					form := 2 if gaps < n && count * 3 < n else 1
					forms[form] += 1
					want = 2 + (gaps if form == 2 else n)
				} else {
					forms[0] += 1
				}
				w := writer(buf[:])
				flags_put(&w, words[:], n)
				testing.expect_value(t, written(&w), want)
				testing.expect_value(t, words, 0)
				_, ok := finish(&w)
				testing.expect(t, ok)
				rd := reader(buf[:])
				most, ok2 := flags_get(&rd, back[:], n)
				testing.expect(t, ok2)
				testing.expect_value(t, rd.pos, want)
				set := 0
				for f, i in flags[:n] {
					bit := back[i / 64] >> uint(i % 64) & 1 == 1
					set += int(bit)
					testing.expectf(t, f == (bit != most), "flag %d of %d, %d%%", i, n, percent)
				}
				if most { testing.expect(t, set * 2 < n) }
				back = 0
				for end in 0 ..< (want + 7) / 8 {
					rd = reader(buf[:end])
					_, ok2 = flags_get(&rd, back[:], n)
					testing.expectf(t, !ok2, "%d bytes of %d bits taken", end, want)
					testing.expect_value(t, back, 0)
				}
			}
		}
	}
	for n in forms { testing.expect(t, n > 100) }
}

// Gaps no writer makes: more of them than flags, one past the last flag, the longest an order
// takes. Each is refused with the scratch clear; the last flag itself is taken.
@(test)
test_bits_flags_hostile :: proc(t: ^testing.T) {
	N :: 70
	Case :: struct { count: u32, k: uint, gap: u32, ok: bool }
	for q in ([?]Case{
		{1, 0, N - 1, true},
		{1, 0, N, false},
		{1, 31, 1 << 31 - 1, false},
		{1, 31, 1 << 32 - 1, false},
		{2, 0, N - 1, false},
		{N, 0, 0, true},
		{N + 1, 0, 0, false},
		{1 << 31, 0, 0, false},
	}) {
		buf: [64]u8
		words: [2]u64
		w := writer(buf[:])
		put(&w, 0b110, 3)
		gamma_put(&w, q.count)
		put(&w, u32(q.k), 5)
		egk_put(&w, q.gap, q.k)
		for _ in 1 ..< min(q.count, N + 1) { egk_put(&w, 0, q.k) }
		_, fit := finish(&w)
		testing.expect(t, fit)
		rd := reader(buf[:])
		most, ok := flags_get(&rd, words[:], N)
		testing.expectf(t, ok == q.ok && !most, "%v", q)
		if !ok { testing.expect_value(t, words, 0) }
		if q.count == N { testing.expect_value(t, words, [2]u64{~u64(0), 1 << (N - 64) - 1}) }
	}
}

// put_fast writes what put writes, at every width from every offset, in a buffer of the smallest
// size room takes; a byte less and room refuses.
@(test)
test_bits_put_fast :: proc(t: ^testing.T) {
	r := u32(1)
	for start in uint(0) ..< 32 {
		a, b: [256]u8
		wa, wb := writer(a[:]), writer(b[:])
		put(&wa, 0, start)
		put(&wb, 0, start)
		bound := 0
		for n in uint(0) ..= 32 { bound += int(n) }
		least := (int(start) + bound) / 8 + 8
		wb.buf = b[:least - 1]
		testing.expect(t, !room(&wb, bound))
		wb.buf = b[:least]
		testing.expect(t, room(&wb, bound))
		for i in uint(0) ..= 32 {
			n := i * 7 % 33
			r = r * 1664525 + 1013904223
			v := u32(u64(r) & (1 << n - 1))
			put(&wa, v, n)
			put_fast(&wb, v, n)
			testing.expect_value(t, written(&wb), written(&wa))
		}
		na, _ := finish(&wa)
		nb, fit := finish(&wb)
		testing.expect(t, fit && na == nb)
		testing.expect_value(t, a, b)
	}
}

// ids_count and flags_count end where ids_get and flags_get do, with their counts, and refuse what
// they refuse for its form.
@(test)
test_bits_counts :: proc(t: ^testing.T) {
	state := rand.create(77)
	context.random_generator = rand.default_random_generator(&state)
	MAX :: 700
	buf: [2048]u8
	scratch: [1024 / 64]u64
	order, ids, got: [MAX]u32
	words: [(MAX + 63) / 64]u64
	for round in 0 ..< 4000 {
		max_n := 1 + rand.int_max(MAX)
		share := rand.float32() if round % 3 != 0 else rand.float32() * 0.03
		if round % 50 == 0 { share = f32(round / 50 % 2) }
		map_bits := length(u32(max_n - 1))
		m := Id_Map{bits = map_bits, mul = 1, inv = 1}
		n := 0
		for id in 0 ..< max_n {
			if rand.float32() >= share { continue }
			ids[n] = u32(id)
			n += 1
		}
		split := rand.int_max(max_n + 1)
		first, rest := 0, 0
		for id in ids[:n] {
			words[id >> 6] |= 1 << (id & 63)
			first += int(int(id) < split)
			rest += int(int(id) >= split)
		}
		w := writer(buf[:])
		ids_put(&w, m, ids[:n], scratch[:], order[:])
		flags_put(&w, words[:], max_n)
		put(&w, 5, 3)
		words = {}
		bytes, ok := finish(&w)
		testing.expect(t, ok)
		a, b := reader(buf[:bytes]), reader(buf[:bytes])
		_, ok = ids_get(&a, m, max_n, got[:])
		testing.expect(t, ok)
		ids_end := a.pos
		_, ok = flags_get(&a, words[:], max_n)
		testing.expect(t, ok)
		words = {}
		nb: int
		nb, ok = ids_count(&b, map_bits, max_n)
		if !testing.expect(t, ok && nb == n && b.pos == ids_end) { return }
		fb, rb: int
		fb, rb, ok = flags_count(&b, max_n, split)
		if !testing.expect(t, ok && fb == first && rb == rest && b.pos == a.pos) { return }
		testing.expect_value(t, get(&b, 3), 5)
		// Cut short or random, both stay inside the bytes and end.
		cut := reader(buf[:rand.int_max(bytes)])
		_, ok = ids_count(&cut, map_bits, max_n)
		if ok { _, _, ok = flags_count(&cut, max_n, split) }
		testing.expect(t, !ok || left(&cut) >= 0)
		for &x in buf[:64] { x = u8(rand.uint32()) }
		noise := reader(buf[:64])
		nb, ok = ids_count(&noise, map_bits, max_n)
		testing.expect(t, !ok || nb <= max_n)
		fb, rb, ok = flags_count(&noise, max_n, split)
		testing.expect(t, !ok || (fb >= 0 && fb <= split && rb >= 0 && rb <= max_n - split))
	}
}

// Writes picked out of held in form 1 and reads it back three ways: whole, cut short at every
// byte, and by a reader without the set. Returns the bits it took.
@(private = "file")
held_round :: proc(t: ^testing.T, held, picked: []u64, b: uint, max_n: int, loc := #caller_location) -> int {
	buf: [2048]u8
	flags: [16]u64
	out: [1024]u32
	list: [1024]u32
	count := 0
	for word, i in picked {
		for p := word; p != 0; p &= p - 1 {
			list[count] = u32(i * 64 + int(intrinsics.count_trailing_zeros(p)))
			count += 1
		}
	}
	want := list[:count]
	picks := slice.clone(want, context.temp_allocator)
	rand.shuffle(picks)
	w := writer(buf[:])
	held_put(&w, held, picks, b, flags[:])
	took := written(&w)
	put(&w, 5, 3)
	bytes, fit := finish(&w)
	testing.expect(t, fit, loc = loc)
	testing.expect(t, flags == {}, "held_put left scratch set", loc = loc)
	testing.expect(t, slice.equal(picks, want), "held_put left its picks out of order", loc = loc)
	r := reader(buf[:bytes])
	testing.expect_value(t, get(&r, 1), 1, loc = loc)
	c := r
	n, ok := held_get(&r, held, flags[:len(held)], b, out[:])
	testing.expect(t, ok && slice.equal(out[:n], want), loc = loc)
	testing.expect(t, flags == {}, "held_get left scratch set", loc = loc)
	nc, cok := held_count(&c, b, max_n)
	testing.expect(t, cok && nc == len(want) && c.pos == r.pos, loc = loc)
	testing.expect_value(t, get(&r, 3), 5, loc = loc)
	for cut in 0 ..< bytes - 1 {
		s := reader(buf[:cut])
		skip(&s, 1)
		k, kok := held_get(&s, held, flags[:len(held)], b, out[:])
		testing.expect(t, !kok || left(&s) >= 0, loc = loc)
		testing.expect(t, k <= len(out) && flags == {}, loc = loc)
	}
	return took
}

// Random picks out of random held sets, thin and full, up to the whole id space: form 1 gives them
// back in order, and held_smaller's pick is the shorter form or close to it.
@(test)
test_bits_held :: proc(t: ^testing.T) {
	state := rand.create(2612)
	context.random_generator = rand.default_random_generator(&state)
	WORDS :: 16
	scratch: [WORDS]u64
	order, ids: [WORDS * 64]u32
	buf: [4096]u8
	most_over := 0
	for round in 0 ..< 6000 {
		max_n := 1 + rand.int_max(WORDS * 64)
		if round % 7 == 0 { max_n = 1 << uint(rand.int_max(11)) }
		b := length(u32(max_n - 1))
		full := round % 5 == 0
		holds := rand.float32()
		if round % 3 == 0 { holds *= 0.1 }
		share := rand.float32()
		if round % 2 == 0 { share *= 0.2 }
		if round % 11 == 0 { share = 1 }
		held, picked: [WORDS]u64
		nh, n := 0, 0
		for id in 0 ..< max_n {
			if !full && rand.float32() >= holds { continue }
			held[id >> 6] |= 1 << uint(id & 63)
			nh += 1
			if rand.float32() >= share { continue }
			picked[id >> 6] |= 1 << uint(id & 63)
			ids[n] = u32(id)
			n += 1
		}
		if n == 0 { continue }
		words := (max_n + 63) / 64
		kept := picked
		took := held_round(t, held[:words], picked[:words], b, max_n)
		// Never more than a flag each past the head.
		testing.expect(t, took <= 1 + int(b) + 2 + nh)
		if kept == held { testing.expect_value(t, took, 1 + int(b) + 2) }
		m := Id_Map{bits = b, mul = 0x9e3779b1 & (1 << b - 1) | 1, xor = 0}
		m.inv = m.mul
		for _ in 0 ..< 5 { m.inv *= 2 - m.mul * m.inv } // wraps: modulo 2^32
		w := writer(buf[:])
		ids_put(&w, m, ids[:n], scratch[:], order[:], true)
		gaps := written(&w)
		_, fit := finish(&w)
		testing.expect(t, fit && buf[0] & 1 == 0, "gaps_only wrote form 1")
		chosen := took if held_smaller(n, nh, b) else gaps
		most_over = max(most_over, chosen - min(took, gaps))
	}
	// The worst of 400,000 such sets lost 52 bits of 1,074, with a third of 1,009 picked.
	testing.expectf(t, most_over <= 60, "held_smaller chose a form %d bits over the other", most_over)
}

// The two ways to the flags of held_put, by a rank for each pick and by a pass over every word, give
// the same flags, count and order, for thin and full sets and from one pick to all.
@(test)
test_bits_held_rank :: proc(t: ^testing.T) {
	state := rand.create(2613)
	context.random_generator = rand.default_random_generator(&state)
	WORDS :: 100
	for round in 0 ..< 2000 {
		words := 1 + rand.int_max(WORDS)
		holds := rand.float32() * (0.02 if round % 2 == 0 else 1.1)
		share := rand.float32() * (0.05 if round % 3 == 0 else 1.1)
		held, fa, fb: [WORDS]u64
		a, b: [WORDS * 64]u32
		n := 0
		for id in 0 ..< u32(words * 64) {
			if rand.float32() >= holds { continue }
			held[id >> 6] |= 1 << (id & 63)
			if rand.float32() >= share { continue }
			a[n] = id
			n += 1
		}
		rand.shuffle(a[:n])
		b = a
		sort_few(a[:n])
		na := held_rank(held[:words], a[:n], fa[:words])
		nb := held_squeeze(held[:words], b[:n], fb[:words])
		testing.expect_value(t, na, nb)
		testing.expect(t, fa == fb && slice.equal(a[:n], b[:n]))
		testing.expect(t, slice.is_sorted(a[:n]))
	}
}

// What no writer makes: none picked, a held count that is not the reader's, more held than there
// can be, and noise.
@(test)
test_bits_held_refused :: proc(t: ^testing.T) {
	held := [2]u64{0xf0f0, 1}
	flags: [2]u64
	out: [128]u32
	buf: [64]u8
	put_head :: proc(buf: []u8, count, all: u32) -> int {
		w := writer(buf)
		put(&w, count, 7)
		put(&w, 1, 1)
		put(&w, all, 1)
		n, _ := finish(&w)
		return n
	}
	for c in ([?]struct { count, all: u32, ok: bool }{{8, 1, true}, {8, 0, false}, {7, 1, false}, {9, 1, false}, {127, 1, false}}) {
		n := put_head(buf[:], c.count, c.all)
		r := reader(buf[:n])
		got, ok := held_get(&r, held[:], flags[:], 7, out[:])
		testing.expect_value(t, ok, c.ok)
		testing.expect(t, !ok || got == 9)
		r = reader(buf[:n])
		_, ok = held_count(&r, 7, 100)
		testing.expect_value(t, ok, c.all == 1 && c.count < 100)
	}
	// Too many for out.
	r := reader(buf[:put_head(buf[:], 8, 1)])
	_, ok := held_get(&r, held[:], flags[:], 7, out[:8])
	testing.expect(t, !ok)
	state := rand.create(9)
	context.random_generator = rand.default_random_generator(&state)
	for _ in 0 ..< 20000 {
		for &x in buf { x = u8(rand.uint32()) }
		w := writer(buf[:])
		put(&w, 8, 7)
		n := 1 + rand.int_max(len(buf))
		r = reader(buf[:n])
		got: int
		got, ok = held_get(&r, held[:], flags[:], 7, out[:])
		testing.expect(t, flags == {} && (!ok || (got >= 1 && got <= 9)))
		for id in out[:got] { testing.expect(t, held[id >> 6] >> (id & 63) & 1 == 1) }
		r = reader(buf[:n])
		got, ok = held_count(&r, 7, 100)
		testing.expect(t, !ok || (got >= 1 && got <= 100))
	}
}
