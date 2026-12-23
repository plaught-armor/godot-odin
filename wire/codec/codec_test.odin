package codec

// codec_gen_test.odin is generated from codec_types_test.odin, from the repo root:
//   odin run tools/codecgen -- wire/codec --out wire/codec/codec_gen_test.odin --package codec \
//       --wire ../ --prefix test_ --state Test_Ship --state Test_Unit --input Test_Move \
//       --input Test_Aim --seed 0x5eed
// codec_gen_seed_test.odin is the same with --out wire/codec/codec_gen_seed_test.odin
// --prefix seed_ --seed 0x5eee, and codec_gen_plain_test.odin with
// --out wire/codec/codec_gen_plain_test.odin --prefix plain_ --no-shuffle (and no --seed).
// example/build.sh checks all three are current.

import "base:runtime"
import "core:math"
import "core:math/rand"
import "core:mem"
import "core:slice"
import "core:testing"
import "../bits"
import "../transport"

@(private = "file")
rand_ship :: proc(g: rand.Generator, s: ^Test_Ship) {
	f :: proc(g: rand.Generator, lo, hi: f32) -> f32 { return lo + (hi - lo) * rand.float32(g) }
	for c in 0 ..< 3 { s.pos[c] = f(g, -4096, 4096) }
	q := [4]f32{f(g, -1, 1), f(g, -1, 1), f(g, -1, 1), f(g, -1, 1)}
	q /= math.sqrt(q.x * q.x + q.y * q.y + q.z * q.z + q.w * q.w)
	s.rot = transmute(quaternion128)q
	for c in 0 ..< 3 { s.vel[c] = f(g, -40, 40) }
	s.hp = u16(rand.uint32(g) % 1001)
	s.team = Test_Team(rand.uint32(g) % 3)
	s.flags = transmute(bit_set[Test_Flag; u8])u8(rand.uint32(g) & 0x1f)
	s.alive = rand.uint32(g) & 1 == 1
	s.heat = rand_finite(g)
	s.score = i32(rand.uint32(g))
	s.yaw = f(g, -10, 10) // wraps
}

// Any bits but those of a NaN or an infinity, which no encoder sends.
rand_finite :: proc(g: rand.Generator) -> f32 {
	v := rand.uint32(g)
	return transmute(f32)(v if is_finite(transmute(f32)v) else v ~ 0x0080_0000)
}

// ship_eq compares heat (a raw f32, so -0 too) by its bits.
@(private = "file")
ship_eq :: proc(a, b: Test_Ship) -> bool {
	a, b := a, b
	if transmute(u32)a.heat != transmute(u32)b.heat { return false }
	a.heat, b.heat = 0, 0
	return a == b
}

// The generated kind procs on their own: capture, diff, put, get, apply, full and delta, give back
// exactly the captured (written back) state.
@(test)
codec_kind_round_trip :: proc(t: ^testing.T) {
	c, ok := test_codec()
	testing.expect(t, ok)
	k := c.kinds[0]
	testing.expect_value(t, k.name, "Test_Ship")
	MAX_N :: 300
	r := rand.create(7)
	g := rand.default_random_generator(&r)
	ships := make(#soa[]Test_Ship, MAX_N)
	got := make(#soa[]Test_Ship, MAX_N)
	defer delete(ships)
	defer delete(got)
	cur := make([]u8, k.row * MAX_N)
	prev := make([]u8, k.row * MAX_N)
	blk := make([]u8, k.row * MAX_N)
	masks := make([]u64, MAX_N)
	cm := make([]u64, MAX_N) // capture's changed fields
	buf := make([]u8, 65536)
	defer { delete(cur); delete(prev); delete(blk); delete(masks); delete(cm); delete(buf) }
	ids: [dynamic]u32
	c_ids: [dynamic]u32
	defer { delete(ids); delete(c_ids) }
	for i in 0 ..< MAX_N { if rand.uint32(g) % 3 != 0 { append(&ids, u32(i)) } }
	for id in ids { s := ships[id]; rand_ship(g, &s); ships[id] = s }
	src := []rawptr{&ships}
	dst := []rawptr{&got}
	cs: Capture_Stats
	k.capture(src, cur, cm, MAX_N, ids[:], nil, true, &cs, nil)
	testing.expect_value(t, cs.clamped, 0)
	testing.expect_value(t, cs.nonfinite, 0)

	// Full: everything a spawn, against zero.
	k.diff(cur, nil, MAX_N, ids[:], masks)
	w := bits.writer(buf)
	k.put(&w, cur, nil, MAX_N, test_lanes(ids[:], nil, masks, MAX_N))
	n, wok := bits.finish(&w)
	testing.expect(t, wok)
	rd := bits.reader(buf[:n])
	testing.expect_value(t, k.get(&rd, blk, MAX_N, test_lanes(ids[:], nil, masks, MAX_N)), Fault.None)
	testing.expect(t, mem.compare(blk, cur) == 0)
	// masks nil: every field of both lists.
	k.apply(dst, blk, MAX_N, &Lanes{s_ids = ids[:len(ids) / 2], c_ids = ids[len(ids) / 2:]})
	for id in ids { testing.expectf(t, ship_eq(got[id], ships[id]), "id %d: %v != %v", id, got[id], ships[id]) }
	// Masked: each field walks its own s and c lists, into cleared storage. A field zero in
	// every ship has no bit and stays zero.
	for i in 0 ..< MAX_N { got[i] = {} }
	k.apply(dst, blk, MAX_N, test_lanes(ids[:len(ids) / 2], ids[len(ids) / 2:], masks, MAX_N))
	for id in ids { testing.expectf(t, ship_eq(got[id], ships[id]), "masked id %d: %v != %v", id, got[id], ships[id]) }
	full_bytes := n

	// Delta: a few move a little, one teleports, one changes team.
	copy(prev, cur)
	for id, i in ids {
		s := ships[id]
		switch i % 10 {
		case 0: s.pos.x += 0.37; s.vel.y -= 1.5; s.yaw += 6.2 // yaw wraps past the range
		case 1: s.pos = {4000, -4000, 0}
		case 2: s.team = Test_Team((u8(s.team) + 1) % 3); s.hp = 0
		}
		ships[id] = s
	}
	// Capture works in place: masks takes the fields it changed, which are the fields a diff
	// against the old rows finds.
	mem.zero_slice(cm)
	k.capture(src, cur, cm, MAX_N, ids[:], nil, true, &cs, nil)
	mem.zero_slice(masks)
	k.diff(cur, prev, MAX_N, ids[:], masks)
	for id in ids { testing.expectf(t, cm[id] == masks[id], "id %d: capture mask %x, diff %x", id, cm[id], masks[id]) }
	for id in ids { if masks[id] != 0 { append(&c_ids, id) } }
	testing.expect(t, len(c_ids) > 0 && len(c_ids) < len(ids))
	w = bits.writer(buf)
	k.put(&w, cur, prev, MAX_N, test_lanes(nil, c_ids[:], masks, MAX_N))
	n, wok = bits.finish(&w)
	testing.expect(t, wok)
	testing.expectf(t, n < full_bytes / 4, "delta %d B, full %d B", n, full_bytes)
	copy(blk, prev)
	rd = bits.reader(buf[:n])
	testing.expect_value(t, k.get(&rd, blk, MAX_N, test_lanes(nil, c_ids[:], masks, MAX_N)), Fault.None)
	testing.expect(t, mem.compare(blk, cur) == 0)
	k.apply(dst, blk, MAX_N, test_lanes(nil, c_ids[:], masks, MAX_N))
	for id in ids { testing.expectf(t, ship_eq(got[id], ships[id]), "id %d: %v != %v", id, got[id], ships[id]) }

	// Truncated by a byte: refused as truncated.
	copy(blk, prev)
	rd = bits.reader(buf[:n - 1])
	testing.expect_value(t, k.get(&rd, blk, MAX_N, test_lanes(nil, c_ids[:], masks, MAX_N)), Fault.Truncated)
}

// Out of range and non-finite at capture: clamped, or the last value, counted, logged once a field.
@(test)
codec_capture_faults :: proc(t: ^testing.T) {
	c, _ := test_codec()
	k := c.kinds[0]
	ships := make(#soa[]Test_Ship, 4)
	defer delete(ships)
	cur := make([]u8, k.row * 4)
	prev := make([]u8, k.row * 4)
	cm := make([]u64, 4)
	defer { delete(cur); delete(prev); delete(cm) }
	ids := []u32{0, 1, 2}
	for i in 0 ..< 3 { ships[i].rot = 1 }
	cs: Capture_Stats
	k.capture({&ships}, prev, cm, 4, ids, nil, true, &cs, nil)
	ships[0].pos.x = 5000
	ships[1].pos.y = -9000
	ships[2].hp = 2000
	ships[1].vel.z = math.nan_f32()
	ships[2].rot = 0
	fault_logs = 0
	// In place over the last capture: a non-finite field keeps its value there.
	copy(cur, prev)
	k.capture({&ships}, cur, cm, 4, ids, nil, true, &cs, proc(level: transport.Log_Level, msg: string) { fault_logs += 1 })
	testing.expect_value(t, cs.clamped, 3)
	testing.expect_value(t, cs.nonfinite, 2)
	testing.expect_value(t, ships[0].pos.x, 4096)
	testing.expect_value(t, ships[2].hp, 1000)
	testing.expect_value(t, ships[1].vel.z, 0)
	r := transmute([4]f32)ships[2].rot
	testing.expectf(t, abs(r.w - 1) < 1e-3, "rot %v", r)
	// pos twice, hp, vel, rot: one log per field.
	testing.expect_value(t, fault_logs, 4)
	k.capture({&ships}, cur, cm, 4, ids, nil, true, &cs, proc(level: transport.Log_Level, msg: string) { fault_logs += 1 })
	testing.expect_value(t, fault_logs, 4)
}

@(private = "file")
fault_logs: int

// The input row: one slot, id 0, src one pointer per --input struct.
@(test)
codec_input_round_trip :: proc(t: ^testing.T) {
	c, _ := test_codec()
	k := c.input
	testing.expect(t, k.fields > 0)
	move := Test_Move{stick = {0.5, -0.25}, yaw = 1.5, keys = {.Boost, .Docked}}
	aim := Test_Aim{target = 4000, fire = true}
	cur := make([]u8, k.row)
	prev := make([]u8, k.row)
	blk := make([]u8, k.row)
	buf := make([]u8, 256)
	defer { delete(cur); delete(prev); delete(blk); delete(buf) }
	masks, cm: [1]u64
	ids := []u32{0}
	cs: Capture_Stats
	k.capture({&move, &aim}, cur, cm[:], 1, ids, nil, true, &cs, nil)
	testing.expect_value(t, cs.clamped, 0)
	k.diff(cur, nil, 1, ids, masks[:])
	w := bits.writer(buf)
	k.put(&w, cur, nil, 1, test_lanes(ids, nil, masks[:], 1))
	n, ok := bits.finish(&w)
	testing.expect(t, ok)
	rd := bits.reader(buf[:n])
	testing.expect_value(t, k.get(&rd, blk, 1, test_lanes(ids, nil, masks[:], 1)), Fault.None)
	testing.expect(t, mem.compare(blk, cur) == 0)
	m2: Test_Move
	a2: Test_Aim
	k.apply({&m2, &a2}, blk, 1, &Lanes{s_ids = ids})
	testing.expect_value(t, m2, move)
	testing.expect_value(t, a2, aim)

	// A stick outside the unit disc: clamped onto it, counted.
	move.stick = {1, 1}
	copy(prev, cur)
	k.capture({&move, &aim}, prev, cm[:], 1, ids, nil, true, &cs, nil)
	testing.expect_value(t, cs.clamped, 1)
	testing.expect(t, move.stick.x * move.stick.x + move.stick.y * move.stick.y <= 1.0001)
}

// floor_f64 and ceil_f64 equal math.floor and math.ceil bit for bit: -0.0, exact negative
// integers, fractions on both sides of zero, the 2^52 edge, huge values, the infinities, NaN.
@(test)
floor_in_house :: proc(t: ^testing.T) {
	vals := [?]f64{
		0, -0.0, 0.5, -0.5, 1, -1, 1.5, -1.5, -2, -3, -1024, -1e9, 0.999999999, -0.999999999,
		-1e-300, 1e-300, 4503599627370495.5, -4503599627370495.5, 4503599627370496, -4503599627370496,
		4503599627370497, -4503599627370497, 1e30, -1e30, 3.4e38 * 163, -3.4e38 * 163,
		math.inf_f64(1), math.inf_f64(-1),
	}
	for v in vals {
		testing.expectf(t, transmute(u64)floor_f64(v) == transmute(u64)math.floor(v), "floor(%v): %v, want %v", v, floor_f64(v), math.floor(v))
		testing.expectf(t, transmute(u64)ceil_f64(v) == transmute(u64)math.ceil(v), "ceil(%v): %v, want %v", v, ceil_f64(v), math.ceil(v))
	}
	testing.expect(t, math.is_nan(floor_f64(math.nan_f64())) && math.is_nan(ceil_f64(math.nan_f64())), "floor of NaN is NaN")
	g := rand.create(0xf100)
	for _ in 0 ..< 100_000 {
		v := (rand.float64(rand.default_random_generator(&g)) - 0.5) * 1e6
		testing.expectf(t, floor_f64(v) == math.floor(v) && ceil_f64(v) == math.ceil(v), "floor/ceil(%v)", v)
	}
}

// The wrap quantizer gives what math.floor gives, for a power-of-two step count (the integer
// fast path's mask) and another (its remainder): on each side of every rounding boundary
// (t = j + 0.5) over four turns either side of zero, on each side of the fast path's 2^52 edge,
// at random, and far out.
@(private = "file")
wrap_edges :: proc(t: ^testing.T, $STEPS: u64) {
	MIN :: 0.0
	INV_Q :: 162.97466575118366
	want :: proc(x: f32) -> u32 {
		// math.mod is exact, as fmod is: the remainder of the true floor.
		t := math.floor((f64(x) - MIN) * INV_Q + 0.5)
		if math.is_nan(t) || math.is_inf(t) { return 0 }
		r := math.mod(t, f64(STEPS))
		return u32(i64(r + f64(STEPS) if r < 0 else r))
	}
	bad := 0
	check :: proc(x: f32, bad: ^int) {
		k, _ := quant_f32(x, MIN, INV_Q, STEPS, true)
		if k != want(x) || u64(k) >= STEPS { bad^ += 1 }
	}
	for j in -4 * int(STEPS) ..= 4 * int(STEPS) {
		edge := f32(MIN + (f64(j) - 0.5) / INV_Q)
		for x in ([?]f32{edge, math.nextafter(edge, -max(f32)), math.nextafter(edge, max(f32))}) { check(x, &bad) }
	}
	for sign in ([?]f32{1, -1}) {
		x := sign * f32(4503599627370496.0 / INV_Q)
		for _ in 0 ..< 64 { x = math.nextafter(x, 0) }
		for _ in 0 ..< 128 {
			check(x, &bad)
			x = math.nextafter(x, sign * max(f32))
		}
	}
	g := rand.create(0x3a9)
	for _ in 0 ..< 100_000 { check((rand.float32(rand.default_random_generator(&g)) - 0.5) * 2e5, &bad) }
	// Every 997th float from just under 2^52 / INV_Q to the largest, each sign: the f64 remainder
	// left 1 in 63 of these out of range at STEPS 1000.
	for b := transmute(u32)f32(4503599627370496.0 / INV_Q) - 64; b < 0x7f800000; b += 997 {
		check(transmute(f32)b, &bad)
		check(-transmute(f32)b, &bad)
	}
	for x in ([?]f32{0, -0.0, -1, -6.2831855, 6.2831855, 1e30, -1e30, max(f32), -max(f32), math.inf_f32(1), math.inf_f32(-1), math.nan_f32()}) { check(x, &bad) }
	testing.expectf(t, bad == 0, "STEPS %d: %d wrap quantizations differ from math.floor's", STEPS, bad)
}

@(test)
quant_wrap_edges :: proc(t: ^testing.T) {
	wrap_edges(t, 1024)
	wrap_edges(t, 1000)
}

// One lane block in each form (plain, two widths, full width) for a Delta and a Wrap lane: it
// round-trips, its header names the form, and every single bit flip of it, the mode bit, k and
// m included, decodes total: a refusal or every value in range, never a read past the block's end.
// The Lanes of one put or get, its scratch in the temp allocator.
@(private = "file")
test_lanes :: proc(s_ids, c_ids: []u32, masks: []u64, max_n: int) -> ^Lanes {
	l := new(Lanes, context.temp_allocator)
	l^ = {s_ids = s_ids, c_ids = c_ids, masks = masks, ids = make([]u32, 64 * max_n, context.temp_allocator)}
	return l
}

@(private = "file")
lane_flips :: proc(t: ^testing.T, cur, base: []u32, want_head: u32, head_bits: uint, $STEPS: u64, $BITS: uint, $CODE: Lane_Code) {
	n := len(cur)
	ids := make([]u32, n, context.temp_allocator)
	for i in 0 ..< n { ids[i] = u32(i) }
	buf: [512]u8
	w := bits.writer(buf[:])
	lane_put(&w, cur, base, nil, ids, BITS, STEPS, 0, 0x15, CODE)
	nb, wok := bits.finish(&w)
	testing.expect(t, wok)
	testing.expect_value(t, u32(buf[0]) & (u32(1) << head_bits - 1), want_head)
	blk := make([]u32, n, context.temp_allocator)
	copy(blk, base)
	r := bits.reader(buf[:nb])
	testing.expect(t, lane_get(&r, blk, nil, ids, BITS, STEPS, 0, 0x15, CODE) && !r.bad)
	for i in 0 ..< n { testing.expect_value(t, blk[i], cur[i]) }
	for b in 0 ..< nb * 8 {
		buf[b / 8] ~= 1 << uint(b % 8)
		copy(blk, base)
		r = bits.reader(buf[:nb])
		_ = lane_get(&r, blk, nil, ids, BITS, STEPS, 0, 0x15, CODE)
		testing.expect(t, r.pos <= r.end)
		for v in blk { testing.expect(t, u64(v) < STEPS) }
		buf[b / 8] ~= 1 << uint(b % 8)
	}
}

// The header of two widths is refused unless k < m <= the lane's width.
@(test)
lane_widths_refused :: proc(t: ^testing.T) {
	for m in u32(1) ..= 32 {
		buf: [16]u8
		w := bits.writer(buf[:])
		bits.put(&w, 0, 2) // not all absolute, two widths
		bits.put(&w, 6, 5) // k
		bits.put(&w, m - 1, 5)
		_, wok := bits.finish(&w)
		testing.expect(t, wok)
		r := bits.reader(buf[:])
		blk := [1]u32{2000}
		ids := [1]u32{0}
		testing.expect_value(t, lane_get(&r, blk[:], nil, ids[:], 12, 4096, 0, 0, .Wrap), m > 6 && m <= 12)
	}
}

@(test)
lane_forms_flip :: proc(t: ^testing.T) {
	n :: 24
	cur, base: [n]u32
	// Delta, 819201 steps in 20 bits: plain (moves of 0..3), two widths (the long
	// values absolute after one teleport, then deltas of a third of the ids), full width.
	for i in 0 ..< n { base[i] = u32(400000 + 37 * i); cur[i] = base[i] + u32(i % 4) }
	lane_flips(t, cur[:], base[:], 0b10, 2, 819201, 20, .Delta)
	cur[5] = 800000
	lane_flips(t, cur[:], base[:], 0b00, 2, 819201, 20, .Delta)
	for i in 0 ..< n { cur[i] = base[i] + u32(i % 4 if i % 3 != 0 else 900 + i) }
	lane_flips(t, cur[:], base[:], 0b00, 2, 819201, 20, .Delta)
	for i in 0 ..< n { cur[i] = u32(i * 34000) }
	lane_flips(t, cur[:], base[:], 0b1, 1, 819201, 20, .Delta)
	// Wrap, 4096 steps in 12 bits: plain across the wrap, and k = 0 (the lane did not move).
	for i in 0 ..< n { base[i] = 4094; cur[i] = u32(i % 3) }
	lane_flips(t, cur[:], base[:], 0b10, 2, 4096, 12, .Wrap)
	for i in 0 ..< n { cur[i] = base[i] }
	lane_flips(t, cur[:], base[:], 0b10, 2, 4096, 12, .Wrap)
	for i in 0 ..< n { cur[i] = (base[i] + u32(i % 3 if i % 4 != 0 else 300 + i)) & 4095 }
	lane_flips(t, cur[:], base[:], 0b00, 2, 4096, 12, .Wrap)
	// Raw, 2 steps: every value flipped (no value bits), then one that flipped back in flight.
	for i in 0 ..< n { base[i] = u32(i & 1); cur[i] = 1 - base[i] }
	lane_flips(t, cur[:], base[:], 0b1, 1, 2, 1, .Raw)
	cur[7] = base[7]
	lane_flips(t, cur[:], base[:], 0b0, 1, 2, 1, .Raw)
	// Raw, 2^12 steps: one or two flags flip (the flipped-bit list), then random words (absolute),
	// then a quaternion-index-like lane whose value stays put (an empty list).
	for i in 0 ..< n { base[i] = u32(i * 977) & 0xfff; cur[i] = base[i] ~ (u32(1) << uint(i % 12)) ~ (u32(i & 1) << 11) }
	lane_flips(t, cur[:], base[:], 0b1, 1, 4096, 12, .Raw)
	for i in 0 ..< n { cur[i] = u32(i * 2731 + 1234) & 0xfff }
	lane_flips(t, cur[:], base[:], 0b0, 1, 4096, 12, .Raw)
	for i in 0 ..< n { base[i] = u32(i & 3); cur[i] = base[i] }
	lane_flips(t, cur[:], base[:], 0b1, 1, 4, 2, .Raw)
	// Raw, 819201 steps: absolute only, no form bit.
	for i in 0 ..< n { base[i] = u32(i * 31); cur[i] = u32(i * 34000) }
	lane_flips(t, cur[:], base[:], u32(cur[0]) & 1, 1, 819201, 20, .Raw)
}

// lane_put keeps the zigzag differences of up to ZZB values between its two walks and computes
// them again for a longer lane: at ZZB - 1, ZZB and ZZB + 1 values, in the plain, two-width
// (the long values deltas, then absolute) and full-width forms, its bits match the walk that always
// computes them, and decode.
@(test)
lane_zz_buffer_edges :: proc(t: ^testing.T) {
	ref_put :: proc(w: ^bits.Writer, cur, base: []u32, c_ids: []u32) {
		hist: [33]u32
		for id in c_ids { hist[bits.length(lane_zz(cur[id], base[id], 819201, .Delta))] += 1 }
		k, m := bits.width_pick(&hist, 20, len(c_ids))
		plain := m == 0
		if k < 0 {
			bits.put(w, 1, 1)
			for id in c_ids { bits.put(w, abs_enc(cur[id], 819201, 0), 20) }
			return
		}
		bits.put(w, u32(k) << 2 | u32(plain) << 1, 7)
		if !plain { bits.put(w, u32(m - 1), 5) }
		km := u32(u64(1) << uint(k) - 1)
		for id, i in c_ids {
			if !plain && i % 64 == 0 {
				for f in c_ids[i:min(i + 64, len(c_ids))] {
					bits.put(w, u32(lane_zz(cur[f], base[f], 819201, .Delta) > km), 1)
				}
			}
			z := lane_zz(cur[id], base[id], 819201, .Delta)
			if plain || z <= km {
				bits.put(w, z, uint(k))
			} else if m < 20 {
				bits.put(w, z, uint(m))
			} else {
				bits.put(w, abs_enc(cur[id], 819201, 0), 20)
			}
		}
	}
	N :: ZZB + 1
	cur := make([]u32, N)
	base := make([]u32, N)
	ids := make([]u32, N)
	blk := make([]u32, N)
	got := make([]u8, N * 4 + 64)
	want := make([]u8, N * 4 + 64)
	defer { delete(cur); delete(base); delete(ids); delete(blk); delete(got); delete(want) }
	for i in 0 ..< N { ids[i] = u32(i); base[i] = u32(400000 + 37 * (i % 9000)) }
	for count in ([?]int{ZZB - 1, ZZB, ZZB + 1}) {
		for form in 0 ..< 4 {
			for i in 0 ..< count {
				switch form {
				case 0: cur[i] = base[i] + u32(i % 4) // plain
				case 1: cur[i] = base[i] + u32(i % 4) if i % 97 != 5 else 800000 // two widths, absolute
				case 2: cur[i] = base[i] - u32(1 + i % 4 if i % 3 != 0 else 900 + i % 90) // two widths, deltas; -4 fills k = 3 bits
				case: cur[i] = u32(i * 199) % 819201 // full width
				}
			}
			gw := bits.writer(got)
			lane_put(&gw, cur, base, nil, ids[:count], 20, 819201, 0, 0, .Delta)
			gn, gok := bits.finish(&gw)
			ww := bits.writer(want)
			ref_put(&ww, cur, base, ids[:count])
			wn, wok := bits.finish(&ww)
			testing.expectf(t, gok && wok && gn == wn && slice.equal(got[:gn], want[:wn]), "count %d form %d: lane_put bits differ from the reference", count, form)
			// The first bits name the form: 1 full width; else 0, then 1 plain or 0 two widths.
			head := [4]u8{0b10, 0b00, 0b00, 0b1}
			testing.expectf(t, got[0] & (0b11 if form < 3 else 0b1) == head[form], "count %d form %d: header %b", count, form, got[0] & 0b11)
			copy(blk, base)
			r := bits.reader(got[:gn])
			testing.expectf(t, lane_get(&r, blk[:], nil, ids[:count], 20, 819201, 0, 0, .Delta) && !r.bad, "count %d form %d: decode failed", count, form)
			testing.expectf(t, slice.equal(blk[:count], cur[:count]), "count %d form %d: decoded values differ", count, form)
		}
	}
}

// A diff of listed ids, through the 64-slot sweep (ascending, dense) or the gather (sparse,
// unordered, short), ORs into each listed id's mask what the every-slot diff gives it, and
// leaves every other mask as it was: against a base and against zero, on a max_n that ends
// mid-chunk.
@(test)
diff_ids_paths :: proc(t: ^testing.T) {
	c, ok := test_codec()
	if !testing.expect(t, ok) { return }
	MAX_N :: 300
	kd := &c.kinds[0]
	n := kd.row * MAX_N
	cur := make([]u8, n, context.temp_allocator)
	base := make([]u8, n, context.temp_allocator)
	zcur := make([]u8, n, context.temp_allocator)
	full := make([]u64, MAX_N, context.temp_allocator)
	zfull := make([]u64, MAX_N, context.temp_allocator)
	masks := make([]u64, MAX_N, context.temp_allocator)
	g := rand.create(0xd1ff)
	gen := rand.default_random_generator(&g)
	for &x in cur { x = u8(rand.uint32(gen)) }
	copy(base, cur)
	for _ in 0 ..< n / 40 { base[rand.int_max(n, gen)] ~= 1 << uint(rand.int_max(8, gen)) }
	// Against zero: every slot not a multiple of 3 cleared.
	copy(zcur, cur)
	for i in 0 ..< n {
		if (i % kd.row) % 3 != 0 { zcur[i] = 0 }
	}
	kd.diff(cur, base, MAX_N, nil, full)
	kd.diff(zcur, nil, MAX_N, nil, zfull)
	lists: [dynamic]u32
	lists.allocator = context.temp_allocator
	bad := 0
	for trial in 0 ..< 400 {
		clear(&lists)
		lo := rand.int_max(MAX_N, gen)
		switch trial % 4 {
		case 0: // a run, often up to the end
			for id in lo ..< min(MAX_N, lo + 32 + rand.int_max(MAX_N, gen)) { append(&lists, u32(id)) }
		case 1: // ascending, about 3 in 4 kept
			for id in lo ..< MAX_N {
				if rand.int_max(4, gen) != 0 { append(&lists, u32(id)) }
			}
		case 2: // ascending, sparse
			for id in lo ..< MAX_N {
				if rand.int_max(9, gen) == 0 { append(&lists, u32(id)) }
			}
		case 3: // dense, out of order
			for id in lo ..< MAX_N { append(&lists, u32(id)) }
			rand.shuffle(lists[:], gen)
		}
		for &m, i in masks { m = u64(i) << 40 }
		against := trial % 8 < 4
		if against { kd.diff(cur, base, MAX_N, lists[:], masks) } else { kd.diff(zcur, nil, MAX_N, lists[:], masks) }
		want := full if against else zfull
		listed := make([]bool, MAX_N, context.temp_allocator)
		for id in lists { listed[id] = true }
		for m, i in masks {
			if m != u64(i) << 40 | (want[i] if listed[i] else 0) { bad += 1 }
		}
	}
	testing.expectf(t, bad == 0, "%d masks differ from the every-slot diff", bad)
	free_all(context.temp_allocator)
}

// A plain-form delta that lands outside [0, STEPS) fails the decode, at either end; the same
// block with in-range deltas decodes.
@(test)
lane_plain_range :: proc(t: ^testing.T) {
	ids := [?]u32{0, 1}
	cases := [?]struct {
		zz:   [2]u32,
		ok:   bool,
		want: [2]u32,
	}{
		{{2, 0}, false, {}}, // 819200 + 1
		{{0, 1}, false, {}}, // 0 - 1
		{{1, 2}, true, {819199, 1}},
	}
	for c in cases {
		buf: [16]u8
		w := bits.writer(buf[:])
		bits.put(&w, u32(2) << 2 | 1 << 1, 7) // a k = 2 plain block
		for z in c.zz { bits.put(&w, z, 2) }
		n, wok := bits.finish(&w)
		testing.expect(t, wok)
		blk := [2]u32{819200, 0}
		r := bits.reader(buf[:n])
		got := lane_get(&r, blk[:], nil, ids[:], 20, 819201, 0, 0, .Delta)
		testing.expectf(t, got == c.ok, "zz %v: decode ok %v, want %v", c.zz, got, c.ok)
		if c.ok { testing.expect_value(t, blk, c.want) }
	}
}

// A packet in a heap block of its exact length, not in the test runner's own allocators, so
// AddressSanitizer catches a read past its end. The caller frees it, with the heap allocator.
@(private)
exact_copy :: proc(pkt: []u8) -> []u8 {
	return slice.clone(pkt, runtime.heap_allocator())
}

// session_hash holds the codec's hash, every kind's max_n in its place, and the tick rate: each of
// these differs from all the others, though 300, 260 and 512 make the same id map.
@(test)
test_session_hash :: proc(t: ^testing.T) {
	Session :: struct {
		build:     u64,
		max_n:     [2]int,
		tick_rate: int,
	}
	cases := [?]Session{
		{1, {300, 64}, 60},
		{2, {300, 64}, 60},
		{1, {260, 64}, 60},
		{1, {512, 64}, 60},
		{1, {513, 64}, 60},
		{1, {300, 65}, 60},
		{1, {64, 300}, 60},
		{1, {300, 64}, 30},
		{1, {300, 60}, 64},
	}
	hashes: [len(cases)]u64
	for &c, i in cases {
		cd := Codec{build_hash = c.build}
		hashes[i] = session_hash(&cd, c.max_n[:], c.tick_rate)
		testing.expect_value(t, session_hash(&cd, c.max_n[:], c.tick_rate), hashes[i])
		testing.expect(t, hashes[i] != c.build)
		for h, j in hashes[:i] { testing.expectf(t, h != hashes[i], "%v and %v have one hash", cases[j], c) }
	}
}
