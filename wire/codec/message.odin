package codec

// One-off messages: a purchase, a chat line, an RPC, sent once and reliably, never diffed. The
// generator (tools/codecgen --message) writes a put and a get proc per message struct; they call
// the helpers below with every constant baked in.
//
// A batch is the messages queued in one tick, packed back to back:
//
//	batch   = { 1, message }* 0, zero bits to the byte
//	message = id (MSG_ID_BITS), the struct's fields in the seed's order
//
// A field is its snapshot form when it is a scalar (a ranged float, int, enum, raw bits or a
// quaternion, each value offset by the seed); a string or []u8 is its length (the bits of max=)
// and its bytes; a slice its length and its entries; a fixed array its N entries; a union its tag
// (permuted by the seed) and the variant.
//
// Decode refuses the whole batch on any fault: a length past max=, a tag or id past the table, a
// value past its range, a raw f32 that is NaN or Inf, a string that is not UTF-8, the packet ending
// early, more than one byte of zero padding or a padding bit set, more messages than the caller's
// slice holds, or an empty batch.
// A batch rides a reliable channel, so loss and reordering never reach decode: a refused batch is a
// broken or hostile peer, never packet loss. Its slots of out are zeroed and the arena is given
// back.
//
// Encode never sends a value the decoder would refuse: an out-of-range number is clamped (logged
// once per field), and a message with a NaN or Inf, a string past max= or not UTF-8, a slice past
// max= or a nil the union does not allow is refused (logged once per field) and not queued.

import "base:intrinsics"
import "core:math"
import "core:mem"
import "core:unicode/utf8"
import "../bits"
import "../transport"

// The most bytes one batch takes on the wire; a batch is cut when the next message would pass it.
// One message larger than this goes alone, up to MSG_MAX_BYTES. The netsync layer checks that a
// batch fits one fragment and a lone message one reliable message.
MSG_BATCH_BYTES :: 1024
MSG_MAX_BYTES :: 65536
// A Msg_Out's batch buffer: one batch, then room for one message that starts near its end.
MSG_BUF_BYTES :: 2 * MSG_BATCH_BYTES + 16
// The most messages one decode call fills; a batch with more is refused as Length.
MSG_BATCH_MAX :: 256

// What a generated codec gives for its messages (count 0 when it has none).
Msg_Table :: struct {
	count:      int,
	id_bits:    int,
	put:        proc(o: ^Msg_Out, m: rawptr) -> bool,
	get:        proc(r: ^bits.Reader, out: rawptr, a: ^Msg_Arena) -> Fault,
	leaf_names: []string, // each field's name, for the logs
	names:      []string, // the message structs by their id on the wire; "" for an id none has
	stride:     int, // size_of the generated Msg union
	arena:      int, // the most arena bytes one decoded batch takes
}

// The bytes decoded strings and slices point into. Reset it once their messages are handled.
Msg_Arena :: struct {
	buf:  []u8,
	used: int,
}

// Per sender, shared by every Msg_Out it owns: which fields were already logged, and counts.
Msg_Log :: struct {
	logged:  [64]u64, // field bits, by leaf index mod 4096
	clamped: int,
	refused: int,
}

Msg_Send_Proc :: #type proc(user: rawptr, batch: []u8) -> bool

// The batch being built for one peer. A batch whose send is refused stays open, to be sent again.
Msg_Out :: struct {
	w:     bits.Writer,
	count: int,
	big:   []u8, // MSG_MAX_BYTES + 8: scratch for a message too large for a batch; may be shared
	cd:    ^Codec,
	lg:    ^Msg_Log,
	log:   transport.Log_Proc,
	send:  Msg_Send_Proc,
	user:  rawptr,
	staged: u64, // messages that did not surely fit and were encoded into big, then copied
	split:  u64, // messages that ran past the open batch: it was sent, the message moved down
}

// Per receiver.
Msg_Stats :: struct {
	batches:  u64,
	messages: u64,
	faults:   [Fault]u64,
}

// buf holds MSG_BUF_BYTES bytes, big MSG_MAX_BYTES + 8.
msg_out_init :: proc(o: ^Msg_Out, cd: ^Codec, buf, big: []u8, lg: ^Msg_Log, log: transport.Log_Proc, send: Msg_Send_Proc, user: rawptr) {
	assert(len(buf) >= MSG_BUF_BYTES && len(big) >= MSG_MAX_BYTES + 8)
	o^ = Msg_Out{w = bits.writer(buf[:MSG_BUF_BYTES]), big = big[:MSG_MAX_BYTES + 8], cd = cd, lg = lg, log = log, send = send, user = user}
}

msg_arena_reset :: #force_inline proc "contextless" (a: ^Msg_Arena) {
	a.used = 0
}

// Queues one message (a pointer to the generated Msg union). A batch that it would overflow is sent
// first. True: the message is in the open batch or sent. False: it was not taken, being refused
// itself (logged) or because a send was; the messages taken before it are kept.
msg_put :: proc(o: ^Msg_Out, m: rawptr) -> bool {
	// A batch holds at most MSG_BATCH_MAX messages: decode refuses more (Fault.Length).
	if o.count == MSG_BATCH_MAX && !msg_flush(o) { return false }
	return o.cd.msgs.put(o, m)
}

// The writer a generated put encodes one message into, its flag bit already written. BOUND is the
// most bits the message can take, the flag and id included. When a batch surely holds it alone it
// is a copy of the batch's writer: the buffer has room past the batch, and msg_end splits it off
// when it ran past. Otherwise, when it does not surely fit the open batch, the scratch buffer's
// (staged), and msg_end copies the bits it took into place. No message is encoded twice.
msg_begin :: #force_inline proc "contextless" (o: ^Msg_Out, $BOUND: int) -> (w: bits.Writer, staged: bool) {
	when BOUND + 1 <= MSG_BATCH_BYTES * 8 {
		w = o.w
	} else {
		if bits.written(&o.w) + BOUND + 1 <= MSG_BATCH_BYTES * 8 {
			w = o.w
		} else {
			w, staged = bits.writer(o.big), true
		}
	}
	bits.put(&w, 1, 1)
	return
}

// Ends a generated put: keeps the message unless ok is false (refused, counted).
msg_end :: #force_inline proc(o: ^Msg_Out, w: bits.Writer, staged, ok: bool) -> bool {
	if !ok {
		o.lg.refused += 1
		return false
	}
	// The cold paths take a copy: a struct passed by value goes by its address, and the caller's
	// writer, once its address escapes, stays in memory through the whole message.
	if staged {
		c := w
		return msg_stage(o, &c)
	}
	if w.at * 8 + int(w.n) + 1 > MSG_BATCH_BYTES * 8 {
		c := w
		return msg_split(o, &c)
	}
	o.w = w
	o.count += 1
	return true
}

// A message written onto the open batch that ran past it: the batch is sent without it, then the
// message's bits move to the front of the buffer as the new batch's first. When the send is refused
// the batch stays as it was, open, and the message is not taken: o.w still ends before it.
@(private = "file", cold)
msg_split :: proc(o: ^Msg_Out, w: ^bits.Writer) -> bool {
	start := bits.written(&o.w)
	n := bits.written(w) - start
	bits.finish(w)
	// A batch holds any message msg_begin writes in place, so the open one has a message.
	assert(o.count > 0 && n + 1 <= MSG_BATCH_BYTES * 8)
	buf := o.w.buf
	// The batch's 0 bit and padding go where the message starts; that byte is kept for the move.
	b := start / 8
	keep := buf[b]
	buf[b] &= u8((1 << uint(start % 8)) - 1)
	sent := o.send(o.user, buf[:b + 1])
	buf[b] = keep
	if !sent { return false }
	o.split += 1
	bits.move_down(buf, start, n)
	o.w = bits.writer_at(buf, n)
	o.count = 1
	return true
}

// A staged message: onto the open batch if it fits, else onto a new one, else alone, as its own
// batch straight from the scratch buffer. Not taken when a send is refused.
@(private = "file")
msg_stage :: proc(o: ^Msg_Out, w: ^bits.Writer) -> bool {
	o.staged += 1
	n := bits.written(w)
	_, fit := bits.finish(w)
	// Alone it is its own batch: the 0 bit that ends it falls in the zeroed rest of the last byte,
	// or a byte of its own.
	size := n / 8 + 1
	if !fit || size > MSG_MAX_BYTES {
		o.lg.refused += 1
		transport.logf(o.log, .Error, "wire: message refused: %d bytes, past MSG_MAX_BYTES", size)
		return false
	}
	if bits.written(&o.w) + n + 1 <= MSG_BATCH_BYTES * 8 {
		bits.append(&o.w, o.big, n)
		o.count += 1
		return true
	}
	if !msg_flush(o) { return false }
	if n + 1 <= MSG_BATCH_BYTES * 8 {
		bits.append(&o.w, o.big, n)
		o.count = 1
		return true
	}
	if n % 8 == 0 { o.big[n / 8] = 0 }
	return o.send(o.user, o.big[:size])
}

// Sends the open batch, if any. False when the send was refused: the batch stays open with all its
// messages, for the next flush.
msg_flush :: proc(o: ^Msg_Out) -> bool {
	if o.count == 0 { return true }
	w := o.w // o.w keeps the batch's bits; only the bytes past them are written here
	bits.put(&w, 0, 1)
	n, _ := bits.finish(&w)
	if !o.send(o.user, w.buf[:n]) { return false }
	o.w = bits.writer(w.buf)
	o.count = 0
	return true
}

// Decodes one batch into out (cap slots of c.msgs.stride bytes). On a fault nothing is kept: n is 0,
// the touched slots are zeroed, the arena is as it was, and the fault is counted in st.
msg_decode :: proc(c: ^Codec, data: []u8, out: rawptr, cap: int, a: ^Msg_Arena, st: ^Msg_Stats) -> (n: int, f: Fault) {
	mark := a.used
	r := bits.reader(data)
	limit := min(cap, MSG_BATCH_MAX)
	for {
		more := bits.get(&r, 1)
		if r.bad { f = .Truncated; break }
		if more == 0 { break }
		if n == limit { f = .Length; break }
		slot := rawptr(uintptr(out) + uintptr(n * c.msgs.stride))
		n += 1
		f = c.msgs.get(&r, slot, a)
		if f == .None && r.bad { f = .Truncated }
		if f != .None { break }
	}
	if f == .None && n == 0 { f = .Length }
	if f == .None {
		left := bits.left(&r)
		if left >= 8 || bits.get(&r, uint(left)) != 0 { f = .Trailing }
	}
	if f != .None {
		a.used = mark
		mem.zero(out, n * c.msgs.stride)
		st.faults[f] += 1
		return 0, f
	}
	st.batches += 1
	st.messages += u64(n)
	return n, .None
}

// ---- Helpers the generated procs call ----

@(private = "file")
log_leaf :: proc(o: ^Msg_Out, leaf: int) -> bool {
	bit := u64(1) << uint(leaf & 63)
	word := &o.lg.logged[(leaf >> 6) & 63]
	if word^ & bit != 0 { return false }
	word^ |= bit
	return true
}

@(private = "file")
leaf_name :: proc(o: ^Msg_Out, leaf: int) -> string {
	names := o.cd.msgs.leaf_names
	return names[leaf] if leaf >= 0 && leaf < len(names) else "(the message)"
}

@(private = "file")
msg_clamped :: proc(o: ^Msg_Out, leaf: int, v: f64) {
	o.lg.clamped += 1
	if log_leaf(o, leaf) {
		transport.logf(o.log, .Error, "wire: message field %s is %v, out of its range: sent clamped (logged once per field, counted in Msg_Log.clamped)", leaf_name(o, leaf), v)
	}
}

@(private = "file")
msg_refused :: proc(o: ^Msg_Out, leaf: int, why: string) -> bool {
	if log_leaf(o, leaf) {
		transport.logf(o.log, .Error, "wire: message refused: field %s %s (logged once per field, counted in Msg_Log.refused)", leaf_name(o, leaf), why)
	}
	return false
}

msg_refuse_nil :: proc(o: ^Msg_Out, leaf: int) -> bool {
	return msg_refused(o, leaf, "is nil, and its union takes no nil (tag it wire:\"nil\")")
}

// Refuses a message with a raw f32 that is NaN or an infinity.
msg_refuse_nan :: proc(o: ^Msg_Out, leaf: int) -> bool {
	return msg_refused(o, leaf, "is NaN or Inf")
}

// An absolute value k < STEPS on the wire: xor with OFF when STEPS is a power of two, else OFF added
// mod STEPS, so every k maps to a value < STEPS and back.
@(private = "file")
abs_enc :: #force_inline proc "contextless" (k: u32, $OFF: u32, $STEPS: u64) -> u32 {
	when STEPS & (STEPS - 1) == 0 {
		return k ~ OFF
	} else {
		// k and OFF are below STEPS, so one subtract is the mod.
		s := u64(k) + u64(OFF)
		return u32(s - STEPS if s >= STEPS else s)
	}
}

@(private = "file")
abs_dec :: #force_inline proc "contextless" (v: u32, $OFF: u32, $STEPS: u64) -> (k: u32, ok: bool) {
	when STEPS & (STEPS - 1) == 0 {
		return v ~ OFF, true
	} else {
		if u64(v) >= STEPS { return 0, false }
		return (v - OFF if v >= OFF else u32(u64(v) + STEPS - u64(OFF))), true
	}
}

mput_tag :: #force_inline proc "contextless" (w: ^bits.Writer, v: u32, $BITS: uint) {
	bits.put(w, v, BITS)
}

mget_tag :: #force_inline proc "contextless" (r: ^bits.Reader, $BITS: uint) -> u32 {
	return bits.get(r, BITS)
}

// N ranged f32 lanes at x. LIMIT > 0 is a norm<= bound on the vector.
mput_f32 :: #force_inline proc(w: ^bits.Writer, o: ^Msg_Out, x: [^]f32, $N: int, $MIN, $Q, $INV_Q: f64, $STEPS: u64, $BITS: uint, $OFF: u32, $WRAP: bool, $LIMIT: f64, leaf: int) -> bool {
	k: [N]u32
	for c in 0 ..< N {
		if !is_finite(x[c]) { return msg_refused(o, leaf, "is NaN or Inf") }
		clamped: bool
		k[c], clamped = quant_f32(x[c], MIN, INV_Q, STEPS, WRAP)
		if clamped { msg_clamped(o, leaf, f64(x[c])) }
	}
	when LIMIT > 0 {
		sum: f64
		for c in 0 ..< N {
			v := f64(dequant_f32(k[c], MIN, Q))
			sum += v * v
		}
		if sum > LIMIT * LIMIT {
			msg_clamped(o, leaf, math.sqrt(sum))
			s := LIMIT / math.sqrt(sum)
			for c in 0 ..< N {
				k[c] = norm_step(f64(dequant_f32(k[c], MIN, Q)) * s, MIN, INV_Q, STEPS)
			}
		}
	}
	for c in 0 ..< N { bits.put(w, abs_enc(k[c], OFF, STEPS), BITS) }
	return true
}

mget_f32 :: #force_inline proc "contextless" (r: ^bits.Reader, x: [^]f32, $N: int, $MIN, $Q: f64, $STEPS: u64, $BITS: uint, $OFF: u32, $LIMIT: f64) -> bool {
	for c in 0 ..< N {
		k, ok := abs_dec(bits.get(r, BITS), OFF, STEPS)
		if !ok { return false }
		x[c] = dequant_f32(k, MIN, Q)
	}
	when LIMIT > 0 {
		bound := norm_max(LIMIT)
		sum: f64
		for c in 0 ..< N { sum += f64(x[c]) * f64(x[c]) }
		if sum > bound * bound { return false }
	}
	return true
}

// A ranged integer or an enum's index: v - MIN, clamped into STEPS. V is i64, or u64 for a field of an
// unsigned 64 bit type, whose upper half an i64 would take for negative.
mput_int :: #force_inline proc(w: ^bits.Writer, o: ^Msg_Out, v: $V, $MIN: i64, $STEPS: u64, $BITS: uint, $OFF: u32, leaf: int) {
	d := i128(v) - i128(MIN)
	if d < 0 || d > i128(STEPS - 1) {
		msg_clamped(o, leaf, f64(v))
		d = clamp(d, 0, i128(STEPS - 1))
	}
	bits.put(w, abs_enc(u32(d), OFF, STEPS), BITS)
}

mget_int :: #force_inline proc "contextless" (r: ^bits.Reader, $MIN: i64, $STEPS: u64, $BITS: uint, $OFF: u32) -> (i64, bool) {
	k, ok := abs_dec(bits.get(r, BITS), OFF, STEPS)
	return i64(k) + MIN, ok
}

// Raw bits (a bool, an untagged integer, a bit_set, a raw f32): the bits in VALID, xor OFF.
mput_bits :: #force_inline proc "contextless" (w: ^bits.Writer, v: u32, $VALID: u64, $BITS: uint, $OFF: u32, leaf: int) {
	bits.put(w, (v & u32(VALID)) ~ OFF, BITS)
}

mget_bits :: #force_inline proc "contextless" (r: ^bits.Reader, $BITS: uint, $OFF: u32) -> u32 {
	return bits.get(r, BITS) ~ OFF
}

// The fixed-width put fast path, the mirror of the get's: every field of the struct is taken to its
// wire form with mq_f32, mq_int or mq_bits, the checks ORed, and the fields go out in words of 64
// bits at most through bits.put_wide. A field that would be refused or clamped falls through to the
// field-by-field put, which logs it.

// One ranged f32 lane in its wire form; bad when it is not finite or would be clamped.
mq_f32 :: #force_inline proc "contextless" (x: f32, $MIN, $INV_Q: f64, $STEPS: u64, $OFF: u32, $WRAP: bool) -> (k: u64, bad: bool) {
	when WRAP {
		q, _ := quant_f32(x, MIN, INV_Q, STEPS, WRAP)
		return u64(abs_enc(q, OFF, STEPS)), !is_finite(x)
	} else {
		// quant_f32 without its branches: a NaN or an infinity fails one of the two compares, and
		// the convert's result is then not used.
		t := (f64(x) - MIN) * INV_Q + 0.5
		bad = !(t >= 0) | !(t < f64(STEPS))
		return u64(abs_enc(u32(i64(t)), OFF, STEPS)), bad // wraps: not used when bad
	}
}

// A ranged integer in its wire form; bad when it would be clamped. A u64 of 2^63 or more is negative
// here, so it is always bad and mput_int clamps it.
mq_int :: #force_inline proc "contextless" (v: i64, $MIN: i64, $STEPS: u64, $OFF: u32) -> (k: u64, bad: bool) {
	d := i128(v) - i128(MIN)
	bad = d < 0 || d > i128(STEPS - 1)
	return u64(abs_enc(u32(d), OFF, STEPS)), bad // wraps: not used when bad
}

// Raw bits in their wire form.
mq_bits :: #force_inline proc "contextless" (v: u32, $VALID: u64, $OFF: u32) -> u64 {
	return u64((v & u32(VALID)) ~ OFF)
}

// The fixed-width struct fast path. When a struct is only ranged f32s, ints and raw bits, the
// generated get checks once that eight bytes stay readable past its last bit, reads windows of 57
// bits at most with mwin, and takes each field out with mfield's constant shifts. The range checks
// are ORed and branch once; on any failure the struct is read again field by field, which refuses
// exactly what it always did.

// The 57 or more bits from bit p on. The caller has checked that p >> 3 + 8 <= len(buf).
mwin :: #force_inline proc "contextless" (buf: []u8, p: int) -> u64 #no_bounds_check {
	return u64(intrinsics.unaligned_load((^u64le)(&buf[p >> 3]))) >> uint(p & 7)
}

// The field at SHIFT in a window, offset back like abs_dec; bad when it is past STEPS.
mfield :: #force_inline proc "contextless" (w: u64, $SHIFT, $BITS: uint, $OFF: u32, $STEPS: u64) -> (k: u32, bad: bool) {
	v := u32((w >> SHIFT) & ((u64(1) << BITS) - 1))
	when STEPS & (STEPS - 1) == 0 {
		return v ~ OFF, false
	} else {
		return (v - OFF if v >= OFF else u32(u64(v) + STEPS - u64(OFF))), u64(v) >= STEPS
	}
}

// A unit quaternion in smallest-three: the index (2 bits, xor IOFF), then three components of BITS
// each (xor OFF). Off unit length by more than 1e-3 squared is normalized (clamped); zero or
// non-finite is refused.
mput_quat :: #force_inline proc(w: ^bits.Writer, o: ^Msg_Out, x: [^]f32, $BITS: uint, $OFF: u32, $IOFF: u32, leaf: int) -> bool {
	q := [4]f32{x[0], x[1], x[2], x[3]}
	n2 := q.x * q.x + q.y * q.y + q.z * q.z + q.w * q.w
	if !is_finite(n2) || n2 < 1e-12 { return msg_refused(o, leaf, "is a zero, NaN or Inf quaternion") }
	if abs(n2 - 1) > 1e-3 {
		msg_clamped(o, leaf, f64(math.sqrt(n2)))
		q /= math.sqrt(n2)
	}
	index, c := bits.quat_pack(q, BITS)
	bits.put(w, index ~ IOFF, 2)
	for j in 0 ..< 3 { bits.put(w, c[j] ~ OFF, BITS) }
	return true
}

mget_quat :: #force_inline proc "contextless" (r: ^bits.Reader, x: [^]f32, $BITS: uint, $OFF: u32, $IOFF: u32) -> bool {
	index := bits.get(r, 2) ~ IOFF
	c: [3]u32
	for j in 0 ..< 3 { c[j] = bits.get(r, BITS) ~ OFF }
	q, ok := bits.quat_unpack(index, c, BITS)
	if !ok { return false }
	for j in 0 ..< 4 { x[j] = q[j] }
	return true
}

@(private = "file")
put_raw :: #force_inline proc "contextless" (w: ^bits.Writer, b: []u8) {
	i := 0
	for ; i + 4 <= len(b); i += 4 {
		bits.put(w, u32(intrinsics.unaligned_load((^u32le)(&b[i]))), 32)
	}
	for ; i < len(b); i += 1 { bits.put(w, u32(b[i]), 8) }
}

@(private = "file")
get_raw :: #force_inline proc "contextless" (r: ^bits.Reader, b: []u8) {
	i := 0
	for ; i + 4 <= len(b); i += 4 {
		intrinsics.unaligned_store((^u32le)(&b[i]), u32le(bits.get(r, 32)))
	}
	for ; i < len(b); i += 1 { b[i] = u8(bits.get(r, 8)) }
}

mput_str :: #force_inline proc(w: ^bits.Writer, o: ^Msg_Out, s: string, $MAX: int, $LBITS: uint, leaf: int) -> bool {
	if len(s) > MAX { return msg_refused(o, leaf, "is longer than its max=") }
	if !utf8.valid_string(s) { return msg_refused(o, leaf, "is not valid UTF-8") }
	bits.put(w, u32(len(s)), LBITS)
	put_raw(w, transmute([]u8)s)
	return true
}

mput_bytes :: #force_inline proc(w: ^bits.Writer, o: ^Msg_Out, s: []u8, $MAX: int, $LBITS: uint, leaf: int) -> bool {
	if len(s) > MAX { return msg_refused(o, leaf, "is longer than its max=") }
	bits.put(w, u32(len(s)), LBITS)
	put_raw(w, s)
	return true
}

// A slice's length; the generated code puts its entries.
mput_len :: #force_inline proc(w: ^bits.Writer, o: ^Msg_Out, n: int, $MAX: int, $LBITS: uint, leaf: int) -> bool {
	if n > MAX { return msg_refused(o, leaf, "has more entries than its max=") }
	bits.put(w, u32(n), LBITS)
	return true
}

// n zeroed entries of T from the arena, aligned for T.
msg_alloc :: proc "contextless" (a: ^Msg_Arena, s: ^[]$T, n: int) -> bool {
	if n == 0 { s^ = nil; return true }
	base := uintptr(raw_data(a.buf))
	at := uintptr(a.used)
	pad := (-(base + at)) & uintptr(align_of(T) - 1)
	need := uintptr(n) * uintptr(size_of(T))
	if at + pad + need > uintptr(len(a.buf)) { return false }
	p := rawptr(base + at + pad)
	intrinsics.mem_zero(p, int(need))
	a.used = int(at + pad + need)
	s^ = ([^]T)(p)[:n]
	return true
}

// A length of LBITS bits, checked against MAX and against what is left of the packet (each entry
// takes at least MIN_ELEM bits), then n entries from the arena.
mget_slice :: #force_inline proc (r: ^bits.Reader, a: ^Msg_Arena, s: ^[]$T, $MAX: int, $LBITS: uint, $MIN_ELEM: i64) -> Fault {
	n := int(bits.get(r, LBITS))
	if r.bad { return .Truncated }
	if n > MAX { return .Length }
	if i64(n) * MIN_ELEM > i64(bits.left(r)) { return .Truncated }
	if !msg_alloc(a, s, n) { return .Space }
	return .None
}

mget_bytes :: #force_inline proc (r: ^bits.Reader, a: ^Msg_Arena, s: ^[]u8, $MAX: int, $LBITS: uint) -> Fault {
	if f := mget_slice(r, a, s, MAX, LBITS, 8); f != .None { return f }
	get_raw(r, s^)
	return .None
}

mget_str :: #force_inline proc (r: ^bits.Reader, a: ^Msg_Arena, s: ^string, $MAX: int, $LBITS: uint) -> Fault {
	b: []u8
	if f := mget_slice(r, a, &b, MAX, LBITS, 8); f != .None { return f }
	get_raw(r, b)
	s^ = string(b)
	if !utf8.valid_string(s^) { return .Utf8 }
	return .None
}
