package inspect

// The file a Recorder writes and a Report reads.
//
//	file    = MAGIC, u32 header bytes, header, record*
//	header  = u8 server, i64 Unix start in ns, u32 tick rate,
//	          u8 channels, { str name, u8 Content }*,
//	          u8 kinds, { u32 max_n, kind }*, u8 wire order per kind, kind (the input row),
//	          u16 message structs, { str name }*
//	kind    = str name, u8 fields, { str name }*, u16 coded lanes, u16 lanes, { u8 field, bit, bits, form }*
//	str     = u16 bytes, UTF-8
//	record  = u32 microseconds since the last one, u32 connection (conn_key), u32 body bytes,
//	          u8 Record_Type, u8 1 for sent, u8 channel, u8 0, body
//	body    = Message: by the channel's Content (record_message)
//	          Totals:  Total as i64s
//	          Link:    endpoint.Link as i64s
//	          Stop:    u8 Stop_Reason
//
// All little-endian. The header holds what codec.size_snapshot and codec.size_input read of a Codec,
// so a report needs nothing of the game. A file without a Stop at its end was cut: the program
// ended, or it is still being written. A report takes every whole record of it.

import "core:encoding/endian"
import "core:unicode/utf8"
import "../codec"
import "../endpoint"

MAGIC :: "WIRECAP1"
HEAD_BYTES :: 16 // of a record

// What the messages of a channel are, and so what a recording holds of them.
Content :: enum u8 {
	Size, // anything else: how long each is
	Snapshot, // of codec.server_encode: whole
	Input, // of codec.client_input: whole
	Messages, // batches of the codec's --message structs: which, and how long, never what they say
}

Channel :: struct {
	name:    string,
	content: Content,
}

Record_Type :: enum u8 {
	Message,
	Totals, // every TOTALS_NS
	Link, // every LINKS_NS, for each connection
	Stop, // the last one
}

Stop_Reason :: enum u8 {
	Closed, // record_close
	Full, // Setup.max_bytes
	Error, // the file took no more
}

// Of endpoint.Stats, since the endpoint opened.
Total :: struct {
	rx_packets, rx_bytes, tx_packets, tx_bytes, tx_full, resent_frags, resent_bytes: int,
}

Header :: struct {
	server:    bool,
	start_ns:  i64, // Unix time
	tick_rate: int,
	channels:  []Channel,
	codec:     codec.Codec, // only what the sizers read, and msgs.names
	max_n:     []int,
}

@(private)
conn_key :: proc "contextless" (h: endpoint.Conn_Handle) -> u32 {
	return h.index & 0xFFFF | h.gen << 16 // wraps: the low half of gen tells apart who had a slot
}

// Names go to a terminal: a file from someone else must not steer it.
@(private)
name_ok :: proc "contextless" (s: string) -> bool {
	for r in s { if r < 0x20 || (r >= 0x7F && r < 0xA0) || r == utf8.RUNE_ERROR { return false } }
	return true
}

// ---- Writing ----

@(private)
put_int :: proc(b: ^[dynamic]u8, $T: typeid, v: int) {
	assert(v >= 0 && u64(v) <= u64(max(T)), "wire: inspect: a number past its place in the header")
	v := u64(v)
	for i in 0 ..< uint(size_of(T)) { append(b, u8(v >> (8 * i) & 0xFF)) }
}

@(private)
put_str :: proc(b: ^[dynamic]u8, s: string) {
	assert(name_ok(s), "wire: inspect: a name with a control character, or not UTF-8")
	put_int(b, u16, len(s))
	append(b, s)
}

@(private)
put_kind :: proc(b: ^[dynamic]u8, k: ^codec.Kind) {
	assert(len(k.field_names) == k.fields, "wire: inspect: a name for each field")
	put_str(b, k.name)
	put_int(b, u8, k.fields)
	for n in k.field_names { put_str(b, n) }
	put_int(b, u16, k.coded)
	put_int(b, u16, len(k.wire))
	for w in k.wire { append(b, w.field, w.bit, w.bits, u8(w.form)) }
}

// The whole start of a file. The caller deletes it.
@(private)
header_put :: proc(h: ^Header, allocator := context.allocator) -> []u8 {
	b := make([dynamic]u8, 0, 4096, allocator)
	append(&b, MAGIC)
	put_int(&b, u32, 0) // below
	append(&b, u8(h.server))
	put_int(&b, i64, int(h.start_ns))
	put_int(&b, u32, h.tick_rate)
	put_int(&b, u8, len(h.channels))
	for c in h.channels {
		put_str(&b, c.name)
		append(&b, u8(c.content))
	}
	put_int(&b, u8, len(h.codec.kinds))
	for &k, i in h.codec.kinds {
		put_int(&b, u32, h.max_n[i])
		put_kind(&b, &k)
	}
	for i in h.codec.wire_order { put_int(&b, u8, i) }
	put_kind(&b, &h.codec.input)
	put_int(&b, u16, len(h.codec.msgs.names))
	for n in h.codec.msgs.names { put_str(&b, n) }
	endian.unchecked_put_u32le(b[len(MAGIC):], u32(len(b) - len(MAGIC) - 4))
	return b[:]
}

// ---- Reading ----

// Reads on past the end as zeros, with bad set.
@(private)
Cursor :: struct {
	b:   []u8,
	at:  int,
	bad: bool,
}

@(private)
get_int :: proc "contextless" (c: ^Cursor, $T: typeid) -> int {
	if len(c.b) - c.at < size_of(T) { c.bad = true; return 0 }
	v: u64
	for i in 0 ..< size_of(T) { v |= u64(c.b[c.at + i]) << (8 * uint(i)) }
	c.at += size_of(T)
	return int(v)
}

@(private)
get_str :: proc "contextless" (c: ^Cursor) -> string {
	n := get_int(c, u16)
	if len(c.b) - c.at < n { c.bad = true; return "" }
	c.at += n
	s := string(c.b[c.at - n:][:n])
	if !name_ok(s) { c.bad = true; return "" }
	return s
}

// A slice of n for the elements that follow, which take at least one byte each: a count that the
// bytes left cannot hold is bad.
@(private)
get_slice :: proc(c: ^Cursor, $T: typeid, n: int, allocator := context.allocator) -> []T {
	if n > len(c.b) - c.at { c.bad = true }
	if c.bad { return nil }
	s, err := make([]T, n, allocator)
	if err != nil { c.bad = true }
	return s
}

@(private)
get_kind :: proc(c: ^Cursor, k: ^codec.Kind, allocator := context.allocator) {
	k.name = get_str(c)
	k.fields = get_int(c, u8)
	if k.fields > 64 { c.bad = true }
	k.field_names = get_slice(c, string, k.fields, allocator)
	for &n in k.field_names { n = get_str(c) }
	k.coded = get_int(c, u16)
	k.wire = get_slice(c, codec.Lane_Wire, get_int(c, u16), allocator)
	for &w in k.wire {
		w.field, w.bit, w.bits = u8(get_int(c, u8)), u8(get_int(c, u8)), u8(get_int(c, u8))
		form := get_int(c, u8)
		// The sizer indexes by them.
		if int(w.field) >= k.fields || w.bit >= 64 || w.bits > 32 || form > int(max(codec.Lane_Form)) || (w.bits == 0 && form == int(codec.Lane_Form.Bits)) {
			c.bad = true
			return
		}
		w.form = codec.Lane_Form(form)
	}
}

// Reads the start of a file; at is where its records begin. The strings point into b. The slices
// are the caller's, best from an arena: a header found bad leaves some behind.
@(private)
header_get :: proc(b: []u8, allocator := context.allocator) -> (h: Header, at: int, fault: Read_Fault) {
	if len(b) < len(MAGIC) + 4 || string(b[:len(MAGIC)]) != MAGIC { return {}, 0, .Not_A_Recording }
	c := Cursor{b = b, at = len(MAGIC)}
	n := get_int(&c, u32)
	if n > len(b) - c.at { return {}, 0, .Bad_Header }
	at = c.at + n
	c.b = b[:at]
	server := get_int(&c, u8)
	h.server, h.start_ns, h.tick_rate = server == 1, i64(get_int(&c, i64)), get_int(&c, u32)
	h.channels = get_slice(&c, Channel, get_int(&c, u8), allocator)
	for &ch in h.channels {
		ch.name = get_str(&c)
		v := get_int(&c, u8)
		if v > int(max(Content)) { c.bad = true; break }
		ch.content = Content(v)
	}
	kinds := get_int(&c, u8)
	if server > 1 || len(h.channels) > endpoint.MAX_CHANNELS || kinds > codec.KINDS_MAX { c.bad = true }
	h.codec.kinds = get_slice(&c, codec.Kind, kinds, allocator)
	h.max_n = get_slice(&c, int, kinds, allocator)
	for &k, i in h.codec.kinds {
		h.max_n[i] = get_int(&c, u32)
		if h.max_n[i] < 1 || h.max_n[i] > 1 << 24 { c.bad = true } // server_init's bounds
		get_kind(&c, &k, allocator)
	}
	h.codec.wire_order = get_slice(&c, int, kinds, allocator)
	seen: bit_set[0 ..< codec.KINDS_MAX]
	for &o in h.codec.wire_order {
		o = get_int(&c, u8)
		if o >= kinds || o in seen { c.bad = true; break }
		seen += {o}
	}
	get_kind(&c, &h.codec.input, allocator)
	h.codec.msgs.names = get_slice(&c, string, get_int(&c, u16), allocator)
	for &s in h.codec.msgs.names { s = get_str(&c) }
	if c.bad || c.at != at { return {}, 0, .Bad_Header }
	return h, at, .None
}
