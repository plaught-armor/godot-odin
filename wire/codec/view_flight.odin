package codec

// The in-flight field masks: per kind, per client, the fields of the C and D+S ops still in
// flight, by id. Deltas apply onto the client's newest tick, so a client may hold any of those
// values; a C against acked leaves out the fields equal to acked's, so it ORs in this mask, and a
// field that went A, B, A while B was in flight still goes. An entry lives while any C or D+S of
// its id is in flight, lost ones included until their fate is known; a D+S counts every field.
//
// One open-addressed table per kind (linear probing, deletion by backward shift), at most half
// full: sized to the ids in flight at once (fm_alloc), grown when a D's drops pass that. Each
// mask is 1, 2, 4 or 8 bytes, from the kind's field count.

import "base:intrinsics"
import "core:mem"

@(private)
FM_EMPTY :: ~u32(0)

@(private)
Flight_Masks :: struct {
	block: []u8, // keys, then masks, then counts
	keys:  []u32, // the id in each slot, FM_EMPTY for none
	count: []u8, // C and D+S ops of the id in flight
	mask:  []u8, // width bytes a slot
	width: int,
	shift: uint, // 32 - log2(len(keys))
	n:     int,
}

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

// Makes fm, empty over a new block, with room for twice ids (at least 16 slots, a power of two);
// the caller frees any old block. False, with fm unchanged, when the block cannot be allocated.
@(private)
fm_make :: proc(fm: ^Flight_Masks, fields, ids: int, allocator: mem.Allocator) -> bool {
	w := fm_width(fields)
	slots := 16
	for slots < 2 * ids { slots <<= 1 }
	block, err := make([]u8, slots * fm_slot_bytes(w), allocator)
	if err != nil { return false }
	fm.block = block
	fm.width = w
	fm.shift = uint(32 - intrinsics.count_trailing_zeros(u32(slots)))
	fm.keys = ([^]u32)(&block[0])[:slots]
	fm.mask = block[4 * slots:][:w * slots]
	fm.count = block[(4 + w) * slots:][:slots]
	for &key in fm.keys { key = FM_EMPTY }
	fm.n = 0
	return true
}

// (Re)makes every kind's table, empty, for cap_ids ops a packet: sized to the ids in flight while
// they stay tracked, FLY x cap_ids but no more than the hold cap. Ids a D drops while their C is
// in flight can pass that; the table then grows (fm_add). False, with nothing changed, when a
// block cannot be allocated.
@(private)
fm_alloc :: proc(s: ^Server, p: ^Peer, cap_ids: int) -> bool {
	fresh: [16]Flight_Masks
	assert(len(p.kinds) <= len(fresh), "wire: codec: more than 16 kinds")
	for &pk, k in p.kinds {
		if !fm_make(&fresh[k], s.codec.kinds[k].fields, min(FLY * cap_ids, pk.cap), p.allocator) {
			for &fm in fresh[:k] { delete(fm.block, p.allocator) }
			return false
		}
	}
	for &pk, k in p.kinds {
		delete(pk.flight.block, p.allocator)
		pk.flight = fresh[k]
	}
	return true
}

// Releases every kind's table.
@(private)
fm_destroy :: proc(p: ^Peer) {
	for &pk in p.kinds {
		delete(pk.flight.block, p.allocator)
		pk.flight = {}
	}
}

// The bytes every kind's table holds.
@(private)
fm_memory :: proc "contextless" (p: ^Peer) -> int {
	b := 0
	for &pk in p.kinds { b += len(pk.flight.block) }
	return b
}

// Doubles fm, keeping its entries.
@(private)
fm_grow :: proc(fm: ^Flight_Masks, allocator: mem.Allocator) {
	assert(fm.width != 0, "wire: codec: an in-flight mask table never made")
	old := fm^
	fm^ = {}
	ok := fm_make(fm, 8 * old.width, len(old.keys), allocator)
	assert(ok, "wire: codec: out of memory for the in-flight masks")
	for key, i in old.keys {
		if key == FM_EMPTY { continue }
		last := len(fm.keys) - 1
		j := fm_home(fm, key)
		for fm.keys[j] != FM_EMPTY { j = (j + 1) & last }
		fm.keys[j], fm.count[j] = key, old.count[i]
		fm_mask_set(fm, j, fm_mask_get(&old, i))
		fm.n += 1
	}
	delete(old.block, allocator)
}

// Empties every table: no C or D+S is in flight.
@(private)
fm_clear :: proc "contextless" (p: ^Peer) {
	for &pk in p.kinds {
		fm := &pk.flight
		if fm.n == 0 { continue }
		for &key in fm.keys { key = FM_EMPTY }
		fm.n = 0
	}
}

@(private)
fm_home :: #force_inline proc "contextless" (fm: ^Flight_Masks, id: u32) -> int {
	return int((id * 0x9E3779B1) >> fm.shift)
}

@(private)
fm_mask_get :: #force_inline proc "contextless" (fm: ^Flight_Masks, i: int) -> u64 #no_bounds_check {
	m := &fm.mask[i * fm.width]
	switch fm.width {
	case 1: return u64(m^)
	case 2: return u64((^u16)(m)^)
	case 4: return u64((^u32)(m)^)
	}
	return (^u64)(m)^
}

@(private)
fm_mask_set :: #force_inline proc "contextless" (fm: ^Flight_Masks, i: int, v: u64) #no_bounds_check {
	m := &fm.mask[i * fm.width]
	switch fm.width {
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
		if key == id { return fm_mask_get(fm, i) }
		if key == FM_EMPTY { return 0 }
	}
}

// One more C or D+S of id in flight, with fields mask.
@(private)
fm_add :: proc(fm: ^Flight_Masks, id: u32, mask: u64, allocator: mem.Allocator) #no_bounds_check {
	if 2 * (fm.n + 1) > len(fm.keys) { fm_grow(fm, allocator) }
	last := len(fm.keys) - 1
	for i := fm_home(fm, id); ; i = (i + 1) & last {
		key := fm.keys[i]
		if key == id {
			fm.count[i] += 1
			fm_mask_set(fm, i, fm_mask_get(fm, i) | mask)
			return
		}
		if key == FM_EMPTY {
			fm.keys[i], fm.count[i] = id, 1
			fm_mask_set(fm, i, mask)
			fm.n += 1
			return
		}
	}
}

// One fewer C or D+S of id in flight, its fate known; the last one takes the entry.
@(private)
fm_drop :: proc(fm: ^Flight_Masks, id: u32) #no_bounds_check {
	last := len(fm.keys) - 1
	i := fm_home(fm, id)
	for fm.keys[i] != id {
		assert(fm.keys[i] != FM_EMPTY, "wire: codec: a C or D+S folded with no in-flight mask")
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
			fm_mask_set(fm, i, fm_mask_get(fm, j))
			i = j
		}
	}
	fm.keys[i] = FM_EMPTY
}
