package codec

// Past states: what an entity was at an earlier tick, for a hit test against what the shooter saw
// (lag compensation) and for judging an input by it. The server's history (history.odin) holds
// every row of the last SNAP_RING ticks already, so this keeps nothing of its own.

// Writes id's fields at an earlier captured tick into dst, a pointer to a one-slot #soa[]Kind of
// the game's struct, as the clients got them: quantized. False, dst left as it is, when the tick is
// not one of the last SNAP_RING captured (with a history cap, when its record is gone), or id was
// absent then. An id may have been another entity then, if it was despawned since.
//
// Reads the history: not while server_capture runs, and one call at a time.
server_past :: proc(s: ^Server, kind: int, id: u32, tick: u32, dst: rawptr) -> (ok: bool) {
	assert(kind >= 0 && kind < len(s.codec.kinds), "wire: codec.server_past: no such kind")
	assert(int(id) < s.max_n[kind], "wire: codec.server_past: id past the kind's max_n")
	snap := ring_find(&s.ring, tick)
	if snap == nil || !id_has(snap.kinds[kind].present, id) { return false }
	h := &s.hist[kind]
	if h.capped && tick < s.tick && tick + 1 < h.oldest { return false }
	// Record t holds the rows tick t touched as they were before it: the first one past tick with a
	// row of id has the row of tick. With none, id has not changed since.
	kd := &s.codec.kinds[kind]
	src, slots, at := h.cur, s.max_n[kind], id
	for t in tick + 1 ..= s.tick { // at most SNAP_RING - 1 ticks: ring_find
		rec := h.rec[t % SNAP_RING]
		slot := record_slot(h, rec, id)
		if slot < 0 { continue }
		slots = slots if rec.dense else rec.m
		src, at = h.arena[rec.at:][:slots * kd.row], u32(slot)
		break
	}
	row := s.past[:kd.row]
	from, zero := [1]u32{at}, [1]u32{0}
	rows_move(kd, row, 1, zero[:], src, slots, from[:])
	ptrs := [1]rawptr{dst}
	kd.apply(ptrs[:], row, 1, &Lanes{s_ids = zero[:]})
	return true
}
