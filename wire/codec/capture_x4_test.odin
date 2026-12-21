package codec

// The vector paths of cap_f32 (4 listed ids at a time, and the bitset in blocks of 4 contiguous
// lanes) against cap_f32_id run on the same ids: the values, masks, Capture_Stats and log lines
// must all be the scalar path's.

import "core:fmt"
import "core:math"
import "core:testing"
import "../transport"

@(private = "file", thread_local)
x4_logs: [dynamic]string

@(private = "file")
x4_log :: proc(level: transport.Log_Level, msg: string) {
	append(&x4_logs, fmt.aprintf("%v %s", level, msg, allocator = context.temp_allocator))
}

@(private = "file")
X4_Rng :: struct { s: u64 }

@(private = "file")
x4_next :: proc(r: ^X4_Rng) -> u64 {
	r.s += 0x9e3779b97f4a7c15
	z := r.s
	z = (z ~ (z >> 30)) * 0xbf58476d1ce4e5b9
	z = (z ~ (z >> 27)) * 0x94d049bb133111eb
	return z ~ (z >> 31)
}

@(private = "file")
x4_unit :: proc(r: ^X4_Rng) -> f64 { return f64(x4_next(r) >> 11) / (1 << 53) }

// A value for a field of the given range: mostly inside it, else one of the cases the vector path
// hands back (bad in 1 of every `bad` draws; 0: never).
@(private = "file")
x4_value :: proc(r: ^X4_Rng, min, q, inv_q: f64, steps: u64, wrap: bool, bad: u64) -> f32 {
	span := q * f64(steps - 1)
	if bad == 0 || x4_next(r) % bad != 0 { return f32(min + x4_unit(r) * span) }
	edge := 2147483648.0 / inv_q // where the index before the wrap crosses 2^31
	switch x4_next(r) % 10 {
	case 0: return math.nan_f32()
	case 1: return math.inf_f32(1)
	case 2: return math.inf_f32(-1)
	case 3: return f32(min - q - x4_unit(r) * span) // below the range
	case 4: return f32(min + span + q + x4_unit(r) * span) // above it
	case 5: return f32(min + edge * (1 + 1e-6)) // just past 2^31
	case 6: return f32(min - edge * (1 + 1e-6)) // just past -2^31
	case 7: return f32(min + edge * (1 - 1e-6)) // just inside
	case 8: return f32(1e30) if x4_next(r) & 1 == 0 else f32(-1e30)
	case: return f32(min - (x4_unit(r) + 1) * span * 3) // far negative: a wrap's floor below zero
	}
}

@(private = "file")
X4_Mode :: enum { List, List_Track, Bitset }

// Runs one capture both ways: n slots, ids ascending, src N components per slot; checks they agree.
@(private = "file")
x4_case :: proc(t: ^testing.T, $T: typeid, $N: int, $MIN, $Q: f64, $STEPS: u64, $WRAP: bool, $LIMIT: f64, src: []f32, ids: []u32, n: int, mode: X4_Mode, r: ^X4_Rng, loc := #caller_location) {
	INV_Q :: 1.0 / Q
	BIT :: 0x4
	want_dst := make([]T, N * n, context.temp_allocator)
	got_dst := make([]T, N * n, context.temp_allocator)
	for i in 0 ..< N * n { want_dst[i] = T(x4_next(r) % STEPS) }
	copy(got_dst, want_dst)
	want_masks, got_masks: []u64
	if mode == .List_Track {
		want_masks = make([]u64, n, context.temp_allocator)
		for i in 0 ..< n { want_masks[i] = x4_next(r) & 0x3 }
		got_masks = make([]u64, n, context.temp_allocator)
		copy(got_masks, want_masks)
	}
	sel: []u64
	if mode == .Bitset {
		sel = make([]u64, (n + 63) / 64, context.temp_allocator)
		for id in ids { sel[id >> 6] |= u64(1) << (id & 63) }
	}
	want_bad := make([]u64, (n + 63) / 64, context.temp_allocator)
	got_bad := make([]u64, (n + 63) / 64, context.temp_allocator)
	want_cs := Capture_Stats{bad = want_bad}
	got_cs := Capture_Stats{bad = got_bad}

	x4_logs = make([dynamic]string, context.temp_allocator)
	for id in ids {
		if mode == .List_Track {
			cap_f32_id(raw_data(src), want_dst, want_masks, id, n, &want_cs, x4_log, "F", N, BIT, MIN, Q, INV_Q, STEPS, WRAP, LIMIT, true)
		} else {
			cap_f32_id(raw_data(src), want_dst, nil, id, n, &want_cs, x4_log, "F", N, BIT, MIN, Q, INV_Q, STEPS, WRAP, LIMIT, false)
		}
	}
	want_logs := x4_logs
	x4_logs = make([dynamic]string, context.temp_allocator)
	cap_f32(raw_data(src), got_dst, got_masks, ids, sel, n, &got_cs, x4_log, "F", N, BIT, MIN, Q, INV_Q, STEPS, WRAP, LIMIT)
	got_logs := x4_logs

	for i in 0 ..< N * n {
		if !testing.expectf(t, got_dst[i] == want_dst[i], "%v: slot %d component %d: %d, the scalar path %d", mode, i % n, i / n, got_dst[i], want_dst[i], loc = loc) { return }
	}
	for i in 0 ..< len(want_masks) {
		if !testing.expectf(t, got_masks[i] == want_masks[i], "%v: masks[%d] %x, the scalar path %x", mode, i, got_masks[i], want_masks[i], loc = loc) { return }
	}
	testing.expectf(t, got_cs.clamped == want_cs.clamped && got_cs.nonfinite == want_cs.nonfinite && got_cs.logged_clamp == want_cs.logged_clamp && got_cs.logged_nonfinite == want_cs.logged_nonfinite, "%v: stats %v, the scalar path %v", mode, got_cs, want_cs, loc = loc)
	for i in 0 ..< len(want_bad) {
		testing.expectf(t, got_bad[i] == want_bad[i], "%v: bad word %d %x, the scalar path %x", mode, i, got_bad[i], want_bad[i], loc = loc)
	}
	if testing.expectf(t, len(got_logs) == len(want_logs), "%v: %d log lines, the scalar path %d", mode, len(got_logs), len(want_logs), loc = loc) {
		for i in 0 ..< len(want_logs) { testing.expectf(t, got_logs[i] == want_logs[i], "%v: log line %d %q, the scalar path %q", mode, i, got_logs[i], want_logs[i], loc = loc) }
	}
}

// Every mode on: random selections of random sizes (the tail included), one bad lane at each
// position of a block, all-bad and all-clamped blocks, and the id counts 0, 1, 3, 4, 5 and 7.
@(private = "file")
x4_form :: proc(t: ^testing.T, $T: typeid, $N: int, $MIN, $Q: f64, $STEPS: u64, $WRAP: bool, $LIMIT: f64, seed: u64) {
	INV_Q :: 1.0 / Q
	r := X4_Rng{seed}
	src_buf := make([]f32, N * 512, context.temp_allocator)
	ids_buf := make([]u32, 512, context.temp_allocator)
	fill :: proc(r: ^X4_Rng, src: []f32, bad: u64, $MIN, $Q, $INV_Q: f64, $STEPS: u64, $WRAP: bool) {
		for &x in src { x = x4_value(r, MIN, Q, INV_Q, STEPS, WRAP, bad) }
	}
	run :: proc(t: ^testing.T, $T: typeid, $N: int, $MIN, $Q: f64, $STEPS: u64, $WRAP: bool, $LIMIT: f64, src: []f32, ids: []u32, n: int, r: ^X4_Rng, loc := #caller_location) {
		for mode in X4_Mode {
			// The bitset's caller holds n slots; its ids are those of the list.
			x4_case(t, T, N, MIN, Q, STEPS, WRAP, LIMIT, src, ids, n, mode, r, loc)
		}
	}
	// Random: n from 1 to 512, a selection of 1 in 1 to 1 in 4 (fuller selections take the
	// bitset blocks with every lane), 1 in 1 to 1 in 32 draws bad.
	for round in 0 ..< 200 {
		n := 1 + int(x4_next(&r) % 512)
		src := src_buf[:N * n]
		fill(&r, src, 1 + x4_next(&r) % 32 if round % 4 != 0 else 0, MIN, Q, INV_Q, STEPS, WRAP)
		every := 1 + x4_next(&r) % 4
		k := 0
		for id in 0 ..< n { if x4_next(&r) % every == 0 { ids_buf[k] = u32(id); k += 1 } }
		run(t, T, N, MIN, Q, STEPS, WRAP, LIMIT, src, ids_buf[:k], n, &r)
	}
	// One bad lane at each position 0-3 of the second block of 8 slots, every slot selected, then
	// every lane bad (each of the bad kinds), then every lane clamped.
	for p in 0 ..< 4 {
		for kind in 0 ..< 3 {
			src := src_buf[:N * 8]
			fill(&r, src, 0, MIN, Q, INV_Q, STEPS, WRAP)
			src[(4 + p) * N + p % N] = [3]f32{math.nan_f32(), f32(MIN) - 1e3 * f32(Q), f32(MIN) + 3e9 * f32(Q)}[kind]
			for id in 0 ..< 8 { ids_buf[id] = u32(id) }
			run(t, T, N, MIN, Q, STEPS, WRAP, LIMIT, src, ids_buf[:8], 8, &r)
		}
	}
	for v in ([]f32{math.nan_f32(), math.inf_f32(-1), f32(MIN) - 1e3 * f32(Q), f32(MIN) + 3e9 * f32(Q)}) {
		src := src_buf[:N * 12]
		for &x in src { x = v }
		for id in 0 ..< 12 { ids_buf[id] = u32(id) }
		run(t, T, N, MIN, Q, STEPS, WRAP, LIMIT, src, ids_buf[:12], 12, &r)
	}
	for count in ([]int{0, 1, 3, 4, 5, 7}) {
		src := src_buf[:N * count]
		fill(&r, src, 8, MIN, Q, INV_Q, STEPS, WRAP)
		for id in 0 ..< count { ids_buf[id] = u32(id) }
		run(t, T, N, MIN, Q, STEPS, WRAP, LIMIT, src, ids_buf[:count], count, &r)
	}
}

@(test)
test_capture_x4_scalar :: proc(t: ^testing.T) {
	x4_form(t, u32, 1, -4096.0, 0.01, 819201, false, 0, 0x1)
	x4_form(t, u32, 1, -10.0, 1e-8, 2000000001, false, 0, 0x2)
	x4_form(t, u16, 3, -40.0, 0.01, 8001, false, 0, 0x3)
	x4_form(t, u8, 2, -1.0, 0.008, 251, false, 0, 0x4)
	free_all(context.temp_allocator)
}

@(test)
test_capture_x4_wrap :: proc(t: ^testing.T) {
	x4_form(t, u16, 1, 0.0, 0.006135923, 1024, true, 0, 0x11)
	x4_form(t, u16, 1, -3.14159265, 0.0016, 3927, true, 0, 0x12)
	x4_form(t, u16, 2, 0.0, 0.0016, 3927, true, 0, 0x13)
	free_all(context.temp_allocator)
}

// LIMIT above zero, STEPS past 2^31 and the input row (one id) keep the scalar path: the same
// results by construction, checked all the same.
@(test)
test_capture_x4_scalar_kinds :: proc(t: ^testing.T) {
	x4_form(t, u8, 2, -1.0, 0.008, 251, false, 1.0, 0x21)
	x4_form(t, u32, 1, -10.0, 5e-9, 4000000001, false, 0, 0x22)
	free_all(context.temp_allocator)
}
