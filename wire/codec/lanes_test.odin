package codec

import "core:math/rand"
import "core:testing"

// lanes_split against the plain filter, per field: every list holds the ids whose mask has the
// field's bit, in the order given, s and c apart. Worst cases: one id, every mask zero, every
// mask full, the full max_n, s only, c only, and 64 fields (the top bit). The uniform path (every
// field set in all of a list or in none) gets one pattern for all ids, one id off by one bit
// (the split again), s and c on different patterns, and uniform low bits under random high bits
// (uniform for 7 fields, mixed for 64).
lanes_check :: proc(t: ^testing.T, s_ids, c_ids: []u32, masks: []u64, max_n: int, $F: int) -> bool {
	ids := make([]u32, F * max_n, context.temp_allocator)
	l := Lanes{s_ids = s_ids, c_ids = c_ids, masks = masks, ids = ids}
	li := lanes_split(&l, max_n, F)
	for f in 0 ..< F {
		for half in 0 ..< 2 {
			src, got := (half == 0 ? s_ids : c_ids), (half == 0 ? li.s[f] : li.c[f])
			n := 0
			for id in src {
				if masks[id] >> uint(f) & 1 == 0 { continue }
				if n >= len(got) || got[n] != id {
					testing.expectf(t, false, "field %d half %d: entry %d wrong", f, half, n)
					return false
				}
				n += 1
			}
			if !testing.expect_value(t, len(got), n) { return false }
		}
	}
	return true
}

@(test)
lanes_split_cases :: proc(t: ^testing.T) {
	MAX :: 257
	r := rand.create(7)
	masks := make([]u64, MAX, context.temp_allocator)
	all := make([]u32, MAX, context.temp_allocator)
	for &id, i in all { id = u32(MAX - 1 - i) } // reversed: order must follow the list, not the id
	fill :: proc(masks: []u64, r: ^rand.Generator, mode: int) {
		for &m in masks {
			switch mode {
			case 0: m = 0
			case 1: m = max(u64)
			case 2: m = rand.uint64(r^)
			case 3: m = 0x5555_5555_5555_5555
			case 4: m = 0b1011001 | rand.uint64(r^) << 7
			}
		}
		if mode == 5 {
			for &m, id in masks { m = 0b0110110 if id >= len(masks) - len(masks) / 3 else 0b1001011 }
		}
	}
	g := rand.default_random_generator(&r)
	for mode in 0 ..< 7 {
		fill(masks, &g, mode)
		cut := MAX / 3 // all[:cut] holds the top cut ids: mode 5's first pattern, c the other
		if mode == 6 {
			fill(masks, &g, 3)
			masks[all[MAX / 2]] ~= 4
		}
		testing.expect(t, lanes_check(t, all[:1], nil, masks, MAX, 7))
		testing.expect(t, lanes_check(t, nil, all[:1], masks, MAX, 7))
		testing.expect(t, lanes_check(t, all[:], nil, masks, MAX, 7))
		testing.expect(t, lanes_check(t, nil, all[:], masks, MAX, 7))
		testing.expect(t, lanes_check(t, all[:cut], all[cut:], masks, MAX, 7))
		testing.expect(t, lanes_check(t, all[:cut], all[cut:], masks, MAX, 64))
		testing.expect(t, lanes_check(t, all[:cut], all[cut:], masks, MAX, 1))
		testing.expect(t, lanes_check(t, nil, nil, masks, MAX, 64))
	}
}
