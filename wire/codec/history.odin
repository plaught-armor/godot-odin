package codec

// A kind's history: the newest tick's block, and per ring tick a record of the rows that tick
// may have overwrote. Record t holds, for each id whose bit is set in has[t], its row as it was
// at tick t - 1, packed in id order. has[t] is a superset of the ids tick t changed (every id
// its capture touched), so an id's row at an older tick b is the row in the oldest record past b
// whose bitset has it, or the newest block's when no record past b does: the id did not change
// between b and that record's tick. This replaces a full block per ring tick:
// a capture writes only the rows that changed, and a delta reads only the rows it sends.
//
// A record of m rows lays its lanes out as a block of m slots (slot_copy's layout with max_n
// m): every u32 lane, then u16, then u8, lane l of size z at (l * m + r) * z past its group. A
// dense record, one that holds HISTORY_DENSE or more of the kind's ids, is instead a copy of the
// whole block (max_n slots, an id's row at its id): one sequential copy costs less than packing
// that many rows lane by lane.

import "base:intrinsics"
import "core:mem"

import "../transport"

@(private)
Record :: struct {
	tick: u32, // the tick this record is of, 0 for none
	m:    int, // rows
	at:   int, // byte offset in the arena
	dense: bool, // a copy of the whole block: row r of id r
	j:    int, // its slot: its bitset in has, its ranks and its arena slot
}

@(private)
History :: struct {
	cur:     []u8, // the newest tick's block, max_n slots, written in place
	has:     []u64, // slots x w: per slot, the ids its record holds
	rank:    []u32, // slots x w: per slot and word, the record rows of the words before
	ids:     []u32, // max_n: a record's ids while it is packed
	masks:   []u64, // max_n: per id, the fields the newest capture changed; zero for an id it did not quantize
	rec:     [SNAP_RING]Record,
	arena:   []u8, // the records: one slot of max_n rows each, or capped a ring of bytes
	slot:    int, // bytes per arena slot (a dense record's, rounded up to 64)
	capped:  bool, // the server's, opt-in: records take their own size from a ring of bytes
	head:    int, // capped: the byte past the newest record
	oldest:  u32, // capped: the oldest tick whose record the arena still holds
	w:       int, // words of max_n bits
	spare:   int, // the client's: the slot no ring tick holds, where a packet's record goes until it applies; -1 on the server
}

// A record of at least max_n / HISTORY_DENSE rows is dense.
@(private)
HISTORY_DENSE :: 32

// The client's: a record of at least max_n / HISTORY_DENSE_CLIENT rows is dense (or one whose
// ids would not fit its slot). Packing a packet's rows beats a block copy further than on the
// server: the rows are listed already. Kes n4096: 1 / 4 measured best of 1 / 32 to 1 / 2.
@(private)
HISTORY_DENSE_CLIENT :: 4

@(private)
// A slot per ring tick, record t in slot t % SNAP_RING; with spare (the client's) one more, and a
// ring tick's slot moves as records commit. Capped (cap bytes, the server's, at least a slot), the
// arena is a ring of cap bytes instead (history_place).
history_init :: proc(h: ^History, kd: ^Kind, n: int, spare: bool, cap: int, allocator: mem.Allocator, log: transport.Log_Proc) -> bool {
	h^ = {}
	w := (n + 63) / 64
	bw := kd.row * n
	slots := SNAP_RING + int(spare)
	h.w = w
	h.slot = (bw + 63) &~ 63
	assert(cap == 0 || (!spare && cap >= h.slot), "wire: codec: a history cap below a dense record")
	h.capped = cap > 0
	h.spare = SNAP_RING if spare else -1
	for &r, i in h.rec { r.j = i }
	errs: [6]mem.Allocator_Error
	h.cur, errs[0] = make([]u8, bw, allocator)
	h.has, errs[1] = make([]u64, slots * w, allocator)
	h.rank, errs[2] = make([]u32, slots * w, allocator)
	h.ids, errs[3] = make([]u32, n, allocator)
	h.masks, errs[5] = make([]u64, n, allocator)
	h.arena, errs[4] = mem.make_aligned([]u8, cap &~ 63 if h.capped else slots * h.slot, 64, allocator)
	for e in errs {
		if e != nil {
			history_destroy(h, allocator)
			return false
		}
	}
	commit_pages(h.cur)
	commit_pages(mem.slice_to_bytes(h.has))
	commit_pages(mem.slice_to_bytes(h.rank))
	commit_pages(mem.slice_to_bytes(h.ids))
	commit_pages(mem.slice_to_bytes(h.masks))
	// The server's arena takes 4 KiB pages: it is made resident whole just below, so huge pages
	// would save no faults; their one gain, fewer TLB misses, measured as no warm gain here, and
	// they would round its tail up to 2 MiB. The advice
	// goes on whole pages inside the arena, so it never reaches a neighbor's. The client's keeps
	// huge pages: its decode walks a record per packet, and 4 KiB pages cost that walk TLB misses.
	if !spare { arena_no_huge_pages(h.arena, log) }
	// Both arenas are made resident now, whole. The server's capture writes a record every tick,
	// and a client's decode one per packet; a first lap that faults page by page costs more than
	// either. Leaving most of it to fault in on use cut a lightly churning kind's residency, but
	// only by paying those faults inside the first SNAP_RING ticks' decodes.
	commit_pages(h.arena)
	return true
}

@(private)
history_destroy :: proc(h: ^History, allocator: mem.Allocator) {
	delete(h.cur, allocator)
	delete(h.has, allocator)
	delete(h.rank, allocator)
	delete(h.ids, allocator)
	delete(h.masks, allocator)
	if h.arena != nil { mem.free_bytes(h.arena, allocator) }
	h^ = {}
}

// Tick t's bitset in has (the slot ring tick t % SNAP_RING holds), for the server to fill
// before history_put.
@(private)
history_has :: #force_inline proc "contextless" (h: ^History, t: u32) -> []u64 {
	return history_set(h, h.rec[t % SNAP_RING].j)
}

// Slot j's bitset in has.
@(private)
history_set :: #force_inline proc "contextless" (h: ^History, j: int) -> []u64 {
	return h.has[j * h.w:][:h.w]
}

// Packs record t from cur before tick t writes it: the rows of the ids set in has[t], in id order.
@(private)
history_put :: proc(h: ^History, kd: ^Kind, n: int, t: u32) {
	ti := t % SNAP_RING
	h.rec[ti] = history_pack(h, kd, n, h.rec[ti].j, t)
	h.rec[ti].tick = t
}

// Packs record t into slot j from cur: the rows of the ids set in slot j's bitset; capped, at the
// bytes history_place gives it. Its tick is 0 until the caller sets it.
@(private)
history_pack :: proc(h: ^History, kd: ^Kind, n: int, j: int, t: u32) -> Record {
	ch := h.has[j * h.w:][:h.w]
	rank := h.rank[j * h.w:][:h.w]
	acc := 0
	for word, wi in ch {
		rank[wi] = u32(acc)
		acc += int(intrinsics.count_ones(word))
	}
	m := acc
	dense := m * HISTORY_DENSE >= n
	at := history_place(h, kd, n, t, n if dense else m) if h.capped else j * h.slot
	// A slot per ring tick, or capped no record left past history_place's, so a record never
	// straddles another.
	assert(m <= n && at + (n if dense else m) * kd.row <= len(h.arena), "wire: codec: a history record runs past its arena slot")
	if dense {
		copy(h.arena[at:][:n * kd.row], h.cur)
	} else {
		id_list(ch, h.ids)
		rows_move(kd, h.arena[at:][:m * kd.row], m, nil, h.cur, n, h.ids[:m])
	}
	return {m = m, at = at, dense = dense, j = j}
}

// Capped: the byte offset for record t of rows rows, at the head of the ring of bytes, or at its
// start when it would run past the end. The records it overlaps go, and on a wrap those past the
// head too: they are the oldest, as records go in tick order, so the records left are those of
// every tick from h.oldest. A base below h.oldest - 1 takes a full (Server.reach).
@(private)
history_place :: proc(h: ^History, kd: ^Kind, n: int, t: u32, rows: int) -> int {
	sz := (rows * kd.row + 63) &~ 63
	if h.oldest == 0 { h.oldest = t }
	if t - h.oldest >= SNAP_RING { h.oldest = t - (SNAP_RING - 1) } // the ring's tick t - SNAP_RING goes too
	at := h.head
	wrap := at + sz > len(h.arena)
	if wrap { at = 0 }
	for ; h.oldest < t; h.oldest += 1 {
		r := h.rec[h.oldest % SNAP_RING]
		if r.tick != h.oldest { continue }
		// A record of no rows (an idle tick) counts as a byte: it must not stop the walk where it
		// lies under the new record, or the older ones past it would stay.
		end := r.at + max((n if r.dense else r.m) * kd.row, 1)
		if !(wrap && r.at >= h.head) && !(r.at < at + sz && at < end) { break }
	}
	h.head = at + sz
	return at
}

// The client's: rec (packed in the spare slot) becomes ring tick t's record, and the slot it
// replaces is the spare.
@(private)
history_commit :: proc "contextless" (h: ^History, t: u32, rec: Record) {
	ti := t % SNAP_RING
	old := h.rec[ti].j
	h.rec[ti] = rec
	h.rec[ti].tick = t
	h.spare = old
}

// The client's records hold their ids as a list, not a bitset: a packet's lists come in id map
// order (C often by id), and setting their bits costs more than packing the rows. A sparse record of m rows lays
// out its m slots, then its m ids (u32, at the first multiple of 4 past the rows) in row order;
// an id may appear twice (a D+S is in both lists), with the same row. A dense record is the
// whole block as it was at the tick applied before: it holds every id, since an id no older
// record past a base holds did not change from the base to that tick.

// The client's: packs a record into the spare slot from cur, the rows of the ids in lists.
@(private)
history_pack_lists :: proc(h: ^History, kd: ^Kind, n: int, lists: [3][]u32) -> Record {
	m := len(lists[0]) + len(lists[1]) + len(lists[2])
	at := h.spare * h.slot
	ia := (m * kd.row + 3) &~ 3
	if m * HISTORY_DENSE_CLIENT >= n || ia + 4 * m > h.slot {
		copy(h.arena[at:][:n * kd.row], h.cur)
		return {m = n, at = at, dense = true, j = h.spare}
	}
	ids := ([^]u32)(raw_data(h.arena[at + ia:]))[:m]
	o := 0
	for l in lists {
		copy(ids[o:], l)
		o += len(l)
	}
	rows_move(kd, h.arena[at:][:m * kd.row], m, nil, h.cur, n, ids)
	return {m = m, at = at, j = h.spare}
}

// The ids of a client's sparse record, in row order.
@(private = "file")
record_ids :: #force_inline proc "contextless" (h: ^History, kd: ^Kind, rec: Record) -> []u32 {
	ia := (rec.m * kd.row + 3) &~ 3
	return ([^]u32)(raw_data(h.arena[rec.at + ia:]))[:rec.m]
}

// The client's: writes rec's rows back into cur, cur as it was when rec was packed.
@(private)
history_unpack :: proc(h: ^History, kd: ^Kind, n: int, rec: Record) {
	if rec.dense {
		copy(h.cur, h.arena[rec.at:][:n * kd.row])
		return
	}
	rows_move(kd, h.cur, n, record_ids(h, kd, rec), h.arena[rec.at:][:rec.m * kd.row], rec.m, nil)
}

// The client's: the rows of ids at tick b into cur, from the history at the newest applied tick t
// (b < t, t - b < SNAP_RING). set holds the bits of ids and is all zero after. A ring tick in
// (b, t] with no record of its own was never applied, so no id changed there: it is skipped.
// An id no record past b holds keeps its row in cur.
@(private)
history_gather_lists :: proc(h: ^History, kd: ^Kind, n: int, ids: []u32, set: []u64, b, t: u32) {
	assert(b < t && t - b < SNAP_RING, "wire: codec: history_gather past the ring")
	di, si: [64]u32
	left := len(ids)
	// != as t may be the last u32, as in gather_word.
	for tt := b + 1; tt != t + 1 && left > 0; tt += 1 { // wraps: 0 after the last tick, as said above
		rec := h.rec[tt % SNAP_RING]
		if rec.tick != tt { continue }
		if rec.dense {
			c := 0
			for id in ids {
				if !id_has(set, id) { continue }
				di[c] = id
				c += 1
				if c == len(di) {
					rows_move(kd, h.cur, n, di[:], h.arena[rec.at:][:n * kd.row], n, di[:])
					c = 0
				}
			}
			rows_move(kd, h.cur, n, di[:c], h.arena[rec.at:][:n * kd.row], n, di[:c])
			left = 0
			break
		}
		c := 0
		for id, r in record_ids(h, kd, rec) {
			if !id_has(set, id) { continue }
			set[id >> 6] &~= u64(1) << (id & 63)
			left -= 1
			di[c], si[c] = id, u32(r)
			c += 1
			if c == len(di) {
				rows_move(kd, h.cur, n, di[:], h.arena[rec.at:][:rec.m * kd.row], rec.m, si[:])
				c = 0
			}
		}
		rows_move(kd, h.cur, n, di[:c], h.arena[rec.at:][:rec.m * kd.row], rec.m, si[:c])
	}
	for id in ids { set[id >> 6] = 0 }
}

// The client's: where the rows at the tick applied just before tick b are, in b's record: the
// record's block, its slot count (0 when b has none), and whether it is whole, each id at its own
// slot. If not, sets the slot in rows of each id the record holds; the row of any other id is the
// one it has at b.
@(private)
history_rows_lists :: proc "contextless" (h: ^History, kd: ^Kind, b: u32, rows: []i32) -> (prev: []u8, prev_n: int, whole: bool) {
	rec := h.rec[b % SNAP_RING]
	if rec.tick != b || rec.m == 0 { return nil, 0, false }
	if !rec.dense {
		for id, i in record_ids(h, kd, rec) { rows[id] = i32(i) }
	}
	return h.arena[rec.at:][:rec.m * kd.row], rec.m, rec.dense
}

// The server's: the slot of id's row in the record rec, or -1 when it holds none.
@(private)
record_slot :: #force_inline proc "contextless" (h: ^History, rec: Record, id: u32) -> i32 {
	if rec.dense { return i32(id) }
	at := rec.j * h.w + int(id >> 6)
	bit := u64(1) << (id & 63)
	cw := h.has[at]
	if cw & bit == 0 { return -1 }
	return i32(h.rank[at]) + i32(intrinsics.count_ones(cw & (bit - 1)))
}

// The server's: where the rows at tick a of the ids with rows[id] >= 0 are, for a < b, every record
// in (a, b] present: a block, its slot count, and per id its slot in rows, or -1 for one with no
// record there, which has the row it has at b. With one record in (a, b] the block is that
// record's, else dst, filled here.
@(private)
history_rows :: proc(h: ^History, kd: ^Kind, n: int, ids: []u32, a, b: u32, rows: []i32, dst: []u8) -> (prev: []u8, prev_n: int) {
	if b == a + 1 {
		rec := h.rec[b % SNAP_RING]
		assert(rec.tick == b, "wire: codec: history_rows: a ring tick has no record")
		if rec.m == 0 { return nil, 0 }
		for id in ids { if rows[id] >= 0 { rows[id] = record_slot(h, rec, id) } }
		sn := n if rec.dense else rec.m // a dense record's m counts the changed ids only
		return h.arena[rec.at:][:sn * kd.row], sn
	}
	di, si: [64]u32
	WANTED :: max(i32)
	for id in ids { if rows[id] >= 0 { rows[id] = WANTED } }
	for t := a + 1; t != b + 1; t += 1 { // wraps: b may be the last tick
		rec := h.rec[t % SNAP_RING]
		assert(rec.tick == t, "wire: codec: history_rows: a ring tick has no record")
		sn := n if rec.dense else rec.m
		src := h.arena[rec.at:][:sn * kd.row]
		c := 0
		for id in ids {
			if rows[id] != WANTED { continue }
			slot := record_slot(h, rec, id)
			if slot < 0 { continue }
			rows[id] = i32(id)
			di[c], si[c] = id, u32(slot)
			c += 1
			if c == len(di) {
				rows_move(kd, dst, n, di[:], src, sn, si[:])
				c = 0
			}
		}
		rows_move(kd, dst, n, di[:c], src, sn, si[:c])
	}
	for id in ids { if rows[id] == WANTED { rows[id] = -1 } }
	return dst, n
}

// A block holding the rows of ids (ascending) at tick b, from the history at tick t (b < t,
// t - b < SNAP_RING, every record in (b, t] present): a dense record b + 1, which is the whole
// block as it was at b, or else dst, filled by history_gather. Only the rows of ids are valid.
@(private)
history_base :: proc(h: ^History, kd: ^Kind, n: int, ids: []u32, b, t: u32, dst: []u8) -> []u8 {
	assert(b < t && t - b < SNAP_RING, "wire: codec: history_base past the ring")
	rec := h.rec[(b + 1) % SNAP_RING]
	assert(rec.tick == b + 1, "wire: codec: history_base: the tick after the base has no record")
	if rec.dense { return h.arena[rec.at:][:n * kd.row] }
	if len(ids) > 0 { history_gather(h, kd, n, ids, b, t, dst) }
	return dst
}

// The rows of ids (ascending) at tick b, into dst's slots, from the history at tick t (b < t,
// t - b < SNAP_RING, every record in (b, t] present).
@(private)
history_gather :: proc(h: ^History, kd: ^Kind, n: int, ids: []u32, b, t: u32, dst: []u8) {
	assert(b < t && t - b < SNAP_RING, "wire: codec: history_gather past the ring")
	for i := 0; i < len(ids); {
		wi := int(ids[i] >> 6)
		word: u64
		j := i
		for j < len(ids) && int(ids[j] >> 6) == wi {
			word |= u64(1) << (ids[j] & 63)
			j += 1
		}
		gather_word(h, kd, n, wi, word, b, t, dst)
		i = j
	}
}

// The rows at tick b of the ids in word wi, into dst's slots: each from the oldest record past b
// that holds it, or else from cur.
@(private = "file")
gather_word :: proc(h: ^History, kd: ^Kind, n: int, wi: int, word: u64, b, t: u32, dst: []u8) {
	di, si: [64]u32
	w := h.w
	todo := word
	// != as t may be the last u32, which no tt is past: t + 1 is 0 then.
	for tt := b + 1; tt != t + 1 && todo != 0; tt += 1 { // wraps: 0 after the last tick, as said above
		rec := h.rec[tt % SNAP_RING]
		assert(rec.tick == tt, "wire: codec: history_gather: a ring tick has no record")
		cw := h.has[rec.j * w + wi]
		m := todo & cw
		if m == 0 { continue }
		c := 0
		if rec.dense {
			for mm := m; mm != 0; mm &= mm - 1 {
				di[c] = u32(wi << 6) | u32(intrinsics.count_trailing_zeros(mm))
				c += 1
			}
			rows_move(kd, dst, n, di[:c], h.arena[rec.at:][:n * kd.row], n, di[:c])
		} else {
			r0 := h.rank[rec.j * w + wi]
			for mm := m; mm != 0; mm &= mm - 1 {
				bit := intrinsics.count_trailing_zeros(mm)
				di[c] = u32(wi << 6) | u32(bit)
				si[c] = r0 + u32(intrinsics.count_ones(cw & (u64(1) << bit - 1)))
				c += 1
			}
			rows_move(kd, dst, n, di[:c], h.arena[rec.at:][:rec.m * kd.row], rec.m, si[:c])
		}
		todo &~= m
	}
	if todo != 0 {
		// Unchanged since b: the newest block's row.
		c := 0
		for mm := todo; mm != 0; mm &= mm - 1 {
			di[c] = u32(wi << 6) | u32(intrinsics.count_trailing_zeros(mm))
			c += 1
		}
		rows_move(kd, dst, n, di[:c], h.cur, n, di[:c])
	}
}

// Copies rows between two blocks of a kind's layout, dn and sn slots: dst slot di[i] takes src
// slot si[i], lane by lane. A nil di means slot i, a nil si too; not both nil.
@(private)
rows_move :: proc "contextless" (kd: ^Kind, dst: []u8, dn: int, di: []u32, src: []u8, sn: int, si: []u32) {
	if dn == 0 || sn == 0 { return }
	da, sa := 0, 0
	d, s := raw_data(dst), raw_data(src)
	for size, z in ([3]int{4, 2, 1}) {
		for l in 0 ..< kd.lanes[z] {
			do_ := da + l * dn * size
			so := sa + l * sn * size
			switch size {
			case 4: lane_move(([^]u32)(d[do_:]), di, ([^]u32)(s[so:]), si)
			case 2: lane_move(([^]u16)(d[do_:]), di, ([^]u16)(s[so:]), si)
			case: lane_move(d[do_:], di, s[so:], si)
			}
		}
		da += kd.lanes[z] * size * dn
		sa += kd.lanes[z] * size * sn
	}
}

@(private = "file")
lane_move :: #force_inline proc "contextless" (d: [^]$T, di: []u32, s: [^]T, si: []u32) #no_bounds_check {
	switch {
	case di == nil: for x, i in si { d[i] = s[x] }
	case si == nil: for x, i in di { d[x] = s[i] }
	case: for x, i in di { d[x] = s[si[i]] }
	}
}
