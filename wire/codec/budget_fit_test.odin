package codec

import "core:log"
import "core:math/rand"
import "core:testing"

// budget_fit against a walk that applies its rounding one id at a time: take q + 1 iff
// used + est * f32(q + 1) <= bud, within the cap. Same count and the same used, to the bit.

@(private = "file")
budget_fit_ref :: proc(used: ^f32, est, bud: f32, m, cap_left: int) -> int {
	q := 0
	for q < m && q < cap_left && used^ + est * f32(q + 1) <= bud { q += 1 }
	used^ += est * f32(q)
	return q
}

// The repeated add the walks used before the closed form, for the count of stops that moved.
@(private = "file")
budget_add_ref :: proc(used: ^f32, est, bud: f32, m, cap_left: int) -> int {
	q := 0
	for q < m && q < cap_left && used^ + est <= bud {
		used^ += est
		q += 1
	}
	return q
}

@(test)
budget_fit_rounding :: proc(t: ^testing.T) {
	r := rand.create(5)
	g := rand.default_random_generator(&r)
	moved, cases, whole, none, worst := 0, 0, 0, 0, 0
	for iter in 0 ..< 200000 {
		m := int(rand.uint32(g) % 300)
		if iter % 50 == 0 { m = 0 }
		bud := 64 + rand.float32(g) * 12000
		used := rand.float32(g) * bud
		est: f32
		switch iter % 5 {
		case 0: est = 1 + rand.float32(g) * 60 // learned scale: not on a dyadic grid
		case 1: est = f32(1 + rand.uint32(g) % 40) * 0.125 // dyadic: sums exact
		case 2: est = (bud - used) * (0.5 + rand.float32(g)) // near the room left: fit 0 or 1
		case 3: est = (bud - used) / f32(1 + rand.uint32(g) % 300) // the stop lands on a boundary
		case 4: est = 0.01 + rand.float32(g)
		}
		cap_left := m + 1 if iter % 3 != 0 else int(rand.uint32(g) % u32(m + 1)) // the cap binds a third
		a, b := used, used
		fa := budget_fit(&a, est, bud, m, cap_left)
		fb := budget_fit_ref(&b, est, bud, m, cap_left)
		if !testing.expectf(t, fa == fb && transmute(u32)a == transmute(u32)b, "iter %d m %d cap %d est %v bud %v used %v: %d %v vs %d %v", iter, m, cap_left, est, bud, used, fa, a, fb, b) { return }
		c := used
		d := budget_add_ref(&c, est, bud, m, cap_left) - fa
		// The repeated add drifts by one rounding a step: within an id while est is far above
		// the rounding of used, further for a tiny est on a large budget. est is op_estimate *
		// est_scale, at least 2 * EST_SCALE_MIN = 1/32; the Kes and steady benches never saw one
		// under 2.1 (median 16 to 32), so the far drift needs a scale learned far under the truth.
		if est >= 1 && !testing.expectf(t, abs(d) <= 1, "iter %d est %v: the repeated add stops %d ids away", iter, est, d) { return }
		worst = max(worst, abs(d))
		moved += int(d != 0)
		whole += int(fa == m && m > 0)
		none += int(fa == 0 && m > 0)
		cases += 1
	}
	// Zero and negative estimates take every id while the budget holds.
	u: f32 = 10
	testing.expect(t, budget_fit(&u, 0, 20, 7, 9) == 7 && u == 10)
	u = 30
	testing.expect(t, budget_fit(&u, 0, 20, 7, 9) == 0)
	testing.expect(t, cases == 200000)
	// Every shape came up: a whole chunk (used must then be used + est * f32(m), the chunk test's
	// own sum), none taken, and a stop inside.
	testing.expectf(t, whole > 1000 && none > 1000, "whole %d none %d", whole, none)
	log.infof("%d of %d stops moved against the repeated add, at most %d ids", moved, cases, worst)
}

// walk_take against a walk that takes one id at a time by the same rounding: the same stop,
// stop_at, count, used (to the bit), tags, and the same masks zeroed past the stop.
@(test)
walk_take_reference :: proc(t: ^testing.T) {
	r := rand.create(7)
	g := rand.default_random_generator(&r)
	ids_n :: 512
	sel_a, sel_b: [ids_n]u32
	tag_a, tag_b: [ids_n]u8
	mask_a, mask_b: [ids_n]u64
	whole, none, inside := 0, 0, 0
	for iter in 0 ..< 20000 {
		pre := int(rand.uint32(g) % 64)
		m := int(rand.uint32(g) % 200)
		if iter % 40 == 0 { m = 0 }
		// The m ids: distinct, in walk order, all past the ids already taken.
		perm := rand.perm(ids_n, gen = g)
		defer delete(perm)
		for i in 0 ..< pre + m { sel_a[i] = u32(perm[i]) }
		sel_b = sel_a
		for i in 0 ..< ids_n {
			mask_a[i] = rand.uint64(g) | 1
			tag_a[i] = 0xEE
		}
		mask_b, tag_b = mask_a, tag_a
		bud := 64 + rand.float32(g) * 4000
		used := rand.float32(g) * bud
		est := 1 + rand.float32(g) * 60
		if iter % 3 == 0 { est = (bud - used) / f32(1 + rand.uint32(g) % 200) }
		cap_ids := pre + m + 1 if iter % 4 != 0 else pre + int(rand.uint32(g) % u32(m + 1))
		zero := iter % 2 == 0
		tag := u8(1 + rand.uint32(g) % 200)

		va := Worker{sel_id = sel_a[:], sel_tag = tag_a[:], stop = -1}
		ca, ua := pre, used
		fa, sa := walk_take(&va, mask_a[:], tag, m, &ca, &ua, est, bud, cap_ids, zero)

		vb := Worker{sel_id = sel_b[:], sel_tag = tag_b[:], stop = -1}
		cb, ub := pre, used
		fb, sb := 0, false
		for q in 0 ..< m {
			id := vb.sel_id[pre + q]
			if cb >= cap_ids || ub + est * f32(fb + 1) > bud {
				if !sb { vb.stop, vb.stop_at, sb = int(tag), id, true }
				if zero { mask_b[id] = 0 }
				continue
			}
			vb.sel_tag[cb] = tag
			cb += 1
			fb += 1
		}
		ub += est * f32(fb)

		ok := fa == fb && sa == sb && ca == cb && transmute(u32)ua == transmute(u32)ub && va.stop == vb.stop && va.stop_at == vb.stop_at && tag_a == tag_b && mask_a == mask_b && sel_a == sel_b
		if !testing.expectf(t, ok, "iter %d pre %d m %d cap %d est %v bud %v used %v zero %v: fit %d/%d stop %d/%d at %d/%d", iter, pre, m, cap_ids, est, bud, used, zero, fa, fb, va.stop, vb.stop, va.stop_at, vb.stop_at) { return }
		whole += int(fa == m && m > 0)
		none += int(fa == 0 && m > 0)
		inside += int(fa > 0 && fa < m)
	}
	testing.expectf(t, whole > 500 && none > 500 && inside > 500, "whole %d none %d inside %d", whole, none, inside)
}
