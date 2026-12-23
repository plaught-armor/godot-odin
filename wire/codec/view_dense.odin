package codec

// The dense tracked-id layout: per kind, the flags H, X, P and U as four bitsets over max_n, so
// the encoder finds candidates a word at a time. Taken by kinds whose hold cap is a large share
// of max_n (DENSE_MIN_PERCENT); the sparse list in view.odin serves the rest. Both layouts keep
// the same rules: tracked means H or P, and an id leaves when it has neither.

import "base:intrinsics"

@(private)
words_count :: proc "contextless" (w: []u64) -> (n: int) {
	for x in w { n += int(intrinsics.count_ones(x)) }
	return
}

@(private)
dense_flags :: proc "contextless" (pk: ^Peer_Kind, id: u32) -> u8 {
	wi, sh := id >> 6, id & 63
	f := u8(pk.h[wi] >> sh) & 1
	f |= (u8(pk.x[wi] >> sh) & 1) << 1
	f |= (u8(pk.p[wi] >> sh) & 1) << 2
	f |= (u8(pk.u[wi] >> sh) & 1) << 3
	f |= (u8(pk.e[wi] >> sh) & 1) << 4
	return f
}

#assert(FL_H == 1 && FL_X == 2 && FL_P == 4 && FL_U == 8 && FL_E == 16)

// Drops every hold pk has (peer_destroy).
@(private)
dense_release :: proc(s: ^Server, wk: ^Worker, pk: ^Peer_Kind, k: int) {
	for wi in 0 ..< len(pk.h) {
		for m := pk.h[wi] | pk.p[wi]; m != 0; m &= m - 1 {
			hold_dec(s, wk, k, u32(wi << 6) + u32(intrinsics.count_trailing_zeros(m)))
		}
	}
}

// The ids of the set bits of m, at base, into out from n; returns the new count.
@(private)
put_bits :: #force_inline proc "contextless" (out: []u32, n: int, m: u64, base: u32) -> int #no_bounds_check {
	n := n
	for b := m; b != 0; b &= b - 1 {
		out[n] = base + u32(intrinsics.count_trailing_zeros(b))
		n += 1
	}
	return n
}

// Zeroes the words of bits that sorted ids set: every word once there are as many ids.
@(private)
clear_sorted :: proc "contextless" (bits: []u64, ids: []u32) #no_bounds_check {
	if len(ids) >= len(bits) {
		intrinsics.mem_zero(raw_data(bits), len(bits) * size_of(u64))
		return
	}
	for id in ids { bits[id >> 6] = 0 }
}

// Relevant ids a word, on average, from which find_cands_dense takes S off the list.
@(private)
RUN_IDS :: 8

// find_cands for a dense kind: the same classes as find_cands_sparse, a word at a time. With rp
// the present relevant ids and T = H | P: S rp & ~T, and of H & ~P: D ~rp, D+S rp & X & ~U,
// C rp & ~X & ~U & since. A full's S is every rp id. U first loses the ids that changed since the
// last find_cands, as in find_cands.
@(private)
find_cands_dense :: proc(s: ^Server, wk: ^Worker, p: ^Peer, pk: ^Peer_Kind, k: int, cur: ^Snap, full: bool) {
	v := wk
	pres := cur.kinds[k].present
	w := len(pres)
	ch := tick_words(s.view.since[k], w, p.cands_tick)
	at := v.kind_at[k]
	cs := v.cand[int(Op.S) * v.sum_n + at:]
	cd := v.cand[int(Op.D) * v.sum_n + at:]
	cds := v.cand[int(Op.DS) * v.sum_n + at:]
	cc := v.cand[int(Op.C) * v.sum_n + at:]
	ns, nd, nds, nc := 0, 0, 0, 0
	// The relevant list as bits, in scratch (zero between uses); nil relevant is every id. With a
	// list, S comes straight off it, in order, as in find_cands_sparse: cheaper than the bits.
	rel := pk.relevant
	rb := pres
	h, x, pp, u := pk.h[:w], pk.x[:w], pk.p[:w], pk.u[:w]
	if full {
		#no_bounds_check for wi in 0 ..< w {
			u[wi] &~= ch[wi]
		}
		if rel == nil {
			#no_bounds_check for wi in 0 ..< w { ns = put_bits(cs, ns, pres[wi], u32(wi << 6)) }
		} else {
			#no_bounds_check for id in rel {
				cs[ns] = id
				ns += int(pres[id >> 6] >> (id & 63) & 1)
			}
		}
	} else {
		// A dense list (RUN_IDS ids a word on average) goes a word's run of ids at a time: S off
		// the list, and the run's bits into scratch, gathered in a register and stored once. A
		// sparser list's runs are too short for that loop to predict: its bits go in one at a
		// time and S comes off the words below.
		listed := false
		if rel != nil {
			rb = v.scr[:w]
			if len(rel) >= RUN_IDS * w {
				listed = true
				i := 0
				#no_bounds_check for i < len(rel) {
					wi := rel[i] >> 6
					m := pres[wi] &~ (h[wi] | pp[wi])
					bits: u64
					for i < len(rel) && rel[i] >> 6 == wi {
						id := rel[i]
						cs[ns] = id
						ns += int(m >> (id & 63) & 1)
						bits |= u64(1) << (id & 63)
						i += 1
					}
					rb[wi] = bits
				}
			} else {
				#no_bounds_check for id in rel { rb[id >> 6] |= u64(1) << (id & 63) }
			}
		}
		since := tick_words(s.view.since[k], w, p.acked)
		#no_bounds_check for wi in 0 ..< w {
			r := rb[wi] & pres[wi]
			hw, pw := h[wi], pp[wi]
			if r | hw | pw == 0 { continue }
			uu := u[wi] &~ ch[wi]
			u[wi] = uu
			base := u32(wi << 6)
			held := hw &~ pw
			rest := held & r &~ uu
			if !listed { ns = put_bits(cs, ns, r &~ (hw | pw), base) }
			nd = put_bits(cd, nd, held &~ r, base)
			nds = put_bits(cds, nds, rest & x[wi], base)
			nc = put_bits(cc, nc, rest &~ x[wi] & since[wi], base)
		}
	}
	if rel != nil && !full { clear_sorted(rb, rel) }
	cn := v.cand_n[k * len(Op):][:len(Op)]
	cn[Op.S], cn[Op.D], cn[Op.DS], cn[Op.C] = ns, nd, nds, nc
}

// commit_ops for one run of a dense kind: S sets P, entering untracked ids; D sets P; D+S and C
// set U.
@(private)
dense_commit :: proc(s: ^Server, wk: ^Worker, pk: ^Peer_Kind, k: int, op: Op, run: []u32) {
	#no_bounds_check switch op {
	case .S:
		if pk.n == 0 {
			// Nothing tracked (a new client's full): every id enters.
			holds_add(s, wk, k, run)
			or_bits(pk.p, run)
			pk.n = len(run)
			assert(pk.n <= pk.cap, "wire: codec: S past the hold cap")
			return
		}
		// The untracked ids, gathered without a branch while P still lacks them; then the bits,
		// then their holds in one pass.
		fresh := wk.cand[:len(run)]
		nf := 0
		for id in run {
			fresh[nf] = id
			nf += int((pk.h[id >> 6] | pk.p[id >> 6]) >> (id & 63) & 1 == 0)
		}
		or_bits(pk.p, run)
		holds_add(s, wk, k, fresh[:nf])
		pk.n += nf
		assert(pk.n <= pk.cap, "wire: codec: S past the hold cap")
	case .D:
		or_bits(pk.p, run)
	case .DS, .C:
		or_bits(pk.u, run)
	}
}

// A hold more on each of ids, in one pass.
@(private)
holds_add :: proc(s: ^Server, wk: ^Worker, k: int, ids: []u32) {
	if !wk.direct {
		for id in ids { log_hold(wk, u32(k) << 25 | id) }
		return
	}
	holds := s.view.holds[k]
	wrapped := false
	#no_bounds_check for id in ids {
		holds[id] += 1
		wrapped |= holds[id] == 0
	}
	assert(!wrapped, "wire: codec: more than 65535 clients hold one id")
}

// Sets the bits of run's ids in w. A run of RUN_IDS ids a word on average is ascending in long
// stretches, so its bits gather per word in a register rather than in a chain of stores to one
// word; a sparser run would mispredict the word change, so its ids go in one at a time.
@(private)
or_bits :: proc "contextless" (w: []u64, run: []u32) #no_bounds_check {
	if len(run) == 0 { return }
	if len(run) < RUN_IDS * len(w) {
		for id in run { w[id >> 6] |= u64(1) << (id & 63) }
		return
	}
	wi := run[0] >> 6
	acc: u64
	for id in run {
		if id >> 6 != wi {
			w[wi] |= acc
			wi, acc = id >> 6, 0
		}
		acc |= u64(1) << (id & 63)
	}
	w[wi] |= acc
}

// fold_delta for one op's ids of a dense kind. A fly run is one or two ascending segments, so its
// ids gather per word: the bits of one word go in a mask and its flags change once a word. A group
// ends at a word change or where the ids stop ascending (a segment break inside one word), so
// hold_dec still runs in run order: the order ids are freed in stays the per-id order.
@(private)
dense_fold :: proc(s: ^Server, wk: ^Worker, pk: ^Peer_Kind, k: int, op: Op, run: []u32, later: []u64, applied: bool) {
	if len(run) == 0 { return }
	wi, prev := run[0] >> 6, run[0]
	bm := u64(1) << (prev & 63)
	#no_bounds_check for id in run[1:] {
		// A repeat starts a group of its own, where the in-flight assert sees it.
		if id >> 6 != wi || id <= prev {
			dense_fold_word(s, wk, pk, k, op, wi, bm, later, applied)
			wi, bm = id >> 6, 0
		}
		bm |= u64(1) << (id & 63)
		prev = id
	}
	dense_fold_word(s, wk, pk, k, op, wi, bm, later, applied)
}

// dense_fold for the ids of bm in word wi, all of one op.
@(private)
dense_fold_word :: #force_no_inline proc(s: ^Server, wk: ^Worker, pk: ^Peer_Kind, k: int, op: Op, wi: u32, bm: u64, later: []u64, applied: bool) #no_bounds_check {
	base := wi << 6
	switch op {
	case .S:
		assert(pk.p[wi] & bm == bm, "wire: codec: an S in flight for an untracked id")
		pk.p[wi] &~= bm
		if applied {
			pk.h[wi] |= bm
			pk.x[wi] &~= bm
			return
		}
		sel := bm &~ pk.h[wi]
		pk.x[wi] &~= sel
		pk.u[wi] &~= sel
		pk.n -= int(intrinsics.count_ones(sel))
		for m := sel; m != 0; m &= m - 1 { hold_dec(s, wk, k, base + u32(intrinsics.count_trailing_zeros(m))) }
	case .D:
		assert(pk.p[wi] & bm == bm, "wire: codec: a D in flight for an untracked id")
		pk.p[wi] &~= bm
		if !applied { return }
		pk.h[wi] &~= bm
		pk.e[wi] &~= bm
		pk.x[wi] &~= bm
		pk.u[wi] &~= bm
		pk.n -= int(intrinsics.count_ones(bm))
		for m := bm; m != 0; m &= m - 1 { hold_dec(s, wk, k, base + u32(intrinsics.count_trailing_zeros(m))) }
	case .DS, .C:
		// A D adopted since dropped the id: nothing left to mark.
		live := bm & (pk.h[wi] | pk.p[wi])
		pk.u[wi] &~= live &~ later[wi]
		if applied { pk.x[wi] &~= live }
	}
}

// fold_x for one tick of a dense kind: X |= H & changed(t); past the ring every held id.
@(private)
dense_fold_x :: proc(s: ^Server, pk: ^Peer_Kind, k: int, t: u32) {
	if s.tick - t >= SNAP_RING {
		for &xw, wi in pk.x { xw |= pk.h[wi] }
		return
	}
	ch := tick_words(s.view.changed[k], len(pk.h), t)
	#no_bounds_check for &xw, wi in pk.x { xw |= pk.h[wi] & ch[wi] }
}

// fold_full for a dense kind: the client holds exactly run, fresh; hold counts follow the change.
@(private)
dense_fold_full :: proc(s: ^Server, wk: ^Worker, pk: ^Peer_Kind, k: int, run: []u32) {
	assert(len(run) <= pk.cap, "wire: codec: a full past the hold cap")
	w := len(pk.h)
	nb := wk.scr[:w]
	#no_bounds_check for id in run { nb[id >> 6] |= u64(1) << (id & 63) }
	#no_bounds_check for wi in 0 ..< w {
		t, now := pk.h[wi] | pk.p[wi], nb[wi]
		base := u32(wi << 6)
		for m := t &~ now; m != 0; m &= m - 1 { hold_dec(s, wk, k, base + u32(intrinsics.count_trailing_zeros(m))) }
		for m := now &~ t; m != 0; m &= m - 1 { hold_inc(s, wk, k, base + u32(intrinsics.count_trailing_zeros(m))) }
		pk.h[wi] = now
		pk.x[wi], pk.p[wi], pk.u[wi], pk.e[wi] = 0, 0, 0, 0
		nb[wi] = 0
	}
	pk.n = len(run)
}
