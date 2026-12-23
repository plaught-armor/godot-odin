package watch

import "core:math"
import "core:testing"

// The score against the exact one of the Lean model (Oracle.lean), and init's limit against the K that
// honest_flags asks for. tools/proofs.sh puts this file and the vectors into a copy of the package.
@(private = "file") Vec :: struct { signal, honest, cheat, hourly, hours, signals, k, i, hit, raised, score: u32 }
@(private = "file") VECS := #load("vectors.bin", []Vec)

@(private = "file")
begin :: proc(t: ^testing.T, w: ^Watch, v: Vec) {
	s := Signal(v.signal)
	cfg := config_default(60, 1)
	cfg.flag_hours = f32(v.hours)
	if v.signals == 1 { cfg.signals = {s} }
	cfg.odds[s] = {f32(v.honest) / 1e6, f32(v.cheat) / 1e6, f32(v.hourly)}
	testing.expect(t, init(w, cfg, 1, context.allocator))
	testing.expect_value(t, card(w.signals), int(v.signals))
	k := f64(v.k) / 1e6
	testing.expectf(t, abs(math.exp(f64(w.limit[s]) / 2) - k) < 1e-5 * k, "%v: limit %v, K %v", s, w.limit[s], k)
}

@(test)
flag_oracle :: proc(t: ^testing.T) {
	w: Watch
	bad, raised := 0, u32(0)
	for v, n in VECS {
		s := Signal(v.signal)
		if v.i == 0 {
			if n > 0 { destroy(&w) }
			begin(t, &w, v)
		}
		w.flags_n = 0
		trial(&w, s, 0, v.hit == 1)
		c := w.scores[0][s]
		if c.count != v.raised || abs(f64(c.score) - f64(v.score) / 1e6) > 1e-3 { bad += 1 }
		raised += u32(w.flags_n)
	}
	destroy(&w)
	testing.expectf(t, bad == 0, "%d of %d trials differ", bad, len(VECS))
	testing.expectf(t, raised > 1000, "only %d flags in %d trials", raised, len(VECS))
}

// The first six cases of the oracle are config_default's odds.
@(test)
flag_defaults :: proc(t: ^testing.T) {
	cfg := config_default(60, 1)
	seen: bit_set[Signal]
	for v in VECS {
		s := Signal(v.signal)
		if s in seen { continue }
		seen += {s}
		testing.expect_value(t, cfg.odds[s], Odds{f32(v.honest) / 1e6, f32(v.cheat) / 1e6, f32(v.hourly)})
		testing.expect_value(t, cfg.flag_hours, f32(v.hours))
	}
	testing.expect_value(t, seen, ~bit_set[Signal]{})
}
