package codec

import "core:math/rand"
import "core:testing"

// apply_f32 dequantizes four ids at a time in f64x4 lanes and the rest one by one. Both must
// write the exact bits of the scalar formula f32(MIN + f64(k) * Q). Random lane values over the
// whole range of T (0 and all bits set often, u32 values past 2^31 too), random sorted id sets of
// every length 0-40 (so every tail length 0-3 and runs of whole blocks), every component count,
// and several scales and bases, including ones that round awkwardly.
@(private = "file")
apply_case :: proc(t: ^testing.T, $T: typeid, $N: int, $MIN, $Q: f64, gen: rand.Generator) {
	MAX_N :: 64
	src: [N * MAX_N]T
	for &v in src {
		// A third of the values sit at the ends of the range: 0 and every bit set.
		switch rand.uint32(gen) % 6 {
		case 0: v = 0
		case 1: v = ~T(0)
		case: v = T(rand.uint64(gen))
		}
	}
	for n in 0 ..= 40 {
		// n distinct ids, ascending, out of MAX_N.
		ids: [40]u32
		m := 0
		for id in 0 ..< MAX_N {
			if m < n && int(rand.uint32(gen) % u32(MAX_N - id)) < n - m {
				ids[m] = u32(id)
				m += 1
			}
		}
		testing.expect_value(t, m, n)
		got, want: [MAX_N * N]f32
		for &v in got { v = -7 }
		for &v in want { v = -7 }
		apply_f32(raw_data(got[:]), src[:], ids[:n], MAX_N, N, MIN, Q)
		for id in ids[:n] {
			for c in 0 ..< N { want[int(id) * N + c] = f32(MIN + f64(u32(src[c * MAX_N + int(id)])) * Q) }
		}
		for i in 0 ..< len(got) {
			if transmute(u32)got[i] != transmute(u32)want[i] {
				testing.expectf(t, false, "apply_f32 %v N=%d MIN=%v Q=%v n=%d slot %d: %x, want %x", typeid_of(T), N, MIN, Q, n, i, transmute(u32)got[i], transmute(u32)want[i])
				return
			}
		}
	}
}

@(test)
apply_f32_vector_vs_scalar :: proc(t: ^testing.T) {
	g := rand.create(0xA991_F32)
	gen := rand.default_random_generator(&g)
	for _ in 0 ..< 50 {
		apply_case(t, u8, 1, -1.0, 1.0 / 125, gen)
		apply_case(t, u8, 2, 0.0, 0.3, gen)
		apply_case(t, u16, 1, 0.0, 0.006135923, gen)
		apply_case(t, u16, 3, -40.0, 0.01, gen)
		apply_case(t, u16, 2, -3.0e5, 1.0 / 3, gen)
		apply_case(t, u32, 1, -4096.0, 0.01, gen)
		apply_case(t, u32, 3, -100000.0, 1.0 / 10000, gen)
		apply_case(t, u32, 2, 1.0e-3, 7.3e-9, gen)
		apply_case(t, u32, 1, -2.0e9, 1.0, gen)
	}
}
