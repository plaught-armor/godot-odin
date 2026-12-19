package wire_bench

import "base:intrinsics"
import "core:fmt"
import "core:slice"
import "core:time"
import "../codec"

// The message bench: Bench_Purchase (2 fields) and Bench_World (50 Bench_Entity), each sent four
// ways, and timed encode and decode, ns a message, with the bytes a message.
//   generated: the codec's msg_put and msg_decode, in batches of codec.MSG_BATCH_BYTES, the
//     framing and id bits included.
//   hand-packed: a fixed little-endian layout, byte-aligned: a 1-byte id, then u16 item and u8
//     qty, or a u8 count and per entity 3 f32 pos, f32 hp, u8 team and u8 alive.
//   LEB128: a 1-byte id, then LEB128 per int (item, qty, team, the count), 4 raw bytes per float,
//     1 byte per bool.
//   LEB128 q: LEB128 with each float as its quantized step, checked and clamped as the codec does
//     (NaN or Inf refuses, out of range clamps, decode refuses a step or team past the range).
// The hand-packed and LEB128 streams are cut at the same batch size, decode into the same Msg_Msg
// slots, and take World's entities from a bump buffer as the codec does from its arena.

MSG_ROUNDS :: 200
MSG_PURCHASES :: 1000
MSG_WORLDS :: 100
MSG_WORLD_ENTS :: 50

Msg_Bench_Row :: struct {
	enc_ns, dec_ns, bytes: f64,
	staged: f64, // share of messages encoded into the scratch writer first (generated only)
	split:  f64, // share of messages that ran past the open batch and moved down (generated only)
}

// The batches one encode pass made: data back to back, and where each ends.
Msg_Stream :: struct {
	data: []u8,
	used: int,
	ends: [dynamic]int,
}

msg_stream_send :: proc(user: rawptr, b: []u8) -> bool {
	s := (^Msg_Stream)(user)
	if s.used + len(b) > len(s.data) { return false }
	intrinsics.mem_copy_non_overlapping(&s.data[s.used], raw_data(b), len(b))
	s.used += len(b)
	append(&s.ends, s.used)
	return true
}

msg_stream_reset :: proc(s: ^Msg_Stream) {
	s.used = 0
	clear(&s.ends)
}

// The checksum of a decoded message, so no decode is optimized away, and a cross check: every
// encoder must give the same sum (the codec's floats are quantized, so the sum skips them).
msg_sum :: proc(m: ^Msg_Msg) -> u64 {
	switch &v in m {
	case Bench_Purchase:
		return u64(v.item) * 64 + u64(v.qty)
	case Bench_World:
		s := u64(len(v.ents))
		for e in v.ents { s = s * 3 + u64(e.team) + (1 if e.alive else 0) }
		return s
	}
	return 0
}

// The generated codec: msg_put into batches, then msg_decode of each batch.
msg_bench_generated :: proc(cd: ^codec.Codec, msgs: []Msg_Msg, s: ^Msg_Stream) -> (row: Msg_Bench_Row, sum: u64) {
	buf: [codec.MSG_BUF_BYTES]u8
	big := make([]u8, codec.MSG_MAX_BYTES + 8)
	defer delete(big)
	arena := codec.Msg_Arena{buf = make([]u8, cd.msgs.arena)}
	defer delete(arena.buf)
	lg: codec.Msg_Log
	o: codec.Msg_Out
	codec.msg_out_init(&o, cd, buf[:], big, &lg, nil, msg_stream_send, s)
	out: [codec.MSG_BATCH_MAX]Msg_Msg
	st: codec.Msg_Stats
	enc, dec: time.Duration
	for round in 0 ..< MSG_ROUNDS {
		msg_stream_reset(s)
		start := time.tick_now()
		for &m in msgs { msg_msg_put(&o, m) }
		codec.msg_flush(&o)
		enc += time.tick_since(start)
		start = time.tick_now()
		at := 0
		round_sum: u64
		for end in s.ends {
			codec.msg_arena_reset(&arena)
			n, f := msg_msg_decode(cd, s.data[at:end], out[:], &arena, &st)
			if f != .None { fmt.eprintfln("FAIL: message bench: generated decode %v", f) }
			for &m in out[:n] { round_sum += msg_sum(&m) }
			at = end
		}
		dec += time.tick_since(start)
		if round == 0 { sum = round_sum }
	}
	total := f64(MSG_ROUNDS * len(msgs))
	return {f64(time.duration_nanoseconds(enc)) / total, f64(time.duration_nanoseconds(dec)) / total, f64(s.used) / f64(len(msgs)), f64(o.staged) / total, f64(o.split) / total}, sum
}

@(private = "file")
put_u8 :: #force_inline proc(b: []u8, at: ^int, v: u8) #no_bounds_check {
	b[at^] = v
	at^ += 1
}

@(private = "file")
put_raw :: #force_inline proc(b: []u8, at: ^int, v: $T) #no_bounds_check {
	intrinsics.unaligned_store((^T)(&b[at^]), v)
	at^ += size_of(T)
}

@(private = "file")
get_raw :: #force_inline proc(b: []u8, at: ^int, $T: typeid) -> T #no_bounds_check {
	v := intrinsics.unaligned_load((^T)(&b[at^]))
	at^ += size_of(T)
	return v
}

@(private = "file")
put_leb :: #force_inline proc(b: []u8, at: ^int, v: u32) #no_bounds_check {
	v := v
	for v >= 0x80 {
		b[at^] = u8(v) | 0x80
		at^ += 1
		v >>= 7
	}
	b[at^] = u8(v)
	at^ += 1
}

@(private = "file")
get_leb :: #force_inline proc(b: []u8, at: ^int) -> (v: u32) #no_bounds_check {
	for shift: u32 = 0; ; shift += 7 {
		c := b[at^]
		at^ += 1
		v |= u32(c & 0x7f) << shift
		if c < 0x80 || shift >= 28 { return }
	}
}

Byte_Mode :: enum {
	Hand, // hand-packed
	Leb, // LEB128, raw floats
	Leb_Q, // LEB128 of the codec's quantized steps: pos at 0.01 from -4096, hp at 0.1
}

// Leb_Q checks and clamps as the generated codec does: a NaN or Inf refuses the message, a value
// out of range is clamped and counted, and decode refuses a step past the range.
@(private = "file")
put_f :: #force_inline proc(b: []u8, at: ^int, x: f32, $MIN, $INV_Q: f64, $STEPS: u32, clamped: ^int, $MODE: Byte_Mode) -> bool {
	when MODE == .Leb_Q {
		if !codec.is_finite(x) { return false }
		t := (f64(x) - MIN) * INV_Q + 0.5
		k: u32
		if t < 0 {
			clamped^ += 1
		} else if t >= f64(STEPS) {
			k = STEPS - 1
			clamped^ += 1
		} else {
			k = u32(t)
		}
		put_leb(b, at, k)
	} else {
		put_raw(b, at, x)
	}
	return true
}

@(private = "file")
get_f :: #force_inline proc(b: []u8, at: ^int, $MIN, $Q: f64, $STEPS: u32, bad: ^bool, $MODE: Byte_Mode) -> f32 {
	when MODE == .Leb_Q {
		k := get_leb(b, at)
		if k >= STEPS { bad^ = true }
		return f32(MIN + f64(k) * Q)
	} else {
		return get_raw(b, at, f32)
	}
}

// The largest encoding of a message, either byte encoder, for cutting batches.
MSG_BYTE_MAX :: 2 + MSG_WORLD_ENTS * 18 + 4

// A byte encoder: writes message m at b[at^:], LEB128 or hand-packed.
@(private = "file")
put_bytes :: proc(b: []u8, at: ^int, m: ^Msg_Msg, clamped: ^int, $MODE: Byte_Mode) -> bool {
	switch &v in m {
	case Bench_Purchase:
		put_u8(b, at, 0)
		when MODE != .Hand {
			put_leb(b, at, u32(v.item))
			put_leb(b, at, u32(v.qty))
		} else {
			put_raw(b, at, v.item)
			put_u8(b, at, v.qty)
		}
	case Bench_World:
		put_u8(b, at, 1)
		when MODE != .Hand { put_leb(b, at, u32(len(v.ents))) } else { put_u8(b, at, u8(len(v.ents))) }
		for &e in v.ents {
			for c in 0 ..< 3 {
				if !put_f(b, at, e.pos[c], -4096, 100, 819201, clamped, MODE) { return false }
			}
			if !put_f(b, at, e.hp, 0, 10, 10001, clamped, MODE) { return false }
			when MODE != .Hand { put_leb(b, at, u32(e.team)) } else { put_u8(b, at, u8(e.team)) }
			put_u8(b, at, u8(e.alive))
		}
	}
	return true
}

@(private = "file")
get_bytes :: proc(b: []u8, at: ^int, m: ^Msg_Msg, ents: []Bench_Entity, used: ^int, bad: ^bool, $MODE: Byte_Mode) #no_bounds_check {
	id := b[at^]
	at^ += 1
	if id == 0 {
		p: Bench_Purchase
		when MODE != .Hand {
			p.item = u16(get_leb(b, at))
			p.qty = u8(get_leb(b, at))
		} else {
			p.item = get_raw(b, at, u16)
			p.qty = get_raw(b, at, u8)
		}
		m^ = p
		return
	}
	n: int
	when MODE != .Hand { n = int(get_leb(b, at)) } else { n = int(get_raw(b, at, u8)) }
	w := Bench_World{ents = ents[used^:][:n]}
	used^ += n
	for &e in w.ents {
		for c in 0 ..< 3 { e.pos[c] = get_f(b, at, -4096, 0.01, 819201, bad, MODE) }
		e.hp = get_f(b, at, 0, 0.1, 10001, bad, MODE)
		when MODE == .Leb_Q {
			t := get_leb(b, at)
			if t > u32(max(Bench_Team)) { bad^ = true }
			e.team = Bench_Team(t)
		} else when MODE == .Leb {
			e.team = Bench_Team(get_leb(b, at))
		} else {
			e.team = Bench_Team(get_raw(b, at, u8))
		}
		e.alive = get_raw(b, at, u8) != 0
	}
	m^ = w
}

// A byte encoder's pass: messages into batches of at most MSG_BATCH_BYTES, then each decoded.
msg_bench_bytes :: proc(msgs: []Msg_Msg, s: ^Msg_Stream, $MODE: Byte_Mode) -> (row: Msg_Bench_Row, sum: u64) {
	out: [codec.MSG_BATCH_MAX]Msg_Msg
	ents := make([]Bench_Entity, codec.MSG_BATCH_MAX * MSG_WORLD_ENTS)
	defer delete(ents)
	enc, dec: time.Duration
	clamped := 0
	for round in 0 ..< MSG_ROUNDS {
		msg_stream_reset(s)
		start := time.tick_now()
		begin, at := 0, 0
		for &m in msgs {
			// Cut a batch where the next message may not fit, as the codec does.
			if at - begin + MSG_BYTE_MAX > codec.MSG_BATCH_BYTES {
				append(&s.ends, at)
				begin = at
			}
			mark := at
			if !put_bytes(s.data, &at, &m, &clamped, MODE) { at = mark }
		}
		if at > begin { append(&s.ends, at) }
		s.used = at
		enc += time.tick_since(start)
		start = time.tick_now()
		begin = 0
		round_sum: u64
		for end in s.ends {
			n, used := 0, 0
			bad := false
			for p := begin; p < end; n += 1 { get_bytes(s.data, &p, &out[n], ents, &used, &bad, MODE) }
			if bad { fmt.eprintfln("FAIL: message bench: %v decode out of range", MODE) }
			for &m in out[:n] { round_sum += msg_sum(&m) }
			begin = end
		}
		dec += time.tick_since(start)
		if round == 0 { sum = round_sum }
	}
	if clamped != 0 { fmt.eprintfln("FAIL: message bench: %v clamped %d values", MODE, clamped) }
	total := f64(MSG_ROUNDS * len(msgs))
	return {f64(time.duration_nanoseconds(enc)) / total, f64(time.duration_nanoseconds(dec)) / total, f64(s.used) / f64(len(msgs)), 0, 0}, sum
}

// Timed runs per case, interleaved so host load hits every encoder alike; the speed gate takes
// each encoder's median.
MSG_RUNS :: 5

// The median of MSG_RUNS samples.
msg_median :: proc(v: [MSG_RUNS]f64) -> f64 {
	v := v
	slice.sort(v[:])
	return v[MSG_RUNS / 2]
}

// The row whose times are the medians of the runs (the bytes and staged share do not vary).
msg_median_row :: proc(rows: [MSG_RUNS]Msg_Bench_Row) -> Msg_Bench_Row {
	enc, dec: [MSG_RUNS]f64
	for r, i in rows { enc[i], dec[i] = r.enc_ns, r.dec_ns }
	row := rows[0]
	row.enc_ns, row.dec_ns = msg_median(enc), msg_median(dec)
	return row
}

// One case: the four encoders on msgs, MSG_RUNS times interleaved. False when the gate fails: the
// generated codec must take fewer bytes than LEB128, and for World its median encode and decode
// times must be no slower than those of LEB128 of the quantized steps, which does the same
// validation. Raw-float LEB128 and hand-packed are references.
msg_bench_case :: proc(cd: ^codec.Codec, name: string, msgs: []Msg_Msg, s: ^Msg_Stream, speed_gate: bool) -> bool {
	gr, hr, lr, qr: [MSG_RUNS]Msg_Bench_Row
	gs, hs, ls, qs: u64
	for i in 0 ..< MSG_RUNS {
		gr[i], gs = msg_bench_generated(cd, msgs, s)
		hr[i], hs = msg_bench_bytes(msgs, s, .Hand)
		lr[i], ls = msg_bench_bytes(msgs, s, .Leb)
		qr[i], qs = msg_bench_bytes(msgs, s, .Leb_Q)
		if speed_gate {
			fmt.printfln("message %-8s run %d: generated %6.1f/%6.1f ns, LEB128 q %6.1f/%6.1f ns (encode/decode)", name, i + 1, gr[i].enc_ns, gr[i].dec_ns, qr[i].enc_ns, qr[i].dec_ns)
		}
	}
	g, h, l, q := msg_median_row(gr), msg_median_row(hr), msg_median_row(lr), msg_median_row(qr)
	fmt.printfln("message %-8s generated:   %6.1f ns encode, %6.1f ns decode, %7.1f bytes a message, %4.1f%% staged, %4.1f%% split (medians of %d)", name, g.enc_ns, g.dec_ns, g.bytes, g.staged * 100, g.split * 100, MSG_RUNS)
	fmt.printfln("message %-8s hand-packed: %6.1f ns encode, %6.1f ns decode, %7.1f bytes a message", name, h.enc_ns, h.dec_ns, h.bytes)
	fmt.printfln("message %-8s LEB128:      %6.1f ns encode, %6.1f ns decode, %7.1f bytes a message", name, l.enc_ns, l.dec_ns, l.bytes)
	fmt.printfln("message %-8s LEB128 q:    %6.1f ns encode, %6.1f ns decode, %7.1f bytes a message", name, q.enc_ns, q.dec_ns, q.bytes)
	ok := true
	if gs != hs || gs != ls || gs != qs {
		fmt.eprintfln("FAIL: message %s: decoded sums differ: generated %d, hand-packed %d, LEB128 %d, LEB128 q %d", name, gs, hs, ls, qs)
		ok = false
	}
	if g.bytes >= l.bytes {
		fmt.eprintfln("FAIL: message %s: generated %.1f bytes, LEB128 %.1f", name, g.bytes, l.bytes)
		ok = false
	}
	if speed_gate && (g.enc_ns > q.enc_ns || g.dec_ns > q.dec_ns) {
		fmt.eprintfln("FAIL: message %s: generated median %.1f/%.1f ns, LEB128 of quantized steps %.1f/%.1f", name, g.enc_ns, g.dec_ns, q.enc_ns, q.dec_ns)
		ok = false
	}
	return ok
}

bench_messages :: proc() -> bool {
	cd, cok := msg_codec()
	if !cok { return false }
	s := Msg_Stream{data = make([]u8, (MSG_PURCHASES + MSG_WORLDS) * (MSG_BYTE_MAX + 8))}
	defer delete(s.data)
	defer delete(s.ends)
	rng := u32(7)
	next :: proc(r: ^u32) -> u32 {
		r^ = r^ * 1664525 + 1013904223
		return r^ >> 8
	}
	buys := make([]Msg_Msg, MSG_PURCHASES)
	defer delete(buys)
	for &m in buys { m = Bench_Purchase{item = u16(next(&rng) % 4096), qty = u8(1 + next(&rng) % 64)} }
	ents := make([]Bench_Entity, MSG_WORLDS * MSG_WORLD_ENTS)
	defer delete(ents)
	for &e in ents {
		// Whole hundredths and tenths, which every encoder carries exactly.
		e.pos = {f32(i32(next(&rng) % 800_000) - 400_000) / 100, f32(i32(next(&rng) % 800_000) - 400_000) / 100, f32(i32(next(&rng) % 800_000) - 400_000) / 100}
		e.hp = f32(next(&rng) % 10_001) / 10
		e.team = Bench_Team(next(&rng) % 3)
		e.alive = next(&rng) % 4 != 0
	}
	worlds := make([]Msg_Msg, MSG_WORLDS)
	defer delete(worlds)
	for &m, i in worlds { m = Bench_World{ents = ents[i * MSG_WORLD_ENTS:][:MSG_WORLD_ENTS]} }
	ok := msg_bench_case(&cd, "Purchase", buys, &s, false)
	ok = msg_bench_case(&cd, "World", worlds, &s, true) && ok
	return ok
}
