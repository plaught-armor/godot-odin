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

@(private)
Record :: struct {
	tick: u32, // the tick this record is of, 0 for none
	m:    int, // rows
	at:   int, // byte offset in the arena
	dense: bool, // a copy of the whole block: row r of id r
}

@(private)
History :: struct {
	cur:     []u8, // the newest tick's block, max_n slots, written in place
	has:     []u64, // SNAP_RING x w: per ring tick, the ids its record holds
	rank:    []u32, // SNAP_RING x w: per ring tick and word, the record rows of the words before
	ids:     []u32, // max_n: a record's ids while it is packed
	masks:   []u64, // max_n: per id, the fields the newest capture changed; zero for an id it did not quantize
	rec:     [SNAP_RING]Record,
	arena:   []u8, // the records: one slot of max_n rows per ring tick
	slot:    int, // bytes per arena slot
	w:       int, // words of max_n bits
}

// A record of at least max_n / HISTORY_DENSE rows is dense.
@(private)
HISTORY_DENSE :: 32

@(private)
history_init :: proc(h: ^History, kd: ^Kind, n: int, allocator: mem.Allocator) -> bool {
	h^ = {}
	w := (n + 63) / 64
	bw := kd.row * n
	h.w = w
	h.slot = (bw + 63) &~ 63
	errs: [6]mem.Allocator_Error
	h.cur, errs[0] = make([]u8, bw, allocator)
	h.has, errs[1] = make([]u64, SNAP_RING * w, allocator)
	h.rank, errs[2] = make([]u32, SNAP_RING * w, allocator)
	h.ids, errs[3] = make([]u32, n, allocator)
	h.masks, errs[5] = make([]u64, n, allocator)
	h.arena, errs[4] = mem.make_aligned([]u8, SNAP_RING * h.slot, 64, allocator)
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
	// The whole arena is made resident now: a dense record fills its slot, and any churn past
	// 1 / HISTORY_DENSE of the ids makes one, so no capture faults.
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

// Tick t's bitset in has, for the caller to fill before history_put.
@(private)
history_has :: #force_inline proc "contextless" (h: ^History, t: u32) -> []u64 {
	return h.has[int(t % SNAP_RING) * h.w:][:h.w]
}

// Packs record t from cur before tick t writes it: the rows of the ids set in has[t], in id order.
@(private)
history_put :: proc(h: ^History, kd: ^Kind, n: int, t: u32) {
	ti := int(t % SNAP_RING)
	ch := h.has[ti * h.w:][:h.w]
	rank := h.rank[ti * h.w:][:h.w]
	acc := 0
	for word, wi in ch {
		rank[wi] = u32(acc)
		acc += int(intrinsics.count_ones(word))
	}
	m := id_list(ch, h.ids)
	at := ti * h.slot
	// A slot per ring tick, so a record never straddles another.
	assert(m <= n && at + n * kd.row <= len(h.arena), "wire: codec: a history record runs past its arena slot")
	dense := m * HISTORY_DENSE >= n
	if dense {
		copy(h.arena[at:][:n * kd.row], h.cur)
	} else {
		rows_move(kd, h.arena[at:][:m * kd.row], m, nil, h.cur, n, h.ids[:m])
	}
	h.rec[ti] = {tick = t, m = m, at = at, dense = dense}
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
	di, si: [64]u32
	w := h.w
	for i := 0; i < len(ids); {
		wi := int(ids[i] >> 6)
		word: u64
		j := i
		for j < len(ids) && int(ids[j] >> 6) == wi {
			word |= u64(1) << (ids[j] & 63)
			j += 1
		}
		todo := word
		for tt := b + 1; tt <= t && todo != 0; tt += 1 {
			ti := int(tt % SNAP_RING)
			cw := h.has[ti * w + wi]
			m := todo & cw
			if m == 0 { continue }
			rec := h.rec[ti]
			assert(rec.tick == tt, "wire: codec: history_gather: a ring tick has no record")
			c := 0
			if rec.dense {
				for mm := m; mm != 0; mm &= mm - 1 {
					di[c] = u32(wi << 6) | u32(intrinsics.count_trailing_zeros(mm))
					c += 1
				}
				rows_move(kd, dst, n, di[:c], h.arena[rec.at:][:n * kd.row], n, di[:c])
			} else {
				r0 := h.rank[ti * w + wi]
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
		i = j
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
