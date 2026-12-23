package codec

import "core:testing"

// The lane arithmetic against vectors from the Lean model (Oracle.lean). tools/proofs.sh puts this
// file and the vectors into a copy of the package.
@(private = "file") Vec :: struct { si, wrap, cur, base, prev, ratio, zin, zz, un, un_ok, uh, uh_ok, pred, szz, spred: u32 }
@(private = "file") VECS := #load("vectors.bin", []Vec)

@(private = "file")
check :: proc(v: Vec, $STEPS: u64, $CODE: Lane_Code) -> bool {
	un, un_ok := lane_unzz(v.base, v.zz, STEPS, CODE)
	uh, uh_ok := lane_unzz(v.base, v.zin, STEPS, CODE)
	ok := lane_zz(v.cur, v.base, STEPS, CODE) == v.zz
	ok &= un == v.un && un_ok == (v.un_ok == 1) && uh == v.uh && uh_ok == (v.uh_ok == 1)
	ok &= lane_pred(v.base, v.prev, i64(v.ratio), STEPS, CODE) == v.pred
	when STEPS <= SWEEP_STEPS {
		cur, base, prev := [1]u32{v.cur}, [1]u32{v.base}, [1]u32{v.prev}
		z, p: [1]u32
		lane_sweep_zz(&z[0], cur[:], base[:], STEPS, CODE)
		lane_sweep_pred(&p[0], base[:], prev[:], i32(v.ratio >> 16), STEPS, CODE)
		ok &= z[0] == v.szz && p[0] == v.spred
	}
	return ok
}

@(private = "file")
check_both :: proc(v: Vec, $STEPS: u64) -> bool {
	if v.wrap == 1 { return check(v, STEPS, .Wrap) }
	when STEPS <= 1 << 31 { return check(v, STEPS, .Delta) } else { return false } // lane_zz refuses it
}

@(test)
lane_oracle :: proc(t: ^testing.T) {
	bad, seen := 0, 0
	for v in VECS {
		ok := false
		switch v.si {
		case 0: ok = check_both(v, 2)
		case 1: ok = check_both(v, 3)
		case 2: ok = check_both(v, 5)
		case 3: ok = check_both(v, 256)
		case 4: ok = check_both(v, 1000)
		case 5: ok = check_both(v, 1024)
		case 6: ok = check_both(v, 3927)
		case 7: ok = check_both(v, 819201)
		case 8: ok = check_both(v, 33554431)
		case 9: ok = check_both(v, 33554432)
		case 10: ok = check_both(v, 33554433)
		case 11: ok = check_both(v, 1073741824)
		case 12: ok = check_both(v, 2147483647)
		case 13: ok = check_both(v, 2147483648)
		case 14: ok = check_both(v, 2147483649)
		case 15: ok = check_both(v, 4294967296)
		}
		seen += 1
		bad += 0 if ok else 1
	}
	testing.expect(t, seen == len(VECS) && seen > 0)
	testing.expectf(t, bad == 0, "%d of %d vectors differ", bad, seen)
}

@(test)
sweep_past_its_bound :: proc(t: ^testing.T) { // Lean: sweepPred_fails_past
	S :: SWEEP_STEPS + 1
	base, prev, dst := [1]u32{1 << 25}, [1]u32{0}, [1]u32{}
	lane_sweep_pred(&dst[0], base[:], prev[:], 63, S, .Delta)
	testing.expect_value(t, dst[0], 0)
	testing.expect_value(t, lane_pred(base[0], prev[0], 63 << 16, S, .Delta), 1 << 25)
}
