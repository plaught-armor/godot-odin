package codec

// The server's per-client view: what a client holds, what is in flight to it, and the budget its
// packets spend. One encoder for every game: with no relevance set and no budget a client gets
// every present entity, as fast as the 64 KiB message cap allows.
//
// Per kind, per client, max_n bits each:
//   relevant: set by the game (wire/interest makes them); nil for every id.
//   h: held by the client at acked, the newest tick it acked (exact under loss and reorder).
//   x: held but stale: the client's value differs from the server's at acked.
//   p: a presence op (S or D) is in flight, fate unknown; the id gets no other op meanwhile.
//   u: a refresh (D+S) or C is in flight and the id has not changed since.
//
// A packet at tick T against base a = acked lists, in this order while the budget lasts:
//   leave   (D):   h & ~(relevant & present) & ~p
//   enter   (S):   relevant & present & ~h & ~p
//   refresh (D+S): h & relevant & present & x & ~p & ~u, every field, absolute
//   fresh   (C):   h & relevant & present & ~x & ~p & ~u & changed(a+1..T), a delta against ring[a]
// Each class walks its own cursor, which never restarts, so every candidate goes out within a
// bounded number of ticks; a lost S or D rewinds its class's cursor to the id, so retries go first.
//
// The client applies an increasing subsequence of the packets and acks the newest with a mask
// of the 32 before (Ack). server_ack folds each packet whose fate it learns, in tick order, the
// way the client applied it, so h and x stay exact. Every packet's fate is known within FLY ticks
// of sending: if a packet goes FLY ticks unacked, or the client falls SNAP_RING ticks behind, or
// at join, the client gets a full snapshot of what fits, and no deltas until one is applied.
//
// Ids: a despawned id stays out of the free list while any client holds it (h | p), counted per
// id across clients, and enters it once the last holder adopted its D or dropped.

import "base:intrinsics"
import "core:mem"
import "core:slice"
import "../bits"
import "../endpoint"

FLY :: 32 // packets in flight per client; the ack mask covers them
FLY_OP_BITS :: 20 // the cap on ops per packet is cap_bits / FLY_OP_BITS (in-flight memory)
SNAP_HEADER_BITS :: 32 + SNAP_BACK_BITS

@(private)
Op :: enum u8 {S, D, DS, C}

@(private)
CLASS_OPS :: [4]Op{.D, .S, .DS, .C}

Peer_Kind :: struct {
	relevant:   []u64, // the game's: nil for every id; else max_n bits, read at each encode
	h, x, p, u: []u64,
	cursor:     [Op]int,
	rewind:     [Op]int, // within one fold: how far back a lost op moves the cursor
}

Peer_Stats :: struct {
	fulls:       int, // full snapshots sent
	fate_lost:   int, // packets FLY ticks unacked: a full followed
	trims:       int, // packets re-encoded smaller to fit the cap
	ops:         [Op]int, // ops sent
	lost:        [Op]int, // ops whose packet was not applied
}

// The server's state for one client (peer_init, peer_destroy).
Peer :: struct {
	kinds:      []Peer_Kind,
	acked:      u32, // the newest tick the client acked and the server folded, 0 for none
	full_tick:  u32, // the newest full snapshot in flight while need_full, 0 for none
	need_full:  bool,
	lost_below: u32, // acks of untracked ticks below this are of dropped packets, not bogus
	fly_tick:   [FLY]u32, // the packet in each slot, 0 for a free slot; tick t at t % FLY
	fly_full:   [FLY]bool,
	fly_n:      []i32, // FLY x kinds x Op: the ids of each op in each packet
	fly_ids:    []u32, // FLY x cap_ids, a slot's ids by kind, then op
	cap_ids:    int,
	cap:        int, // the packet cap in bits, overhead included
	overhead:   int, // bits each packet costs outside the snapshot (endpoint header, AEAD tag)
	rate:       int, // ticks a second, 0 for no budget
	per_tick:   int, // credit a tick, bits x rate
	credit:     int, // bits x rate, at most cap x rate
	est_scale:  f32, // actual over estimated op bits, from the last packet
	stats:      Peer_Stats,
	words:      []u64,
	allocator:  mem.Allocator,
}

// Server-side state for views, owned by Server.
@(private)
View_Server :: struct {
	holds:   [][]u16, // per kind, per id: clients holding it (h | p)
	waiting: [][]u64, // per kind: despawned, held, not yet free
	changed: [][]u64, // per kind: SNAP_RING x words, the ids whose values changed at tick t
	since:   [][]u64, // per kind: SNAP_RING x words, changed(t+1..tick) for each ring tick t
	sel_id:  []u32,
	sel_tag: []u8, // kind << 2 | op
	sum_n:   int,
	// One encode's active words per kind, ascending: words where h or relevant has a bit, the
	// only words with candidates. act_from[k] is kind k's start, act_n[k] its count.
	act:      []u32,
	act_from: []int,
	act_n:    []int,
	// Each class's candidate words over the active words, len(Op) runs of sum_w; cand_ops[k] has
	// a bit for each class with any candidate in kind k.
	cand:     []u64,
	cand_ops: []u8,
	sum_w:    int,
	// Kinds whose masks a full filled in one dense pass, a bit each: commit clears them all.
	dense: u64,
}

@(private)
view_server_init :: proc(s: ^Server) -> bool {
	v := &s.view
	nk := len(s.codec.kinds)
	errs: [8]mem.Allocator_Error
	v.holds, errs[0] = make([][]u16, nk, s.allocator)
	v.waiting, errs[1] = make([][]u64, nk, s.allocator)
	v.changed, errs[2] = make([][]u64, nk, s.allocator)
	v.since, errs[3] = make([][]u64, nk, s.allocator)
	for e in errs[:4] { if e != nil { return false } }
	for k in 0 ..< nk {
		n := s.max_n[k]
		w := (n + 63) / 64
		v.sum_n += n
		v.holds[k], errs[0] = make([]u16, n, s.allocator)
		v.waiting[k], errs[1] = make([]u64, w, s.allocator)
		v.changed[k], errs[2] = make([]u64, SNAP_RING * w, s.allocator)
		v.since[k], errs[3] = make([]u64, SNAP_RING * w, s.allocator)
		for e in errs[:4] { if e != nil { return false } }
	}
	v.sel_id, errs[5] = make([]u32, v.sum_n, s.allocator)
	v.sel_tag, errs[6] = make([]u8, v.sum_n, s.allocator)
	sum_w := 0
	for n in s.max_n { sum_w += (n + 63) / 64 }
	v.act, errs[7] = make([]u32, sum_w, s.allocator)
	v.act_from, errs[0] = make([]int, nk, s.allocator)
	v.act_n, errs[1] = make([]int, nk, s.allocator)
	v.cand, errs[2] = make([]u64, sum_w * len(Op), s.allocator)
	v.cand_ops, errs[3] = make([]u8, nk, s.allocator)
	v.sum_w = sum_w
	for e in errs { if e != nil { return false } }
	return true
}

@(private)
view_server_destroy :: proc(s: ^Server) {
	v := &s.view
	for k in 0 ..< len(v.holds) {
		delete(v.holds[k], s.allocator)
		delete(v.waiting[k], s.allocator)
		delete(v.changed[k], s.allocator)
		delete(v.since[k], s.allocator)
	}
	delete(v.holds, s.allocator)
	delete(v.waiting, s.allocator)
	delete(v.changed, s.allocator)
	delete(v.since, s.allocator)
	delete(v.sel_id, s.allocator)
	delete(v.sel_tag, s.allocator)
	delete(v.act, s.allocator)
	delete(v.act_from, s.allocator)
	delete(v.act_n, s.allocator)
	delete(v.cand, s.allocator)
	delete(v.cand_ops, s.allocator)
}

@(private)
tick_words :: #force_inline proc "contextless" (all: []u64, words: int, t: u32) -> []u64 {
	return all[int(t % SNAP_RING) * words:][:words]
}

// After a capture: which ids changed at the new tick, and changed-since for every ring tick.
@(private)
view_capture :: proc(s: ^Server, k: int, cur, prev: ^Snap_Kind) {
	kd := &s.codec.kinds[k]
	sc := &s.scratch[k]
	n := s.max_n[k]
	w := len(cur.present)
	t := s.tick
	kd.diff(cur.blk, prev.blk, n, nil, sc.masks)
	ch := tick_words(s.view.changed[k], w, t)
	for wi in 0 ..< w {
		ms := sc.masks[wi << 6:][:min(64, n - (wi << 6))]
		word: u64
		#no_bounds_check for mask, b in ms { word |= u64(mask != 0) << uint(b) }
		ch[wi] = word
		mem.zero_slice(ms)
	}
	for back in u32(1) ..< SNAP_RING {
		if back >= t { break }
		sn := tick_words(s.view.since[k], w, t - back)
		for wi in 0 ..< w { sn[wi] |= ch[wi] }
	}
	mem.zero_slice(tick_words(s.view.since[k], w, t))
}

@(private)
hold_inc :: #force_inline proc(s: ^Server, k: int, id: u32) {
	h := &s.view.holds[k][id]
	assert(h^ < max(u16), "wire: codec: more than 65535 clients hold one id")
	h^ += 1
}

@(private)
hold_dec :: proc(s: ^Server, k: int, id: u32) {
	h := &s.view.holds[k][id]
	assert(h^ > 0, "wire: codec: a hold count went below zero")
	h^ -= 1
	if h^ == 0 && id_has(s.view.waiting[k], id) {
		s.view.waiting[k][id >> 6] &~= u64(1) << (id & 63)
		id_free(&s.ids[k], id, s.tick + 1)
	}
}

// Ids still held by clients after their despawn, per kind: they are not free yet.
held_despawned :: proc(s: ^Server, kind: int) -> int {
	n := 0
	for w in s.view.waiting[kind] { n += int(intrinsics.count_ones(w)) }
	return n
}

// bytes_per_second 0 for no budget. tick_rate is the server's ticks a second; overhead_bytes what
// each packet costs outside the snapshot (the endpoint's header and AEAD tag).
peer_init :: proc(s: ^Server, p: ^Peer, bytes_per_second := 0, tick_rate := 60, overhead_bytes := 0) -> bool {
	p^ = {allocator = s.allocator, est_scale = 1}
	nk := len(s.codec.kinds)
	total := 0
	for n in s.max_n { total += 4 * ((n + 63) / 64) }
	err1, err2, err3: mem.Allocator_Error
	p.kinds, err1 = make([]Peer_Kind, nk, s.allocator)
	p.words, err2 = make([]u64, total, s.allocator)
	p.fly_n, err3 = make([]i32, FLY * nk * len(Op), s.allocator)
	if err1 != nil || err2 != nil || err3 != nil {
		peer_destroy(s, p)
		return false
	}
	at := 0
	for n, k in s.max_n {
		w := (n + 63) / 64
		pk := &p.kinds[k]
		pk.h = p.words[at:][:w]
		pk.x = p.words[at + w:][:w]
		pk.p = p.words[at + 2 * w:][:w]
		pk.u = p.words[at + 3 * w:][:w]
		at += 4 * w
	}
	if _, _, ok := set_budget(s, p, bytes_per_second, tick_rate, overhead_bytes); !ok {
		peer_destroy(s, p)
		return false
	}
	return true
}

// The bytes p holds: four bitsets per kind and the in-flight lists. A budget of B bytes a tick
// holds FLY x 8B / FLY_OP_BITS ids in flight; no budget holds as many as MAX_MESSAGE allows.
peer_memory :: proc "contextless" (p: ^Peer) -> int {
	return len(p.kinds) * size_of(Peer_Kind) + len(p.words) * 8 + len(p.fly_n) * 4 + len(p.fly_ids) * 4
}

// The bytes the server's view state holds, past its peers.
view_memory :: proc "contextless" (s: ^Server) -> int {
	v := &s.view
	b := len(v.sel_id) * 5
	for k in 0 ..< len(v.holds) { b += len(v.holds[k]) * 2 + (len(v.waiting[k]) + len(v.changed[k]) + len(v.since[k])) * 8 }
	return b
}

// Releases the client's holds: ids only it held and that despawned become free.
peer_destroy :: proc(s: ^Server, p: ^Peer) {
	if p.words != nil {
		for &pk, k in p.kinds {
			for wi in 0 ..< len(pk.h) {
				for m := pk.h[wi] | pk.p[wi]; m != 0; m &= m - 1 {
					hold_dec(s, k, u32(wi << 6) + u32(intrinsics.count_trailing_zeros(m)))
				}
			}
		}
	}
	delete(p.kinds, p.allocator)
	delete(p.words, p.allocator)
	delete(p.fly_n, p.allocator)
	delete(p.fly_ids, p.allocator)
	p^ = {}
}

// The fewest bits a packet cap may be: the overhead and the largest single op (D+S of the largest
// kind), so one op always fits.
packet_floor :: proc "contextless" (s: ^Server, overhead_bytes: int) -> int {
	ent := 0
	for kd, k in s.codec.kinds {
		lanes := kd.lanes[0] + kd.lanes[1] + kd.lanes[2]
		idb := int(s.maps[k].bits)
		// three id sets (form bit, gamma count, k, one coded gap), mask, values with width headers
		e := 3 * (1 + 3 + 5) + 2 * (2 * idb + 2) + 1 + kd.fields + kd.full_bits + 7 * lanes
		ent = max(ent, e)
	}
	return overhead_bytes * 8 + SNAP_HEADER_BITS + len(s.codec.kinds) + 7 + ent
}

// Sets p's budget: bytes_per_second 0 for none. The cap is one tick's credit, raised to
// packet_floor when under it (clamped true: the caller logs it, naming the client); credit carries
// over up to one cap, so a rate under the floor still sends, a packet every few ticks. Returns the
// cap in bytes; ok false, with nothing changed, when the in-flight lists cannot be allocated.
set_budget :: proc(s: ^Server, p: ^Peer, bytes_per_second, tick_rate, overhead_bytes: int) -> (cap_bytes: int, clamped, ok: bool) {
	assert(bytes_per_second >= 0 && tick_rate >= 1 && overhead_bytes >= 0, "wire: codec.set_budget: a negative budget or overhead, or no tick rate")
	most := endpoint.MAX_MESSAGE * 8 + overhead_bytes * 8
	cap := most
	floor := packet_floor(s, overhead_bytes)
	if bytes_per_second != 0 {
		want := (bytes_per_second * 8 + tick_rate - 1) / tick_rate
		clamped = want < floor
		cap = min(max(want, floor), most)
	}
	ids := min(cap / FLY_OP_BITS, s.view.sum_n)
	if ids != p.cap_ids {
		fresh, err := make([]u32, FLY * ids, p.allocator)
		if err != nil { return 0, false, false }
		delete(p.fly_ids, p.allocator)
		p.fly_ids, p.cap_ids = fresh, ids
		lose_flight(p, s.tick)
	}
	p.cap, p.overhead = cap, overhead_bytes * 8
	p.rate = tick_rate if bytes_per_second != 0 else 0
	p.per_tick = bytes_per_second * 8
	p.credit = cap * p.rate
	return (cap + 7) / 8, clamped, true
}

// Forgets every packet in flight (its fate can no longer be learned); a full snapshot follows.
// p and the hold counts keep their bits until that full is applied.
@(private)
lose_flight :: proc(p: ^Peer, now: u32) {
	busy := false
	for t in p.fly_tick { busy ||= t != 0 }
	p.fly_tick = {}
	p.fly_full = {}
	p.lost_below = now + 1
	p.full_tick = 0
	if busy || p.acked != 0 { p.need_full = true }
}

// Ids the client holds that are stale, per kind: refreshes waiting for budget.
peer_stale :: proc(p: ^Peer, kind: int) -> int {
	n := 0
	for w in p.kinds[kind].x { n += int(intrinsics.count_ones(w)) }
	return n
}

@(private)
fly_list :: proc "contextless" (p: ^Peer, slot, k: int, op: Op) -> []u32 {
	nk := len(p.kinds)
	at := 0
	base := slot * nk * len(Op)
	for i in 0 ..< k * len(Op) + int(op) { at += int(p.fly_n[base + i]) }
	return p.fly_ids[slot * p.cap_ids + at:][:p.fly_n[base + k * len(Op) + int(op)]]
}

@(private)
present_word :: #force_inline proc "contextless" (ck: ^Snap_Kind, rel: []u64, wi: int) -> u64 #no_bounds_check { return ck.present[wi] & rel[wi] }

// The estimated bits of one op of kind k, before est_scale.
@(private)
op_estimate :: #force_inline proc "contextless" (s: ^Server, k: int, op: Op) -> f32 {
	kd := &s.codec.kinds[k]
	lanes := kd.lanes[0] + kd.lanes[1] + kd.lanes[2]
	idb := 2 * int(s.maps[k].bits) + 2
	vals := 1 + kd.fields + kd.full_bits + lanes
	switch op {
	case .D: return f32(idb)
	case .S, .C: return f32(idb + vals)
	case .DS: return f32(2 * idb + vals)
	}
	return 0
}

// Picks ops into sel_id and sel_tag while the estimate fits budget bits; C masks are left in
// scratch masks. Returns how many and their estimated bits.
@(private)
select_ops :: proc(s: ^Server, p: ^Peer, cur, base: ^Snap, full: bool, budget: f32) -> (count: int, used: f32) {
	v := &s.view
	v.dense = 0
	// Every class's candidates in one pass over the active words, with rp the present relevant ids
	// and ~p the ids no packet in flight carries an op for: S ~h & rp, D h & ~rp, D+S h & rp & x &
	// ~u, C h & rp & ~x & ~u & since (changed after acked).
	for &pk, k in p.kinds {
		ck := &cur.kinds[k]
		rel := pk.relevant if pk.relevant != nil else ck.present
		from := v.act_from[k]
		act := v.act[from:][:v.act_n[k]]
		cs := v.cand[from:]
		any: [len(Op)]u64
		if full {
			#no_bounds_check for wi, j in act {
				m := present_word(ck, rel, int(wi))
				cs[j] = m
				any[Op.S] |= m
			}
		} else {
			since := tick_words(v.since[k], len(pk.h), p.acked)
			sw := v.sum_w
			#no_bounds_check for wi, j in act {
				w := int(wi)
				rp := ck.present[w] & rel[w]
				h, x, live := pk.h[w], pk.x[w], ~pk.p[w]
				ss := ~h & rp & live
				d := h & ~rp & live
				ds := h & rp & x & live & ~pk.u[w]
				c := h & rp & ~x & live & ~pk.u[w] & since[w]
				cs[j] = ss
				cs[j + sw] = d
				cs[j + 2 * sw] = ds
				cs[j + 3 * sw] = c
				any[Op.S] |= ss
				any[Op.D] |= d
				any[Op.DS] |= ds
				any[Op.C] |= c
			}
		}
		ops: u8
		for a, op in any { ops |= u8(a != 0) << uint(op) }
		v.cand_ops[k] = ops
	}
	for op in CLASS_OPS {
		if full && op != .S { continue }
		for &pk, k in p.kinds {
			if v.cand_ops[k] & (u8(1) << uint(op)) == 0 { continue }
			n := s.max_n[k]
			ck := &cur.kinds[k]
			est := op_estimate(s, k, op) * p.est_scale
			start := pk.cursor[op] % n
			sw, sb := start >> 6, uint(start & 63)
			sc := &s.scratch[k]
			// The active words from the cursor's word on, then from the first up to it, whose
			// bits below the cursor go last.
			act := v.act[v.act_from[k]:][:v.act_n[k]]
			cands := v.cand[int(op) * v.sum_w + v.act_from[k]:][:len(act)]
			na := len(act)
			if na == 0 { continue }
			// A full that sends most of a kind diffs all its slots in one pass, which vectorizes,
			// rather than a word at a time. Absent slots are zero, so their masks are too.
			if full && pk.relevant == nil && est * f32(present_count(ck.present)) <= budget {
				s.codec.kinds[k].diff(ck.blk, nil, n, nil, sc.masks)
				v.dense |= u64(1) << uint(k)
			}
			dense := v.dense & (u64(1) << uint(k)) != 0
			j0, _ := slice.binary_search(act, u32(sw))
			if j0 == na { j0 = 0 }
			tag := u8(k << 2) | u8(op)
			diff := op != .D && !dense
			// In chunks of about what the budget has room for: the candidate ids in cursor order,
			// then their masks in one diff (S and D+S against zero, the fields to send; C against
			// the base, where an id whose values came back to the base's is no change), then the
			// ops that fit.
			i := 0
			for i <= na {
				room := min(p.cap_ids - count, int((budget - used) / est) + 1)
				if room <= 0 { return }
				nb := 0
				#no_bounds_check for ; i <= na && nb < room; i += 1 {
					idx := j0 + i
					if idx >= na { idx -= na }
					wi := int(act[idx])
					if i == na && wi != sw { i += 1; break }
					m := cands[idx]
					if wi == sw {
						if i == 0 { m &= ~u64(0) << sb }
						if i == na { m &= (u64(1) << sb) - 1 }
					}
					id0 := u32(wi << 6)
					for ; m != 0; m &= m - 1 {
						sc.c[nb] = id0 + u32(intrinsics.count_trailing_zeros(m))
						nb += 1
					}
				}
				if nb == 0 { continue }
				ids := sc.c[:nb]
				if diff { s.codec.kinds[k].diff(ck.blk, base.kinds[k].blk if op == .C else nil, n, ids, sc.masks) }
				if !(diff && op == .C) && used + est * f32(nb) <= budget && count + nb <= p.cap_ids {
					// The whole chunk fits.
					copy(v.sel_id[count:], ids)
					mem.set(&v.sel_tag[count], tag, nb)
					count += nb
					used += est * f32(nb)
					continue
				}
				#no_bounds_check for id, j in ids {
					if diff && op == .C && sc.masks[id] == 0 { continue }
					if used + est > budget || count == p.cap_ids {
						if diff { for rest in ids[j:] { sc.masks[rest] = 0 } }
						return
					}
					v.sel_id[count] = id
					v.sel_tag[count] = tag
					count += 1
					used += est
				}
			}
		}
	}
	return
}

// Writes the packet of the first count selected ops; returns its bytes, or -1 past MAX_MESSAGE.
@(private)
encode_ops :: proc(s: ^Server, p: ^Peer, cur, base: ^Snap, full: bool, count: int) -> int {
	v := &s.view
	w := bits.writer(s.out)
	bits.put(&w, cur.tick, 32)
	bits.put(&w, 0 if full else cur.tick - p.acked, SNAP_BACK_BITS)
	for k in s.codec.wire_order {
		kd := &s.codec.kinds[k]
		sc := &s.scratch[k]
		// Each class is one run of the selection (see commit_ops).
		ns, nd, nc := 0, 0, 0
		for i := 0; i < count; {
			j := run_end(v.sel_tag[:count], i)
			if int(v.sel_tag[i] >> 2) == k {
				run := v.sel_id[i:j]
				switch Op(v.sel_tag[i] & 3) {
				case .S: ns += copy(sc.s[ns:], run)
				case .D: nd += copy(sc.d[nd:], run)
				case .DS:
					ns += copy(sc.s[ns:], run)
					nd += copy(sc.d[nd:], run)
				case .C: nc += copy(sc.c[nc:], run)
				}
			}
			i = j
		}
		if ns + nd + nc == 0 {
			bits.put(&w, 0, 1)
			continue
		}
		bits.put(&w, 1, 1)
		m := s.maps[k]
		bits.ids_put(&w, m, sc.s[:ns], s.bits, sc.s)
		bits.ids_put(&w, m, sc.d[:nd], s.bits, sc.d)
		bits.ids_put(&w, m, sc.c[:nc], s.bits, sc.c)
		prev: u64
		lw := w // in registers: see lane_put
		for list in ([2][]u32{sc.s[:ns], sc.c[:nc]}) {
			for id in list {
				mask := sc.masks[id]
				if mask == prev {
					bits.put(&lw, 1, 1)
					continue
				}
				bits.put(&lw, 0, 1)
				mask_put(&lw, mask, kd.fields)
				prev = mask
			}
		}
		w = lw
		kd.put(&w, cur.kinds[k].blk, nil if full else base.kinds[k].blk, s.max_n[k], sc.s[:ns], sc.c[:nc], sc.masks)
	}
	n, ok := bits.finish(&w)
	return n if ok else -1
}

// Encodes the newest tick for p within its budget: a delta against p.acked, or a full snapshot
// of what fits (at join, after a lost fate, or SNAP_RING ticks behind). pkt is nil when the
// budget has no room yet or a full is in flight; it is valid until the next encode; full picks
// its channel.
server_encode :: proc(s: ^Server, p: ^Peer) -> (pkt: []u8, full: bool) {
	assert(s.tick != 0, "codec.server_encode before the first capture")
	v := &s.view
	t := s.tick
	cur := &s.ring[t % SNAP_RING]
	at := 0
	for &pk, k in p.kinds {
		ch := tick_words(v.changed[k], len(pk.u), t)
		rel := pk.relevant if pk.relevant != nil else cur.kinds[k].present
		v.act_from[k] = at
		#no_bounds_check for wi in 0 ..< len(pk.u) {
			pk.u[wi] &~= ch[wi]
			v.act[at] = u32(wi)
			at += int((pk.h[wi] | rel[wi]) != 0)
		}
		v.act_n[k] = at - v.act_from[k]
	}
	if p.rate != 0 { p.credit = min(p.credit + p.per_tick, p.cap * p.rate) }
	for ft in p.fly_tick {
		if ft != 0 && t - ft >= FLY {
			p.stats.fate_lost += 1
			lose_flight(p, t)
			break
		}
	}
	if !p.need_full && (p.acked == 0 || t - p.acked >= SNAP_RING) {
		if p.acked != 0 { s.stats.too_old += 1 }
		// Deltas in flight no longer matter: the full replaces what they did.
		for ft, i in p.fly_tick { if ft != 0 && !p.fly_full[i] { p.fly_tick[i] = 0 } }
		p.lost_below = t + 1
		p.need_full = true
	}
	full = p.need_full
	if full && p.full_tick != 0 && t - p.full_tick < SNAP_RING { return nil, true }
	avail := endpoint.MAX_MESSAGE * 8
	if p.rate != 0 { avail = min(avail, p.credit / p.rate - p.overhead, p.cap - p.overhead) }
	empty := SNAP_HEADER_BITS + len(p.kinds) + 7
	if avail < empty { return nil, full }
	base := ring_find(&s.ring, p.acked) if !full else nil
	count, used := select_ops(s, p, cur, base, full, f32(avail - empty))
	nb := encode_ops(s, p, cur, base, full, count)
	if nb < 0 || nb * 8 > avail {
		p.stats.trims += 1
		lo, hi := 0, count - 1
		for lo < hi {
			mid := (lo + hi + 1) / 2
			if b := encode_ops(s, p, cur, base, full, mid); b >= 0 && b * 8 <= avail { lo = mid } else { hi = mid - 1 }
		}
		for i in lo ..< count { s.scratch[v.sel_tag[i] >> 2].masks[v.sel_id[i]] = 0 }
		count = lo
		nb = encode_ops(s, p, cur, base, full, count)
		assert(nb >= 0 && nb * 8 <= avail, "wire: codec.server_encode: an empty packet past the cap")
	}
	if count > 0 && used > 0 {
		ratio := f32(nb * 8 - empty) / used * p.est_scale
		p.est_scale = clamp(ratio * 1.05, 1.0 / 64, 1)
	}
	commit_ops(s, p, full, count)
	for k in 0 ..< len(p.kinds) {
		if v.dense & (u64(1) << uint(k)) != 0 { mem.zero_slice(s.scratch[k].masks[:s.max_n[k]]) }
	}
	s.stats.bytes_out += nb
	if p.rate != 0 { p.credit -= (nb * 8 + p.overhead) * p.rate }
	if full {
		p.full_tick = t
		p.stats.fulls += 1
		s.stats.fulls += 1
	} else {
		s.stats.deltas += 1
		if nb > endpoint.FRAG_BYTES { s.stats.fragmented += 1 }
	}
	return s.out[:nb], full
}

@(private)
present_count :: proc "contextless" (words: []u64) -> (n: int) {
	for w in words { n += int(intrinsics.count_ones(w)) }
	return
}

// The end of the run of tags equal to tags[i].
@(private)
run_end :: #force_inline proc "contextless" (tags: []u8, i: int) -> int #no_bounds_check {
	j := i + 1
	for j < len(tags) && tags[j] == tags[i] { j += 1 }
	return j
}

// Files the sent ops in the packet's slot and marks them in p and u; clears their masks.
@(private)
commit_ops :: proc(s: ^Server, p: ^Peer, full: bool, count: int) {
	v := &s.view
	nk := len(p.kinds)
	slot := int(s.tick % FLY)
	counts := p.fly_n[slot * nk * len(Op):][:nk * len(Op)]
	for &c in counts { c = 0 } // a few words: no memset call
	for i := 0; i < count; {
		j := run_end(v.sel_tag[:count], i)
		counts[v.sel_tag[i]] += i32(j - i)
		i = j
	}
	offs: [64]i32
	assert(nk * len(Op) <= len(offs), "wire: codec: more than 16 kinds")
	at: i32
	for c, i in counts {
		offs[i] = at
		at += c
	}
	ids := p.fly_ids[slot * p.cap_ids:][:p.cap_ids]
	// select_ops picks each class of each kind in one run, in cursor order: its ids go to the
	// class's place in the slot, and its last id moves the cursor.
	for i := 0; i < count; {
		tag := int(v.sel_tag[i])
		j := run_end(v.sel_tag[:count], i)
		run := v.sel_id[i:j]
		copy(ids[offs[tag]:], run)
		k, op := tag >> 2, Op(tag & 3)
		pk := &p.kinds[k]
		masks := s.scratch[k].masks
		#no_bounds_check switch op {
		case .S:
			for id in run {
				wi, bit := id >> 6, u64(1) << (id & 63)
				if (pk.h[wi] | pk.p[wi]) & bit == 0 { hold_inc(s, k, id) }
				pk.p[wi] |= bit
				masks[id] = 0
			}
		case .D:
			for id in run { pk.p[id >> 6] |= u64(1) << (id & 63) }
		case .DS, .C:
			for id in run {
				pk.u[id >> 6] |= u64(1) << (id & 63)
				masks[id] = 0
			}
		}
		p.stats.ops[op] += j - i
		pk.cursor[op] = (int(run[len(run) - 1]) + 1) % s.max_n[k]
		i = j
	}
	p.fly_tick[slot] = s.tick
	p.fly_full[slot] = full
}

// x |= changed(from+1..to); ticks past the ring mark every held id stale.
@(private)
fold_x :: proc(s: ^Server, p: ^Peer, from, to: u32) {
	if from == 0 { return }
	for t := from + 1; t <= to; t += 1 {
		for &pk, k in p.kinds {
			if s.tick - t >= SNAP_RING {
				copy(pk.x, pk.h)
				continue
			}
			ch := tick_words(s.view.changed[k], len(pk.x), t)
			for wi in 0 ..< len(pk.x) { pk.x[wi] |= ch[wi] }
		}
	}
}

// Takes the client's ack, which rides on its input packet, and folds every packet whose fate it
// tells, in tick order. Refused and counted for a future tick, or for a tick the server never sent
// this client; an ack not past the last one changes nothing.
server_ack :: proc(s: ^Server, p: ^Peer, ack: Ack) -> bool {
	n := ack.newest
	if n > s.tick {
		s.stats.bad_acks += 1
		return false
	}
	if n == 0 || n <= p.acked {
		s.stats.acks += 1
		return true
	}
	if p.fly_tick[n % FLY] != n {
		if n < p.lost_below {
			s.stats.acks += 1
			return true
		}
		s.stats.bad_acks += 1
		return false
	}
	s.stats.acks += 1
	for &pk in p.kinds { pk.rewind = {} }
	f := p.acked
	first := n - FLY if n > FLY else 1
	for t in max(p.acked + 1, first) ..= n {
		slot := int(t % FLY)
		if p.fly_tick[slot] != t { continue }
		applied := t == n || ack.mask & (u32(1) << (n - 1 - t)) != 0
		fold_x(s, p, f, t)
		f = t
		if p.fly_full[slot] {
			if applied {
				fold_full(s, p, slot, t)
			} else if p.full_tick == t {
				// p keeps the lost full's bits until a full is applied; the next encode sends one.
				p.full_tick = 0
			}
		} else {
			fold_delta(s, p, slot, applied)
		}
		p.fly_tick[slot] = 0
	}
	fold_x(s, p, f, n)
	for &pk, k in p.kinds {
		for wi in 0 ..< len(pk.x) { pk.x[wi] &= pk.h[wi] }
		nk := s.max_n[k]
		for op in Op { pk.cursor[op] = (pk.cursor[op] - pk.rewind[op] + nk) % nk }
	}
	p.acked = n
	return true
}

@(private)
fold_delta :: proc(s: ^Server, p: ^Peer, slot: int, applied: bool) {
	for &pk, k in p.kinds {
		n := s.max_n[k]
		for op in Op {
			for id in fly_list(p, slot, k, op) {
				wi, bit := id >> 6, u64(1) << (id & 63)
				if !applied {
					p.stats.lost[op] += 1
					if op == .S || op == .D {
						back := (pk.cursor[op] - int(id) + n) % n
						pk.rewind[op] = max(pk.rewind[op], back)
					}
				}
				switch op {
				case .S:
					pk.p[wi] &~= bit
					if applied {
						pk.h[wi] |= bit
						pk.x[wi] &~= bit
					} else {
						hold_dec(s, k, id)
					}
				case .D:
					pk.p[wi] &~= bit
					if applied {
						pk.h[wi] &~= bit
						hold_dec(s, k, id)
					}
				case .DS, .C:
					pk.u[wi] &~= bit
					if applied { pk.x[wi] &~= bit }
				}
			}
		}
	}
}

// An applied full: the client holds exactly its S ids, fresh at its tick. p keeps only the ids of
// later fulls in flight; hold counts follow the change of h | p.
@(private)
fold_full :: proc(s: ^Server, p: ^Peer, slot: int, t: u32) {
	for &pk, k in p.kinds {
		// x holds the old h | p until the diff below; x and u end empty.
		for wi in 0 ..< len(pk.h) {
			pk.x[wi] = pk.h[wi] | pk.p[wi]
			pk.h[wi], pk.p[wi], pk.u[wi] = 0, 0, 0
		}
		for id in fly_list(p, slot, k, .S) { pk.h[id >> 6] |= u64(1) << (id & 63) }
		for ft, i in p.fly_tick {
			if ft > t && p.fly_full[i] {
				for id in fly_list(p, i, k, .S) { pk.p[id >> 6] |= u64(1) << (id & 63) }
			}
		}
		for wi in 0 ..< len(pk.h) {
			old, now := pk.x[wi], pk.h[wi] | pk.p[wi]
			pk.x[wi] = 0
			id0 := u32(wi << 6)
			for m := old &~ now; m != 0; m &= m - 1 { hold_dec(s, k, id0 + u32(intrinsics.count_trailing_zeros(m))) }
			for m := now &~ old; m != 0; m &= m - 1 { hold_inc(s, k, id0 + u32(intrinsics.count_trailing_zeros(m))) }
		}
	}
	if p.full_tick == t {
		p.full_tick = 0
		p.need_full = false
	}
}
