package codec

// The stage 2 codec: the runtime half. tools/codecgen reads the game's synced structs and writes,
// for each kind of entity and for the combined input row, flat procs (capture, diff, put, get,
// apply) that call the #force_inline helpers below with every field's constants baked in. The
// snapshot driver (snapshot.odin) and the input path (input.odin) call those procs through one
// Kind table per kind, one indirect call per kind per packet; the loops inside are straight
// per-field loops over contiguous arrays.
//
// Storage. A kind's quantized state for one tick is a block: for each lane (a scalar slot of at
// most 32 bits: one component of a vector, an int, a bool, an enum index, the index or one of the
// three sent components of a quaternion), max_n values of the lane's storage type (u8, u16 or
// u32, the smallest that holds its bits), indexed by net id. A field (one struct member; the unit
// of the per-entity changed mask, at most 64 per kind) owns consecutive lanes of one storage type,
// so lane c of a field at row offset `at` starts at byte at*max_n + c*max_n*size. The generator
// orders storage by size, u32 first, so every lane is aligned. A slot whose id is absent is all
// zero in every lane; capture and decode both keep that invariant.
//
// Lane codes:
//   Delta  bits.zigzag(cur - base); decode refuses base + delta outside [0, steps).
//   Wrap   (cur - base) mod steps, centered, then bits.zigzag; decode takes base + delta mod steps.
//   Raw    the absolute value whenever the field changed (bool, enum index, bit_set, raw f32 bits,
//          a quaternion's index).
// An absolute value on the wire is (v + off) mod steps (v ~ off when steps is a power of 2); decode
// refuses one at or past steps. A spawned entity's lanes are always absolute.
//
// A Delta or Wrap lane's changed values in a packet form one block: 1 bit, then
//   1: every value absolute, or
//   0: in a kind whose packet offers extrapolation, 1 bit that is 1 when the lane's deltas are
//      against the extrapolated baseline (lane_pred), not the baseline itself; then
//      1 mode bit, 5 bits k (k below the lane's width), then
//      mode 0 (two widths): 5 bits m - 1 (k < m, m at most the lane's width), then for every 64
//      values (the last time the rest) a flag bit each, then each value: for a flag of 0
//      bits.zigzag(delta) ~ (xor & (2^k - 1)) in k bits, for a 1 the same in m bits, or the
//      absolute value when m is the lane's width. The flags go first so that a value's place
//      follows from them alone, not from reading the value before it;
//      mode 1 (plain): per value bits.zigzag(delta) ~ (xor & (2^k - 1)) in k bits, no flag bit,
//      when every value fits k bits. k = 0 is legal: the field changed, this lane did not.
// bits.width_pick chooses k and m from a histogram of the values' bit lengths, so slow movers cost a
// few bits and one teleport does not widen the whole lane.
//
// The per-build shuffle (the generator's --seed) permutes the kinds, fields and lanes on the wire,
// picks each lane's off and xor, and the odd multiplier and xor of the id map. It is
// obfuscation, not security: it makes a packet parser or bot tied to one build stop working on the
// next. The encryption is the security, and against a hostile client the defense is server
// authority plus the range checks every decode makes.

import "base:intrinsics"
import "core:math"
import "core:mem"
import "core:simd"
import "../bits"
import "../transport"

Lane_Code :: enum u8 {
	Delta,
	Wrap,
	Raw,
}

// Why a decode refused a packet. Truncated is the reader running off the packet's end.
Fault :: enum u8 {
	None,
	Truncated,
	Range, // an absolute value at or past steps, base + delta out of range, or k past the lane's bits
	Id,    // an id past max_n, a despawn or change of an id the baseline lacks, an id listed twice
	Quat,  // a smallest-three whose three components square-sum past 1
	Norm,  // a norm<= vector past its bound
	Mask,  // a changed entity with an empty field mask, or a mask bit past the field count
	// Messages (message.odin):
	Length,   // a string, []u8 or slice past its max=, more messages than the caller holds, or none
	Tag,      // a union tag past the union's variants
	Utf8,     // a string that is not UTF-8
	Space,    // the caller's Msg_Arena ran out
	Trailing, // a byte or more past the batch's end, or a padding bit set
}

// Out-of-range and non-finite values the server's game wrote into a synced field (Q2). Capture
// clamps an out-of-range value, and sends the field's last sent value in place of a NaN or Inf;
// each is counted, and logged as an Error once per field.
Capture_Stats :: struct {
	clamped:          int,
	nonfinite:        int,
	logged_clamp:     u64, // field bits already logged
	logged_nonfinite: u64,
	bad:              []u64, // the server's: bit id set when a capture clamped or kept a field of id
}

Capture_Proc :: #type proc(src: []rawptr, cur: []u8, masks: []u64, max_n: int, ids: []u32, sel: []u64, write_back: bool, cs: ^Capture_Stats, log: transport.Log_Proc)
Diff_Proc :: #type proc "contextless" (cur, base: []u8, max_n: int, ids: []u32, masks: []u64)
Put_Proc :: #type proc "contextless" (w: ^bits.Writer, cur, base: []u8, max_n: int, l: ^Lanes)
Get_Proc :: #type proc "contextless" (r: ^bits.Reader, blk: []u8, max_n: int, l: ^Lanes) -> Fault

// The ids one put or get takes: s_ids absolute, c_ids coded against a base, each carrying the
// fields set in masks[id]. ids is scratch of the kind's fields * max_n: lanes_split lays field f's
// s ids, then its c ids, at ids[f * max_n:], so a lane walks only the ids that carry its field.
Lanes :: struct {
	s_ids, c_ids: []u32,
	masks:        []u64,
	ids:          []u32,
	// Rows at an earlier tick than the base, laid out as a block of prev_n slots, and per id
	// its slot there, or below 0 for an id whose row is the base's or that may not extrapolate; set
	// for c_ids only. No rows: every c id is at its own slot of max_n. ratio is the ticks past the
	// base over the ticks between the two, in 16.16 (lane_pred). ratio 0: no lane may extrapolate,
	// and the rest is not read.
	prev:         []u8,
	prev_n:       int,
	rows:         []i32,
	ratio:        i64,
}

// Field f's ids of a Lanes, in the order the caller listed them (lanes_split).
Lane_Ids :: struct($F: int) {
	s, c: [F][]u32,
}

// Splits the ids of l by field in one pass: each id goes into every field's list, whose count
// grows only where the id's mask has the field's bit, so no branch on the mask. len(s_ids) +
// len(c_ids) <= max_n, and F is the kind's field count.
lanes_split :: #force_inline proc "contextless" (l: ^Lanes, max_n: int, $F: int) -> (out: Lane_Ids(F)) #no_bounds_check {
	assert_contextless(len(l.s_ids) + len(l.c_ids) <= max_n && len(l.ids) >= F * max_n, "wire: codec: lanes_split: more ids than slots, or scratch too short")
	// Locals, not l's fields: a store through a list could alias them. Each field's write
	// position is its count too, one register per field.
	masks, ids := raw_data(l.masks), raw_data(l.ids)
	// A field set in every id of a list, or in none, needs no list of its own: the list is the
	// whole one or empty. Regular change sets (every mover changes the same fields) skip the
	// stores entirely; a mask test per id would predict well there, the stores would not pay.
	s_all, s_any, c_all, c_any := ~u64(0), u64(0), ~u64(0), u64(0)
	for id in l.s_ids { m := masks[id]; s_all &= m; s_any |= m }
	for id in l.c_ids { m := masks[id]; c_all &= m; c_any |= m }
	if len(l.s_ids) == 0 { s_all = 0 }
	if len(l.c_ids) == 0 { c_all = 0 }
	field_bits := ~u64(0) >> uint(64 - F)
	if ((s_all ~ s_any) | (c_all ~ c_any)) & field_bits == 0 {
		#unroll for f in 0 ..< F {
			out.s[f] = l.s_ids[:len(l.s_ids) * int(s_all >> uint(f) & 1)]
			out.c[f] = l.c_ids[:len(l.c_ids) * int(c_all >> uint(f) & 1)]
		}
		return
	}
	at: [F][^]u32
	#unroll for f in 0 ..< F { at[f] = ids[f * max_n:] }
	for id in l.s_ids {
		m := masks[id]
		#unroll for f in 0 ..< F {
			at[f][0] = id
			at[f] = at[f][m >> uint(f) & 1:]
		}
	}
	mid := at
	for id in l.c_ids {
		m := masks[id]
		#unroll for f in 0 ..< F {
			at[f][0] = id
			at[f] = at[f][m >> uint(f) & 1:]
		}
	}
	#unroll for f in 0 ..< F {
		base := ids[f * max_n:]
		ns := intrinsics.ptr_sub(mid[f], base)
		out.s[f] = base[:ns]
		out.c[f] = mid[f][:intrinsics.ptr_sub(at[f], mid[f])]
	}
	return
}
Apply_Proc :: #type proc "contextless" (dst: []rawptr, blk: []u8, max_n: int, l: ^Lanes)
Raw_Proc :: #type proc "contextless" (op: Raw_Op, src: []rawptr, raw: []u8, max_n: int, ids: []u32, changed: []u64) -> int

// The server's change filter (server_capture): raw holds each field's source bits as last
// captured, one region of max_n values per field, each region 8-byte aligned.
Raw_Op :: enum u8 {
	Size, // the bytes raw takes; raw, ids and changed unused
	Diff, // ORs into changed the bit of every one of the max_n ids whose source bits differ from raw, and copies them into raw
	Store, // copies the source bits of ids into raw: after a write back
}

// One generated kind. The procs:
//   capture  quantizes the game's fields of ids into cur, in place: cur holds each id's previous
//            value (zero for an id spawned since), which a NaN or Inf field keeps. Unless masks is
//            nil, it ORs into masks[id] the bit of every field whose lanes it changed. The server
//            passes only the ids its change filter picks (server_capture). sel, when not nil, is
//            the bitset of ids (max_n bits) and masks is nil: a field may then walk the bitset in
//            blocks instead of the list. With write_back it then dequantizes into the game's fields, so
//            the server simulates what clients see.
//   diff     ORs into masks[id] a bit per field whose lanes differ between cur and base (base nil:
//            against zero, which is what a spawn is coded against). ids nil: sets masks[i] for every one
//            of the max_n slots, in one fused pass; absent slots must be zero in cur and base.
//   put      writes, lane by lane in wire order, the values of l's s_ids (absolute) and c_ids (coded
//            against base) whose field bit is set in masks[id]; it splits the ids by field first
//            (lanes_split), which overwrites l.ids.
//   get      the mirror of put, in place: blk holds the baseline's values for c_ids and zero for
//            s_ids (l.ids overwritten as by put), and ends holding the new values. Then the field checks (quaternions, norms).
//   apply    dequantizes into the game's fields: l.masks nil, every field of every id in s_ids and
//            c_ids; else the fields set in masks[id], walked per field after lanes_split (which
//            overwrites l.ids).
//   smooth   the prediction's smoothing offsets of the float and quaternion fields (smooth.odin).
//   raw      the server's change filter over the game's fields as it holds them (Raw_Op).
// src and dst point at the game's storage: for a state kind one ^#soa[]Kind of max_n slots indexed
// by id; for the input row one pointer per --input struct, in the order given to the generator.
Kind :: struct {
	name:        string,
	fields:      int, // F, at most 64
	row:         int, // storage bytes of one slot
	lanes:       [3]int, // u32, u16 and u8 lanes: the block holds every u32 lane, then u16, then u8
	coded:       int, // the Delta and Wrap lanes, which can take an extrapolated baseline
	full_bits:   int, // the most value bits one spawned entity can take
	field_names: []string,
	wire:        []Lane_Wire, // every lane, in the order put writes them
	id_map:      Id_Map_Seed,
	capture:     Capture_Proc,
	diff:        Diff_Proc,
	put:         Put_Proc,
	get:         Get_Proc,
	apply:       Apply_Proc,
	smooth_w:    int, // offsets per predicted slot (smooth.odin): its float components, 4 per quaternion
	smooth:      Smooth_Proc, // nil for the input row
	raw:         Raw_Proc, // nil for the input row
}

// The id map's constants as the generator gives them; the driver masks them to the id space.
Id_Map_Seed :: struct {
	mul, xor: u32, // mul odd
}

// One lane as a packet holds it. Its length follows from this, the ids and the masks alone, never from
// a baseline or a value, so size.odin reads what each field took out of one packet by itself.
Lane_Wire :: struct {
	field: u8, // its index in Kind.field_names
	bit:   u8, // the field's bit in the changed mask
	bits:  u8, // of an absolute value
	form:  Lane_Form,
}

Lane_Form :: enum u8 {
	Coded, // Delta or Wrap (lane_put)
	Whole, // Raw: always the absolute value
	Flip,  // Raw with 2 steps: 1 bit when every value flipped, else 0 and the values
	Bits,  // Raw with 2^bits steps: 1 bit, then the flipped bits' indices, or the values
}

// A generated codec: the state kinds in the order the game declared them, the order they go on the
// wire, and the input row (fields 0 when the game has no --input struct).
Codec :: struct {
	kinds:      []Kind,
	wire_order: []int,
	input:      Kind,
	build_hash: u64,
	msgs:       Msg_Table, // count 0 when the game has no --message struct
	// CODEC_GEN_VERSION of the tools/codecgen that wrote it: server_init and client_init refuse
	// another, as a codec generated before a change to the procs' contract would run wrong.
	gen_version: int,
}

// The hash a server and its clients must share, for endpoint.Config.build_hash: the codec's, with
// every kind's max_n and the tick rate. The id map comes from max_n (id_map_make), so sides that
// differ in one would show entities at other ids or refuse every snapshot; and a predicting
// client's clock runs at the server's rate. Each step is a bijection of h, so hashes of one codec
// that differ in a single number always differ.
session_hash :: proc "contextless" (cd: ^Codec, max_n: []int, tick_rate: int) -> u64 {
	mix :: #force_inline proc "contextless" (h, x: u64) -> u64 {
		m := (h ~ x) * 0x9e3779b97f4a7c15 // wraps: modulo 2^64, by an odd number
		return m ~ m >> 32
	}
	h := cd.build_hash
	for n in max_n { h = mix(h, u64(n)) }
	return mix(h, u64(tick_rate))
}

// The generated procs' contract: tools/codecgen writes it into every Codec, and bumps it with
// any change to what a generated proc takes or does.
CODEC_GEN_VERSION :: 6

// The id map for ids < max_n: a bijection on 2^b, b the bits of max_n - 1.
id_map_make :: proc "contextless" (seed: Id_Map_Seed, max_n: int) -> bits.Id_Map {
	b := bits.length(u32(max(max_n - 1, 0)))
	mask := u32(u64(1) << b - 1)
	mul := seed.mul | 1
	// Newton's iteration for the inverse of an odd number mod 2^32, which is also its inverse mod 2^b.
	inv := mul
	for _ in 0 ..< 5 { inv *= 2 - mul * inv } // wraps: modulo 2^32
	return bits.Id_Map{bits = b, mul = mul & mask | 1, inv = inv & mask | 1, xor = seed.xor & mask}
}

// Net ids of one kind: the game allocates an id when an entity spawns and releases it when it
// despawns. present is the set the server captures. A released id waits in a first-in first-out
// queue and is taken again no sooner than SNAP_RING ticks after its release, so no snapshot
// baseline a client can still use sees an id despawn and spawn again: a client tells a spawn and a
// despawn apart by presence alone. An id that clients still hold is released, and queued, only once
// the last of them lets it go; until then gone[id] is the tick it despawned (server_despawn).
// max_n must cover the live entities, those released in the last SNAP_RING ticks and those held.
Id_Set :: struct {
	present:   []u64,
	gone:      []u32,
	queue:     []u32, // free ids, oldest release first, from head
	freed:     []u32, // the tick each queued id was released, 0 for never allocated
	head:      int,
	nfree:     int,
	max_n:     int,
	allocator: mem.Allocator,
}

id_set_init :: proc(s: ^Id_Set, max_n: int, allocator: mem.Allocator) -> bool {
	s^ = {max_n = max_n, allocator = allocator}
	err1, err2, err3, err4: mem.Allocator_Error
	s.present, err1 = make([]u64, (max_n + 63) / 64, allocator)
	s.gone, err2 = make([]u32, max_n, allocator)
	s.queue, err3 = make([]u32, max_n, allocator)
	s.freed, err4 = make([]u32, max_n, allocator)
	if err1 != nil || err2 != nil || err3 != nil || err4 != nil {
		id_set_destroy(s)
		return false
	}
	for i in 0 ..< max_n { s.queue[i] = u32(i) }
	s.nfree = max_n
	return true
}

id_set_destroy :: proc(s: ^Id_Set) {
	delete(s.present, s.allocator)
	delete(s.gone, s.allocator)
	delete(s.queue, s.allocator)
	delete(s.freed, s.allocator)
	s^ = {}
}

// The free id released longest ago, marked present, to spawn at tick; ok false when every free
// id was released less than SNAP_RING ticks before tick, or none is free.
id_alloc :: proc "contextless" (s: ^Id_Set, tick: u32) -> (id: u32, ok: bool) {
	if s.nfree == 0 { return 0, false }
	if f := s.freed[s.head]; f != 0 && tick - f < SNAP_RING { return 0, false }
	id = s.queue[s.head]
	s.head = (s.head + 1) % s.max_n
	s.nfree -= 1
	s.present[id >> 6] |= u64(1) << (id & 63)
	return id, true
}

// Releases a present id at tick (at least 1), queued when free is true; else id_free queues it
// later. false (and no change) for an id not present.
id_release :: proc "contextless" (s: ^Id_Set, id: u32, tick: u32, free := true) -> bool {
	if int(id) >= s.max_n || !id_has(s.present, id) { return false }
	s.present[id >> 6] &~= u64(1) << (id & 63)
	if free { id_free(s, id, tick) }
	return true
}

// Queues a released id, taken again no sooner than SNAP_RING ticks after tick.
id_free :: proc "contextless" (s: ^Id_Set, id: u32, tick: u32) {
	at := (s.head + s.nfree) % s.max_n
	s.queue[at], s.freed[at] = id, max(tick, 1)
	s.nfree += 1
}

id_has :: #force_inline proc "contextless" (present: []u64, id: u32) -> bool {
	return present[id >> 6] & (u64(1) << (id & 63)) != 0
}

// The ids set in present, ascending, into out; returns how many.
id_list :: proc "contextless" (present: []u64, out: []u32) -> int {
	n := 0
	for word, wi in present {
		for m := word; m != 0; m &= m - 1 {
			out[n] = u32(wi << 6) + u32(intrinsics.count_trailing_zeros(m))
			n += 1
		}
	}
	return n
}

// x is neither NaN nor an infinity.
is_finite :: #force_inline proc "contextless" (x: f32) -> bool {
	return transmute(u32)x & 0x7f80_0000 != 0x7f80_0000
}

// math.floor, in house: math.floor is a call (modf) even with SSE4.1. Equal to it for every
// input, the sign of zero included. Every f64 with |t| >= 2^52 is already an integer, so it is
// its own floor (as are NaN and the infinities, which fail the < test); below that, the convert
// to i64 truncates toward zero exactly. t itself on an exact integer keeps -0.0 and the negative
// integers, where the truncate would give +0.0 or the same value.
@(private)
floor_f64 :: #force_inline proc "contextless" (t: f64) -> f64 {
	if !(abs(t) < 4503599627370496.0) { return t }
	i := f64(i64(t))
	if i == t { return t }
	return i - 1 if i > t else i
}

// math.ceil, in house: the floor of -t, negated (ceil(-0.5) is -0.0, as math.ceil gives).
@(private)
ceil_f64 :: #force_inline proc "contextless" (t: f64) -> f64 {
	return -floor_f64(-t)
}

// Step-0 size accounting, off by default: -define:WIRE_BIT_TRACE=true adds up, over every
// encode_ops call (trimming retries included), the bits each section of a snapshot packet takes.
// For measuring only; never on in a build that ships.
WIRE_BIT_TRACE :: #config(WIRE_BIT_TRACE, false)

Bit_Trace :: struct {
	packets:   int,
	total:     int, // bits, all sections
	header:    int, // the packet header and each kind's present bit
	ids:       [3]int, // ids listed: S, D, C
	id_bits:   [3]int, // bits of the S, D and C id lists
	masks:     int,
	fields:    int, // lane blocks: headers and values
	lane_head: int, // the delta and wrap lane block headers, part of fields
	lane_vals: int, // values in delta and wrap lanes
}

when WIRE_BIT_TRACE { bit_trace: Bit_Trace }

// ---- Generated-code helpers. Everything with a $ is a constant the generator bakes in. ----

// The lane values of a field: lanes lanes of T, max_n each, at row offset at.
lane_region :: #force_inline proc "contextless" ($T: typeid, blk: []u8, at, lanes, max_n: int) -> []T {
	if blk == nil { return nil }
	return ([^]T)(raw_data(blk[at * max_n:]))[:lanes * max_n]
}

@(private)
log_clamp :: proc(log: transport.Log_Proc, cs: ^Capture_Stats, bit: u64, name: string, id: u32, value: f64) {
	cs.clamped += 1
	if cs.bad != nil { cs.bad[id >> 6] |= u64(1) << (id & 63) }
	if cs.logged_clamp & bit != 0 { return }
	cs.logged_clamp |= bit
	transport.logf(log, .Error, "wire: capture: %s of id %d is %v, outside its declared range: clamped (logged once per field, counted in Capture_Stats.clamped)", name, id, value)
}

@(private)
log_nonfinite :: proc(log: transport.Log_Proc, cs: ^Capture_Stats, bit: u64, name: string, id: u32, value: f64) {
	cs.nonfinite += 1
	if cs.bad != nil { cs.bad[id >> 6] |= u64(1) << (id & 63) }
	if cs.logged_nonfinite & bit != 0 { return }
	cs.logged_nonfinite |= bit
	transport.logf(log, .Error, "wire: capture: %s of id %d is %v: sent its last value instead (logged once per field, counted in Capture_Stats.nonfinite)", name, id, value)
}

// One field of a Raw_Proc: W bytes per id at src, its region of raw at byte at; returns where the
// next region starts. Compared as bits, so a NaN that keeps its bits is unchanged.
raw_field :: #force_inline proc "contextless" (op: Raw_Op, src: rawptr, raw: []u8, at, max_n: int, $W: int, ids: []u32, changed: []u64) -> int #no_bounds_check {
	U :: u32 when W % 4 == 0 else u16 when W % 2 == 0 else u8
	C :: W / size_of(U)
	next := at + (W * max_n + 7) &~ 7
	if op == .Size { return next }
	s := ([^]U)(src)
	r := ([^]U)(raw_data(raw[at:next]))
	if op == .Store {
		for id in ids {
			#unroll for c in 0 ..< C { r[int(id) * C + c] = s[int(id) * C + c] }
		}
		return next
	}
	base := 0
	when C == 1 {
		// 32 bytes at a time: one compare and one sign-bit gather per L ids.
		L :: 32 / size_of(U)
		M :: u8 when L == 8 else u16 when L == 16 else u32
		for ; base + 64 <= max_n; base += 64 {
			word: u64
			#unroll for j in 0 ..< 64 / L {
				a := intrinsics.unaligned_load((^#simd[L]U)(&s[base + j * L]))
				b := intrinsics.unaligned_load((^#simd[L]U)(&r[base + j * L]))
				word |= u64(transmute(M)intrinsics.simd_extract_msbs(intrinsics.simd_lanes_ne(a, b))) << uint(j * L)
				intrinsics.unaligned_store((^#simd[L]U)(&r[base + j * L]), a)
			}
			changed[base >> 6] |= word
		}
	}
	for ; base < max_n; base += 64 {
		nb := min(64, max_n - base)
		sc, rc := s[base * C:], r[base * C:]
		word: u64
		for b in 0 ..< nb {
			d: U
			#unroll for c in 0 ..< C {
				d |= sc[b * C + c] ~ rc[b * C + c]
				rc[b * C + c] = sc[b * C + c]
			}
			word |= u64(d != 0) << uint(b)
		}
		changed[base >> 6] |= word
	}
	return next
}

// A ranged float to its step index. WRAP takes it mod STEPS; otherwise an index outside [0, STEPS)
// is clamped and reported.
quant_f32 :: #force_inline proc "contextless" (x: f32, $MIN, $INV_Q: f64, $STEPS: u64, $WRAP: bool) -> (k: u32, clamped: bool) {
	when WRAP {
		u := (f64(x) - MIN) * INV_Q + 0.5
		if abs(u) < 4503599627370496.0 {
			// Below 2^52 the floor is the truncating convert, one less when that rounded up, and
			// the wrap is an integer remainder: the same value as the f64 path below, which is
			// exact on integers this small.
			i := i64(u)
			i -= i64(f64(i) > u)
			when STEPS & (STEPS - 1) == 0 {
				return u32(i & i64(STEPS - 1)), false
			} else {
				r := i % i64(STEPS)
				return u32(r + i64(STEPS) if r < 0 else r), false
			}
		}
		// |u| >= 2^52: u is the integer m * 2^e, m < 2^53 and e >= 0, and its remainder is m's,
		// shifted up e bits mod STEPS. An f64 remainder is not exact here: at STEPS 1000 it gave an
		// index below 0 or at STEPS and above for 1 in 63 such floats. NaN and infinity take 0.
		#assert(STEPS <= 1 << 32)
		if !(abs(u) <= max(f64)) { return 0, false }
		ub := transmute(u64)u
		r := ((ub & (1 << 52 - 1)) | 1 << 52) % STEPS
		for e := int((ub >> 52) & 0x7ff) - 1075; e > 0; e -= 31 {
			r = (r << uint(min(e, 31))) % STEPS
		}
		if ub >> 63 != 0 && r != 0 { r = STEPS - r }
		return u32(r), false
	} else {
		// floor(t) < 0 exactly when t < 0, and floor(t) > STEPS - 1 when t >= STEPS; in between
		// t >= 0, where the truncating convert is floor. math.floor is a call on baseline x86-64.
		t := (f64(x) - MIN) * INV_Q + 0.5
		if t < 0 { return 0, true }
		if t >= f64(STEPS) { return u32(STEPS - 1), true }
		// Through i64: t < 2^32, so it is exact, and one convert, where f64 to u32 takes two.
		return u32(i64(t)), false // wraps: a NaN gives 0
	}
}

dequant_f32 :: #force_inline proc "contextless" (k: u32, $MIN, $Q: f64) -> f32 {
	return f32(MIN + f64(k) * Q)
}

// Captures a field of N ranged f32 components (a scalar when N is 1). A field with any component
// non-finite keeps all its components' previous values. With LIMIT above zero the field carries a
// norm<= bound: after quantizing, a vector whose norm is past LIMIT is scaled onto it and quantized
// again, rounding toward zero, and reported as clamped. The field's bit in masks compares the final
// lanes against the previous ones. sel (the bitset of ids, masks nil) takes the dense path.
cap_f32 :: #force_inline proc(src: [^]f32, dst: []$T, masks: []u64, ids: []u32, sel: []u64, max_n: int, cs: ^Capture_Stats, log: transport.Log_Proc, name: string, $N: int, $BIT: u64, $MIN, $Q, $INV_Q: f64, $STEPS: u64, $WRAP: bool, $LIMIT: f64) {
	when LIMIT == 0 && STEPS <= 1 << 31 {
		if sel != nil {
			assert(masks == nil, "wire: capture: a bitset of ids comes without masks")
			cap_f32_sel(src, dst, sel, max_n, cs, log, name, N, BIT, MIN, Q, INV_Q, STEPS, WRAP)
			return
		}
	}
	if masks == nil { cap_f32_ids(src, dst, masks, ids, max_n, cs, log, name, N, BIT, MIN, Q, INV_Q, STEPS, WRAP, LIMIT, false) } else { cap_f32_ids(src, dst, masks, ids, max_n, cs, log, name, N, BIT, MIN, Q, INV_Q, STEPS, WRAP, LIMIT, true) }
}

@(private = "file")
cap_f32_ids :: #force_inline proc(src: [^]f32, dst: []$T, masks: []u64, ids: []u32, max_n: int, cs: ^Capture_Stats, log: transport.Log_Proc, name: string, $N: int, $BIT: u64, $MIN, $Q, $INV_Q: f64, $STEPS: u64, $WRAP: bool, $LIMIT: f64, $TRACK: bool) {
	i := 0
	// Four ids at a time, every lane quantized at once. A block with a lane the vector path does
	// not finish (non-finite, clamped, or a wrap past 2^31) runs the scalar path on all its ids in
	// order, so the logs, the counts and the kept values are the scalar path's.
	when LIMIT == 0 && STEPS <= 1 << 31 {
		#no_bounds_check for ; i + 4 <= len(ids); i += 4 {
			id4 := ids[i:][:4]
			q: [N]#simd[4]u32
			bad: #simd[4]u64
			for c in 0 ..< N {
				x := #simd[4]f32{src[int(id4[0]) * N + c], src[int(id4[1]) * N + c], src[int(id4[2]) * N + c], src[int(id4[3]) * N + c]}
				k, b := quant_f32x4(x, MIN, INV_Q, STEPS, WRAP)
				q[c] = k
				bad |= b
			}
			if simd.reduce_or(bad) != 0 {
				for id in id4 { cap_f32_id(src, dst, masks, id, max_n, cs, log, name, N, BIT, MIN, Q, INV_Q, STEPS, WRAP, LIMIT, TRACK) }
				continue
			}
			for j in 0 ..< 4 {
				id := int(id4[j])
				when TRACK {
					diff: T
					for c in 0 ..< N { diff |= dst[c * max_n + id] ~ T(simd.extract(q[c], j)) }
					masks[id] |= BIT if diff != 0 else 0
				}
				for c in 0 ..< N { dst[c * max_n + id] = T(simd.extract(q[c], j)) }
			}
		}
	}
	for id in ids[i:] { cap_f32_id(src, dst, masks, id, max_n, cs, log, name, N, BIT, MIN, Q, INV_Q, STEPS, WRAP, LIMIT, TRACK) }
}

// The dense path of cap_f32: the ids are the bits of sel, walked 4 at a time from the source's
// contiguous lanes. A block's unselected lanes are read, and then their old values stored back. A
// selected lane the vector path does not finish sends the block's selected ids, in order, down the
// scalar path, as cap_f32_ids.
@(private = "file")
cap_f32_sel :: #force_no_inline proc(src: [^]f32, dst: []$T, sel: []u64, max_n: int, cs: ^Capture_Stats, log: transport.Log_Proc, name: string, $N: int, $BIT: u64, $MIN, $Q, $INV_Q: f64, $STEPS: u64, $WRAP: bool) {
	V :: #simd[4]T
	n4 := max_n &~ 3
	assert(len(sel) * 64 >= max_n && len(dst) >= N * max_n)
	#no_bounds_check for i := 0; i < n4; i += 4 {
		m := (sel[i >> 6] >> uint(i & 63)) & 0xf
		if m == 0 { continue }
		q: [N]#simd[4]u32
		bad: #simd[4]u64
		for c in 0 ..< N {
			x := #simd[4]f32{src[i * N + c], src[(i + 1) * N + c], src[(i + 2) * N + c], src[(i + 3) * N + c]}
			k, b := quant_f32x4(x, MIN, INV_Q, STEPS, WRAP)
			q[c] = k
			bad |= b
		}
		if simd.reduce_or(bad & cast(#simd[4]u64)simd.lanes_ne(#simd[4]u64{1, 2, 4, 8} & u64(m), 0)) != 0 {
			for j in 0 ..< 4 {
				if m >> uint(j) & 1 != 0 { cap_f32_id(src, dst, nil, u32(i + j), max_n, cs, log, name, N, BIT, MIN, Q, INV_Q, STEPS, WRAP, 0, false) }
			}
			continue
		}
		pick := simd.lanes_ne(V{1, 2, 4, 8} & V(T(m)), 0)
		for c in 0 ..< N {
			at := (^V)(&dst[c * max_n + i])
			intrinsics.unaligned_store(at, simd.select(pick, cast(V)q[c], intrinsics.unaligned_load(at)))
		}
	}
	for i in n4 ..< max_n {
		if sel[i >> 6] >> uint(i & 63) & 1 != 0 { cap_f32_id(src, dst, nil, u32(i), max_n, cs, log, name, N, BIT, MIN, Q, INV_Q, STEPS, WRAP, 0, false) }
	}
}

// quant_f32 on 4 lanes, for every lane that is finite and lands inside [0, STEPS) (WRAP: whose
// index before the wrap is inside [-2^31, 2^31)). bad is nonzero on the other lanes, whose k is
// not defined. The same f64 operations as quant_f32, in the same order, so the same results.
quant_f32x4 :: #force_inline proc "contextless" (x: #simd[4]f32, $MIN, $INV_Q: f64, $STEPS: u64, $WRAP: bool) -> (k: #simd[4]u32, bad: #simd[4]u64) {
	F :: #simd[4]f64
	I :: #simd[4]i32
	#assert(STEPS <= 1 << 31)
	xb := simd.to_bits(x)
	bad = cast(#simd[4]u64)simd.lanes_eq(xb & 0x7f80_0000, 0x7f80_0000)
	t := (cast(F)x - F(MIN)) * F(INV_Q) + 0.5
	when WRAP {
		// floor by the truncating convert, one less where that rounded up, as quant_f32.
		bad |= ~(simd.lanes_ge(t, -2147483648.0) & simd.lanes_lt(t, 2147483648.0))
		i := cast(I)t
		i += cast(I)simd.lanes_gt(cast(F)i, t)
		when STEPS & (STEPS - 1) == 0 {
			k = cast(#simd[4]u32)(i & I(STEPS - 1))
		} else {
			// The floored remainder, in f64, exact: a and STEPS are integers below 2^31, and a
			// quotient off an integer is at least 1 / STEPS from it, far more than its rounding.
			a := cast(F)i
			d := a / F(STEPS)
			f := cast(I)d
			f += cast(I)simd.lanes_gt(cast(F)f, d)
			k = cast(#simd[4]u32)cast(I)(a - F(STEPS) * cast(F)f)
		}
	} else {
		bad |= simd.lanes_lt(t, 0) | simd.lanes_ge(t, F(STEPS))
		k = cast(#simd[4]u32)cast(I)t
	}
	return
}

// The step of one component of a vector scaled onto its norm<= limit, rounded toward zero so the
// vector stays inside it. Zero's own step is rounded to a whole number first (codecgen takes no
// other grid): -MIN * INV_Q can fall just under it, and a zero component would then step to -Q.
@(private)
norm_step :: #force_inline proc "contextless" (v: f64, $MIN, $INV_Q: f64, $STEPS: u64) -> u32 {
	zero: f64 = -MIN * INV_Q + 0.5
	return u32(clamp(i64(zero) + i64(v * INV_Q), 0, i64(STEPS - 1)))
}

// The longest vector a norm<= check takes: LIMIT and the rounding of its components to f32, which
// adds under 2e-7 of it. The encoders round toward zero, so an honest vector is never longer.
@(private)
norm_max :: #force_inline proc "contextless" ($LIMIT: f64) -> f64 {
	return LIMIT * (1 + 1e-6)
}

// One id of cap_f32: the scalar path, and the oracle of the vector paths' tests.
@(private)
cap_f32_id :: #force_inline proc(src: [^]f32, dst: []$T, masks: []u64, id: u32, max_n: int, cs: ^Capture_Stats, log: transport.Log_Proc, name: string, $N: int, $BIT: u64, $MIN, $Q, $INV_Q: f64, $STEPS: u64, $WRAP: bool, $LIMIT: f64, $TRACK: bool) {
	x := src[int(id) * N:][:N]
	finite := true
	for c in 0 ..< N { finite &= is_finite(x[c]) }
	if !finite {
		bad := x[0]
		for c in 0 ..< N { if !is_finite(x[c]) { bad = x[c] } }
		log_nonfinite(log, cs, BIT, name, id, f64(bad))
		return
	}
	q: [N]T
	for c in 0 ..< N {
		k, clamped := quant_f32(x[c], MIN, INV_Q, STEPS, WRAP)
		if clamped { log_clamp(log, cs, BIT, name, id, f64(x[c])) }
		q[c] = T(k)
	}
	when LIMIT > 0 {
		v: [N]f64
		sum: f64
		for c in 0 ..< N {
			v[c] = f64(dequant_f32(u32(q[c]), MIN, Q))
			sum += v[c] * v[c]
		}
		if sum > LIMIT * LIMIT {
			log_clamp(log, cs, BIT, name, id, math.sqrt(sum))
			s := LIMIT / math.sqrt(sum)
			for c in 0 ..< N { q[c] = T(norm_step(v[c] * s, MIN, INV_Q, STEPS)) }
		}
	}
	when TRACK {
		diff: T
		for c in 0 ..< N { diff |= dst[c * max_n + int(id)] ~ q[c] }
		masks[id] |= BIT if diff != 0 else 0
	}
	for c in 0 ..< N { dst[c * max_n + int(id)] = q[c] }
}

apply_f32 :: #force_inline proc "contextless" (dst: [^]f32, src: []$T, ids: []u32, max_n: int, $N: int, $MIN, $Q: f64) {
	i := 0
	for ; i + 4 <= len(ids); i += 4 {
		a, b, d, e := int(ids[i]), int(ids[i + 1]), int(ids[i + 2]), int(ids[i + 3])
		for c in 0 ..< N {
			o := c * max_n
			k := #simd[4]u32{u32(src[o + a]), u32(src[o + b]), u32(src[o + d]), u32(src[o + e])}
			x := cast(#simd[4]f64)k * (#simd[4]f64)(f64(Q)) + (#simd[4]f64)(f64(MIN))
			y := cast(#simd[4]f32)x
			dst[a * N + c] = simd.extract(y, 0)
			dst[b * N + c] = simd.extract(y, 1)
			dst[d * N + c] = simd.extract(y, 2)
			dst[e * N + c] = simd.extract(y, 3)
		}
	}
	for ; i < len(ids); i += 1 {
		id := ids[i]
		for c in 0 ..< N { dst[int(id) * N + c] = dequant_f32(u32(src[c * max_n + int(id)]), MIN, Q) }
	}
}

// The decode side of norm<=: refuses a vector longer than LIMIT (norm_max).
check_norm :: #force_inline proc "contextless" (blk: []$T, s_ids, c_ids: []u32, max_n: int, $N: int, $MIN, $Q: f64, $LIMIT: f64) -> bool {
	bound := norm_max(LIMIT)
	for list in ([2][]u32{s_ids, c_ids}) {
		for id in list {
			sum: f64
			for c in 0 ..< N {
				x := f64(dequant_f32(u32(blk[c * max_n + int(id)]), MIN, Q))
				sum += x * x
			}
			if sum > bound * bound { return false }
		}
	}
	return true
}

// A ranged integer field of source type S: v - MIN, clamped into STEPS.
cap_int :: #force_inline proc(src: [^]$S, dst: []$T, masks: []u64, ids: []u32, cs: ^Capture_Stats, log: transport.Log_Proc, name: string, $BIT: u64, $MIN: i64, $STEPS: u64) {
	if masks == nil { cap_int_ids(src, dst, masks, ids, cs, log, name, BIT, MIN, STEPS, false) } else { cap_int_ids(src, dst, masks, ids, cs, log, name, BIT, MIN, STEPS, true) }
}

@(private = "file")
cap_int_ids :: #force_inline proc(src: [^]$S, dst: []$T, masks: []u64, ids: []u32, cs: ^Capture_Stats, log: transport.Log_Proc, name: string, $BIT: u64, $MIN: i64, $STEPS: u64, $TRACK: bool) {
	for id in ids {
		when size_of(S) == 8 {
			// Compared in the source's own type: past the ends of an i64 the difference, or a u64 made
			// an i64, wraps to the other side and would come back as the far end of the range.
			v: i64
			if x := src[id]; x < S(MIN) || x > S(MIN + i64(STEPS - 1)) {
				log_clamp(log, cs, BIT, name, id, f64(x))
				v = 0 if x < S(MIN) else i64(STEPS - 1)
			} else {
				v = i64(x) - MIN
			}
		} else {
			v := i64(src[id]) - MIN
			if v < 0 || v > i64(STEPS - 1) {
				log_clamp(log, cs, BIT, name, id, f64(src[id]))
				v = clamp(v, 0, i64(STEPS - 1))
			}
		}
		when TRACK { masks[id] |= BIT if dst[id] != T(v) else 0 }
		dst[id] = T(v)
	}
}

apply_int :: #force_inline proc "contextless" (dst: [^]$S, src: []$T, ids: []u32, $MIN: i64) {
	for id in ids {
		dst[id] = S(i64(src[id]) + MIN)
	}
}

// A field sent as its bits: an untagged integer, bool, raw f32, or (with VALID narrower than the
// bits) a bit_set, whose bits past its card are clamped off and reported. An enum is a ranged
// integer of its index. A raw f32 that is NaN or an infinity keeps its last value, as a ranged one
// does.
cap_bits :: #force_inline proc(src: [^]$S, dst: []$T, masks: []u64, ids: []u32, cs: ^Capture_Stats, log: transport.Log_Proc, name: string, $BIT: u64, $U: typeid, $VALID: u64) {
	if masks == nil { cap_bits_ids(src, dst, masks, ids, cs, log, name, BIT, U, VALID, false) } else { cap_bits_ids(src, dst, masks, ids, cs, log, name, BIT, U, VALID, true) }
}

@(private = "file")
cap_bits_ids :: #force_inline proc(src: [^]$S, dst: []$T, masks: []u64, ids: []u32, cs: ^Capture_Stats, log: transport.Log_Proc, name: string, $BIT: u64, $U: typeid, $VALID: u64, $TRACK: bool) {
	#assert(size_of(S) == size_of(U))
	for id in ids {
		when S == f32 {
			if !is_finite(src[id]) {
				log_nonfinite(log, cs, BIT, name, id, f64(src[id]))
				continue
			}
		}
		v := u64(transmute(U)src[id])
		if v & ~VALID != 0 {
			log_clamp(log, cs, BIT, name, id, f64(v))
			v &= VALID
		}
		when TRACK { masks[id] |= BIT if dst[id] != T(v) else 0 }
		dst[id] = T(v)
	}
}

apply_bits :: #force_inline proc "contextless" (dst: [^]$S, src: []$T, ids: []u32, $U: typeid) {
	for id in ids {
		dst[id] = transmute(S)U(src[id])
	}
}

// The decode side of a raw f32 in an input: refuses NaN and the infinities, which a game's own range
// checks can let through.
check_finite :: #force_inline proc "contextless" (blk: []$T, s_ids, c_ids: []u32) -> bool {
	#assert(size_of(T) == size_of(f32))
	for list in ([2][]u32{s_ids, c_ids}) {
		for id in list {
			if !is_finite(transmute(f32)blk[int(id)]) { return false }
		}
	}
	return true
}

// A unit quaternion in smallest-three: lane 0 the left-out index, lanes 1 to 3 the components, BITS
// each. Off unit length by more than 1e-3 squared is normalized and reported as clamped; zero or
// non-finite keeps the previous value.
cap_quat :: #force_inline proc(src: [^][4]f32, dst: []$T, masks: []u64, ids: []u32, max_n: int, cs: ^Capture_Stats, log: transport.Log_Proc, name: string, $BIT: u64, $BITS: uint) {
	if masks == nil { cap_quat_ids(src, dst, masks, ids, max_n, cs, log, name, BIT, BITS, false) } else { cap_quat_ids(src, dst, masks, ids, max_n, cs, log, name, BIT, BITS, true) }
}

@(private = "file")
cap_quat_ids :: #force_inline proc(src: [^][4]f32, dst: []$T, masks: []u64, ids: []u32, max_n: int, cs: ^Capture_Stats, log: transport.Log_Proc, name: string, $BIT: u64, $BITS: uint, $TRACK: bool) {
	for id in ids {
		q := src[id]
		n2 := q.x * q.x + q.y * q.y + q.z * q.z + q.w * q.w
		if !is_finite(n2) || n2 < 1e-12 {
			log_nonfinite(log, cs, BIT, name, id, f64(n2))
			continue
		}
		if abs(n2 - 1) > 1e-3 {
			log_clamp(log, cs, BIT, name, id, f64(math.sqrt(n2)))
			q /= math.sqrt(n2)
		}
		index, c := bits.quat_pack(q, BITS)
		when TRACK {
			diff := dst[int(id)] ~ T(index)
			for j in 0 ..< 3 { diff |= dst[(j + 1) * max_n + int(id)] ~ T(c[j]) }
			masks[id] |= BIT if diff != 0 else 0
		}
		dst[int(id)] = T(index)
		for j in 0 ..< 3 { dst[(j + 1) * max_n + int(id)] = T(c[j]) }
	}
}

apply_quat :: #force_inline proc "contextless" (dst: [^][4]f32, src: []$T, ids: []u32, max_n: int, $BITS: uint) {
	for id in ids {
		q, _ := bits.quat_unpack(u32(src[int(id)]), {u32(src[max_n + int(id)]), u32(src[2 * max_n + int(id)]), u32(src[3 * max_n + int(id)])}, BITS)
		dst[id] = q
	}
}

check_quat :: #force_inline proc "contextless" (blk: []$T, s_ids, c_ids: []u32, max_n: int, $BITS: uint) -> bool {
	for list in ([2][]u32{s_ids, c_ids}) {
		for id in list {
			_, ok := bits.quat_unpack(u32(blk[int(id)]), {u32(blk[max_n + int(id)]), u32(blk[2 * max_n + int(id)]), u32(blk[3 * max_n + int(id)])}, BITS)
			if !ok { return false }
		}
	}
	return true
}

abs_enc :: #force_inline proc "contextless" (v: u32, $STEPS: u64, $OFF: u32) -> u32 {
	when STEPS & (STEPS - 1) == 0 {
		return v ~ OFF
	} else {
		e := u64(v) + u64(OFF)
		return u32(e - STEPS if e >= STEPS else e)
	}
}

abs_dec :: #force_inline proc "contextless" (e: u32, $STEPS: u64, $OFF: u32) -> (v: u32, ok: bool) {
	when STEPS & (STEPS - 1) == 0 {
		return e ~ OFF, true
	} else {
		if u64(e) >= STEPS { return 0, false }
		return e - OFF if e >= OFF else u32(u64(e) + STEPS - u64(OFF)), true
	}
}

// Whether a generated diff takes its ids through 64-slot chunks: the ids ascend and fill at
// least half the slots they span, so a wide pass over each chunk that holds one, then a pick of
// its ids, beats a gather of every field per id.
diff_sweeps :: proc "contextless" (ids: []u32) -> bool {
	n := len(ids)
	if n < DIFF_SWEEP_MIN || int(ids[n - 1]) - int(ids[0]) + 1 > 2 * n { return false }
	up := true
	#no_bounds_check for j in 1 ..< n { up &= ids[j] > ids[j - 1] }
	return up
}

@(private)
DIFF_SWEEP_MIN :: 32 // below this many ids the gather is as cheap

// bits.zigzag of the coded difference of a Delta or Wrap lane. Past 2^31 steps a Delta difference
// does not fit an i32, and the value does not come back.
// tools/proofs proves what this proc, lane_unzz, lane_pred and the sweeps rest on: a change to one of
// them changes the model there too, and tools/proofs.sh checks both.
lane_zz :: #force_inline proc "contextless" (cur, base: u32, $STEPS: u64, $CODE: Lane_Code) -> u32 {
	when CODE == .Delta { #assert(STEPS <= 1 << 31) }
	d := i64(cur) - i64(base)
	when CODE == .Wrap {
		if d > i64(STEPS - 1) / 2 { d -= i64(STEPS) }
		if d < -i64(STEPS / 2) { d += i64(STEPS) }
	}
	return bits.zigzag(i32(d))
}

// The value z codes against base. z is under STEPS, as every k-bit value of a lane is, so a Wrap
// value is at most one turn out.
lane_unzz :: #force_inline proc "contextless" (base, z: u32, $STEPS: u64, $CODE: Lane_Code) -> (v: u32, ok: bool) {
	when CODE == .Delta { #assert(STEPS <= 1 << 31) }
	t := i64(base) + i64(bits.unzigzag(z))
	when CODE == .Wrap {
		t += i64(STEPS) if t < 0 else 0
		t -= i64(STEPS) if t >= i64(STEPS) else 0
	} else {
		if t < 0 || t >= i64(STEPS) { return 0, false }
	}
	return u32(t), true
}

// How far past its baseline a packet lies, in steps from the tick before the baseline to it: 16.16,
// 0 for no gap.
@(private)
lane_ratio :: #force_inline proc "contextless" (offset, gap: u32) -> i64 {
	return i64((offset << 16 + gap / 2) / gap) if gap != 0 else 0
}

// Where a Delta or Wrap lane goes if it keeps its pace: base plus ratio (16.16) times its step
// from prev to base, rounded, clamped to [0, STEPS) for Delta and mod STEPS for Wrap. Both ends
// compute it from the same two values in integers, so it is the same on every machine. The step
// is under 2^32 and ratio at most 63 << 16, so nothing overflows.
lane_pred :: #force_inline proc "contextless" (base, prev: u32, ratio: i64, $STEPS: u64, $CODE: Lane_Code) -> u32 {
	d := i64(base) - i64(prev)
	when CODE == .Wrap {
		if d > i64(STEPS - 1) / 2 { d -= i64(STEPS) }
		if d < -i64(STEPS / 2) { d += i64(STEPS) }
	}
	p := i64(base) + (d * ratio + 0x8000) >> 16
	when CODE == .Wrap {
		if p >= 0 && p < i64(STEPS) { return u32(p) } // most are: no division
		when STEPS & (STEPS - 1) == 0 { return u32(p & i64(STEPS - 1)) } else when STEPS <= SWEEP_STEPS { return u32(i32(p) %% i32(STEPS)) } else { return u32(p %% i64(STEPS)) }
	} else {
		return u32(clamp(p, 0, i64(STEPS) - 1))
	}
}

// lane_pred of id's value base, its earlier one in prev at the slot rows names (Lanes).
@(private)
lane_moved :: #force_inline proc "contextless" (base: u32, prev: []$T, rows: []i32, id: u32, ratio: i64, $STEPS: u64, $CODE: Lane_Code) -> u32 {
	r := i32(id) if rows == nil else rows[id]
	if r < 0 { return base }
	return lane_pred(base, u32(prev[r]), ratio, STEPS, CODE)
}

// A lane with at least one changed slot in this many is computed for every slot at once, in 32-bit
// steps the compiler makes vectors of; the values of the other slots are not used.
@(private)
SWEEP_SHARE :: 4
// The most steps whose pace over 63 ticks fits an i32.
@(private)
SWEEP_STEPS :: u64(1) << 25

@(private)
lane_sweeps :: #force_inline proc "contextless" (count, max_n: int, $STEPS: u64) -> bool {
	return STEPS <= SWEEP_STEPS && count >= DIFF_SWEEP_MIN && count * SWEEP_SHARE >= max_n && max_n <= ZZB
}

// Whether lane_sweep_pred gives lane_pred's values: a whole number of paces, and each row at its slot.
@(private)
lane_sweeps_pred :: #force_inline proc "contextless" (rows: []i32, ratio: i64) -> bool {
	return rows == nil && ratio & 0xffff == 0
}

// The difference d of two values of a Delta or Wrap lane, the short way round for Wrap.
@(private)
lane_near :: #force_inline proc "contextless" (d: i32, $STEPS: u64, $CODE: Lane_Code) -> i32 {
	d := d
	when CODE == .Wrap {
		d = d - i32(STEPS) if d > i32(STEPS - 1) / 2 else d
		d = d + i32(STEPS) if d < -i32(STEPS / 2) else d
	}
	return d
}

// lane_zz of every slot into z.
@(private)
lane_sweep_zz :: #force_no_inline proc "contextless" (z: [^]u32, cur, base: []$T, $STEPS: u64, $CODE: Lane_Code) {
	cur := raw_data(cur)
	for b, i in base {
		z[i] = bits.zigzag(lane_near(i32(cur[i]) - i32(b), STEPS, CODE))
	}
}

// lane_pred of every slot into dst, for pace whole steps of the ratio.
@(private)
lane_sweep_pred :: #force_no_inline proc "contextless" (dst: [^]$T, base, prev: []T, pace: i32, $STEPS: u64, $CODE: Lane_Code) {
	prev := raw_data(prev)
	for v, i in base {
		b := i32(v)
		p := b + lane_near(b - i32(prev[i]), STEPS, CODE) * pace
		when CODE == .Delta {
			p = clamp(p, 0, i32(STEPS) - 1)
		} else when STEPS & (STEPS - 1) == 0 {
			p &= i32(STEPS) - 1
		} else {
			p %%= i32(STEPS)
		}
		dst[i] = T(p)
	}
}

// Moves blk's values at ids on in place (lane_moved). Not inlined: lane_get has no register to spare.
@(private)
lane_move :: #force_no_inline proc "contextless" (blk, prev: []$T, rows: []i32, ids: []u32, ratio: i64, $STEPS: u64, $CODE: Lane_Code) {
	blk, prev, rows := raw_data(blk), raw_data(prev), raw_data(rows)
	if rows == nil {
		for id in ids { blk[id] = T(lane_pred(u32(blk[id]), u32(prev[id]), ratio, STEPS, CODE)) }
		return
	}
	for id in ids {
		if row := rows[id]; row >= 0 { blk[id] = T(lane_pred(u32(blk[id]), u32(prev[row]), ratio, STEPS, CODE)) }
	}
}

// The encoder first copies the changed values of a lane with few of them out of their slots, up to
// a run of this many at a time, so the sweeps can work on them as on whole lanes. The decoder reads
// them one at a time anyway, and gains nothing from it.
@(private)
RUN :: 256

// blk's values at ids into dst, in the order of ids.
@(private)
lane_pack :: #force_inline proc "contextless" (dst: ^[RUN]$T, blk: []T, ids: []u32) {
	blk := raw_data(blk)
	for id, i in ids { dst[i] = blk[id] }
}

// lane_moved of base[i], the value of ids[i], into dst[i], for up to RUN ids.
@(private)
lane_run_pred :: #force_no_inline proc "contextless" (dst, base: ^[RUN]$T, prev: []T, rows: []i32, ids: []u32, ratio: i64, $STEPS: u64, $CODE: Lane_Code) {
	before: [RUN]T = ---
	if rows == nil {
		lane_pack(&before, prev, ids)
	} else {
		rows, prev := raw_data(rows), raw_data(prev)
		for id, i in ids {
			row := rows[id]
			before[i] = prev[row] if row >= 0 else base[i] // no step from base: stays there
		}
	}
	n := len(ids)
	when STEPS <= SWEEP_STEPS {
		if ratio & 0xffff == 0 {
			lane_sweep_pred(raw_data(dst), base[:n], before[:n], i32(ratio >> 16), STEPS, CODE)
			return
		}
	}
	for i in 0 ..< n { dst[i] = T(lane_pred(u32(base[i]), u32(before[i]), ratio, STEPS, CODE)) }
}

// lane_zz of a run of n values cur against base into z; returns them or-ed.
@(private)
lane_run_zz :: #force_no_inline proc "contextless" (z: [^]u32, cur, base: ^[RUN]$T, n: int, $STEPS: u64, $CODE: Lane_Code) -> (any: u32) {
	when STEPS <= SWEEP_STEPS {
		for i in 0 ..< n {
			d := bits.zigzag(lane_near(i32(cur[i]) - i32(base[i]), STEPS, CODE))
			z[i] = d
			any |= d
		}
	} else {
		for i in 0 ..< n {
			d := lane_zz(u32(cur[i]), u32(base[i]), STEPS, CODE)
			z[i] = d
			any |= d
		}
	}
	return
}

// The zigzag differences of a lane of up to RUN changed values into z, against the baseline, or the
// extrapolated one where that leaves shorter ones (pred); any is the differences or-ed.
@(private)
lane_run :: #force_inline proc "contextless" (z: [^]u32, cur, base, prev: []$T, rows: []i32, c_ids: []u32, ratio: i64, $STEPS: u64, $CODE: Lane_Code) -> (any: u32, pred: bool) {
	n := len(c_ids)
	c, b, m: [RUN]T = ---, ---, ---
	lane_pack(&c, cur, c_ids)
	lane_pack(&b, base, c_ids)
	any = lane_run_zz(z, &c, &b, n, STEPS, CODE)
	if any == 0 || ratio == 0 { return }
	zp: [RUN]u32 = ---
	lane_run_pred(&m, &b, prev, rows, c_ids, ratio, STEPS, CODE)
	any_pred := lane_run_zz(&zp[0], &c, &m, n, STEPS, CODE)
	if any_pred != 0 {
		step := max(1, n / PRED_SAMPLE)
		base_len, pred_len := 0, 0
		for i in 0 ..< min(n, PRED_SAMPLE) {
			base_len += int(bits.length(z[i * step]))
			pred_len += int(bits.length(zp[i * step]))
		}
		if pred_len >= base_len { return }
	}
	copy(z[:n], zp[:n])
	return any_pred, true
}

// The ids of a lane lane_put measures to choose between the baseline and the extrapolated one.
@(private)
PRED_SAMPLE :: 16

// Whether the extrapolated baseline leaves the shorter differences, by the summed bit lengths of
// up to PRED_SAMPLE ids spread over c_ids. The decoder reads the choice, so it need not be exact.
@(private)
lane_picks_pred :: #force_inline proc "contextless" (cur, base, prev: []$T, rows: []i32, c_ids: []u32, ratio: i64, $STEPS: u64, $CODE: Lane_Code) -> bool {
	step := max(1, len(c_ids) / PRED_SAMPLE)
	n := min(len(c_ids), PRED_SAMPLE)
	base_len, pred_len := 0, 0
	for i in 0 ..< n {
		id := c_ids[i * step]
		base_len += int(bits.length(lane_zz(u32(cur[id]), u32(base[id]), STEPS, CODE)))
	}
	if base_len == 0 { return false } // a lane at rest: nothing is shorter
	for i in 0 ..< n {
		id := c_ids[i * step]
		pred_len += int(bits.length(lane_zz(u32(cur[id]), lane_moved(u32(base[id]), prev, rows, id, ratio, STEPS, CODE), STEPS, CODE)))
	}
	return pred_len < base_len
}

// lane_zz of id against the lane's chosen baseline.
@(private)
lane_diff :: #force_inline proc "contextless" (cur, base, prev: []$T, rows: []i32, id: u32, ratio: i64, pred: bool, $STEPS: u64, $CODE: Lane_Code) -> u32 {
	b := u32(base[id])
	if pred { b = lane_moved(b, prev, rows, id, ratio, STEPS, CODE) }
	return lane_zz(u32(cur[id]), b, STEPS, CODE)
}

// A Raw lane's changed values in a packet form one block, its form picked by size (ties go to
// the absolute form):
// - 2 steps (a bool or a one-flag bit_set, always a field of its own): 1 bit, then
//   1: every value is the baseline's other one, no value bits, or
//   0: every value absolute. A mask bit does not prove the value flipped: the bits still in
//   flight join the mask, and a value can flip back while in flight.
// - 2^b steps (b >= 2: a bit_set, an untagged integer, raw f32 bits, a quaternion's index): 1 bit,
//   then 1: per value the bits where it differs from the baseline, ascending, each as 1 bit 1 and
//   its index in length(b - 1) bits, then 1 bit 0; or 0: every value absolute.
// - other step counts: every value absolute, no form bit.
@(private)
raw_put :: #force_inline proc "contextless" (w: ^bits.Writer, cur, base: []$T, c_ids: []u32, $BITS: uint, $STEPS: u64, $OFF: u32) {
	when STEPS == 2 {
		count, flips := len(c_ids), 0
		if count == 0 { return }
		for id in c_ids { flips += int(cur[id] != base[id]) }
		when WIRE_BIT_TRACE { bit_trace.lane_head += 1 }
		if flips == count {
			bits.put(w, 1, 1)
			return
		}
		bits.put(w, 0, 1)
	} else when STEPS == u64(1) << BITS {
		lb := uint(bits.length(u32(BITS - 1)))
		count, cost := len(c_ids), 0
		if count == 0 { return }
		for id in c_ids { cost += 1 + int(intrinsics.count_ones(u32(cur[id]) ~ u32(base[id]))) * int(lb + 1) }
		when WIRE_BIT_TRACE { bit_trace.lane_head += 1 }
		if cost < count * int(BITS) {
			bits.put(w, 1, 1)
			for id in c_ids {
				for x := u32(cur[id]) ~ u32(base[id]); x != 0; x &= x - 1 {
					bits.put(w, u32(intrinsics.count_trailing_zeros(x)) << 1 | 1, lb + 1)
				}
				bits.put(w, 0, 1)
			}
			return
		}
		bits.put(w, 0, 1)
	}
	for id in c_ids {
		bits.put(w, abs_enc(u32(cur[id]), STEPS, OFF), BITS)
	}
}

// Reads raw_put's block in place over the baseline in blk. False on a value out of range or a
// flipped-bit index past the width or not ascending.
@(private)
raw_get :: #force_inline proc "contextless" (r: ^bits.Reader, blk: []$T, c_ids: []u32, $BITS: uint, $STEPS: u64, $OFF: u32) -> bool {
	when STEPS == 2 || STEPS == u64(1) << BITS {
		if len(c_ids) == 0 { return true }
		if bits.get(r, 1) == 1 {
			when STEPS == 2 {
				for id in c_ids {
					blk[id] = T(1 - u32(blk[id]))
				}
			} else {
				lb := uint(bits.length(u32(BITS - 1)))
				for id in c_ids {
					x := u32(blk[id])
					at := 0 // the lowest index the next flipped bit may have
					for bits.get(r, 1) == 1 {
						i := int(bits.get(r, lb))
						if i < at || i >= int(BITS) { return false } // also ends the walk: at most BITS steps
						x ~= u32(1) << uint(i)
						at = i + 1
					}
					blk[id] = T(x)
				}
			}
			return true
		}
	}
	ok := true
	for id in c_ids {
		v, good := abs_dec(bits.get(r, BITS), STEPS, OFF)
		ok &= good
		blk[id] = T(v)
	}
	return ok
}

// A lane of at most ZZB changed values keeps their zigzag differences on the stack between the
// histogram walk and the writes (16 KiB); a longer one computes them again.
@(private)
ZZB :: 4096

// Writes one lane: the values of s_ids absolute, then those of c_ids in the lane's code. With a
// ratio, c_ids may be coded against the extrapolated baseline (lane_pred).
lane_put :: #force_inline proc "contextless" (out: ^bits.Writer, cur, base: []$T, s_ids, c_ids: []u32, $BITS: uint, $STEPS: u64, $OFF, $XOR: u32, $CODE: Lane_Code, prev: []T = nil, rows: []i32 = nil, ratio: i64 = 0) {
	// A local copy, so the writer's fields stay in registers: a store into its buffer could alias
	// them through the pointer.
	lw := out^
	w := &lw
	defer out^ = lw
	for id in s_ids {
		bits.put(w, abs_enc(u32(cur[id]), STEPS, OFF), BITS)
	}
	when CODE == .Raw {
		raw_put(w, cur, base, c_ids, BITS, STEPS, OFF)
	} else {
		count := len(c_ids)
		if count == 0 { return }
		hist: [33]u32
		zb: [ZZB]u32 = ---
		buffered := count <= ZZB
		any: u32 // the buffered differences, or-ed
		pred: bool
		sweeps := lane_sweeps(count, len(cur), STEPS)
		if count <= RUN && !sweeps {
			any, pred = lane_run(&zb[0], cur, base, prev, rows, c_ids, ratio, STEPS, CODE)
		} else {
			pred = ratio != 0 && lane_picks_pred(cur, base, prev, rows, c_ids, ratio, STEPS, CODE)
			if sweeps && (!pred || lane_sweeps_pred(rows, ratio)) {
				when STEPS <= SWEEP_STEPS {
					all: [ZZB]u32 = ---
					moved: [ZZB]T = ---
					from := base
					if pred {
						lane_sweep_pred(&moved[0], base, prev, i32(ratio >> 16), STEPS, CODE)
						from = moved[:len(base)]
					}
					lane_sweep_zz(&all[0], cur, from, STEPS, CODE)
					for id, i in c_ids { z := all[id]; zb[i] = z; any |= z }
				}
			} else if buffered {
				for at := 0; at < count; at += RUN {
					ids := c_ids[at:min(at + RUN, count)]
					c, b, moved: [RUN]T = ---, ---, ---
					lane_pack(&c, cur, ids)
					lane_pack(&b, base, ids)
					from := &b
					if pred {
						lane_run_pred(&moved, &b, prev, rows, ids, ratio, STEPS, CODE)
						from = &moved
					}
					any |= lane_run_zz(&zb[at], &c, from, len(ids), STEPS, CODE)
				}
			} else {
				for id in c_ids { hist[bits.length(lane_diff(cur, base, prev, rows, id, ratio, pred, STEPS, CODE))] += 1 }
			}
		}
		if buffered && any == 0 && count * int(BITS) > 6 {
			// Every value is its baseline, as in most lanes of most packets: what width_pick picks,
			// plain at 0 bits, without the histogram.
			when WIRE_BIT_TRACE {
				bit_trace.lane_head += 7 if ratio == 0 else 8
				bit_trace.lane_vals += count
			}
			if ratio == 0 { bits.put(w, 1 << 1, 7) } else { bits.put(w, 1 << 2 | u32(pred) << 1, 8) }
			return
		}
		if buffered { for z in zb[:count] { hist[bits.length(z)] += 1 } }
		k, m := bits.width_pick(&hist, BITS, count)
		plain := m == 0
		when WIRE_BIT_TRACE {
			bit_trace.lane_head += 1 if k < 0 else (7 if ratio == 0 else 8) + (0 if plain else 5)
			bit_trace.lane_vals += count
		}
		if k < 0 {
			bits.put(w, 1, 1)
			for id in c_ids {
				bits.put(w, abs_enc(u32(cur[id]), STEPS, OFF), BITS)
			}
			return
		}
		if ratio == 0 {
			bits.put(w, u32(k) << 2 | u32(plain) << 1, 7)
		} else {
			bits.put(w, u32(k) << 3 | u32(plain) << 2 | u32(pred) << 1, 8)
		}
		km := u32(u64(1) << uint(k) - 1)
		if plain {
			if k == 0 { return } // every value is its baseline
			if buffered {
				per := 64 / k // to a word
				for at := 0; at < count; at += per {
					part := zb[at:min(at + per, count)]
					word: u64
					for z, i in part { word |= u64(z ~ (XOR & km)) << uint(i * k) }
					bits.put_wide(w, word, uint(len(part)) * uint(k))
				}
				return
			}
			for id in c_ids {
				bits.put(w, lane_diff(cur, base, prev, rows, id, ratio, pred, STEPS, CODE) ~ (XOR & km), uint(k))
			}
			return
		}
		bits.put(w, u32(m - 1), 5)
		mm := u32(u64(1) << uint(m) - 1)
		for at := 0; at < count; at += FLAGS {
			part := c_ids[at:min(at + FLAGS, count)]
			zs: [FLAGS]u32 = ---
			vals := zs[:len(part)]
			if buffered {
				vals = zb[at:][:len(part)]
			} else {
				for id, i in part { zs[i] = lane_diff(cur, base, prev, rows, id, ratio, pred, STEPS, CODE) }
			}
			long: u64
			for z, i in vals { long |= u64(z > km) << uint(i) }
			bits.put_wide(w, long, uint(len(part)))
			fast := bits.room(w, len(part) * m)
			for z, i in vals {
				is_long := long >> uint(i) & 1 != 0
				v := z ~ (XOR & (mm if is_long else km))
				if m == int(BITS) && is_long { v = abs_enc(u32(cur[part[i]]), STEPS, OFF) }
				if fast { bits.put_fast(w, v, uint(m if is_long else k)) } else { bits.put(w, v, uint(m if is_long else k)) }
			}
		}
	}
}

// The values of one run of a two-width block, whose flags go before them in one word.
@(private)
FLAGS :: 64

// Reads one lane in place: blk holds zero for s_ids and the baseline for c_ids. False on a value
// out of range; the caller checks the reader for truncation. Each list's widest read count bounds
// its bits, so one fits check per list picks a loop without per-read end checks; near the end of
// the packet the checked loop runs, and sets bad as before. prev and ratio are lane_put's.
lane_get :: #force_inline proc "contextless" (rp: ^bits.Reader, blk: []$T, s_ids, c_ids: []u32, $BITS: uint, $STEPS: u64, $OFF, $XOR: u32, $CODE: Lane_Code, prev: []T = nil, rows: []i32 = nil, ratio: i64 = 0) -> bool {
	// A local copy: blk's stores may alias *rp as far as the compiler knows, so reading through rp
	// would store pos and reload buf every value. The deferred copy-back covers every return.
	rr := rp^
	r := &rr
	defer rp^ = rr
	ok := true
	if bits.fits(r, len(s_ids) * int(BITS)) {
		ok = lane_abs(r, blk, s_ids, BITS, STEPS, OFF, true)
	} else {
		ok = lane_abs(r, blk, s_ids, BITS, STEPS, OFF, false)
	}
	when CODE == .Raw {
		ok &= raw_get(r, blk, c_ids, BITS, STEPS, OFF)
	} else {
		if len(c_ids) == 0 { return ok }
		if bits.get(r, 1) == 1 {
			if bits.fits(r, len(c_ids) * int(BITS)) {
				return ok & lane_abs(r, blk, c_ids, BITS, STEPS, OFF, true)
			}
			return ok & lane_abs(r, blk, c_ids, BITS, STEPS, OFF, false)
		}
		pred := ratio != 0 && bits.get(r, 1) == 1
		when ODIN_TEST { pred_forms[.Pred if pred else .Base] += 1 }
		plain := bits.get(r, 1) == 1
		k := uint(bits.get(r, 5))
		if k >= BITS { return false }
		m := k // the most bits a value takes, past its flag
		if !plain {
			m = uint(bits.get(r, 5)) + 1
			if m <= k || m > BITS { return false }
		}
		from := blk // the coded baseline of each id, at its slot
		each := pred // from is still the plain one: the loop moves each id's value on as it reads it
		when STEPS <= SWEEP_STEPS { // no scope of its own: moved lives as long as from
			moved: [ZZB]T = ---
			if pred && lane_sweeps(len(c_ids), len(blk), STEPS) && lane_sweeps_pred(rows, ratio) {
				lane_sweep_pred(&moved[0], blk, prev, i32(ratio >> 16), STEPS, CODE)
				from, each = moved[:len(blk)], false
			}
		}
		if plain && k == 0 { // every value is its baseline
			if each {
				lane_move(blk, prev, rows, c_ids, ratio, STEPS, CODE)
			} else if pred {
				for id in c_ids { blk[id] = from[id] }
			}
			return ok
		}
		if bits.fits(r, len(c_ids) * int(k if plain else 1 + m)) {
			if each { return ok & lane_vals(r, blk, from, c_ids, plain, k, m, BITS, STEPS, OFF, XOR, CODE, prev, rows, ratio, true, true) }
			return ok & lane_vals(r, blk, from, c_ids, plain, k, m, BITS, STEPS, OFF, XOR, CODE, prev, rows, ratio, false, true)
		}
		if each {
			lane_move(blk, prev, rows, c_ids, ratio, STEPS, CODE)
		}
		return ok & lane_vals(r, blk, from, c_ids, plain, k, m, BITS, STEPS, OFF, XOR, CODE, prev, rows, ratio, false, false)
	}
	return ok
}

// lane_read is get, or get_fast in a loop a fits check has covered.
@(private)
lane_read :: #force_inline proc "contextless" (r: ^bits.Reader, n: uint, $FAST: bool) -> u32 {
	when FAST { return bits.get_fast(r, n) } else { return bits.get(r, n) }
}

// lane_abs reads BITS-wide absolute values into blk at ids.
@(private)
lane_abs :: #force_inline proc "contextless" (r: ^bits.Reader, blk: []$T, ids: []u32, $BITS: uint, $STEPS: u64, $OFF: u32, $FAST: bool) -> bool {
	ok := true
	for id in ids {
		v, good := abs_dec(lane_read(r, BITS, FAST), STEPS, OFF)
		ok &= good
		blk[id] = T(v)
	}
	return ok
}

// lane_vals reads the values of ids into blk: k-bit deltas against base, which may be blk, moved on
// first for PRED (lane_moved), all of them (plain) or those with a flag of 0; a flag of 1 is an
// m-bit delta, or a BITS-wide absolute value when m is BITS. The flags of every FLAGS values go
// before them.
@(private)
lane_vals :: #force_inline proc "contextless" (r: ^bits.Reader, blk, base: []$T, ids: []u32, plain: bool, k, m: uint, $BITS: uint, $STEPS: u64, $OFF, $XOR: u32, $CODE: Lane_Code, prev: []T, rows: []i32, ratio: i64, $PRED, $FAST: bool) -> bool {
	km := u32(u64(1) << k - 1)
	ok := true
	if plain {
		for id in ids {
			b := u32(base[id])
			when PRED { b = lane_moved(b, prev, rows, id, ratio, STEPS, CODE) }
			v, good := lane_unzz(b, lane_read(r, k, FAST) ~ (XOR & km), STEPS, CODE)
			ok &= good
			blk[id] = T(v)
		}
		return ok
	}
	mm := u32(u64(1) << m - 1)
	for at := 0; at < len(ids); at += FLAGS {
		part := ids[at:min(at + FLAGS, len(ids))]
		long := u64(lane_read(r, uint(min(len(part), 32)), FAST))
		if len(part) > 32 { long |= u64(lane_read(r, uint(len(part) - 32), FAST)) << 32 }
		if m < BITS { // both widths hold deltas: no branch on the width
			for id in part {
				b := u32(base[id])
				when PRED { b = lane_moved(b, prev, rows, id, ratio, STEPS, CODE) }
				is_long := long & 1 != 0
				long >>= 1
				v, good := lane_unzz(b, lane_read(r, m if is_long else k, FAST) ~ (XOR & (mm if is_long else km)), STEPS, CODE)
				ok &= good
				blk[id] = T(v)
			}
			continue
		}
		for id in part {
			v: u32
			good: bool
			if long & 1 == 0 {
				b := u32(base[id])
				when PRED { b = lane_moved(b, prev, rows, id, ratio, STEPS, CODE) }
				v, good = lane_unzz(b, lane_read(r, k, FAST) ~ (XOR & km), STEPS, CODE)
			} else {
				v, good = abs_dec(lane_read(r, BITS, FAST), STEPS, OFF)
			}
			long >>= 1
			ok &= good
			blk[id] = T(v)
		}
	}
	return ok
}
