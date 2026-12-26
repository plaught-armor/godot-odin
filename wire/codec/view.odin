package codec

// The server's per-client view: what a client holds, what is in flight to it, and the budget its
// packets spend. One encoder for every game: with no relevance set and no budget a client gets
// every present entity, as fast as the 64 KiB message cap allows.
//
// Per kind, per client, a sorted list of the ids it tracks, sized by its hold cap, not by the id
// space, so a client's memory and work follow what it holds and could get:
//   relevant: set by the game before each encode, sorted ids (wire/interest makes them); nil for
//             every id.
//   tracked:  h | p, ascending, with a flag byte each:
//   H: held by the client at acked, the newest tick it acked (exact under loss and reorder).
//   X: held but stale: the client's value differs from the server's at acked; also an id that
//      changed with an op in flight its in-flight mask table had no room for (view_flight.odin).
//   P: a presence op (S or D) is in flight, fate unknown; the id gets no other op meanwhile.
//   U: a refresh (D+S) or C is in flight and the id has not changed since. It holds the id's next op
//      back, but not an owned id's: that one is repeated until acked (lift_owned).
//
// A packet at tick T against base a = acked lists, in this order while the budget lasts:
//   leave   (D):   H & ~(relevant & present) & ~P
//   enter   (S):   relevant & present & untracked, while the tracked list has room
//   refresh (D+S): H & relevant & present & X & ~P & ~U, every field, absolute
//   fresh   (C):   H & relevant & present & ~X & ~P & ~U & changed(a+1..T), a delta against ring[a]
//                  of the fields that differ from it or that a C or D+S in flight carries: the client
//                  applies it onto its newest tick, which may hold those (view_flight.odin)
// Each class walks one ring over every kind's ids: from its turn kind, each kind from its cursor
// round to it, then the next kinds. A kind's cursor never restarts, and the turn moves to the kind
// where the budget ran out, so every candidate of every kind goes out within a bounded number of
// ticks; a lost S or D rewinds its class's cursor to the id and moves the turn to its kind, so its
// retries go first.
// The classes go in order (CLASS_OPS), each with what the ones before leave of the budget, so the
// bound holds only while the leave and enter rate is below the budget; churn at or past it starves
// refresh and fresh for as long as it lasts (snap_lag_classes).
// A client whose tracked list is full gets no S until a D it adopts makes room: leaves go first.
//
// The client applies an increasing subsequence of the packets and acks the newest with a mask
// of the 32 before (Ack). server_ack folds each packet whose fate it learns, in tick order, the
// way the client applied it, so H and X stay exact. Every packet's fate is known within FLY ticks
// of sending: if a packet goes FLY ticks unacked, or the client falls SNAP_RING ticks behind, or
// at join, the client gets a full snapshot of what fits, and no deltas until one is applied.
//
// Ids: a despawned id stays out of the free list while any client tracks it, counted per id across
// clients, and enters it once the last holder adopted its D or dropped.

import "base:intrinsics"
import "core:mem"
import "core:slice"
import "../bits"
import "../endpoint"
import "../transport"

FLY :: 32 // packets in flight per client; the ack mask covers them
FLY_OP_BITS :: 20 // the cap on ops per packet is cap_bits / FLY_OP_BITS (in-flight memory)
SNAP_HEADER_BITS :: 32 + SNAP_SLACK_BITS + SNAP_BACK_BITS + SNAP_GAP_BITS

@(private)
Op :: enum u8 {S, D, DS, C}

@(private)
CLASS_OPS :: [4]Op{.D, .S, .DS, .C}

// Tracked flags.
@(private) FL_H :: u8(1)
@(private) FL_X :: u8(2)
@(private) FL_P :: u8(4)
@(private) FL_U :: u8(8)
// The client's row of the id was the server's at Peer.prev, and is one still: a C of it may be coded
// against an extrapolation from there.
@(private) FL_E :: u8(16)

// A kind's tracked ids are a sorted list (sparse) or five bitsets over max_n (dense), chosen per
// kind at peer_init by its hold cap: see DENSE_MIN_PERCENT.
Peer_Kind :: struct {
	relevant: []u32, // the game's: nil for every id; else sorted unique ids, read at each encode
	dense:    bool,
	cap:      int, // the hold cap: tracked ids at most
	n:        int, // tracked ids (H or P)
	// sparse
	ids:      []u32, // tracked ids, ascending, the first n; len is the hold cap
	fl:       []u8, // their flags, FL_H | FL_X | FL_P | FL_U | FL_E
	// dense: one bit per id of each flag, max_n bits each
	h, x, p, u, e: []u64,
	cursor:   [Op]int,
	rewind:   [Op]int, // within one fold: how far back a lost op moves the cursor
	flight:   Flight_Masks, // the fields of each id's C and D+S ops in flight (view_flight.odin)
	fd:       Flight_Dense, // the same by id, for a dense kind, in place of flight
	owned:    [OWNED_MAX]u32, // the ids this client owns, ascending, the first n_owned (peer_own)
	n_owned:  int,
}

// The ids of one kind a client can own (peer_own).
OWNED_MAX :: 8

Peer_Stats :: struct {
	fulls:       int, // full snapshots sent
	fate_lost:   int, // packets FLY ticks unacked: a full followed
	trims:       int, // packets re-encoded smaller to fit the cap
	ops:         [Op]int, // ops sent
	lost:        [Op]int, // ops whose packet was not applied
	unrecorded:  int, // C and D+S ops past a full in-flight mask table (view_flight.odin)
	forced_ds:   int, // ids sent a D+S, not a C, as their in-flight fields went unrecorded
	owned_late:  int, // owned ops not sent the tick they were due (no hold room, packet ids or MAX_MESSAGE): a bug, logged
}

// The server's state for one client (peer_init, peer_destroy).
Peer :: struct {
	kinds:      []Peer_Kind,
	acked:      u32, // the newest tick the client acked and the server folded, 0 for none
	prev:       u32, // the tick the client applied before acked, 0 for none known: see FL_E
	full_tick:  u32, // the newest full snapshot in flight while need_full, 0 for none
	cands_tick: u32, // the tick of the last find_cands, 0 for none: U loses what changed since
	held:       [2]u32, // acked and cands_tick as counted in Worker.refs (peer_refs)
	need_full:  bool,
	slack:      i8, // sent in each packet: the game sets it from input_slack before server_encode
	want_grow:  bool, // an in-flight mask table left ops unrecorded: grow it between ticks
	lost_below: u32, // acks of untracked ticks below this are of dropped packets, not bogus
	fly_tick:   [FLY]u32, // the packet in each slot, 0 for a free slot; tick t at t % FLY
	fly_full:   [FLY]bool,
	fly_n:      []i32, // FLY x kinds x Op: the ids of each op in each packet
	fly_ids:    []u32, // FLY x cap_ids, a slot's ids by kind, then op
	cap_ids:    int,
	max_message: int, // the most bytes of a packet, budget or not
	cap:        int, // the packet cap in bits, overhead included
	overhead:   int, // bits each packet costs outside the snapshot (endpoint header, AEAD tag)
	rate:       int, // ticks a second, 0 for no budget
	per_tick:   int, // credit a tick, bits x rate
	credit:     int, // bits x rate, at most cap x rate
	est_scale:  f32, // actual over estimated op bits, from the last packet
	turn:       [Op]u8, // per class, the kind its walk starts at
	stats:      Peer_Stats,
	track_ids:  []u32, // every kind's tracked ids, one block
	track_fl:   []u8,
	dense_words: []u64, // every dense kind's h, x, p, u, e, one block
	// server_step_range's packet for this client, valid until its next encode; nil for none.
	pkt:        []u8,
	pkt_full:   bool,
	out:        []u8, // pkt's buffer, grown to the largest packet so far
	allocator:  mem.Allocator,
}

// Server-side state for views, owned by Server.
@(private)
View_Server :: struct {
	holds:   [][]u16, // per kind, per id: clients tracking it
	waiting: [][]u64, // per kind: despawned, held, not yet free
	changed: [][]u64, // per kind: SNAP_RING x words, the ids whose values changed at tick t
	since:   [][]u64, // per kind: SNAP_RING x words, changed(t+1..tick) for each ring tick t >= oldest
	oldest:  u32, // the oldest ring tick the last capture kept since for
	// Tests set it: the capture keeps since for every ring tick, as before refs.
	since_full_ring: bool,
	sum_n:   int,
	kind_at: []int, // kind k's run in a Worker's cand blocks starts at kind_at[k]
	logged:  u64, // bit 2k (sparse) or 2k+1 (dense): kind k's layout was logged
	main:    Worker, // the one server_encode and server_ack use
	// The slots each in-flight mask table starts with, 0 for FM_SLOTS (view_flight.odin); set
	// before the first set_budget.
	flight_slots: int,
	// Every kind's in-flight masks in a table, the dense kinds' too; tests set it, before the
	// first set_budget, to check the dense form against the table.
	flight_table_only: bool,
	// The bits peer_own lets the owned ops alone take, 0 for OWNED_BITS_MAX; tests lower it.
	owned_bits_max: int,
	ranges:  int, // server_step_range calls running, counted in debug builds only (atomic)
	unreplayed: int, // workers ranged and not yet replayed, counted in debug builds only (atomic)
}

// One thread's scratch for encoding and folding acks, and its share of what they change in the
// server. The server's own (main_worker) changes the server in place. One from worker_init, for
// server_step_range on another thread, writes only its scratch, the peers
// it is given and its log; worker_replay then applies the log on the main thread.
Worker :: struct {
	sel_id:  []u32,
	sel_tag: []u8, // kind << 2 | op
	// One encode's candidates: len(Op) blocks of sum_n, each a run per kind at kind_at[k], its
	// ids ascending, cand_n[k * len(Op) + op] long. Also the ack folds' scratch.
	cand:    []u32,
	cand_n:  []int,
	kind_at: []int, // the server's, read only
	sum_n:   int,
	// Kinds whose masks a full filled in one dense pass, a bit each: commit clears them all.
	dense:   u64,
	// Where select_ops ran out of budget: kind << 2 | op, -1 for none, and the id to go on from.
	stop:    int,
	stop_at: u32,
	scr:     []u64, // find_cands_dense, dense_fold_full and changed_put scratch, the largest kind's words, clear between uses
	rel:     []u32, // a relevant list with the owned ids joined in: the largest max_n + OWNED_MAX
	scratch: []Kind_Scratch, // per kind: lists and masks (the server's own for main_worker)
	bits:    []u64, // bits.ids_put and changed_put scratch, the largest id space, clear between uses
	planes:  []u64, // planes_put scratch, 8 flags for each id of the largest kind (worker_scratch)
	out:     []u8, // the packet being written, endpoint.MAX_MESSAGE
	// The bits the last encode_ops' shared masks saved over the per-id masks (two less per kind
	// that sent per-id masks): est_scale learns from the per-id cost, so a packet whose masks
	// differ never runs past the estimate a shared one taught. Masks sent field by field count as
	// they are: how ids differ holds from one packet to the next, and the budget is to fill.
	mask_saved: int,
	stats:   ^Stats, // the server's for main_worker, else own
	own:     Stats,
	// Hold count changes in order, dec << 31 | kind << 25 | id; main_worker's go straight in.
	log:     [dynamic]u32,
	direct:  bool,
	failed:  int, // the range index of the first peer that could not be done, -1 for none
	range:   []^Peer, // the last range's peers, for worker_replay's table growth
	lists:   []u32, // own scratch lists and words (worker_init)
	lanes:   []u32, // own Lanes.ids, every kind's fields * max_n (worker_init)
	words:   []u64,
	// An encode's snaps: cur's blocks are the history's newest, base's a dense record's or this
	// worker's gather blocks, which select_ops fills with the base rows of the C candidates
	// (history_base).
	cur, base: Snap,
	snap_kinds: []Snap_Kind, // 2 x kinds: cur's, then base's
	gather:  []u8,
	prevs:   []u8, // one kind's rows at Peer.prev, while encode_ops writes it and no one record has them
	rows:    []i32, // per id of one kind, its slot in the block of those rows (Lanes.rows)
	// The ticks the clients read since for (peer_refs), counted at tick % SNAP_RING while in the
	// ring, else in stale: main_worker's are the server's counts, another worker's the changes its
	// range made, which worker_replay adds in.
	refs:    [SNAP_RING]i32,
	stale:   i32,
	ranged:  bool, // a range ran since the last worker_replay, kept in debug builds only
	allocator: mem.Allocator,
}

// The server's own worker, for the main thread.
@(private)
main_worker :: #force_inline proc "contextless" (s: ^Server) -> ^Worker {
	wk := &s.view.main
	wk.stats = &s.stats
	return wk
}

// Tests only: -define:WIRE_CODEC_LAYOUT=sparse or =dense makes every kind take that layout, so
// the codec suite runs on each.
@(private)
FORCE_LAYOUT :: #config(WIRE_CODEC_LAYOUT, "")
#assert(FORCE_LAYOUT == "" || FORCE_LAYOUT == "sparse" || FORCE_LAYOUT == "dense")

@(private)
view_server_init :: proc(s: ^Server) -> bool {
	v := &s.view
	nk := len(s.codec.kinds)
	errs: [8]mem.Allocator_Error
	v.holds, errs[0] = make([][]u16, nk, s.allocator)
	v.waiting, errs[1] = make([][]u64, nk, s.allocator)
	v.changed, errs[2] = make([][]u64, nk, s.allocator)
	v.since, errs[3] = make([][]u64, nk, s.allocator)
	v.kind_at, errs[4] = make([]int, nk, s.allocator)
	for e in errs[:5] { if e != nil { return false } }
	for k in 0 ..< nk {
		n := s.max_n[k]
		w := (n + 63) / 64
		v.kind_at[k] = v.sum_n
		v.sum_n += n
		v.holds[k], errs[0] = make([]u16, n, s.allocator)
		v.waiting[k], errs[1] = make([]u64, w, s.allocator)
		v.changed[k], errs[2] = make([]u64, SNAP_RING * w, s.allocator)
		v.since[k], errs[3] = make([]u64, SNAP_RING * w, s.allocator)
		for e in errs[:4] { if e != nil { return false } }
	}
	// The history's records follow changed; worker_scratch points the encode snaps at it.
	err: mem.Allocator_Error
	s.hist, err = make([]History, nk, s.allocator)
	if err != nil { return false }
	for &kd, k in s.codec.kinds {
		cap, _ := history_share(s, k)
		if !history_init(&s.hist[k], &kd, s.max_n[k], false, cap, s.allocator, s.log) { return false }
	}
	wk := &v.main
	wk.scratch, wk.bits, wk.out, wk.direct = s.scratch, s.bits, s.out, true
	return worker_scratch(s, wk)
}

// Kind k's share of the history cap, its part of the uncapped arenas' bytes, and its dense
// record's bytes; 0 uncapped. server_init refuses a share under the record.
@(private)
history_share :: proc(s: ^Server, k: int) -> (cap, slot: int) {
	full := 0
	for &kd, i in s.codec.kinds { full += SNAP_RING * ((kd.row * s.max_n[i] + 63) &~ 63) }
	slot = (s.codec.kinds[k].row * s.max_n[k] + 63) &~ 63
	if s.history_cap == 0 || full == 0 { return 0, slot }
	// Past every ring tick's dense record, more bytes would go unused.
	return min(int(i128(s.history_cap) * i128(SNAP_RING * slot) / i128(full)), SNAP_RING * slot), slot
}

// The scratch every worker owns: sel_id, sel_tag, cand, cand_n, scr and rel.
@(private)
worker_scratch :: proc(s: ^Server, wk: ^Worker) -> bool {
	v := &s.view
	wk.kind_at, wk.sum_n, wk.failed, wk.allocator = v.kind_at, v.sum_n, -1, s.allocator
	mw := 0
	mn := 0
	for n in s.max_n {
		mw = max(mw, (n + 63) / 64)
		mn = max(mn, n)
	}
	nk := len(s.max_n)
	gb := 0
	for kd, k in s.codec.kinds { gb += kd.row * s.max_n[k] }
	pb := 0
	for kd, k in s.codec.kinds { pb = max(pb, kd.row * s.max_n[k]) }
	errs: [11]mem.Allocator_Error
	wk.planes, errs[10] = make([]u64, 8 * mw, s.allocator)
	wk.prevs, errs[8] = make([]u8, pb, s.allocator)
	wk.rows, errs[9] = make([]i32, mn, s.allocator)
	wk.snap_kinds, errs[6] = make([]Snap_Kind, 2 * nk, s.allocator)
	wk.gather, errs[7] = make([]u8, gb, s.allocator)
	wk.sel_id, errs[0] = make([]u32, v.sum_n, s.allocator)
	wk.sel_tag, errs[1] = make([]u8, v.sum_n, s.allocator)
	wk.cand, errs[2] = make([]u32, v.sum_n * len(Op), s.allocator)
	wk.cand_n, errs[3] = make([]int, len(s.max_n) * len(Op), s.allocator)
	wk.scr, errs[4] = make([]u64, mw, s.allocator)
	wk.rel, errs[5] = make([]u32, mn + OWNED_MAX, s.allocator)
	for e in errs { if e != nil { return false } }
	wk.cur.kinds, wk.base.kinds = wk.snap_kinds[:nk], wk.snap_kinds[nk:]
	at := 0
	for kd, k in s.codec.kinds {
		wk.cur.kinds[k].blk = s.hist[k].cur
		wk.base.kinds[k].blk = wk.gather[at:][:kd.row * s.max_n[k]]
		at += kd.row * s.max_n[k]
	}
	return true
}

// Frees what worker_scratch and worker_init made.
@(private)
worker_free :: proc(wk: ^Worker) {
	delete(wk.sel_id, wk.allocator)
	delete(wk.sel_tag, wk.allocator)
	delete(wk.cand, wk.allocator)
	delete(wk.cand_n, wk.allocator)
	delete(wk.scr, wk.allocator)
	delete(wk.rel, wk.allocator)
	delete(wk.snap_kinds, wk.allocator)
	delete(wk.gather, wk.allocator)
	delete(wk.prevs, wk.allocator)
	delete(wk.rows, wk.allocator)
	delete(wk.planes, wk.allocator)
	if !wk.direct {
		delete(wk.scratch, wk.allocator)
		delete(wk.lists, wk.allocator)
		delete(wk.lanes, wk.allocator)
		delete(wk.words, wk.allocator)
		delete(wk.out, wk.allocator)
		delete(wk.log)
	}
	wk^ = {}
}

@(private)
view_server_destroy :: proc(s: ^Server) {
	v := &s.view
	// One loop each: when view_server_init failed, some of the four are nil and some not.
	for x in v.holds { delete(x, s.allocator) }
	for x in v.waiting { delete(x, s.allocator) }
	for x in v.changed { delete(x, s.allocator) }
	for x in v.since { delete(x, s.allocator) }
	delete(v.holds, s.allocator)
	delete(v.waiting, s.allocator)
	delete(v.changed, s.allocator)
	delete(v.since, s.allocator)
	worker_free(&v.main)
	delete(v.kind_at, s.allocator)
}

@(private)
tick_words :: #force_inline proc "contextless" (all: []u64, words: int, t: u32) -> []u64 {
	return all[int(t % SNAP_RING) * words:][:words]
}

@(private)
hold_inc :: #force_inline proc(s: ^Server, wk: ^Worker, k: int, id: u32) #no_bounds_check {
	if !wk.direct {
		log_hold(wk, u32(k) << 25 | id)
		return
	}
	h := &s.view.holds[k][id]
	assert(h^ < max(u16), "wire: codec: more than 65535 clients hold one id")
	h^ += 1
}

@(private)
hold_dec :: proc(s: ^Server, wk: ^Worker, k: int, id: u32) {
	if !wk.direct {
		log_hold(wk, 1 << 31 | u32(k) << 25 | id)
		return
	}
	hold_dec_now(s, k, id)
}

// A worker's hold change, for worker_replay. log_room has made the room.
@(private)
log_hold :: #force_inline proc(wk: ^Worker, e: u32) {
	_, err := append(&wk.log, e)
	assert(err == nil, "wire: codec: a hold change past the room log_room kept")
}

// Room in wk's log for every hold change p's next ack and encode can make, so that none is lost
// once p is stepped. The ack drops tracked ids and may enter one full's; the encode may drop those
// again (a flight taken for lost) and enter up to the hold cap: n + cap, then cap + cap. False
// when the log could not grow.
@(private)
log_room :: proc(wk: ^Worker, p: ^Peer) -> bool {
	need := len(wk.log)
	for &pk in p.kinds { need += pk.n + 3 * pk.cap }
	if need <= cap(wk.log) { return true }
	return reserve(&wk.log, max(need, 2 * cap(wk.log))) == nil
}

@(private)
hold_dec_now :: proc(s: ^Server, k: int, id: u32) {
	h := &s.view.holds[k][id]
	assert(h^ > 0, "wire: codec: a hold count went below zero")
	h^ -= 1
	if h^ == 0 && id_has(s.view.waiting[k], id) {
		s.view.waiting[k][id >> 6] &~= u64(1) << (id & 63)
		id_free(&s.ids[k], id, s.tick + 1) // wraps: 0 at the last tick, which has no next
	}
}

// Ids still held by clients after their despawn, per kind: they are not free yet.
held_despawned :: proc(s: ^Server, kind: int) -> int {
	n := 0
	for w in s.view.waiting[kind] { n += int(intrinsics.count_ones(w)) }
	return n
}

// The age in ticks of the oldest despawn a client still holds the id of, over every kind; 0 for
// none. Only a client's acks, or its end, let such an id go.
held_despawned_age :: proc(s: ^Server) -> int {
	age, _, _ := oldest_waiting(s, nil)
	return age
}

// The oldest waiting id that p tracks, or of all for a nil p. The age counts to the next capture,
// as server_despawn's tick does, so a despawn since the last capture has age 0.
@(private)
oldest_waiting :: proc(s: ^Server, p: ^Peer) -> (age, kind: int, id: u32) {
	for words, k in s.view.waiting {
		for w, wi in words {
			for rest := w; rest != 0; rest &= rest - 1 {
				at := u32(wi) << 6 + u32(intrinsics.count_trailing_zeros(rest))
				a := int(s.tick + 1 - s.ids[k].gone[at]) // wraps: the age still comes out right at the last tick
				if a <= age || p != nil && track_flags(&p.kinds[k], at) & (FL_H | FL_P) == 0 { continue }
				age, kind, id = a, k, at
			}
		}
	}
	return
}

// bytes_per_second 0 for no budget. tick_rate is the server's ticks a second; overhead_bytes what
// each packet costs outside the snapshot (the endpoint's header and AEAD tag). max_held, one per
// kind, caps the ids the client tracks of each kind (held, or with a presence op in flight); nil
// or 0 for the kind's max_n. Tracking costs 5 bytes an id of cap.
peer_init :: proc(s: ^Server, p: ^Peer, bytes_per_second := 0, tick_rate := 60, overhead_bytes := 0, max_held: []int = nil, max_message := endpoint.MAX_MESSAGE) -> bool {
	assert(max_held == nil || len(max_held) == len(s.max_n), "wire: codec.peer_init: max_held needs one cap per kind")
	p^ = {allocator = s.allocator, est_scale = 1, slack = SLACK_NONE, max_message = max_message}
	nk := len(s.codec.kinds)
	total, words := 0, 0
	for k in 0 ..< len(s.max_n) {
		c := held_cap(s, max_held, k)
		if layout_dense(s, c, k) { words += 5 * ((s.max_n[k] + 63) / 64) } else { total += c }
	}
	errs: [5]mem.Allocator_Error
	p.kinds, errs[0] = make([]Peer_Kind, nk, s.allocator)
	p.track_ids, errs[1] = make([]u32, total, s.allocator)
	p.track_fl, errs[2] = make([]u8, total, s.allocator)
	p.fly_n, errs[3] = make([]i32, FLY * nk * len(Op), s.allocator)
	p.dense_words, errs[4] = make([]u64, words, s.allocator)
	for e in errs {
		if e != nil {
			peer_destroy(s, p)
			return false
		}
	}
	at, wat := 0, 0
	for k in 0 ..< nk {
		pk := &p.kinds[k]
		c := held_cap(s, max_held, k)
		pk.cap = c
		pk.dense = layout_dense(s, c, k)
		if bit := u64(1) << uint(2 * k + int(pk.dense)); s.view.logged & bit == 0 {
			s.view.logged |= bit
			transport.logf(s.log, .Info, "wire: codec: kind %d tracks ids %s (hold cap %d of %d)", k, "dense" if pk.dense else "sparse", c, s.max_n[k])
		}
		if pk.dense {
			w := (s.max_n[k] + 63) / 64
			pk.h = p.dense_words[wat:][:w]
			pk.x = p.dense_words[wat + w:][:w]
			pk.p = p.dense_words[wat + 2 * w:][:w]
			pk.u = p.dense_words[wat + 3 * w:][:w]
			pk.e = p.dense_words[wat + 4 * w:][:w]
			wat += 5 * w
		} else {
			pk.ids = p.track_ids[at:][:c]
			pk.fl = p.track_fl[at:][:c]
			at += c
		}
	}
	if _, _, ok := set_budget(s, p, bytes_per_second, tick_rate, overhead_bytes); !ok {
		peer_destroy(s, p)
		return false
	}
	return true
}

// The dense layout costs 0.625 bytes an id of max_n, the sparse 5 bytes an id of cap and a slower
// walk: a kind goes dense when its hold cap is at least this share of max_n. Dense pays per id
// of max_n and sparse per id held, and a culled client holds far fewer ids than its cap, so the
// threshold sits above the crossover of full sets. 2026-12-20, Ryzen 7 7700X.
// wbench layout (100k ids, relevant half the cap, 1200 B a tick; server_encode plus server_ack
// a client, us, sparse vs dense; the same at 256, 1024 and 4096 clients):
//   1%:  9.9 vs 11.2    2%: 18.4 vs 16.8    3%: 20.6 vs 18.1    5%: 28.2 vs 20.4
//   10%: 38.3 vs 25.4   25%: 36.4 vs 33.3   100%: 54.0 vs 46.0
// wbench view-par (4096 clients x 100k ids, cap 2048 = 2%, relevant about 220 ids grid or 77
// exact; tick ms, sparse vs dense, by workers):
//   grid  1: 29.95 vs 47.25    8: 7.42 vs 12.80    16: 6.61 vs 11.15
//   exact 1: 20.98 vs 40.44    8: 5.74 vs 11.61    16: 5.25 vs 10.34
// A client whose set really fills a 2 to 5% cap pays up to about 23% more encode on sparse.
// Sparse holds less memory below 10%.
DENSE_MIN_PERCENT :: 5

@(private)
layout_dense :: proc "contextless" (s: ^Server, cap, k: int) -> bool {
	when FORCE_LAYOUT == "sparse" { return false }
	when FORCE_LAYOUT == "dense" { return true }
	return cap * 100 >= s.max_n[k] * DENSE_MIN_PERCENT
}

@(private)
held_cap :: proc "contextless" (s: ^Server, max_held: []int, k: int) -> int {
	if max_held == nil || max_held[k] <= 0 { return s.max_n[k] }
	return min(max_held[k], s.max_n[k])
}

// The bytes p holds: the tracked lists, 5 bytes an id of hold cap (sparse) or 0.625 an id of max_n
// (dense), and the in-flight lists. A budget of B bytes a tick holds FLY x 8B / FLY_OP_BITS ids
// in flight; no budget holds as many as MAX_MESSAGE allows.
peer_memory :: proc "contextless" (p: ^Peer) -> int {
	return len(p.kinds) * size_of(Peer_Kind) + len(p.track_ids) * 5 + len(p.dense_words) * 8 + len(p.fly_n) * 4 + len(p.fly_ids) * 4 + fm_memory(p)
}

// The bytes the server's view state holds, past its peers.
view_memory :: proc "contextless" (s: ^Server) -> int {
	v := &s.view
	b := len(v.main.sel_id) * 5 + len(v.main.cand) * 4 + len(v.main.rel) * 4
	for k in 0 ..< len(v.holds) { b += len(v.holds[k]) * 2 + (len(v.waiting[k]) + len(v.changed[k]) + len(v.since[k])) * 8 }
	return b
}

// Releases the client's holds: ids only it held and that despawned become free.
peer_destroy :: proc(s: ^Server, p: ^Peer) {
	peer_refs(s, main_worker(s), p, release = true)
	wk := main_worker(s)
	for &pk, k in p.kinds {
		if pk.dense { dense_release(s, wk, &pk, k) } else { for id in pk.ids[:pk.n] { hold_dec(s, wk, k, id) } }
	}
	fm_destroy(p)
	delete(p.kinds, p.allocator)
	delete(p.track_ids, p.allocator)
	delete(p.track_fl, p.allocator)
	delete(p.dense_words, p.allocator)
	delete(p.fly_n, p.allocator)
	delete(p.fly_ids, p.allocator)
	delete(p.out, p.allocator)
	p^ = {}
}

// The ticks a client reads since for: its acked tick (encode_one, find_cands_sparse,
// find_cands_dense), its cands_tick (find_cands) and its in-flight packets' ticks (fold_delta).
// Each is one the server set, at most s.tick: cands_tick and a packet's tick are the tick of the
// encode that set them, whose since the capture zeroed; an acked tick was a packet's. Each counts
// in Worker.refs while the client holds it (held mirrors the acked and cands_tick counted; a
// packet's tick counts where fly_tick is written, by ref_move), so the capture ORs a tick's
// changes only into since[oldest ..< t], oldest the oldest counted tick in the ring, and since[x] is
// whole for every x a client reads. A new client holds none: its first encode reads none.
// Ordering: an encode or ack changes refs at its end, in its worker's counts (no other thread
// writes them); worker_replay adds a range's counts into the server's on the main thread, after
// the ranges and before the next capture (a debug build asserts the capture finds no range
// unreplayed), so the capture sees every ref, moves oldest on the main thread, and every since[x]
// a worker reads is for an x counted before that capture.
@(private)
peer_refs :: proc(s: ^Server, wk: ^Worker, p: ^Peer, release := false) {
	ref_move(s, wk, &p.held[0], 0 if release else p.acked)
	ref_move(s, wk, &p.held[1], 0 if release else p.cands_tick)
	if release { for &ft in p.fly_tick { ref_move(s, wk, &ft, 0) } }
}

// Moves a client's ref from h to r, and sets h to r.
@(private)
ref_move :: #force_inline proc(s: ^Server, wk: ^Worker, h: ^u32, r: u32) {
	if h^ == r { return }
	if h^ != 0 { refs_bucket(s, wk, h^)^ -= 1 }
	if r != 0 {
		assert(r <= s.tick && (r >= s.view.oldest || s.tick - r >= SNAP_RING), "wire: codec: a client reads since for a tick the capture passed")
		refs_bucket(s, wk, r)^ += 1
	}
	h^ = r
}

// Where tick t counts: its ring slot, or stale once SNAP_RING ticks old (server_capture moves the
// slot's count there as the slot takes the new tick).
@(private)
refs_bucket :: #force_inline proc "contextless" (s: ^Server, wk: ^Worker, t: u32) -> ^i32 {
	return &wk.stale if s.tick - t >= SNAP_RING else &wk.refs[t % SNAP_RING]
}

// The fewest bits a packet cap may be: the overhead and the largest single op (D+S of the largest
// kind), so one op always fits.
packet_floor :: proc "contextless" (s: ^Server, overhead_bytes: int) -> int {
	ent := 0
	for kd, k in s.codec.kinds {
		lanes := kd.lanes[0] + kd.lanes[1] + kd.lanes[2]
		idb := int(s.maps[k].bits)
		// three id sets (form bit, gamma count, gap form bit, k, one coded gap), mask, values with
		// width headers, and what an extrapolation adds: two bits and one a coded lane
		e := 3 * (1 + 3 + 6) + 2 * (2 * idb + 2) + 1 + kd.fields + kd.full_bits + 7 * lanes + 2 + kd.coded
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
	most := p.max_message * 8 + overhead_bytes * 8
	cap := most
	floor := packet_floor(s, overhead_bytes)
	if bytes_per_second != 0 {
		want := (bytes_per_second * 8 + tick_rate - 1) / tick_rate
		clamped = want < floor
		cap = min(max(want, floor), most)
	}
	// At least room for every id the client may own (peer_own).
	ids := min(max(cap / FLY_OP_BITS, OWNED_MAX * len(p.kinds)), s.view.sum_n)
	if ids != p.cap_ids {
		fresh, err := make([]u32, FLY * ids, p.allocator)
		if err != nil { return 0, false, false }
		if !fm_alloc(s, p) {
			delete(fresh, p.allocator)
			return 0, false, false
		}
		delete(p.fly_ids, p.allocator)
		p.fly_ids, p.cap_ids = fresh, ids
		lose_flight(s, main_worker(s), p, s.tick)
	}
	p.cap, p.overhead = cap, overhead_bytes * 8
	p.rate = tick_rate if bytes_per_second != 0 else 0
	p.per_tick = bytes_per_second * 8
	p.credit = cap * p.rate
	return (cap + 7) / 8, clamped, true
}

// Makes p's next packet a full. Deltas in flight no longer matter: the full replaces what they did.
@(private)
full_next :: proc(s: ^Server, wk: ^Worker, p: ^Peer) {
	for &ft, i in p.fly_tick { if ft != 0 && !p.fly_full[i] { ref_move(s, wk, &ft, 0) } }
	fm_clear(p)
	p.lost_below = s.tick + 1 // wraps: 0 at the last tick, where acks of dropped packets then count as bad
	p.need_full = true
}

// When client p holds an id more than limit ticks after its despawn, sends it nothing but a full
// snapshot from its next encode until it acks one: that ack frees every despawned id p holds.
// True when it does, counted in Stats.held_late, with the age, kind and id of the oldest; false,
// and nothing changes, when p holds none that old or waits for a full already. On the main
// thread, with no range of the tick running or unreplayed.
peer_free_held :: proc(s: ^Server, p: ^Peer, limit: int) -> (age, kind: int, id: u32, forced: bool) {
	when ODIN_DEBUG { assert(intrinsics.atomic_load(&s.view.ranges) == 0 && intrinsics.atomic_load(&s.view.unreplayed) == 0, "wire: codec.peer_free_held: a range is running or unreplayed") }
	if p.need_full { return }
	age, kind, id = oldest_waiting(s, p)
	if age <= limit { return }
	s.stats.held_late += 1
	full_next(s, main_worker(s), p)
	return age, kind, id, true
}

// Forgets every packet in flight (its fate can no longer be learned); a full snapshot follows.
// p and the hold counts keep their bits until that full is applied.
@(private)
lose_flight :: proc(s: ^Server, wk: ^Worker, p: ^Peer, now: u32) {
	busy := false
	for t in p.fly_tick { busy ||= t != 0 }
	for &ft in p.fly_tick { ref_move(s, wk, &ft, 0) }
	p.fly_full = {}
	p.lost_below = now + 1 // wraps: 0 at the last tick, as in full_next
	p.full_tick = 0
	fm_clear(p)
	if busy || p.acked != 0 { p.need_full = true }
}


// Ids the client holds that are stale, per kind: refreshes waiting for budget.
peer_stale :: proc(p: ^Peer, kind: int) -> int {
	pk := &p.kinds[kind]
	if pk.dense { return words_count(pk.x) }
	n := 0
	for f in pk.fl[:pk.n] { n += int(f & FL_X != 0) }
	return n
}

// Ids the client holds, per kind (adopted, not only in flight).
peer_held :: proc(p: ^Peer, kind: int) -> int {
	pk := &p.kinds[kind]
	if pk.dense { return words_count(pk.h) }
	n := 0
	for f in pk.fl[:pk.n] { n += int(f & FL_H != 0) }
	return n
}

// Marks kind's id as owned by this client, or not (on false): its avatar, say. An owned id is
// relevant whatever Peer_Kind.relevant holds, and goes the tick it changes: select_ops keeps
// budget, packet ids and hold room for owned ops before the rest, and a trim keeps them. Owned
// ops alone may pass the budget, never endpoint.MAX_MESSAGE: the credit then goes below zero, a
// packet's worth at most, and later ticks pay it back. A full in flight holds every op back,
// owned ones too, until it is acked or lost: the full carries them. An owned op that could not
// go counts in Peer_Stats.owned_late and logs an error; peer_own's refusals keep that from
// happening. Returns false for an id past the kind's max_n, and, logged as an error, for a kind
// with OWNED_MAX ids owned already, an untracked id the hold list has no room kept for (the
// untracked ids, owned ones counted whether tracked or not, stay within the hold cap), or one
// whose owned ops could pass OWNED_BITS_MAX (owned_bits). Turning ownership off never fails.
peer_own :: proc(s: ^Server, p: ^Peer, kind: int, id: u32, on := true) -> bool {
	if kind < 0 || kind >= len(p.kinds) || int(id) >= s.max_n[kind] { return false }
	pk := &p.kinds[kind]
	o := pk.owned[:pk.n_owned]
	i := lower_bound(o, id)
	has := i < len(o) && o[i] == id
	if on == has { return true }
	if on {
		if pk.n_owned == OWNED_MAX {
			transport.logf(s.log, .Error, "wire: codec.peer_own: kind %d has %d owned ids already; id %d refused", kind, OWNED_MAX, id)
			return false
		}
		if track_flags(pk, id) & (FL_H | FL_P) == 0 && pk.n - owned_tracked(pk) + pk.n_owned + 1 > pk.cap {
			transport.logf(s.log, .Error, "wire: codec.peer_own: kind %d: no hold room kept for owned id %d (hold cap %d, %d tracked, %d owned)", kind, id, pk.cap, pk.n, pk.n_owned)
			return false
		}
		most := s.view.owned_bits_max if s.view.owned_bits_max != 0 else OWNED_BITS_MAX
		if b := owned_bits(s, p, kind); b > most {
			transport.logf(s.log, .Error, "wire: codec.peer_own: kind %d: owned id %d would take the owned ops to %d bits, past %d", kind, id, b, most)
			return false
		}
		copy(pk.owned[i + 1:pk.n_owned + 1], pk.owned[i:pk.n_owned])
		pk.owned[i] = id
		pk.n_owned += 1
	} else {
		copy(pk.owned[i:pk.n_owned - 1], pk.owned[i + 1:pk.n_owned])
		pk.n_owned -= 1
	}
	return true
}

// Takes p's owned marks off the ids whose entities despawned (server_live). An owned id's despawn
// goes before the rest only while its mark is on, so sweep after the tick's encode; an id is taken
// again no sooner than SNAP_RING ticks after its release (id_alloc), long after that.
peer_sweep_owned :: proc "contextless" (s: ^Server, p: ^Peer) {
	for &pk, k in p.kinds {
		n := 0
		for id in pk.owned[:pk.n_owned] {
			if !id_has(s.ids[k].present, id) { continue }
			pk.owned[n] = id
			n += 1
		}
		pk.n_owned = n
	}
}

// The share of a packet the owned ops alone may take: half of endpoint.MAX_MESSAGE.
OWNED_BITS_MAX :: endpoint.MAX_MESSAGE * 8 / 2

// The most bits a packet of p's owned ops alone can take, with one more id of kind (-1 for none):
// the header, then per kind its present bit, and for a kind with owned ids three id sets of
// them (form bit, gamma count, gap form bit, k, an exp-Golomb gap of at most 2b + 1 bits per id
// as k < b, which the fixed gap form, taken only when cheaper, never exceeds, and an id in two
// sets for a D+S), the width headers and each id's full values, as in max_bits. C as flags over the
// held rows (changed_put) has b bits and a few more to its head, which the second set counted for
// each id covers: an id in C is in no other.
owned_bits :: proc "contextless" (s: ^Server, p: ^Peer, kind := -1) -> int {
	total := SNAP_HEADER_BITS + 7
	for kd, k in s.codec.kinds {
		total += 1
		m := p.kinds[k].n_owned + int(k == kind)
		if m == 0 { continue }
		lanes := kd.lanes[0] + kd.lanes[1] + kd.lanes[2]
		b := int(s.maps[k].bits)
		total += 3 * bits.ids_head_bits(m) + 1 + 7 * lanes + 2 + kd.coded + m * (2 * (2 * b + 1) + kd.full_bits + lanes + kd.fields + 2)
	}
	return total
}

// How many of pk's owned ids are tracked (held or pending).
@(private)
owned_tracked :: proc "contextless" (pk: ^Peer_Kind) -> int {
	t := 0
	for id in pk.owned[:pk.n_owned] { t += int(track_flags(pk, id) & (FL_H | FL_P) != 0) }
	return t
}

// Finds the ids of a run in cursor order (an ascending run, then one ascending from a lower id)
// in pk's tracked list, galloping on from the last find, so a run of r ids over a list of n costs
// about r log(n / r), not r log n.
@(private)
Track_Walk :: struct {
	i:    int,
	last: u32,
}

// The index of id in pk's tracked list, or -1; ids must come in the run's order.
@(private)
track_next :: #force_inline proc "contextless" (pk: ^Peer_Kind, w: ^Track_Walk, id: u32) -> int #no_bounds_check {
	if id < w.last { w.i = 0 } // the run wrapped: start over
	w.last = id
	ids := pk.ids[:pk.n]
	lo := w.i
	if lo + 8 <= len(ids) {
		// Most finds are a few ids on: eight at once, with no branch on how many. Ids ascend, so the
		// lanes below id are the first ones.
		next := intrinsics.unaligned_load((^#simd[8]u32)(&ids[lo]))
		below := transmute(u8)intrinsics.simd_extract_msbs(intrinsics.simd_lanes_lt(next, (#simd[8]u32)(id)))
		n := int(intrinsics.count_trailing_zeros(~u32(below)))
		lo += n
		if n < 8 {
			w.i = lo
			return lo if ids[lo] == id else -1
		}
	}
	if lo < len(ids) && ids[lo] < id {
		// ids[lo] < id: double the step until ids[lo + step] >= id, then search the last step.
		step := 1
		for lo + step < len(ids) && ids[lo + step] < id {
			lo += step
			step <<= 1
		}
		lo = lo + 1 + lower_bound(ids[lo + 1:min(lo + step, len(ids))], id)
	}
	w.i = lo
	return lo if lo < len(ids) && ids[lo] == id else -1
}

// The index of id in pk's tracked list, or -1.
@(private)
track_find :: proc "contextless" (pk: ^Peer_Kind, id: u32) -> int {
	i := lower_bound(pk.ids[:pk.n], id)
	return i if i < pk.n && pk.ids[i] == id else -1
}

// The first index in sorted a whose value is not below id, len(a) for none.
@(private)
lower_bound :: proc "contextless" (a: []u32, id: u32) -> int #no_bounds_check {
	lo, hi := 0, len(a)
	for lo < hi {
		mid := int(uint(lo + hi) >> 1)
		if a[mid] < id { lo = mid + 1 } else { hi = mid }
	}
	return lo
}

// id's tracked flags, 0 when untracked.
@(private)
track_flags :: proc "contextless" (pk: ^Peer_Kind, id: u32) -> u8 {
	if pk.dense { return dense_flags(pk, id) }
	i := track_find(pk, id)
	return pk.fl[i] if i >= 0 else 0
}

@(private)
fly_list :: proc "contextless" (p: ^Peer, slot, k: int, op: Op) -> []u32 {
	nk := len(p.kinds)
	at := 0
	base := slot * nk * len(Op)
	for i in 0 ..< k * len(Op) + int(op) { at += int(p.fly_n[base + i]) }
	return p.fly_ids[slot * p.cap_ids + at:][:p.fly_n[base + k * len(Op) + int(op)]]
}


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


// kind k's candidates of class op, ascending.
@(private)
cand_list :: #force_inline proc "contextless" (v: ^Worker, k: int, op: Op) -> []u32 {
	return v.cand[int(op) * v.sum_n + v.kind_at[k]:][:v.cand_n[k * len(Op) + int(op)]]
}

// Every class's candidates, per kind, in one walk of the tracked list beside the relevant list
// (with rp the present relevant ids): S rp untracked, and of the tracked ids without P: D ~rp, D+S
// rp & X & ~U, C rp & ~X & ~U & since (changed after acked). A full's S is every rp id. lift_owned
// took U off the owned ids before, so theirs repeat until acked. U first loses the ids that changed
// since the last find_cands (an encode can skip it: a full in flight, no budget); past the
// changed-since ring, every U id counts as changed and becomes X, since what changed is no longer
// known.
@(private)
find_cands :: proc(s: ^Server, wk: ^Worker, p: ^Peer, cur: ^Snap, full: bool) {
	if p.cands_tick == 0 || s.tick - p.cands_tick >= SNAP_RING {
		for &pk in p.kinds {
			if pk.dense {
				for &uw, wi in pk.u {
					pk.x[wi] |= uw
					uw = 0
				}
			} else {
				#assert(FL_U == FL_X << 2)
				for &f in pk.fl[:pk.n] { f = (f | (f & FL_U) >> 2) &~ FL_U }
			}
		}
		p.cands_tick = s.tick
	}
	defer p.cands_tick = s.tick
	for &pk, k in p.kinds {
		if pk.flight.unrec != 0 { fm_mark_x(s, p, &pk, k) }
		// Owned ids are relevant whatever the game's list holds: one it lacks joins it for this walk.
		rel := pk.relevant
		defer pk.relevant = rel
		if rel != nil && pk.n_owned > 0 { pk.relevant = join_owned(rel, pk.owned[:pk.n_owned], wk.rel) }
		if pk.dense { find_cands_dense(s, wk, p, &pk, k, cur, full) } else { find_cands_sparse(s, wk, p, &pk, k, cur, full) }
		if full { full_hold_room(wk, &pk, k) }
	}
}

// An owned id goes every tick until its last change is acked, not once: a client predicts it, and a
// snapshot without the change, applied while the packet that has it is lost or late, would show the
// prediction the old value. So U does not hold an owned id back: it comes off before select_ops, and
// commit_ops sets it again with the op. That op always goes: a U left by the fold means acked is
// from before the id's last change, so the id is due. Called by encode_one, not find_cands: a call
// inside the walks cost a client that owns nothing up to 2,000 instructions an encode in spilled
// registers.
@(private)
lift_owned :: #force_no_inline proc(p: ^Peer) {
	for &pk in p.kinds {
		for id in pk.owned[:pk.n_owned] {
			if track_flags(&pk, id) & FL_U == 0 { continue }
			// As in fm_mark_x, which finds no U here now: after an op the table has no entry for, only
			// a D+S may make one, since a C's entry would pass for all the fields in flight.
			x := pk.flight.unrec != 0 && !fm_has(&pk.flight, id)
			p.stats.forced_ds += int(x)
			if pk.dense {
				m := u64(1) << (id & 63)
				pk.u[id >> 6] &~= m
				if x { pk.x[id >> 6] |= m }
			} else {
				f := &pk.fl[track_find(&pk, id)]
				f^ = (f^ | (FL_X if x else 0)) &~ FL_U
			}
		}
	}
}

// Drops the ids a full has no hold room for from its S candidates. The tracked list keeps the ids
// of the fulls sent before it until one of them is acked, so a full may send every tracked and
// every owned id again, but only as many others as the hold cap has room for, lowest ids first.
// The full, once acked, frees the ids it lacks, and the ones dropped here follow as deltas.
@(private)
full_hold_room :: proc(wk: ^Worker, pk: ^Peer_Kind, k: int) {
	room := pk.cap - pk.n - (pk.n_owned - owned_tracked(pk))
	assert(room >= 0, "wire: codec: no hold room for the owned ids")
	cands := cand_list(wk, k, .S)
	if len(cands) <= room { return }
	owned := pk.owned[:pk.n_owned]
	n := 0
	for id in cands {
		if track_flags(pk, id) & (FL_H | FL_P) == 0 && !slice.contains(owned, id) {
			if room == 0 { continue }
			room -= 1
		}
		cands[n] = id
		n += 1
	}
	wk.cand_n[k * len(Op) + int(Op.S)] = n
}

// rel with the owned ids it lacks: rel itself when it has them all, else the union in buf.
@(private)
join_owned :: proc "contextless" (rel, owned, buf: []u32) -> []u32 {
	missing := false
	for id in owned {
		i := lower_bound(rel, id)
		missing |= i == len(rel) || rel[i] != id
	}
	if !missing { return rel }
	n, j := 0, 0
	#no_bounds_check for id in rel {
		for j < len(owned) && owned[j] < id {
			buf[n] = owned[j]
			n, j = n + 1, j + 1
		}
		j += int(j < len(owned) && owned[j] == id)
		buf[n] = id
		n += 1
	}
	#no_bounds_check for o in owned[j:] {
		buf[n] = o
		n += 1
	}
	return buf[:n]
}

@(private)
find_cands_sparse :: proc(s: ^Server, wk: ^Worker, p: ^Peer, pk: ^Peer_Kind, k: int, cur: ^Snap, full: bool) {
	v := wk
	{
		ck := &cur.kinds[k]
		pres := ck.present
		rel := pk.relevant
		ids, fl := pk.ids[:pk.n], pk.fl[:pk.n]
		ch := tick_words(s.view.since[k], len(pres), p.cands_tick)
		at := v.kind_at[k]
		cs := v.cand[int(Op.S) * v.sum_n + at:]
		cd := v.cand[int(Op.D) * v.sum_n + at:]
		cds := v.cand[int(Op.DS) * v.sum_n + at:]
		cc := v.cand[int(Op.C) * v.sum_n + at:]
		ns, nd, nds, nc := 0, 0, 0, 0
		if full {
			#no_bounds_check for id, i in ids { if id_has(ch, id) { fl[i] &~= FL_U } }
			if rel == nil {
				ns = id_list(pres, cs)
			} else {
				#no_bounds_check for id in rel {
					cs[ns] = id
					ns += int(id_has(pres, id))
				}
			}
		} else {
			since := tick_words(s.view.since[k], len(pres), p.acked)
			r := 0
			#no_bounds_check for id, i in ids {
				f := fl[i]
				if f & FL_U != 0 && id_has(ch, id) {
					f &~= FL_U
					fl[i] = f
				}
				in_rel := true
				if rel != nil {
					for r < len(rel) && rel[r] < id {
						cs[ns] = rel[r]
						ns += int(id_has(pres, rel[r]))
						r += 1
					}
					in_rel = r < len(rel) && rel[r] == id
					r += int(in_rel)
				}
				if f & FL_P != 0 { continue }
				if !in_rel || !id_has(pres, id) {
					cd[nd] = id
					nd += 1
				} else if f & FL_U == 0 {
					if f & FL_X != 0 {
						cds[nds] = id
						nds += 1
					} else {
						cc[nc] = id
						nc += int(id_has(since, id))
					}
				}
			}
			if rel != nil {
				#no_bounds_check for id in rel[r:] {
					cs[ns] = id
					ns += int(id_has(pres, id))
				}
			} else {
				// Every present id the walk of the tracked list does not meet.
				j := 0
				#no_bounds_check for wi in 0 ..< len(pres) {
					m := pres[wi]
					base := u32(wi << 6)
					// The tracked ids of this word come off its mask; ids is ascending.
					for j < len(ids) && ids[j] < base + 64 {
						m &~= u64(1) << (ids[j] - base)
						j += 1
					}
					for ; m != 0; m &= m - 1 {
						cs[ns] = base + u32(intrinsics.count_trailing_zeros(m))
						ns += 1
					}
				}
			}
		}
		cn := v.cand_n[k * len(Op):][:len(Op)]
		cn[Op.S], cn[Op.D], cn[Op.DS], cn[Op.C] = ns, nd, nds, nc
	}
}

// Picks ops into sel_id and sel_tag while the estimate fits budget bits; C masks are left in
// scratch masks. Returns how many, their estimated bits, and pre: the ops from pre on are owned
// ids past where the walk stopped (peer_own). Budget, packet ids and hold room for every owned
// candidate are kept back from the walk, so an owned op always fits; the owned ids the walk meets
// spend from the walk's share, which leaves a little of the reserve unused.
@(private)
select_ops :: proc(s: ^Server, wk: ^Worker, p: ^Peer, cur, base: ^Snap, full: bool, budget, scale: f32) -> (count: int, used: f32, pre: int) {
	v := wk
	v.dense = 0
	v.stop = -1
	find_cands(s, wk, p, cur, full)
	nk := len(p.kinds)
	// C diffs and puts against the base: its rows, for the C candidates only (history_base).
	if !full {
		at := 0
		for k in 0 ..< nk {
			kd := &s.codec.kinds[k]
			bw := kd.row * s.max_n[k]
			base.kinds[k].blk = history_base(&s.hist[k], kd, s.max_n[k], cand_list(v, k, .C), base.tick, cur.tick, wk.gather[at:][:bw])
			at += bw
		}
	}
	held: [16]int // S ops picked per kind (only S takes hold room): the turn kind is visited twice
	// Hold room kept per kind for the owned ids not tracked yet: peer_own keeps the untracked ids
	// at most the hold cap less n_owned, so the room is always there.
	ohold: [16]int
	bud, cap_ids := budget, p.cap_ids
	owns := false // with no owned ids, the walk ends at its first stop
	for &pk, k in p.kinds {
		if pk.n_owned == 0 { continue }
		owns = true
		for op in CLASS_OPS {
			if full && op != .S { continue }
			cands := cand_list(v, k, op)
			no := 0
			for o in pk.owned[:pk.n_owned] {
				i := lower_bound(cands, o)
				no += int(i < len(cands) && cands[i] == o)
			}
			bud -= op_estimate(s, k, op) * scale * f32(no)
			cap_ids -= no
		}
		ohold[k] = pk.n_owned - owned_tracked(&pk)
		assert(ohold[k] <= pk.cap - pk.n, "wire: codec: no hold room for the owned ids")
	}
	// Past the first stop, the walk goes on for owned ids only.
	owned_only := false
	pre = -1
	for op in CLASS_OPS {
		if full && op != .S { continue }
		// The ring: the turn kind from its cursor to its last id, every other kind whole, then the
		// turn kind from its lowest id up to the cursor.
		for step in 0 ..= nk {
			if owned_only && !owns { break }
			k := (int(p.turn[op]) + step) % nk
			pk := &p.kinds[k]
			cands := cand_list(v, k, op)
			na := len(cands)
			if na == 0 { continue }
			at := lower_bound(cands, u32(pk.cursor[op] % s.max_n[k])) if k == int(p.turn[op]) else 0
			lo, hi := 0, na
			if step == 0 { lo = at } else if step == nk { hi = at }
			if lo == hi { continue }
			n := s.max_n[k]
			ck := &cur.kinds[k]
			est := op_estimate(s, k, op) * scale
			sc := &wk.scratch[k]
			// A full that sends most of a kind diffs all its slots in one pass, which vectorizes,
			// rather than a chunk at a time. Absent slots are zero, so their masks are too.
			if !owned_only && step == 0 && full && pk.relevant == nil && est * f32(na) <= bud {
				s.codec.kinds[k].diff(ck.blk, nil, n, nil, sc.masks)
				v.dense |= u64(1) << uint(k)
			}
			dense := v.dense & (u64(1) << uint(k)) != 0
			// S needs room in the tracked list. A full's candidates have it (full_hold_room).
			hold_room, hres := na, 0
			if op == .S && !full { hold_room, hres = pk.cap - pk.n - held[k], ohold[k] }
			room0 := hold_room
			tag := u8(k << 2) | u8(op)
			diff := op != .D && !dense
			o := Owned_Pick{s, v, p, pk, k, op, tag, ck, base, dense, est}
			if owned_only {
				if pk.n_owned > 0 { pick_owned(&o, cands[lo:hi], &count, &used, &hold_room) }
				if op == .S { held[k] += room0 - hold_room }
				continue
			}
			// In chunks of about what the budget has room for: the candidate ids in cursor order,
			// then their masks in one diff (S and D+S against zero, the fields to send; C against
			// the base, where an id whose values came back to the base's is no change), then the
			// ops that fit. Where the walk stops, the owned ids from there on are picked.
			chunks: for i := lo; i < hi; {
				room := min(cap_ids - count, int((bud - used) / est) + 1)
				if room <= 0 {
					v.stop, v.stop_at = int(tag), cands[i]
					pre, owned_only = count, true
					if pk.n_owned > 0 { pick_owned(&o, cands[i:hi], &count, &used, &hold_room) }
					break
				}
				room = min(room, hold_room - hres, hi - i)
				if room <= 0 {
					// The tracked list is full: the owned ids still get their room.
					if pk.n_owned > 0 { pick_owned(&o, cands[i:hi], &count, &used, &hold_room) }
					break
				}
				ids := cands[i:][:room]
				i += room
				if diff && op == .C && base.tick + 1 == s.tick && cur.tick == s.tick {
					// Against the tick before: the fields its capture changed are the diff.
					hm := s.hist[k].masks
					#no_bounds_check for id in ids { sc.masks[id] |= hm[id] }
				} else if diff {
					s.codec.kinds[k].diff(ck.blk, base.kinds[k].blk if op == .C else nil, n, ids, sc.masks)
				}
				// The client may hold the values of a C or D+S in flight: those fields go too.
				if diff && op == .C {
					if pk.fd.n > 0 {
						#no_bounds_check for id in ids { sc.masks[id] |= fd_get(&pk.fd, id) }
					} else if pk.flight.n > 0 {
						#no_bounds_check for id in ids { sc.masks[id] |= fm_get(&pk.flight, id) }
					}
				}
				if diff && op == .C {
					// The changed ids first, compacted without a branch where they go (each class's
					// ids of a kind are disjoint from the rest, so sel_id has room); then the same
					// budget take over them.
					c0 := count
					m := 0
					#no_bounds_check for id in ids {
						v.sel_id[c0 + m] = id
						m += int(sc.masks[id] != 0)
					}
					if _, stopped := walk_take(v, sc.masks, tag, m, &count, &used, est, bud, cap_ids, true); stopped {
						pre, owned_only = count, true
						if pk.n_owned > 0 { pick_owned(&o, cands[lower_bound(cands[:hi], v.stop_at):hi], &count, &used, &hold_room) }
						break chunks
					}
					continue
				}
				copy(v.sel_id[count:], ids)
				fit, stopped := walk_take(v, sc.masks, tag, room, &count, &used, est, bud, cap_ids, diff)
				hold_room -= fit
				if stopped {
					pre, owned_only = count, true
					if pk.n_owned > 0 { pick_owned(&o, cands[i - room + fit:hi], &count, &used, &hold_room) }
					break chunks
				}
			}
			if op == .S { held[k] += room0 - hold_room }
		}
	}
	if pre < 0 { pre = count }
	return
}

@(private)
Owned_Pick :: struct {
	s:     ^Server,
	v:     ^Worker,
	p:     ^Peer,
	pk:    ^Peer_Kind,
	k:     int,
	op:    Op,
	tag:   u8,
	ck:    ^Snap_Kind,
	base:  ^Snap,
	dense: bool, // the kind's masks are filled already
	est:   f32,
}

// How many of m ids a budget walk takes: the most q with used + est * f32(q) <= bud, the one
// rounding every take uses, and no more than cap_left; used moves past them. The f64 quotient
// is within a step of the f32 answer either way.
@(private)
budget_fit :: proc(used: ^f32, est, bud: f32, m, cap_left: int) -> int {
	k := m
	if est > 0 {
		q := (f64(bud) - f64(used^)) / f64(est)
		k = 0 if q <= 0 else (m if q >= f64(m) else int(q))
		down := 0
		for k > 0 && used^ + est * f32(k) > bud {
			k -= 1
			down += 1
		}
		assert(down <= 2, "wire: codec: a budget quotient two steps past its rounding")
		if k < m && used^ + est * f32(k + 1) <= bud { k += 1 }
		assert(k == m || used^ + est * f32(k + 1) > bud, "wire: codec: a budget quotient two steps short of its rounding")
	} else if used^ > bud {
		k = 0
	}
	fit := min(k, cap_left)
	used^ += est * f32(fit)
	return fit
}

// Takes the first of the m ids at sel_id[count:] (one op's candidates in walk order) that the
// budget and the packet's id cap have room for, tagged. Where it stops, the walk's stop is the
// first id not taken; with zero, the ids not taken lose their masks, which went unsent.
@(private)
walk_take :: proc(v: ^Worker, masks: []u64, tag: u8, m: int, count: ^int, used: ^f32, est, bud: f32, cap_ids: int, zero: bool) -> (fit: int, stopped: bool) {
	list := v.sel_id[count^:][:m]
	fit = budget_fit(used, est, bud, m, cap_ids - count^)
	mem.set(raw_data(v.sel_tag[count^:]), tag, fit)
	count^ += fit
	if fit == m { return fit, false }
	v.stop, v.stop_at = int(tag), list[fit]
	if zero { for rest in list[fit:] { masks[rest] = 0 } }
	return fit, true
}

// Picks the owned ids among cands (ascending, a piece of one visit of the walk) whatever the
// budget: a C only if it changed. One past the packet ids or hold room the reserve kept counts
// in owned_late: peer_own and set_budget keep that from happening.
@(private)
pick_owned :: proc(o: ^Owned_Pick, cands: []u32, count: ^int, used: ^f32, hold_room: ^int) {
	pk, v, k := o.pk, o.v, o.k
	sc := &v.scratch[k]
	n := o.s.max_n[k]
	for id in pk.owned[:pk.n_owned] {
		i := lower_bound(cands, id)
		if i == len(cands) || cands[i] != id { continue }
		one := cands[i:][:1]
		if o.op != .D && !o.dense {
			o.s.codec.kinds[k].diff(o.ck.blk, o.base.kinds[k].blk if o.op == .C else nil, n, one, sc.masks)
			if o.op == .C {
				if pk.fd.n > 0 { sc.masks[id] |= fd_get(&pk.fd, id) } else if pk.flight.n > 0 { sc.masks[id] |= fm_get(&pk.flight, id) }
				if sc.masks[id] == 0 { continue }
			}
		}
		if count^ == o.p.cap_ids || (o.op == .S && hold_room^ <= 0) {
			if o.op != .D && !o.dense { sc.masks[id] = 0 }
			o.p.stats.owned_late += 1
			continue
		}
		v.sel_id[count^] = id
		v.sel_tag[count^] = o.tag
		count^ += 1
		used^ += o.est
		hold_room^ -= 1
	}
}

// list with run after it: the first run as it is, later ones joined in buf.
@(private)
join_run :: #force_inline proc "contextless" (list, buf, run: []u32) -> []u32 {
	if len(list) == 0 { return run }
	if raw_data(list) != raw_data(buf) { copy(buf, list) }
	copy(buf[len(list):], run)
	return buf[:len(list) + len(run)]
}

// The packet's gap at tick t: from p.acked back to p.prev, 0 when the client may hold no rows of
// that tick, the history has none, or the gap does not fit.
@(private)
prev_gap :: proc "contextless" (s: ^Server, p: ^Peer, t: u32) -> u32 {
	if p.prev == 0 || t - p.prev >= SNAP_RING || p.prev + 1 < s.reach { return 0 }
	gap := p.acked - p.prev
	return gap if gap < 1 << SNAP_GAP_BITS else 0
}

// Below one id in this many that can be extrapolated, a kind's bit an id costs more than they save.
@(private)
PREV_MIN_SHARE :: 4

// Sets l to extrapolate the C ids ids (ascending) from their rows at tick a, the client's before
// its base b, and returns whether every one may. Leaves l.ratio 0 when too few have moved.
@(private)
prev_rows :: proc(s: ^Server, wk: ^Worker, pk: ^Peer_Kind, k: int, ids: []u32, a, b: u32, ratio: i64, l: ^Lanes) -> bool {
	rows := wk.rows
	can := 0
	if pk.dense {
		for id in ids {
			e := i32(pk.e[id >> 6] >> (id & 63) & 1)
			rows[id] = e - 1
			can += int(e)
		}
	} else {
		walk: Track_Walk
		for id in ids {
			e := i32(pk.fl[track_next(pk, &walk, id)] / FL_E & 1)
			rows[id] = e - 1
			can += int(e)
		}
	}
	if can * PREV_MIN_SHARE < len(ids) { return false }
	kd, n := &s.codec.kinds[k], s.max_n[k]
	if rec := s.hist[k].rec[b % SNAP_RING]; can == len(ids) && b == a + 1 && rec.dense {
		assert(rec.tick == b, "wire: codec: prev_rows: a ring tick has no record")
		if rec.m * PREV_MIN_SHARE < len(ids) { return false } // m counts its changed ids
		l.prev, l.prev_n, l.ratio = s.hist[k].arena[rec.at:][:n * kd.row], n, ratio
		return true
	}
	l.prev, l.prev_n = history_rows(&s.hist[k], kd, n, ids, a, b, rows, wk.prevs[:n * kd.row])
	if l.prev_n == 0 { return false }
	moved := 0
	for id in ids { moved += int(rows[id] >= 0) }
	if moved * PREV_MIN_SHARE < len(ids) { return false }
	l.rows, l.ratio = rows, ratio
	return can == len(ids)
}

// Writes the packet of the first count selected ops; returns its bytes, or -1 past MAX_MESSAGE.
@(private)
encode_ops :: proc(s: ^Server, wk: ^Worker, p: ^Peer, cur, base: ^Snap, full: bool, count: int) -> int {
	v := wk
	v.mask_saved = 0
	when ODIN_TEST { shared_mask_at = -1 }
	w := bits.writer(wk.out)
	bits.put(&w, cur.tick, 32)
	bits.put(&w, u32(u8(p.slack)), SNAP_SLACK_BITS)
	gap := 0 if full else prev_gap(s, p, cur.tick)
	bits.put(&w, 0 if full else cur.tick - p.acked, SNAP_BACK_BITS)
	bits.put(&w, gap, SNAP_GAP_BITS)
	when WIRE_BIT_TRACE {
		bit_trace.packets += 1
		bit_trace.header += bits.written(&w)
		at := bits.written(&w)
	}
	for k in s.codec.wire_order {
		kd := &s.codec.kinds[k]
		sc := &wk.scratch[k]
		// Each class of a kind is one run of the selection, or two for its turn kind (see
		// commit_ops). A list of one run is read in place; more runs (two of a class, or S and
		// D+S, or D and D+S) join in scratch.
		ls, ld, lc: []u32
		for i := 0; i < count; {
			j := run_end(v.sel_tag[:count], i)
			if int(v.sel_tag[i] >> 2) == k {
				run := v.sel_id[i:j]
				switch Op(v.sel_tag[i] & 3) {
				case .S: ls = join_run(ls, sc.s, run)
				case .D: ld = join_run(ld, sc.d, run)
				case .DS:
					ls = join_run(ls, sc.s, run)
					ld = join_run(ld, sc.d, run)
				case .C: lc = join_run(lc, sc.c, run)
				}
			}
			i = j
		}
		ns, nd, nc := len(ls), len(ld), len(lc)
		if ns + nd + nc == 0 {
			bits.put(&w, 0, 1)
			when WIRE_BIT_TRACE { bit_trace.header += 1 }
			continue
		}
		bits.put(&w, 1, 1)
		m := s.maps[k]
		when WIRE_BIT_TRACE {
			bit_trace.header += 1
			bit_trace.ids[0] += ns
			bit_trace.ids[1] += nd
			bit_trace.ids[2] += nc
			at = bits.written(&w)
		}
		// Each list's wire order goes to its scratch list, which the masks and fields then follow.
		bits.ids_put(&w, m, ls, wk.bits, sc.s)
		when WIRE_BIT_TRACE { bit_trace.id_bits[0] += bits.written(&w) - at; at = bits.written(&w) }
		bits.ids_put(&w, m, ld, wk.bits, sc.d)
		when WIRE_BIT_TRACE { bit_trace.id_bits[1] += bits.written(&w) - at; at = bits.written(&w) }
		l := Lanes{s_ids = sc.s[:ns], c_ids = sc.c[:nc], masks = sc.masks, ids = sc.lanes}
		offer := gap != 0 && nc > 0 && kd.coded > 0
		all := offer && prev_rows(s, wk, &p.kinds[k], k, lc, p.prev, p.acked, lane_ratio(cur.tick - p.acked, gap), &l)
		changed_put(&w, wk, &p.kinds[k], m, ld, lc, sc.c)
		when WIRE_BIT_TRACE { bit_trace.id_bits[2] += bits.written(&w) - at; at = bits.written(&w) }
		lw := w // in registers: see lane_put
		if ns + nc > 0 {
			// 1 and one mask when every S and C id has it and that is the smaller form, else 0 and
			// the smaller of the per-id masks and a flag per id and field.
			shared := sc.masks[sc.s[0] if ns > 0 else sc.c[0]]
			some, every, prev, runs := u64(0), ~u64(0), u64(0), 0
			for list in ([2][]u32{sc.s[:ns], sc.c[:nc]}) {
				for id in list {
					mask := sc.masks[id]
					some |= mask
					every &= mask
					runs += int(mask != prev)
					prev = mask
				}
			}
			// The per-id form: 1 bit an id, and F for each that differs from the one before (from 0,
			// the first).
			per := ns + nc + kd.fields * runs
			same := some == every && kd.fields < per
			bits.put(&lw, u32(same), 1)
			planes := false
			if !same {
				// 2 bits for a field all ids agree on; else 2 and a flag each, or at least 9.
				differ := int(intrinsics.count_ones(some ~ every))
				if 2 * kd.fields + differ * min(ns + nc, 7) < per {
					before := lw
					from := bits.written(&lw)
					bits.put(&lw, 1, 1)
					planes_put(&lw, sc.masks, sc.s[:ns], sc.c[:nc], kd.fields, wk.planes)
					planes = bits.written(&lw) - from - 1 < per
					if !planes { lw = before }
				}
				if !planes { bits.put(&lw, 0, 1) }
			}
			if same {
				v.mask_saved += per - 1 - kd.fields
				when ODIN_TEST { if nc > 0 { shared_mask_at = bits.written(&lw) } }
				mask_put(&lw, shared, kd.fields)
			} else if !planes {
				v.mask_saved -= 2
				prev = 0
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
			}
		}
		w = lw
		if offer { bits.put(&w, u32(l.ratio != 0), 1) }
		if l.ratio != 0 {
			bits.put(&w, u32(all), 1)
			// An id with the base's row there codes the same either way.
			if !all {
				for id, i in sc.c[:nc] { wk.bits[i >> 6] |= u64(l.rows[id] >= 0) << uint(i & 63) }
				bits.flags_put(&w, wk.bits, nc)
			}
		}
		when WIRE_BIT_TRACE { bit_trace.masks += bits.written(&w) - at; at = bits.written(&w) }
		kd.put(&w, cur.kinds[k].blk, nil if full else base.kinds[k].blk, s.max_n[k], &l)
		when WIRE_BIT_TRACE { bit_trace.fields += bits.written(&w) - at }
	}
	when WIRE_BIT_TRACE { bit_trace.total += bits.written(&w) }
	n, ok := bits.finish(&w)
	return n if ok else -1
}


// The changed ids lc of a kind, their wire order to order: the gaps between them in the id space,
// or a flag for each row the client holds at the baseline (pk's H, which its present set there is)
// less ld, the ones this packet despawns: bits.held_put. The flags go by ascending id, whether pk
// is a list, whose places stand for its ids here, or a bitset.
@(private)
changed_put :: proc(w: ^bits.Writer, wk: ^Worker, pk: ^Peer_Kind, m: bits.Id_Map, ld, lc, order: []u32) {
	// pk.n counts the ids with only a spawn in flight too: near enough to choose by.
	if len(lc) == 0 || !(bits.held_smaller(len(lc), pk.n, m.bits) || HELD_ALWAYS) {
		bits.ids_put(w, m, lc, wk.bits, order, true)
		return
	}
	picks := order[:len(lc)]
	if pk.dense {
		copy(picks, lc)
		// Out of H while it is coded and back after, as a copy takes a pass over the whole id space.
		for id in ld {
			assert(pk.h[id >> 6] >> (id & 63) & 1 == 1, "wire: codec: a despawn of a row not held")
			pk.h[id >> 6] &~= u64(1) << (id & 63)
		}
		bits.held_put(w, pk.h, picks, m.bits, wk.bits)
		for id in ld { pk.h[id >> 6] |= u64(1) << (id & 63) }
		return
	}
	held := wk.scr[:(pk.n + 63) / 64]
	held_flags(pk.fl[:pk.n], held)
	for id in ld {
		i := track_find(pk, id)
		assert(i >= 0, "wire: codec: a despawn of an id not tracked")
		held[i >> 6] &~= u64(1) << uint(i & 63)
	}
	walk: Track_Walk
	for id, i in lc {
		at := track_next(pk, &walk, id)
		assert(at >= 0, "wire: codec: a change of an id not tracked")
		picks[i] = u32(at)
	}
	bits.held_put(w, held, picks, m.bits, wk.bits)
	for &at in picks { at = pk.ids[at] }
	mem.zero_slice(held)
}

// H of a list's flags as a bitset, bit i for fl[i].
@(private)
held_flags :: proc "contextless" (fl: []u8, out: []u64) {
	#assert(FL_H == 1)
	assert_contextless(len(out) == (len(fl) + 63) / 64, "wire: codec: held_flags: two sizes")
	#no_bounds_check for &word, w in out {
		v: #simd[64]u8
		if at := w << 6; at + 64 <= len(fl) {
			v = intrinsics.unaligned_load((^#simd[64]u8)(&fl[at]))
		} else {
			last: [64]u8
			copy(last[:], fl[at:])
			v = transmute(#simd[64]u8)last
		}
		word = transmute(u64)intrinsics.simd_extract_lsbs(v)
	}
}

// Tests only: -define:WIRE_CODEC_HELD=true lists every changed set by the held rows, so that the
// codec suite checks at each delta that both sides hold the same ones.
@(private)
HELD_ALWAYS :: #config(WIRE_CODEC_HELD, false)

// Encodes the newest tick for p within its budget: a delta against p.acked, or a full snapshot
// of what fits (at join, after a lost fate, or SNAP_RING ticks behind). pkt is nil when the
// budget has no room yet or a full is in flight; it is valid until the next encode; full picks
// its channel.
server_encode :: proc(s: ^Server, p: ^Peer) -> (pkt: []u8, full: bool) {
	pkt, full = encode_one(s, main_worker(s), p)
	if p.want_grow { fm_grow_peer(s, p) }
	return
}

// The lowest est_scale: what a packet's ratio may teach, and what a full selects at.
EST_SCALE_MIN :: 1.0 / 64

@(private)
encode_one :: proc(s: ^Server, wk: ^Worker, p: ^Peer) -> (pkt: []u8, full: bool) {
	assert(s.tick != 0, "codec.server_encode before the first capture")
	assert(len(wk.out) >= p.max_message, "wire: codec: a peer whose packets outgrow the worker's buffer")
	defer peer_refs(s, wk, p)
	v := wk
	t := s.tick
	// The ring's snaps hold presence; the values come from the history (worker_scratch).
	cur := &wk.cur
	cur.tick = t
	for &sk, k in cur.kinds { sk.present = s.ring[t % SNAP_RING].kinds[k].present }
	if p.rate != 0 { p.credit = min(p.credit + p.per_tick, p.cap * p.rate) }
	// Without a branch a slot, so it vectorizes: a lost fate is rare.
	late := false
	for ft in p.fly_tick { late |= ft != 0 && t - ft >= FLY }
	if late {
		p.stats.fate_lost += 1
		lose_flight(s, wk, p, t)
	}
	if !p.need_full && (p.acked == 0 || t - p.acked >= SNAP_RING || p.acked + 1 < s.reach) {
		if p.acked != 0 { wk.stats.too_old += 1 }
		full_next(s, wk, p)
	}
	full = p.need_full
	if full && p.full_tick != 0 && t - p.full_tick < SNAP_RING { return nil, true }
	avail := p.max_message * 8
	if p.rate != 0 { avail = min(avail, p.credit / p.rate - p.overhead, p.cap - p.overhead) }
	empty := SNAP_HEADER_BITS + len(p.kinds) + 7
	// Under the floor a tick's credit pays for an empty packet or less. The peer saves it up until
	// one op of any size fits, else empty packets would spend it all and nothing would ever arrive.
	if p.rate != 0 && p.credit < packet_floor(s, p.overhead / 8) * p.rate { avail = min(avail, empty - 1) }
	// Owned ids go even past the budget (peer_own).
	owns := false
	for &pk in p.kinds { owns |= pk.n_owned > 0 }
	if avail < empty && !owns { return nil, full }
	base: ^Snap
	if rb := ring_find(&s.ring, p.acked); rb != nil && !full {
		base = &wk.base
		base.tick = rb.tick
		for &sk, k in base.kinds { sk.present = rb.kinds[k].present }
	}
	// peer_own's refusals keep owned ops from going late: one that does is a bug, logged.
	late0 := p.stats.owned_late
	defer if d := p.stats.owned_late - late0; d > 0 {
		wk.stats.owned_late += d
		if wk.direct { transport.logf(s.log, .Error, "wire: codec: %d owned ops could not go this tick", d) }
		when ODIN_DEBUG { panic("wire: codec: an owned op could not go") }
	}
	// A full selects at the lowest scale, so it takes every candidate that could fit, and the
	// trim below keeps what does: sized by the estimate (est_scale starts at 1, and a spawn's
	// estimate runs about 1.4x its real bits), a full at join left a seventh of 4096 spawns to
	// the next delta. The packet's ratio then sets est_scale as for any other; the lowest scale
	// is never stored on the peer, so a full that teaches nothing leaves est_scale as it was.
	scale := EST_SCALE_MIN if full else p.est_scale
	if owns && !full { lift_owned(p) }
	count, used, pre := select_ops(s, wk, p, cur, base, full, f32(avail - empty), scale)
	if count == 0 && avail < empty { return nil, full }
	nb := encode_ops(s, wk, p, cur, base, full, count)
	if nb < 0 || nb * 8 > avail {
		p.stats.trims += 1
		kept := count
		if owns {
			count, kept = trim_owned(s, wk, p, cur, base, full, count, pre, avail)
		} else {
			lo, hi := 0, count - 1
			for lo < hi {
				mid := (lo + hi + 1) / 2
				if b := encode_ops(s, wk, p, cur, base, full, mid); b >= 0 && b * 8 <= avail { lo = mid } else { hi = mid - 1 }
			}
			for i in lo ..< count { wk.scratch[v.sel_tag[i] >> 2].masks[v.sel_id[i]] = 0 }
			count, kept = lo, lo
		}
		// The walk now stops past the last op of the walk's own kept.
		wk.stop = int(v.sel_tag[kept - 1]) if kept > 0 else -1
		if kept > 0 { wk.stop_at = v.sel_id[kept - 1] + 1 }
		nb = encode_ops(s, wk, p, cur, base, full, count)
		assert(nb >= 0 && (nb * 8 <= avail || kept == 0), "wire: codec.server_encode: an empty packet past the cap")
		// The ratio below compares the bits sent with the estimate of the ops sent: select's used
		// counts the ops the trim dropped too, so the ratio read low and est_scale fell under the
		// truth, and the next walk took too much and was trimmed again, every saturated tick.
		used = sel_used(s, wk, count, scale)
	} else {
		when ODIN_DEBUG {
			u := sel_used(s, wk, count, scale)
			assert(abs(u - used) <= 1e-3 * max(used, 1), "wire: codec: select's used is not the estimate of its ops")
		}
	}
	if count > 0 && used > 0 {
		ratio := f32(nb * 8 - empty + wk.mask_saved) / used * scale
		p.est_scale = clamp(ratio * 1.05, EST_SCALE_MIN, 1)
	}
	when ODIN_TEST { if owns { owned_seen_bits = owned_ops_bits(s, wk, p, cur, base, full, count) } }
	commit_ops(s, wk, p, full, count)
	for k in 0 ..< len(p.kinds) {
		if v.dense & (u64(1) << uint(k)) != 0 { mem.zero_slice(wk.scratch[k].masks[:s.max_n[k]]) }
	}
	// Every mask is zero between packets: the next walk ORs the flight's fields into them, and a
	// mask left on an id the walk did not take would send stale fields with it.
	when ODIN_TEST {
		for k in 0 ..< len(p.kinds) {
			for mk in wk.scratch[k].masks[:s.max_n[k]] { assert(mk == 0, "wire: codec.server_encode: a mask left set past the packet") }
		}
	}
	wk.stats.bytes_out += nb
	// Owned ids past the budget take the credit below zero, a packet's worth at most.
	if p.rate != 0 { p.credit = max(p.credit - (nb * 8 + p.overhead) * p.rate, -p.cap * p.rate) }
	if full {
		p.full_tick = t
		p.stats.fulls += 1
		wk.stats.fulls += 1
	} else {
		wk.stats.deltas += 1
		if nb > endpoint.FRAG_BYTES { wk.stats.fragmented += 1 }
	}
	return wk.out[:nb], full
}


// The estimate of the first count selected ops at scale, as select_ops adds it for each.
@(private)
sel_used :: proc "contextless" (s: ^Server, wk: ^Worker, count: int, scale: f32) -> f32 {
	#assert(len(Op) == 4) // a tag is kind << 2 | op
	n: [KINDS_MAX * len(Op)]int // by tag; common_init refuses more kinds
	for tag in wk.sel_tag[:count] { n[tag] += 1 }
	used: f32
	for c, tag in n {
		if c != 0 { used += op_estimate(s, tag >> 2, Op(tag & 3)) * scale * f32(c) }
	}
	return used
}

// A trim with owned ids selected: the longest prefix of the walk's ops, below pre, that fits
// avail with every owned op after it kept too (in walk order, past the prefix). Owned ops alone
// may pass avail; past MAX_MESSAGE the last of them go, counted in owned_late. Clears the masks
// of the ops dropped; returns the ops kept and how many of them are the prefix.
@(private)
trim_owned :: proc(s: ^Server, wk: ^Worker, p: ^Peer, cur, base: ^Snap, full: bool, count, pre, avail: int) -> (n, kept: int) {
	v := wk
	// The owned ops by place, at most OWNED_MAX a kind as each id has one class.
	MAX :: OWNED_MAX * 16
	pos: [MAX]int
	oid: [MAX]u32
	otag: [MAX]u8
	no := 0
	for i in 0 ..< count {
		pk := &p.kinds[v.sel_tag[i] >> 2]
		o := pk.owned[:pk.n_owned]
		j := lower_bound(o, v.sel_id[i])
		if j == len(o) || o[j] != v.sel_id[i] { continue }
		pos[no], oid[no], otag[no] = i, v.sel_id[i], v.sel_tag[i]
		no += 1
	}
	// The ops of a cut at mid: sel[:mid], then the owned ops from mid on, from f; what they cover
	// goes to bk, and back after.
	bk_id: [MAX]u32
	bk_tag: [MAX]u8
	try :: proc(s: ^Server, wk: ^Worker, p: ^Peer, cur, base: ^Snap, full: bool, mid, f, to: int, oid: []u32, otag: []u8, bk_id: []u32, bk_tag: []u8) -> int {
		w := to - f
		copy(bk_id[:w], wk.sel_id[mid:][:w])
		copy(bk_tag[:w], wk.sel_tag[mid:][:w])
		copy(wk.sel_id[mid:], oid[f:to])
		copy(wk.sel_tag[mid:], otag[f:to])
		b := encode_ops(s, wk, p, cur, base, full, mid + w)
		copy(wk.sel_id[mid:], bk_id[:w])
		copy(wk.sel_tag[mid:], bk_tag[:w])
		return b
	}
	first :: proc(pos: []int, mid: int) -> int {
		f := 0
		for f < len(pos) && pos[f] < mid { f += 1 }
		return f
	}
	lo, hi := 0, pre - 1
	for lo < hi {
		mid := (lo + hi + 1) / 2
		f := first(pos[:no], mid)
		if b := try(s, wk, p, cur, base, full, mid, f, no, oid[:], otag[:], bk_id[:], bk_tag[:]); b >= 0 && b * 8 <= avail { lo = mid } else { hi = mid - 1 }
	}
	f := first(pos[:no], lo)
	to := no
	if lo == 0 {
		// The owned ops alone, past MAX_MESSAGE: the last go.
		for to > 0 && try(s, wk, p, cur, base, full, 0, 0, to, oid[:], otag[:], bk_id[:], bk_tag[:]) < 0 { to -= 1 }
		p.stats.owned_late += no - to
	}
	// Clear the masks of what goes: the walk's ops from lo on, the owned past to.
	q := f
	for i in lo ..< count {
		if q < no && pos[q] == i {
			q += 1
			if q <= to { continue }
		}
		wk.scratch[v.sel_tag[i] >> 2].masks[v.sel_id[i]] = 0
	}
	copy(v.sel_id[lo:], oid[f:to])
	copy(v.sel_tag[lo:], otag[f:to])
	return lo + max(to - f, 0), lo
}

// Tests only: the bit where the last encode_ops wrote a shared mask, of the last kind that sent
// one with C ids, -1 for none; on the encoding thread. Declared as owned_seen_bits is.
@(private, thread_local)
shared_mask_at: int

// Tests only: the bits of the last packet's owned ops encoded alone (owned_ops_bits), on the
// encoding thread. Declared outside the when, as odin check reads the test files without ODIN_TEST.
@(private, thread_local)
owned_seen_bits: int

when ODIN_TEST {
	// The bits the owned ops among the count selected take in a packet of their own, header
	// included; wk.out holds the whole packet again after.
	@(private)
	owned_ops_bits :: proc(s: ^Server, wk: ^Worker, p: ^Peer, cur, base: ^Snap, full: bool, count: int) -> int {
		v := wk
		MAX :: OWNED_MAX * 16
		bk_id: [MAX]u32
		bk_tag: [MAX]u8
		oid: [MAX]u32
		otag: [MAX]u8
		no := 0
		for i in 0 ..< count {
			pk := &p.kinds[v.sel_tag[i] >> 2]
			o := pk.owned[:pk.n_owned]
			j := lower_bound(o, v.sel_id[i])
			if j == len(o) || o[j] != v.sel_id[i] { continue }
			oid[no], otag[no] = v.sel_id[i], v.sel_tag[i]
			no += 1
		}
		copy(bk_id[:no], v.sel_id[:no])
		copy(bk_tag[:no], v.sel_tag[:no])
		copy(v.sel_id[:no], oid[:no])
		copy(v.sel_tag[:no], otag[:no])
		b := encode_ops(s, wk, p, cur, base, full, no)
		copy(v.sel_id[:no], bk_id[:no])
		copy(v.sel_tag[:no], bk_tag[:no])
		encode_ops(s, wk, p, cur, base, full, count)
		return b * 8
	}
}

// The end of the run of tags equal to tags[i].
@(private)
run_end :: #force_inline proc "contextless" (tags: []u8, i: int) -> int #no_bounds_check {
	j := i + 1
	// Eight tags a step: runs are long (a class of a kind each).
	rep := u64(tags[i]) * 0x0101010101010101
	for j + 8 <= len(tags) {
		d := intrinsics.unaligned_load((^u64)(&tags[j])) ~ rep
		if d != 0 { return j + int(intrinsics.count_trailing_zeros(d) >> 3) }
		j += 8
	}
	for j < len(tags) && tags[j] == tags[i] { j += 1 }
	return j
}


// Files the sent ops in the packet's slot and marks them in the tracked lists; clears their masks.
@(private)
commit_ops :: proc(s: ^Server, wk: ^Worker, p: ^Peer, full: bool, count: int) {
	v := wk
	nk := len(p.kinds)
	slot := int(s.tick % FLY)
	counts := p.fly_n[slot * nk * len(Op):][:nk * len(Op)]
	for &c in counts { c = 0 } // a few words: no memset call
	for i := 0; i < count; {
		j := run_end(v.sel_tag[:count], i)
		counts[v.sel_tag[i]] += i32(j - i)
		i = j
	}
	offs: [KINDS_MAX * len(Op)]i32 = ---
	assert(nk * len(Op) <= len(offs), "wire: codec: more than KINDS_MAX kinds")
	at: i32
	for c, i in counts {
		offs[i] = at
		at += c
	}
	ids := p.fly_ids[slot * p.cap_ids:][:p.cap_ids]
	// select_ops picks each class of each kind in ring order, one run, or two for the turn kind
	// (its ids from the cursor, then those below it): they go to the class's place in the slot.
	for i := 0; i < count; {
		tag := int(v.sel_tag[i])
		j := run_end(v.sel_tag[:count], i)
		run := v.sel_id[i:j]
		copy(ids[offs[tag]:], run)
		k, op := tag >> 2, Op(tag & 3)
		pk := &p.kinds[k]
		masks := wk.scratch[k].masks
		if op == .C || op == .DS {
			// An op the table has no room for goes unrecorded; the main thread grows it later.
			every := ~u64(0) >> uint(64 - s.codec.kinds[k].fields)
			kept := 0
			if pk.fd.width != 0 {
				if op == .C {
					#no_bounds_check for id in run { fd_add(&pk.fd, id, masks[id]) }
				} else {
					for id in run { fd_add(&pk.fd, id, every) }
				}
				kept = len(run)
			} else if op == .C {
				#no_bounds_check for id in run { kept += int(fm_add(&pk.flight, id, masks[id])) }
			} else {
				for id in run { kept += int(fm_add(&pk.flight, id, every)) }
			}
			if kept != len(run) {
				p.want_grow = true
				p.stats.unrecorded += len(run) - kept
			}
		}
		if pk.dense {
			dense_commit(s, wk, pk, k, op, run)
		} else {
			commit_sparse(s, wk, pk, k, op, run)
		}
		// A kind a full diffed in one pass is zeroed whole after commit.
		if op != .D && v.dense & (u64(1) << uint(k)) == 0 { #no_bounds_check for id in run { masks[id] = 0 } }
		p.stats.ops[op] += j - i
		offs[tag] += i32(j - i)
		i = j
	}
	ref_move(s, wk, &p.fly_tick[slot], s.tick)
	p.fly_full[slot] = full
	// The ring goes on where the budget ran out; the kinds past the turn walk from their lowest id.
	if v.stop >= 0 {
		op, k := Op(v.stop & 3), v.stop >> 2
		p.turn[op] = u8(k)
		p.kinds[k].cursor[op] = int(v.stop_at) % s.max_n[k]
	}
	for &pk, k in p.kinds {
		for op in Op { if k != int(p.turn[op]) { pk.cursor[op] = 0 } }
	}
}

@(private)
commit_sparse :: proc(s: ^Server, wk: ^Worker, pk: ^Peer_Kind, k: int, op: Op, run: []u32) {
	{
		#no_bounds_check switch op {
		case .S:
			track_enter(s, wk, pk, k, run)
		case .D:
			w: Track_Walk
			for id in run { pk.fl[track_next(pk, &w, id)] |= FL_P }
		case .DS, .C:
			w: Track_Walk
			for id in run { pk.fl[track_next(pk, &w, id)] |= FL_U }
		}
	}
}

// The length of the ascending head of run, which is in cursor order: an ascending run from the
// cursor on, then one from the lowest id below it.
@(private)
wrap_at :: proc "contextless" (run: []u32) -> int #no_bounds_check {
	for q in 1 ..< len(run) { if run[q] < run[q - 1] { return q } }
	return len(run)
}

// Sets P on the S ids of run, entering the untracked ones (a full sends held ids too), in one
// merge from the back: run sorted is its tail, then its head.
@(private)
track_enter :: proc(s: ^Server, wk: ^Worker, pk: ^Peer_Kind, k: int, run: []u32) {
	w := wrap_at(run)
	head, tail := run[:w], run[w:]
	sorted :: #force_inline proc "contextless" (head, tail: []u32, q: int) -> u32 #no_bounds_check {
		return tail[q] if q < len(tail) else head[q - len(tail)]
	}
	ids, fl := pk.ids, pk.fl
	if pk.n == 0 {
		// Nothing tracked (a new client's full): the run sorted is the list.
		assert(len(run) <= len(ids), "wire: codec: S past the tracked list's cap")
		copy(ids, tail)
		copy(ids[len(tail):], head)
		for &f in fl[:len(run)] { f = FL_P }
		#no_bounds_check for id in run { hold_inc(s, wk, k, id) }
		pk.n = len(run)
		return
	}
	add := 0
	i := 0
	#no_bounds_check for q in 0 ..< len(run) {
		id := sorted(head, tail, q)
		for i < pk.n && ids[i] < id { i += 1 }
		if i < pk.n && ids[i] == id {
			fl[i] |= FL_P
		} else {
			add += 1
		}
	}
	if add == 0 { return }
	assert(pk.n + add <= len(ids), "wire: codec: S past the tracked list's cap")
	at := pk.n + add - 1
	i = pk.n - 1
	#no_bounds_check for q := len(run) - 1; q >= 0; at -= 1 {
		id := sorted(head, tail, q)
		if i >= 0 && ids[i] >= id {
			if ids[i] == id { q -= 1 }
			ids[at], fl[at] = ids[i], fl[i]
			i -= 1
		} else {
			ids[at], fl[at] = id, FL_P
			hold_inc(s, wk, k, id)
			q -= 1
		}
	}
	pk.n += add
}

// Drops the tracked ids with neither H nor P.
@(private)
track_compact :: proc(pk: ^Peer_Kind) {
	// Most acks drop nothing: a read-only scan finds the first dead id before any copy.
	n := 0
	#no_bounds_check for n < pk.n && pk.fl[n] & (FL_H | FL_P) != 0 { n += 1 }
	#no_bounds_check for i in n ..< pk.n {
		f := pk.fl[i]
		pk.ids[n], pk.fl[n] = pk.ids[i], f
		n += int(f & (FL_H | FL_P) != 0)
	}
	pk.n = n
}

// X |= changed(from+1..to) on the held ids; ticks past the ring mark every held id stale.
@(private)
fold_x :: proc(s: ^Server, wk: ^Worker, p: ^Peer, from, to: u32) {
	if from == 0 { return }
	// The step comes first: to may be the last u32, which no t is past.
	for t := from; t < to; {
		t += 1
		for &pk, k in p.kinds {
			if pk.dense {
				dense_fold_x(s, &pk, k, t)
				continue
			}
			ids, fl := pk.ids[:pk.n], pk.fl[:pk.n]
			if s.tick - t >= SNAP_RING {
				for &f in fl { if f & FL_H != 0 { f |= FL_X } }
				continue
			}
			ch := tick_words(s.view.changed[k], (s.max_n[k] + 63) / 64, t)
			// Branchless: FL_X is FL_H shifted up one, so X |= H & changed.
			#assert(FL_X == FL_H << 1)
			#no_bounds_check for id, i in ids {
				bit := u8(ch[id >> 6] >> (id & 63)) & FL_H
				fl[i] |= (fl[i] & bit) << 1
			}
		}
	}
}

// Takes the client's ack, which rides on its input packet, and folds every packet whose fate it
// tells, in tick order. Refused and counted for a future tick, or for a tick the server never sent
// this client; an ack not past the last one changes nothing.
server_ack :: proc(s: ^Server, p: ^Peer, ack: Ack) -> bool {
	return ack_one(s, main_worker(s), p, ack)
}

@(private)
ack_one :: proc(s: ^Server, wk: ^Worker, p: ^Peer, ack: Ack) -> bool {
	// After the checks below: refs take only ticks the server sent, never the raw ack.
	defer peer_refs(s, wk, p)
	n := ack.newest
	if n > s.tick {
		wk.stats.bad_acks += 1
		return false
	}
	if n == 0 || n <= p.acked {
		wk.stats.acks += 1
		return true
	}
	if p.fly_tick[n % FLY] != n {
		if n < p.lost_below {
			wk.stats.acks += 1
			return true
		}
		wk.stats.bad_acks += 1
		return false
	}
	wk.stats.acks += 1
	for &pk in p.kinds { pk.rewind = {} }
	f := p.acked
	prev := p.acked
	if prev != 0 { mark_prev(p) }
	first := n - FLY if n > FLY else 1
	for t in max(p.acked + 1, first) ..= n {
		slot := int(t % FLY)
		applied := t == n || ack.mask & (u32(1) << (n - 1 - t)) != 0
		if p.fly_tick[slot] != t {
			continue // nothing sent, or taken for lost: a full follows (lose_flight), and clears prev
		}
		fold_x(s, wk, p, f, t)
		f = t
		if p.fly_full[slot] {
			if applied {
				fold_full(s, wk, p, slot, t)
				if t == n { prev = 0 }
			} else if p.full_tick == t {
				// p keeps the lost full's bits until a full is applied; the next encode sends one.
				p.full_tick = 0
			}
		} else {
			fold_delta(s, wk, p, slot, t, applied)
		}
		if applied && t < n {
			prev = t
			mark_prev(p)
		}
		ref_move(s, wk, &p.fly_tick[slot], 0)
	}
	fold_x(s, wk, p, f, n)
	for &pk, k in p.kinds {
		if !pk.dense { track_compact(&pk) }
		nk := s.max_n[k]
		for op in Op { pk.cursor[op] = (pk.cursor[op] - pk.rewind[op] + nk) % nk }
	}
	// A lost S or D outside the turn kind moves the turn to it, from its lowest lost id (the other
	// kinds' cursors are 0), so retries go first; every other kind then walks from its lowest id.
	for op in ([2]Op{.S, .D}) {
		t := int(p.turn[op])
		if p.kinds[t].rewind[op] != 0 { continue }
		for step in 1 ..< len(p.kinds) {
			k := (t + step) % len(p.kinds)
			if p.kinds[k].rewind[op] == 0 { continue }
			p.turn[op] = u8(k)
			for &pk, j in p.kinds { if j != k { pk.cursor[op] = 0 } }
			break
		}
	}
	p.acked, p.prev = n, prev
	return true
}

// Within a fold, at a tick the client applied: E on the ids whose row the client holds as the
// server had it at that tick, H and not X. An applied D takes it off again, a full off every id.
@(private)
mark_prev :: proc "contextless" (p: ^Peer) {
	#assert(FL_E == FL_H << 4 && FL_E == FL_X << 3)
	for &pk in p.kinds {
		if pk.dense {
			#no_bounds_check for &e, wi in pk.e { e = pk.h[wi] &~ pk.x[wi] }
			continue
		}
		for &f in pk.fl[:pk.n] { f = (f &~ FL_E) | (f & FL_H) << 4 &~ ((f & FL_X) << 3) }
	}
}


// A packet's fate, folded into the tracked lists. Its D+S and C ids lose U only if they have not
// changed since its tick t: a changed id's U, if set, belongs to a later packet still in flight.
#assert(FLY < SNAP_RING) // a fold's tick is still in the changed-since ring
@(private)
fold_delta :: proc(s: ^Server, wk: ^Worker, p: ^Peer, slot: int, t: u32, applied: bool) {
	for &pk, k in p.kinds {
		n := s.max_n[k]
		later := tick_words(s.view.since[k], len(s.view.since[k]) / SNAP_RING, t)
		for op in Op {
			run := fly_list(p, slot, k, op)
			if !applied && len(run) > 0 {
				p.stats.lost[op] += len(run)
				if op == .S || op == .D {
					for id in run { pk.rewind[op] = max(pk.rewind[op], (pk.cursor[op] - int(id) + n) % n) }
				}
			}
			if pk.dense { dense_fold(s, wk, &pk, k, op, run, later, applied) } else { fold_sparse(s, wk, &pk, k, op, run, later, applied) }
			// Applied or lost, the op's fate is known: its fields leave the in-flight masks.
			if op == .C || op == .DS {
				if pk.fd.width != 0 { for id in run { fd_drop(&pk.fd, id) } } else { for id in run { fm_drop(&pk.flight, id) } }
			}
		}
	}
}

@(private)
fold_sparse :: proc(s: ^Server, wk: ^Worker, pk: ^Peer_Kind, k: int, op: Op, run: []u32, later: []u64, applied: bool) {
	{
		{
			w: Track_Walk
			for id in run {
				i := track_next(pk, &w, id)
				switch op {
				case .S:
					assert(i >= 0 && pk.fl[i] & FL_P != 0, "wire: codec: an S in flight for an untracked id")
					pk.fl[i] &~= FL_P
					if applied {
						pk.fl[i] = (pk.fl[i] | FL_H) &~ FL_X
					} else if pk.fl[i] & FL_H == 0 {
						hold_dec(s, wk, k, id)
					}
				case .D:
					assert(i >= 0 && pk.fl[i] & FL_P != 0, "wire: codec: a D in flight for an untracked id")
					pk.fl[i] &~= FL_P
					if applied {
						pk.fl[i] = 0
						hold_dec(s, wk, k, id)
					}
				case .DS, .C:
					// A D adopted since dropped the id: nothing left to mark.
					if i < 0 { continue }
					if !id_has(later, id) { pk.fl[i] &~= FL_U }
					if applied { pk.fl[i] &~= FL_X }
				}
			}
		}
	}
}

// An applied full: the client holds exactly its S ids, fresh at its tick. A full goes out only
// with no other full in flight, and no delta follows it before it is applied, so the tracked list
// becomes its S ids; hold counts follow the change.
@(private)
fold_full :: proc(s: ^Server, wk: ^Worker, p: ^Peer, slot: int, t: u32) {
	for ft, i in p.fly_tick { assert(!(ft > t && p.fly_full[i]), "wire: codec: two fulls in flight") }
	for &pk, k in p.kinds {
		run := fly_list(p, slot, k, .S)
		if pk.dense {
			dense_fold_full(s, wk, &pk, k, run)
			continue
		}
		assert(len(run) <= len(pk.ids), "wire: codec: a full past the tracked list's cap")
		// run sorted, into scratch: its tail, then its head.
		w := wrap_at(run)
		now := wk.cand[:len(run)]
		copy(now, run[w:])
		copy(now[len(run) - w:], run[:w])
		old := pk.ids[:pk.n]
		i, j := 0, 0
		#no_bounds_check for i < len(old) || j < len(now) {
			if j == len(now) || (i < len(old) && old[i] < now[j]) {
				hold_dec(s, wk, k, old[i])
				i += 1
			} else if i == len(old) || now[j] < old[i] {
				hold_inc(s, wk, k, now[j])
				j += 1
			} else {
				i += 1
				j += 1
			}
		}
		copy(pk.ids, now)
		mem.set(raw_data(pk.fl), FL_H, len(now))
		pk.n = len(now)
	}
	if p.full_tick == t {
		p.full_tick = 0
		p.need_full = false
	}
}
