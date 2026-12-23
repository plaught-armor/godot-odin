package codec

import "base:runtime"
import "core:math/rand"
import "core:testing"
import "../bits"

// Extrapolated lanes against a plain reading of their definition: lane_pred by hand and against
// wide integers, the sweeps against the per-value procs, and whole lanes through a reference
// decoder that takes every value alone.

// lane_pred in 128-bit integers, with nothing done early.
@(private = "file")
pred_ref :: proc "contextless" (base, prev: u32, ratio: i64, STEPS: u64, CODE: Lane_Code) -> u32 {
	n := i128(STEPS)
	d := i128(base) - i128(prev)
	if CODE == .Wrap { // the short way round, exactly half a turn going down
		d = d %% n
		if d > (n - 1) / 2 { d -= n }
	}
	x := d * i128(ratio) + 0x8000
	p := i128(base) + (x - x %% 0x10000) / 0x10000
	return u32(p %% n if CODE == .Wrap else clamp(p, 0, n - 1))
}

@(test)
lane_pred_values :: proc(t: ^testing.T) {
	ONE :: i64(1) << 16
	testing.expect_value(t, lane_pred(100, 90, ONE, 1000, .Delta), 110)
	testing.expect_value(t, lane_pred(100, 90, 3 * ONE, 1000, .Delta), 130)
	testing.expect_value(t, lane_pred(100, 107, ONE / 2, 1000, .Delta), 97) // 96.5 rounds up
	testing.expect_value(t, lane_pred(100, 93, ONE / 2, 1000, .Delta), 104) // 103.5
	testing.expect_value(t, lane_pred(100, 100, 63 * ONE, 1000, .Delta), 100)
	testing.expect_value(t, lane_pred(990, 970, ONE, 1000, .Delta), 999) // clamped
	testing.expect_value(t, lane_pred(10, 30, ONE, 1000, .Delta), 0)
	testing.expect_value(t, lane_pred(990, 970, ONE, 1000, .Wrap), 10) // once round
	testing.expect_value(t, lane_pred(10, 30, ONE, 1000, .Wrap), 990)
	testing.expect_value(t, lane_pred(5, 995, ONE, 1000, .Wrap), 15) // the step itself crosses 0
	testing.expect_value(t, lane_pred(995, 5, 2 * ONE, 1000, .Wrap), 975)
	testing.expect_value(t, lane_pred(400, 0, 63 * ONE, 1000, .Wrap), 600) // 25600: many turns
	testing.expect_value(t, lane_pred(0, 400, 63 * ONE, 1000, .Wrap), 800)
	testing.expect_value(t, lane_pred(500, 0, ONE, 1000, .Wrap), 0) // half a turn goes down
	testing.expect_value(t, lane_ratio(3, 1), 3 * ONE)
	testing.expect_value(t, lane_ratio(1, 2), ONE / 2)
	testing.expect_value(t, lane_ratio(2, 3), 43691)
	testing.expect_value(t, lane_ratio(5, 0), 0)
}

// Per STEPS: lane_pred, lane_unzz and, where they apply, both sweeps, on the ends of the range,
// its middle and random values, at every whole ratio and some between.
@(private = "file")
pred_math :: proc(t: ^testing.T, $T: typeid, $STEPS: u64, $BITS: uint, $CODE: Lane_Code) {
	N :: 256
	g := rand.create(STEPS)
	gen := rand.default_random_generator(&g)
	base, prev, cur: [N]T
	edges := [?]u64{0, 1, STEPS / 2 - 1, STEPS / 2, STEPS / 2 + 1, STEPS - 2, STEPS - 1}
	for i in 0 ..< N {
		if i < len(edges) * len(edges) {
			base[i] = T(edges[i % len(edges)] % STEPS)
			prev[i] = T(edges[i / len(edges)] % STEPS)
		} else {
			base[i] = T(rand.uint64(gen) % STEPS)
			prev[i] = T(rand.uint64(gen) % STEPS)
		}
		cur[i] = T(rand.uint64(gen) % STEPS)
	}
	bad := 0
	for whole in i64(0) ..< 64 {
		for part in ([?]i64{0, 1, 0x5555, 0x8000, 0xffff}) {
			ratio := whole << 16 | part
			if ratio > 63 << 16 { continue }
			for i in 0 ..< N {
				if lane_pred(u32(base[i]), u32(prev[i]), ratio, STEPS, CODE) != pred_ref(u32(base[i]), u32(prev[i]), ratio, STEPS, CODE) { bad += 1 }
			}
		}
		when STEPS <= SWEEP_STEPS {
			dst: [N]T
			lane_sweep_pred(&dst[0], base[:], prev[:], i32(whole), STEPS, CODE)
			for i in 0 ..< N {
				if u32(dst[i]) != pred_ref(u32(base[i]), u32(prev[i]), whole << 16, STEPS, CODE) { bad += 1 }
			}
		}
	}
	testing.expectf(t, bad == 0, "%v %d steps: %d extrapolated values wrong", CODE, STEPS, bad)
	bad = 0
	when STEPS <= SWEEP_STEPS {
		zs: [N]u32
		for from in ([?][]T{cur[:], prev[:]}) {
			lane_sweep_zz(&zs[0], from, base[:], STEPS, CODE)
			for z, i in zs {
				if z != lane_zz(u32(from[i]), u32(base[i]), STEPS, CODE) { bad += 1 }
			}
		}
	}
	// lane_unzz at the widest k a lane has, against a modulo.
	top := u32(u64(1) << (BITS - 1) - 1)
	for b in base {
		for z in ([?]u32{0, 1, 2, top / 2, top - 1, top}) {
			v, ok := lane_unzz(u32(b), z, STEPS, CODE)
			want := i128(b) + i128(bits.unzigzag(z))
			when CODE == .Wrap {
				if !ok || i128(v) != want %% i128(STEPS) { bad += 1 }
			} else {
				if ok != (want >= 0 && want < i128(STEPS)) || ok && i128(v) != want { bad += 1 }
			}
		}
	}
	testing.expectf(t, bad == 0, "%v %d steps: %d differences wrong", CODE, STEPS, bad)
}

@(test)
lane_pred_math :: proc(t: ^testing.T) {
	pred_math(t, u32, 819201, 20, .Delta)
	pred_math(t, u16, 1000, 10, .Delta)
	pred_math(t, u8, 5, 3, .Delta)
	pred_math(t, u32, SWEEP_STEPS, 25, .Delta)
	pred_math(t, u32, SWEEP_STEPS + 1, 26, .Delta)
	pred_math(t, u32, 1 << 30, 30, .Delta)
	pred_math(t, u16, 4096, 12, .Wrap)
	pred_math(t, u16, 3001, 12, .Wrap)
	pred_math(t, u8, 256, 8, .Wrap)
	pred_math(t, u32, SWEEP_STEPS, 25, .Wrap)
	pred_math(t, u32, SWEEP_STEPS - 1, 25, .Wrap)
	pred_math(t, u32, SWEEP_STEPS + 1, 26, .Wrap)
	pred_math(t, u32, 1 << 30, 30, .Wrap)
}

// How the values of a lane go on from the extrapolated ones.
@(private = "file")
Motion :: enum {
	Exact, // as extrapolated
	Near, // a step or two off
	Jumps, // Near, but one id in 29 anywhere
	Random, // anywhere
	Still, // at the baseline
}

@(private = "file")
Pred_Case :: struct {
	n, step: int, // slots, and every step-th one is in the lane
	listed:  bool, // the earlier rows in a list, one id in 11 without; else each at its own slot
	ratio:   i64,
	motion:  Motion,
}

@(private = "file")
Lane_Head :: struct {
	abs, pred, plain: bool,
	k, m:             uint, // m is 0 for plain
}

// A lane read value by value, as the format comment has it.
@(private = "file")
pred_get_ref :: proc(r: ^bits.Reader, blk: []$T, s_ids, c_ids: []u32, prev: []T, rows: []i32, ratio: i64, STEPS: u64, BITS: uint, XOR: u32, $CODE: Lane_Code, $S: u64) -> (h: Lane_Head, ok: bool) {
	ok = true
	for id in s_ids {
		v := bits.get(r, BITS)
		ok &= u64(v) < STEPS
		blk[id] = T(v if u64(v) < STEPS else 0)
	}
	if len(c_ids) == 0 { return }
	h.abs = bits.get(r, 1) == 1
	if !h.abs {
		if ratio != 0 { h.pred = bits.get(r, 1) == 1 }
		h.plain = bits.get(r, 1) == 1
		h.k = uint(bits.get(r, 5))
		if h.k >= BITS { return h, false }
		if !h.plain {
			h.m = uint(bits.get(r, 5)) + 1
			if h.m <= h.k || h.m > BITS { return h, false }
		}
	}
	flags: u64
	for id, i in c_ids {
		if !h.abs && !h.plain && i % 64 == 0 {
			// Up to 32 flags a read, as lane_vals: a cut read gives 0 for all of them.
			n := min(len(c_ids) - i, 64)
			flags = u64(bits.get(r, uint(min(n, 32))))
			if n > 32 { flags |= u64(bits.get(r, uint(n - 32))) << 32 }
		}
		long := flags >> uint(i % 64) & 1 != 0
		if h.abs || long && h.m == BITS {
			v := bits.get(r, BITS)
			ok &= u64(v) < STEPS
			blk[id] = T(v if u64(v) < STEPS else 0)
			continue
		}
		b := u32(blk[id])
		if h.pred {
			row := i32(id) if rows == nil else rows[id]
			if row >= 0 { b = pred_ref(b, u32(prev[row]), ratio, STEPS, CODE) }
		}
		n := h.m if long else h.k
		z := (bits.get(r, n) if n > 0 else 0) ~ (XOR & u32(u64(1) << n - 1))
		v, good := lane_unzz(b, z, S, CODE)
		ok &= good
		blk[id] = T(v)
	}
	return
}

@(private = "file")
pred_case :: proc(t: ^testing.T, $T: typeid, $STEPS: u64, $BITS: uint, $CODE: Lane_Code, c: Pred_Case, gen: rand.Generator, cuts := false) -> bool {
	XOR :: u32(0x15)
	context.allocator = context.temp_allocator
	defer free_all(context.temp_allocator)
	base, cur, got, ref := make([]T, c.n), make([]T, c.n), make([]T, c.n), make([]T, c.n)
	prev := make([]T, c.n + 1)
	rows: []i32
	if c.listed {
		rows = make([]i32, c.n)
		for &row, id in rows { row = -1 if id % 11 == 7 else i32(c.n - id) } // from the back
	}
	for &p in prev { p = T(rand.uint64(gen) % STEPS) }
	listed := make([dynamic]u32)
	for id := 0; id < c.n; id += c.step { append(&listed, u32(id)) }
	n_s := min(2, len(listed) / 8)
	s_ids, c_ids := listed[:n_s], listed[n_s:]
	for id in 0 ..< c.n {
		b := rand.uint64(gen) % STEPS
		pace := STEPS / 40 + rand.uint64(gen) % (STEPS / 20) // enough to show at a ratio of a third
		base[id] = T(b)
		p := base[id]
		if row := i32(id) if rows == nil else rows[id]; row >= 0 {
			prev[row] = T(b - pace if b >= pace else b + pace)
			p = T(pred_ref(u32(b), u32(prev[row]), c.ratio, STEPS, CODE))
		}
		near := T(clamp(i64(p) + i64(id % 4) - 1, 0, i64(STEPS) - 1))
		anywhere := T(rand.uint64(gen) % STEPS)
		switch c.motion {
		case .Exact: cur[id] = p
		case .Near: cur[id] = near
		case .Jumps: cur[id] = anywhere if id % 29 == 3 else near
		case .Random: cur[id] = anywhere
		case .Still: cur[id] = base[id]
		}
	}
	start := make([]T, c.n) // what a get begins from
	copy(start, base)
	for id in s_ids { start[id] = 0 }

	buf := make([]u8, c.n * 5 + 64)
	w := bits.writer(buf)
	lane_put(&w, cur, base, s_ids, c_ids, BITS, STEPS, 0, XOR, CODE, prev, rows, c.ratio)
	nb, wok := bits.finish(&w)
	if !testing.expect(t, wok) { return false }
	pkt := exact_copy(buf[:nb])
	defer delete(pkt, runtime.heap_allocator())

	copy(ref, start)
	r := bits.reader(pkt)
	head, rok := pred_get_ref(&r, ref, s_ids, c_ids, prev, rows, c.ratio, STEPS, BITS, XOR, CODE, STEPS)
	copy(got, start)
	q := bits.reader(pkt)
	gok := lane_get(&q, got, s_ids, c_ids, BITS, STEPS, 0, XOR, CODE, prev, rows, c.ratio)
	good := rok && gok && !r.bad && !q.bad && r.pos == q.pos
	in_lane := make([]bool, c.n)
	for id in listed { in_lane[id] = true }
	for id in 0 ..< c.n {
		want := cur[id] if in_lane[id] else base[id]
		good &= got[id] == want && ref[id] == want
	}
	// The choices that are not a close call.
	#partial switch c.motion {
	case .Exact: good &= !head.abs && head.plain && head.k == 0 && head.pred == (c.ratio != 0)
	case .Still: good &= !head.abs && head.plain && head.k == 0 && !head.pred
	case .Near: good &= head.pred == (c.ratio != 0)
	}
	if !good {
		testing.expectf(t, false, "%v %d steps %v: head %v, ok %v/%v bad %v/%v", CODE, STEPS, c, head, rok, gok, r.bad, q.bad)
		return false
	}
	if !cuts { return true }
	for cut in 0 ..< nb {
		short := exact_copy(pkt[:cut])
		defer delete(short, runtime.heap_allocator())
		copy(ref, start)
		copy(got, start)
		r, q = bits.reader(short), bits.reader(short)
		_, rok = pred_get_ref(&r, ref, s_ids, c_ids, prev, rows, c.ratio, STEPS, BITS, XOR, CODE, STEPS)
		gok = lane_get(&q, got, s_ids, c_ids, BITS, STEPS, 0, XOR, CODE, prev, rows, c.ratio)
		same := rok == gok && r.bad == q.bad && r.pos == q.pos
		for v, id in got { same &= v == ref[id] }
		if !same {
			testing.expectf(t, false, "%v %d steps %v cut at %d of %d: ok %v/%v bad %v/%v pos %d/%d", CODE, STEPS, c, cut, nb, rok, gok, r.bad, q.bad, r.pos, q.pos)
			return false
		}
	}
	return true
}

// Whole lanes: every slot, one in 3 (swept) and one in 5 (not), both sides of DIFF_SWEEP_MIN, the
// earlier rows at their slots or listed, whole and broken ratios, and none.
@(private = "file")
pred_cases :: proc(t: ^testing.T, $T: typeid, $STEPS: u64, $BITS: uint, $CODE: Lane_Code) {
	g := rand.create(STEPS ~ 0xca5e)
	gen := rand.default_random_generator(&g)
	for size in ([?][2]int{{300, 1}, {300, 3}, {300, 5}, {34, 1}, {33, 1}, {9, 1}, {1, 1}}) {
		for ratio in ([?]i64{0, 1 << 16, 3 << 16, 63 << 16, lane_ratio(1, 3), lane_ratio(7, 2)}) {
			for motion in Motion {
				for listed in ([?]bool{false, true}) {
					// At 63 steps on, a clamped lane sits at an end and a wrapped one is anywhere: near is still near.
					c := Pred_Case{size[0], size[1], listed, ratio, motion}
					if !pred_case(t, T, STEPS, BITS, CODE, c, gen, cuts = size[0] <= 34 || size[1] == 3 && ratio <= 3 << 16) { return }
				}
			}
		}
	}
}

@(test)
lane_pred_delta :: proc(t: ^testing.T) {
	pred_cases(t, u32, 819201, 20, .Delta)
	pred_cases(t, u16, 1000, 10, .Delta)
	pred_cases(t, u32, 1 << 30, 30, .Delta)
}

@(test)
lane_pred_wrap :: proc(t: ^testing.T) {
	pred_cases(t, u16, 4096, 12, .Wrap)
	pred_cases(t, u16, 3001, 12, .Wrap)
	pred_cases(t, u32, 1 << 30, 30, .Wrap)
}

// At ZZB slots a lane is swept, past it neither swept nor its differences kept.
@(test)
lane_pred_long :: proc(t: ^testing.T) {
	g := rand.create(ZZB)
	gen := rand.default_random_generator(&g)
	for n in ([?]int{ZZB - 1, ZZB, ZZB + 1}) {
		for motion in Motion {
			for listed in ([?]bool{false, true}) {
				pred_case(t, u32, 819201, 20, .Delta, {n, 1, listed, 2 << 16, motion}, gen)
				pred_case(t, u16, 4096, 12, .Wrap, {n, 1, listed, 2 << 16, motion}, gen)
			}
		}
	}
}

// A lane too sparse to sweep is coded RUN values at a time: counts at both sides of one run and of two.
@(test)
lane_pred_runs :: proc(t: ^testing.T) {
	g := rand.create(RUN)
	gen := rand.default_random_generator(&g)
	for count in ([?]int{RUN - 1, RUN, RUN + 1, 2 * RUN, 2 * RUN + 1, 3 * RUN + FLAGS + 1}) {
		for ratio in ([?]i64{0, 1 << 16, lane_ratio(7, 2)}) {
			for motion in Motion {
				for listed in ([?]bool{false, true}) {
					// pred_case makes the first two ids of a lane this long new ones.
					c := Pred_Case{(count + 2) * (SWEEP_SHARE + 1), SWEEP_SHARE + 1, listed, ratio, motion}
					cuts := count == RUN + 1 && ratio != 0
					if !pred_case(t, u32, 819201, 20, .Delta, c, gen, cuts) { return }
					if !pred_case(t, u16, 4096, 12, .Wrap, c, gen, cuts) { return }
					if !pred_case(t, u32, 1 << 30, 30, .Wrap, c, gen) { return }
				}
			}
		}
	}
}
