package codec

// The in-flight field masks: per kind, per client, the fields of the C and D+S ops still in
// flight, by id. Deltas apply onto the client's newest tick, so a client may hold any of those
// values; a C against acked leaves out the fields equal to acked's, so it ORs in this mask, and a
// field that went A, B, A while B was in flight still goes. An entry lives while any C or D+S of
// its id is in flight, lost ones included until their fate is known; a D+S counts every field.
//
// One open-addressed table per kind (linear probing, deletion by backward shift), at most half
// full. Each mask is 1, 2, 4 or 8 bytes, from the kind's field count. A table starts small
// (FM_SLOTS) and only the main thread grows it, between ticks (fm_grow_peer): an encode, which may
// run on a worker, never allocates here. An op whose id would push its table past half full goes
// unrecorded instead (fm_add) and asks for growth; while any unrecorded op is in flight, an id
// that changed with an op in flight and no entry gets an X (fm_mark_x), so its next op is a D+S,
// which carries every field. An unrecorded op's fold finds no entry, or one a later D+S made, so
// the D+S's entry may go first; either way a missing entry while unrec > 0 means X, and unrec
// counts the folds still to find none.
//
// A kind with the dense layout keeps its masks by id instead (Flight_Dense): a mask and a count
// for each id of max_n, made with the peer's tables, so it never fills and no op goes unrecorded.

import "base:intrinsics"
import "core:mem"

import "../transport"

@(private)
FM_EMPTY :: ~u32(0)

// The slots a table starts with, unless the server's view sets flight_slots (a power of two).
@(private)
FM_SLOTS :: 64

@(private)
Flight_Masks :: struct {
	block: []u8, // keys, then masks, then counts
	keys:  []u32, // the id in each slot, FM_EMPTY for none
	count: []u8, // C and D+S ops of the id in flight
	mask:  []u8, // width bytes a slot
	width: int,
	shift: uint, // 32 - log2(len(keys))
	n:     int,
	unrec: int, // C and D+S ops in flight with no entry of their own, their folds still to come
	want:  int, // ops left unrecorded since the last growth: the table grows to hold them too
}

// A dense kind's in-flight masks, by id: id's entry is live while count[id] > 0.
@(private)
Flight_Dense :: struct {
	block: []u8, // masks, then counts
	mask:  []u8, // width bytes an id
	count: []u8, // C and D+S ops of the id in flight
	width: int, // 0 while the kind has no dense form
	n:     int, // ids with an entry
}

// An id has at most one op of a packet in flight, so FLY a count.
#assert(FLY < 256)

// Bytes a slot takes at mask width w.
@(private)
fm_slot_bytes :: #force_inline proc "contextless" (w: int) -> int { return 4 + 1 + w }

@(private)
fm_width :: proc "contextless" (fields: int) -> int {
	switch {
	case fields <= 8: return 1
	case fields <= 16: return 2
	case fields <= 32: return 4
	}
	return 8
}

// Makes fm, empty over a new block of slots (a power of two, at least 4) at mask width w; the
// caller frees any old block. False, with fm unchanged, when the block cannot be allocated.
@(private)
fm_make :: proc(fm: ^Flight_Masks, w, slots: int, allocator: mem.Allocator) -> bool {
	assert(slots >= 4 && slots & (slots - 1) == 0, "wire: codec: an in-flight mask table of no power of two")
	block, err := make([]u8, slots * fm_slot_bytes(w), allocator)
	if err != nil { return false }
	fm.block = block
	fm.width = w
	fm.shift = uint(32 - intrinsics.count_trailing_zeros(u32(slots)))
	fm.keys = ([^]u32)(&block[0])[:slots]
	fm.mask = block[4 * slots:][:w * slots]
	fm.count = block[(4 + w) * slots:][:slots]
	for &key in fm.keys { key = FM_EMPTY }
	fm.n, fm.unrec, fm.want = 0, 0, 0
	return true
}

// Makes every kind's table that has none yet, empty, at the start size; tables already made keep
// their size, the peak growth gave them. False, with nothing changed, when a block cannot be
// allocated.
@(private)
fm_alloc :: proc(s: ^Server, p: ^Peer) -> bool {
	fresh: [KINDS_MAX]Flight_Masks
	assert(len(p.kinds) <= len(fresh), "wire: codec: more than KINDS_MAX kinds")
	slots := s.view.flight_slots if s.view.flight_slots != 0 else FM_SLOTS
	dense: [KINDS_MAX]Flight_Dense
	for &pk, k in p.kinds {
		w := fm_width(s.codec.kinds[k].fields)
		ok := true
		if pk.dense && !s.view.flight_table_only {
			if pk.fd.width != 0 { continue }
			n := s.max_n[k]
			block, err := make([]u8, n * (w + 1), p.allocator)
			ok = err == nil
			if ok { dense[k] = {block = block, mask = block[:n * w], count = block[n * w:], width = w} }
		} else if pk.flight.width == 0 {
			ok = fm_make(&fresh[k], w, slots, p.allocator)
		}
		if !ok {
			for j in 0 ..< k {
				delete(fresh[j].block, p.allocator)
				delete(dense[j].block, p.allocator)
			}
			return false
		}
	}
	for &pk, k in p.kinds {
		if fresh[k].width != 0 { pk.flight = fresh[k] }
		if dense[k].width != 0 { pk.fd = dense[k] }
	}
	return true
}

// Releases every kind's table.
@(private)
fm_destroy :: proc(p: ^Peer) {
	for &pk in p.kinds {
		delete(pk.flight.block, p.allocator)
		delete(pk.fd.block, p.allocator)
		pk.flight, pk.fd = {}, {}
	}
}

// The bytes every kind's table holds.
@(private)
fm_memory :: proc "contextless" (p: ^Peer) -> int {
	b := 0
	for &pk in p.kinds { b += len(pk.flight.block) + len(pk.fd.block) }
	return b
}

// On the main thread, between ticks (never during server_step_range): grows the tables of p that
// left ops unrecorded, to at least double and to hold those ops too, keeping their entries. An
// allocation that fails keeps the old table, which stays exact (its ops go unrecorded and become
// D+S), and is logged.
@(private)
fm_grow_peer :: proc(s: ^Server, p: ^Peer) {
	when ODIN_DEBUG { assert(intrinsics.atomic_load(&s.view.ranges) == 0, "wire: codec: an in-flight mask table grown while ranges run") }
	p.want_grow = false
	for &pk in p.kinds {
		fm := &pk.flight
		if fm.want == 0 { continue }
		slots := 2 * len(fm.keys)
		for slots < 2 * (fm.n + fm.want) { slots <<= 1 }
		old := fm^
		if !fm_make(fm, old.width, slots, p.allocator) {
			fm^ = old
			transport.logf(s.log, .Error, "wire: codec: out of memory growing an in-flight mask table to %d slots", slots)
			continue
		}
		last := len(fm.keys) - 1
		for key, i in old.keys {
			if key == FM_EMPTY { continue }
			j := fm_home(fm, key)
			for fm.keys[j] != FM_EMPTY { j = (j + 1) & last }
			fm.keys[j], fm.count[j] = key, old.count[i]
			flight_mask_set(fm.mask, fm.width, j, flight_mask_get(old.mask, old.width, i))
		}
		fm.n, fm.unrec = old.n, old.unrec
		delete(old.block, p.allocator)
	}
}

// Empties every table: no C or D+S is in flight.
@(private)
fm_clear :: proc "contextless" (p: ^Peer) {
	for &pk in p.kinds {
		if pk.fd.n > 0 {
			mem.zero_slice(pk.fd.block)
			pk.fd.n = 0
		}
		fm := &pk.flight
		fm.unrec = 0
		if fm.n == 0 { continue }
		for &key in fm.keys { key = FM_EMPTY }
		fm.n = 0
	}
}

@(private)
fm_home :: #force_inline proc "contextless" (fm: ^Flight_Masks, id: u32) -> int {
	return int((id * 0x9E3779B1) >> fm.shift)
}

// Slot or id i's mask in an array of masks w bytes each.
@(private)
flight_mask_get :: #force_inline proc "contextless" (mask: []u8, w, i: int) -> u64 #no_bounds_check {
	m := &mask[i * w]
	switch w {
	case 1: return u64(m^)
	case 2: return u64((^u16)(m)^)
	case 4: return u64((^u32)(m)^)
	}
	return (^u64)(m)^
}

@(private)
flight_mask_set :: #force_inline proc "contextless" (mask: []u8, w, i: int, v: u64) #no_bounds_check {
	m := &mask[i * w]
	switch w {
	case 1: m^ = u8(v)
	case 2: (^u16)(m)^ = u16(v)
	case 4: (^u32)(m)^ = u32(v)
	case: (^u64)(m)^ = v
	}
}

// The fields of id's C and D+S ops in flight, 0 for none.
@(private)
fm_get :: #force_inline proc "contextless" (fm: ^Flight_Masks, id: u32) -> u64 #no_bounds_check {
	last := len(fm.keys) - 1
	for i := fm_home(fm, id); ; i = (i + 1) & last {
		key := fm.keys[i]
		if key == id { return flight_mask_get(fm.mask, fm.width, i) }
		if key == FM_EMPTY { return 0 }
	}
}

// While pk's table has ops unrecorded in flight: each id with a C or D+S in flight (U) that changed
// since the last find_cands and has no entry may hold fields the table lacks, so it gets an X and
// its next op is a D+S (the U it loses goes in find_cands).
@(private)
fm_mark_x :: proc(s: ^Server, p: ^Peer, pk: ^Peer_Kind, k: int) {
	fm := &pk.flight
	marked := 0
	assert(pk.fd.width == 0, "wire: codec: a kind with a dense in-flight form left an op unrecorded")
	if pk.dense {
		w := len(s.view.since[k]) / SNAP_RING
		ch := tick_words(s.view.since[k], w, p.cands_tick)
		#no_bounds_check for wi in 0 ..< w {
			m := pk.u[wi] & ch[wi]
			for m != 0 {
				b := intrinsics.count_trailing_zeros(m)
				m &= m - 1
				if !fm_has(fm, u32(wi << 6) | u32(b)) {
					pk.x[wi] |= u64(1) << b
					marked += 1
				}
			}
		}
	} else {
		ch := tick_words(s.view.since[k], len(s.view.since[k]) / SNAP_RING, p.cands_tick)
		#no_bounds_check for id, i in pk.ids[:pk.n] {
			if pk.fl[i] & FL_U != 0 && id_has(ch, id) && !fm_has(fm, id) {
				pk.fl[i] |= FL_X
				marked += 1
			}
		}
	}
	p.stats.forced_ds += marked
}

// Whether id has an entry: a C or D+S of it in flight, recorded.
@(private)
fm_has :: #force_inline proc "contextless" (fm: ^Flight_Masks, id: u32) -> bool #no_bounds_check {
	last := len(fm.keys) - 1
	for i := fm_home(fm, id); ; i = (i + 1) & last {
		key := fm.keys[i]
		if key == id { return true }
		if key == FM_EMPTY { return false }
	}
}

// One more C or D+S of id in flight, with fields mask. A new entry that would take the table past
// half full is left out: the op goes unrecorded (unrec), and the table asks to grow. False then.
@(private)
fm_add :: proc "contextless" (fm: ^Flight_Masks, id: u32, mask: u64) -> bool #no_bounds_check {
	last := len(fm.keys) - 1
	for i := fm_home(fm, id); ; i = (i + 1) & last {
		key := fm.keys[i]
		if key == id {
			fm.count[i] += 1
			flight_mask_set(fm.mask, fm.width, i, flight_mask_get(fm.mask, fm.width, i) | mask)
			return true
		}
		if key == FM_EMPTY {
			if 2 * (fm.n + 1) > len(fm.keys) {
				fm.unrec += 1
				fm.want += 1
				return false
			}
			fm.keys[i], fm.count[i] = id, 1
			flight_mask_set(fm.mask, fm.width, i, mask)
			fm.n += 1
			return true
		}
	}
}

// One fewer C or D+S of id in flight, its fate known; the last one takes the entry. With no
// entry, the op went unrecorded.
@(private)
fm_drop :: proc(fm: ^Flight_Masks, id: u32) #no_bounds_check {
	last := len(fm.keys) - 1
	i := fm_home(fm, id)
	for fm.keys[i] != id {
		if fm.keys[i] == FM_EMPTY {
			assert(fm.unrec > 0, "wire: codec: a C or D+S folded with no in-flight mask")
			fm.unrec -= 1
			return
		}
		i = (i + 1) & last
	}
	fm.count[i] -= 1
	if fm.count[i] != 0 { return }
	// Backward shift: each later entry of the cluster that may sit at i moves there.
	fm.n -= 1
	for j := (i + 1) & last; fm.keys[j] != FM_EMPTY; j = (j + 1) & last {
		h := fm_home(fm, fm.keys[j])
		// j's entry may move to i unless its home lies cyclically in (i, j].
		if (j > i && (h <= i || h > j)) || (j < i && (h <= i && h > j)) {
			fm.keys[i], fm.count[i] = fm.keys[j], fm.count[j]
			flight_mask_set(fm.mask, fm.width, i, flight_mask_get(fm.mask, fm.width, j))
			i = j
		}
	}
	fm.keys[i] = FM_EMPTY
}

// The fields of id's C and D+S ops in flight in a dense form, 0 for none.
@(private)
fd_get :: #force_inline proc(fd: ^Flight_Dense, id: u32) -> u64 {
	when ODIN_DEBUG || ODIN_TEST { assert(int(id) < len(fd.count), "wire: codec: an id past the dense in-flight form") }
	return flight_mask_get(fd.mask, fd.width, int(id))
}

// One more C or D+S of id in flight, with fields mask.
@(private)
fd_add :: #force_inline proc(fd: ^Flight_Dense, id: u32, mask: u64) #no_bounds_check {
	when ODIN_DEBUG || ODIN_TEST { assert(int(id) < len(fd.count), "wire: codec: an id past the dense in-flight form") }
	c := fd.count[id]
	assert(c < FLY, "wire: codec: more C and D+S ops of an id in flight than packets")
	fd.n += int(c == 0)
	fd.count[id] = c + 1
	flight_mask_set(fd.mask, fd.width, int(id), flight_mask_get(fd.mask, fd.width, int(id)) | mask)
}

// One fewer C or D+S of id in flight, its fate known; the last one clears the mask.
@(private)
fd_drop :: #force_inline proc(fd: ^Flight_Dense, id: u32) #no_bounds_check {
	when ODIN_DEBUG || ODIN_TEST { assert(int(id) < len(fd.count), "wire: codec: an id past the dense in-flight form") }
	c := fd.count[id]
	assert(c > 0, "wire: codec: a C or D+S folded with no in-flight mask")
	fd.count[id] = c - 1
	if c == 1 {
		flight_mask_set(fd.mask, fd.width, int(id), 0)
		fd.n -= 1
	}
}
