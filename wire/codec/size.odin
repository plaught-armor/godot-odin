package codec

// What each kind and field takes out of a packet, read from the packet alone.
//
// A snapshot is coded against a baseline, but how long each of its parts is follows from the ids,
// the masks and the mode bits it carries itself. So a packet can be measured without the ones
// before it, after a loss or from the middle of a recording, and without the game's structs: of
// the codec these read only name, fields, coded, field_names, wire and wire_order. wire/netreport
// fills those in from a recording's header.
//
// The format is the decoders': decode_kind (snapshot.odin), lane_get and raw_get (codec.odin) and
// input_row_get (input.odin). In a test build every packet a client or server takes is measured
// too, and must come out as it was decoded (size_check_snapshot, size_check_input).

import "base:intrinsics"
import "../bits"

Field_Size :: struct {
	spawns, changes:         int, // values sent, with an entity's spawn and in its changes
	spawn_bits, change_bits: int,
}

Kind_Size :: struct {
	packets:                     int, // that carry any of it
	spawned, despawned, changed: int, // entities listed; for the input: ticks sent whole, 0, ticks changed
	id_bits:                     int, // the three lists
	mask_bits:                   int, // which fields each entity sends, and which entities extrapolate
	fields:                      [64]Field_Size, // by index in Kind.field_names
}

// The bits of one packet, or of many (sizes_add): head_bits and every kind's parts add up to bits.
Sizes :: struct {
	packets:   int,
	bits:      int,
	head_bits: int, // the header, a bit per kind, and the zero bits up to the last byte
	kinds:     [KINDS_MAX]Kind_Size, // by index in Codec.kinds
	input:     Kind_Size,
}

sizes_add :: proc "contextless" (to: ^Sizes, s: ^Sizes) {
	to.packets += s.packets
	to.bits += s.bits
	to.head_bits += s.head_bits
	for &k, i in s.kinds { kind_size_add(&to.kinds[i], &k) }
	kind_size_add(&to.input, &s.input)
}

@(private)
kind_size_add :: proc "contextless" (to, k: ^Kind_Size) {
	if k.packets == 0 { return }
	to.packets += k.packets
	to.spawned += k.spawned
	to.despawned += k.despawned
	to.changed += k.changed
	to.id_bits += k.id_bits
	to.mask_bits += k.mask_bits
	for f, i in k.fields {
		to.fields[i].spawns += f.spawns
		to.fields[i].changes += f.changes
		to.fields[i].spawn_bits += f.spawn_bits
		to.fields[i].change_bits += f.change_bits
	}
}

field_bits :: proc "contextless" (f: Field_Size) -> int { return f.spawn_bits + f.change_bits }

kind_bits :: proc "contextless" (k: ^Kind_Size) -> int {
	n := k.id_bits + k.mask_bits
	for f in k.fields { n += field_bits(f) }
	return n
}

// Measures one snapshot packet into out, which it overwrites. False for bytes that are no snapshot
// of this codec at these max_n; out is then part filled.
@(require_results)
size_snapshot :: proc "contextless" (out: ^Sizes, codec: ^Codec, max_n: []int, pkt: []u8) -> bool {
	assert_contextless(len(codec.kinds) <= KINDS_MAX && len(max_n) == len(codec.kinds), "wire: codec: size_snapshot: a max_n per kind")
	out^ = {packets = 1, bits = len(pkt) * 8}
	r := bits.reader(pkt)
	tick := bits.get(&r, 32)
	bits.skip(&r, SNAP_SLACK_BITS)
	back := bits.get(&r, SNAP_BACK_BITS)
	gap := bits.get(&r, SNAP_GAP_BITS)
	if r.bad || tick == 0 || (back == 0 && gap != 0) { return false }
	out.head_bits = r.pos
	for k in codec.wire_order {
		out.head_bits += 1
		if bits.get(&r, 1) == 0 { continue }
		size_kind(&out.kinds[k], &codec.kinds[k], max_n[k], &r, back == 0, gap != 0) or_return
	}
	return size_end(out, &r)
}

// Measures one input packet into out, which it overwrites, as size_snapshot does.
@(require_results)
size_input :: proc "contextless" (out: ^Sizes, codec: ^Codec, pkt: []u8) -> bool {
	kd := &codec.input
	out^ = {packets = 1, bits = len(pkt) * 8}
	r := bits.reader(pkt)
	bits.skip(&r, 3 * 32) // the ack, its mask and the newest tick
	n := int(bits.get(&r, 3))
	if r.bad || (n > 0 && kd.fields == 0) { return false }
	out.head_bits = r.pos
	in_size := &out.input
	in_size.packets = int(n > 0)
	for i in 0 ..< n {
		from := r.pos
		same := i > 0 && bits.get(&r, 1) == 1
		mask := mask_get(&r, kd.fields) if !same else 0
		in_size.mask_bits += r.pos - from
		if same { continue }
		s, c: [64]int
		list := &s if i == 0 else &c
		for f in 0 ..< uint(kd.fields) { list[f] = int(mask >> f & 1) }
		in_size.spawned += int(i == 0)
		in_size.changed += int(i > 0)
		size_lanes(in_size, kd, &r, &s, &c, false) or_return
	}
	return size_end(out, &r)
}

// The zero bits up to the byte.
@(private)
size_end :: proc "contextless" (out: ^Sizes, r: ^bits.Reader) -> bool {
	left := bits.left(r)
	if r.bad || left >= 8 || bits.get(r, uint(left)) != 0 { return false }
	out.head_bits += left
	return true
}

@(private)
size_kind :: proc "contextless" (out: ^Kind_Size, kd: ^Kind, max_n: int, r: ^bits.Reader, full, gap: bool) -> bool {
	from := r.pos
	map_bits := bits.length(u32(max(max_n - 1, 0)))
	out.packets = 1
	out.spawned = bits.ids_count(r, map_bits, max_n) or_return
	out.despawned = bits.ids_count(r, map_bits, max_n) or_return
	if bits.get(r, 1) == 1 {
		out.changed = bits.held_count(r, map_bits, max_n) or_return
	} else {
		out.changed = bits.ids_gaps_count(r, max_n) or_return
	}
	if full && out.despawned + out.changed != 0 { return false }
	out.id_bits = r.pos - from
	from = r.pos
	s, c: [64]int // the spawned and the changed entities that send each mask bit's field
	if out.spawned + out.changed > 0 { size_masks(kd.fields, r, out.spawned, out.changed, &s, &c) or_return }
	pred := gap && out.changed > 0 && kd.coded > 0 && bits.get(r, 1) == 1
	if pred && bits.get(r, 1) == 0 { // not all of them
		_, _ = bits.flags_count(r, out.changed, 0) or_return
	}
	out.mask_bits = r.pos - from
	return size_lanes(out, kd, r, &s, &c, pred)
}

// Counts the masks of ns spawned and nc changed entities by bit.
@(private)
size_masks :: proc "contextless" (fields: int, r: ^bits.Reader, ns, nc: int, s, c: ^[64]int) -> bool {
	if bits.get(r, 1) == 1 { // one mask for all
		mask := mask_get(r, fields)
		for f in 0 ..< uint(fields) {
			s[f] = ns * int(mask >> f & 1)
			c[f] = nc * int(mask >> f & 1)
		}
		return !r.bad
	}
	if bits.get(r, 1) == 1 { // field by field
		for f in 0 ..< fields { s[f], c[f] = bits.flags_count(r, ns + nc, ns) or_return }
		return true
	}
	mask: u64
	for i in 0 ..< ns + nc {
		if bits.get(r, 1) == 0 { mask = mask_get(r, fields) }
		if r.bad { return false }
		list := s if i < ns else c
		for left := mask; left != 0; left &= left - 1 { list[intrinsics.count_trailing_zeros(left)] += 1 }
	}
	return true
}

@(private)
size_lanes :: proc "contextless" (out: ^Kind_Size, kd: ^Kind, r: ^bits.Reader, s, c: ^[64]int, pred: bool) -> bool {
	seen: u64 // the fields whose values are counted: one may have several lanes
	for w in kd.wire {
		ns, nc := s[w.bit], c[w.bit]
		f := &out.fields[w.field]
		if seen >> w.field & 1 == 0 {
			seen |= 1 << w.field
			f.spawns += ns
			f.changes += nc
		}
		from := r.pos
		bits.skip(r, ns * int(w.bits))
		f.spawn_bits += r.pos - from
		from = r.pos
		if nc > 0 { size_lane(r, w, nc, pred) or_return }
		f.change_bits += r.pos - from
	}
	return !r.bad
}

// Passes over the n > 0 changed values of one lane.
@(private)
size_lane :: proc "contextless" (r: ^bits.Reader, w: Lane_Wire, n: int, pred: bool) -> bool {
	width := int(w.bits)
	if w.form == .Whole || (bits.get(r, 1) == 1) == (w.form == .Coded) {
		bits.skip(r, n * width)
		return !r.bad
	}
	switch w.form {
	case .Whole, .Flip: // Flip: every value flipped, and nothing more
	case .Bits:
		index := int(bits.length(u32(width - 1)))
		for _ in 0 ..< n {
			flips := 0
			for bits.get(r, 1) == 1 {
				flips += 1
				if flips > width { return false }
				bits.skip(r, index)
			}
		}
	case .Coded:
		if pred { bits.skip(r, 1) }
		plain := bits.get(r, 1) == 1
		k := int(bits.get(r, 5))
		if k >= width { return false }
		if plain {
			bits.skip(r, n * k)
			break
		}
		m := int(bits.get(r, 5)) + 1
		if m <= k || m > width { return false }
		for at := 0; at < n; at += FLAGS {
			part := min(FLAGS, n - at)
			long := int(intrinsics.count_ones(bits.get(r, uint(min(part, 32)))))
			if part > 32 { long += int(intrinsics.count_ones(bits.get(r, uint(part - 32)))) }
			bits.skip(r, long * m + (part - long) * k)
		}
	}
	return !r.bad
}

// The parts added up: bits, for whatever size_snapshot and size_input took. For the tests.
@(private)
size_sum :: proc "contextless" (z: ^Sizes) -> int {
	n := z.head_bits + kind_bits(&z.input)
	for &k in z.kinds { n += kind_bits(&k) }
	return n
}

when ODIN_TEST {
	// Right after decode_kind took every kind of pkt.
	@(private)
	size_check_snapshot :: proc(c: ^Client, pkt: []u8) {
		z: Sizes
		assert(size_snapshot(&z, c.codec, c.max_n, pkt), "wire: codec: size_snapshot refused a snapshot the client took")
		assert(size_sum(&z) == z.bits, "wire: codec: size_snapshot: the parts are not the whole")
		for &k, i in z.kinds[:len(c.codec.kinds)] {
			sc := &c.scratch[i]
			// An id in both S and D is a change by now.
			both := k.spawned - sc.ns
			assert(both >= 0 && k.despawned - sc.nd == both && sc.nc - k.changed == both, "wire: codec: size_snapshot: other entities than decoded")
			if both != 0 { continue }
			for w in c.codec.kinds[i].wire {
				s, ch: int
				for id in sc.s[:sc.ns] { s += int(sc.masks[id] >> w.bit & 1) }
				for id in sc.c[:sc.nc] { ch += int(sc.masks[id] >> w.bit & 1) }
				assert(k.fields[w.field].spawns == s && k.fields[w.field].changes == ch, "wire: codec: size_snapshot: other fields than decoded")
			}
		}
	}

	@(private)
	size_check_input :: proc(s: ^Input_Server, pkt: []u8) {
		z: Sizes
		assert(size_input(&z, s.codec, pkt), "wire: codec: size_input refused a packet the server took")
		assert(size_sum(&z) == z.bits, "wire: codec: size_input: the parts are not the whole")
	}
}
