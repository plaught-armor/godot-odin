package inspect

// Records what an endpoint sends and receives, to see later which kinds and fields the bandwidth
// goes to: wire/netreport prints that from the file, without the game.
//
// record_open puts itself on the endpoint's tap; call record_tick after every poll and record_close
// at the end. Snapshots and inputs are kept whole. Of the game's own messages (a chat line, a
// purchase) the file holds which struct each was and its length, never what it said. Still, treat a
// recording as the match it is of: it shows where everyone was, and only its owner may read the file.
//
// It writes from the thread that polls, a buffer at a time, about BUF_BYTES / 2 per write. A disk
// that stalls stalls the tick, so it is for looking at a problem, not for leaving on.

import "core:encoding/endian"
import "core:mem"
import "core:os"
import "core:time"
import "../bits"
import "../codec"
import "../endpoint"
import "../transport"

// Holds any one record, twice over.
BUF_BYTES :: 2 * (HEAD_BYTES + endpoint.MAX_MESSAGE)
MAX_BYTES_DEFAULT :: 256 << 20
TOTALS_NS :: 100_000_000
LINKS_NS :: 1_000_000_000
// The id a batch's rest is under from a message that did not decode.
NO_MESSAGE :: 0xFFFF
@(private)
STOP_BYTES :: HEAD_BYTES + 1
@(private)
MSG_BODY_MAX :: 4 + codec.MSG_BATCH_MAX * 6

Setup :: struct {
	channels:  []Channel, // in the endpoint's order; one past its end is a Size without a name
	codec:     ^codec.Codec, // for the Snapshot, Input and Messages channels; must outlive the recording
	max_n:     []int, // per kind
	tick_rate: int, // for the report's heading; 0 when there is none
	max_bytes: int, // the file's limit, where the recording stops; 0 for MAX_BYTES_DEFAULT
	log:       transport.Log_Proc,
}

// Zero is one that does not record. It must stay where it is while it does.
Recorder :: struct {
	file:      ^os.File, // nil: not recording, never opened or stopped
	buf:       []u8,
	n:         int, // bytes in buf
	bytes:     int, // the file's, with those in buf
	max_bytes: int,
	last_us:   i64, // the last record's time
	totals_ns: i64, // when the next are due
	links_ns:  i64,
	content:   [endpoint.MAX_CHANNELS]Content,
	codec:     ^codec.Codec,
	scratch:   []u8, // one decoded message, then its strings
	log:       transport.Log_Proc,
	allocator: mem.Allocator,
}

recording :: proc "contextless" (r: ^Recorder) -> bool { return r.file != nil }

// Starts a new file at path, for its owner's eyes only. False, with an error logged, when there is
// something at path already or it cannot be made, or when the endpoint has a tap.
@(require_results)
record_open :: proc(r: ^Recorder, path: string, e: ^endpoint.Endpoint, set: Setup, now_ns: i64, allocator := context.allocator) -> bool {
	assert(r.buf == nil, "wire: inspect: record_open: this Recorder is open, record_close it first")
	assert(len(set.channels) <= endpoint.MAX_CHANNELS && len(e.conns) <= 1 << 16, "wire: inspect: record_open: too many channels or connections")
	for c in set.channels { assert(c.content == .Size || set.codec != nil, "wire: inspect: record_open: a channel's content needs the codec") }
	if e.tap.on_message != nil {
		transport.logf(set.log, .Error, "wire: recording %s: the endpoint has a tap already", path)
		return false
	}
	h := Header{server = e.cfg.role == .Server, start_ns = time.time_to_unix_nano(time.now()), tick_rate = set.tick_rate, channels = set.channels, max_n = set.max_n}
	if set.codec != nil {
		assert(len(set.max_n) == len(set.codec.kinds), "wire: inspect: record_open: a max_n per kind")
		h.codec = set.codec^
	}
	r^ = {codec = set.codec, log = set.log, allocator = allocator, max_bytes = set.max_bytes if set.max_bytes > 0 else MAX_BYTES_DEFAULT}
	for c, i in set.channels { r.content[i] = c.content }
	err: mem.Allocator_Error
	r.buf, err = make([]u8, BUF_BYTES, allocator)
	if err == nil { r.scratch, err = make([]u8, h.codec.msgs.stride + h.codec.msgs.arena, allocator) }
	if err != nil {
		transport.logf(set.log, .Error, "wire: recording %s: no memory", path)
		buffers_free(r)
		return false
	}
	ferr: os.Error
	r.file, ferr = os.open(path, {.Write, .Create, .Excl}, {.Read_User, .Write_User})
	if ferr != nil {
		transport.logf(set.log, .Error, "wire: recording %s: %v", path, ferr)
		r.file = nil
		buffers_free(r)
		return false
	}
	head := header_put(&h, allocator)
	defer delete(head, allocator)
	r.last_us, r.totals_ns, r.links_ns = now_ns / 1000, now_ns, now_ns
	r.bytes = len(head)
	if _, ferr = os.write(r.file, head); ferr != nil {
		record_stop(r, .Error, ferr)
		buffers_free(r)
		return false
	}
	e.tap = {record_message, r}
	record_tick(r, e, now_ns)
	return true
}

// Ends the recording and closes the file. For one that stopped by itself, or never opened, it only
// clears up.
record_close :: proc(r: ^Recorder, e: ^endpoint.Endpoint, now_ns: i64) {
	if r.buf == nil { return }
	if e.tap.user == r { e.tap = {} }
	r.totals_ns, r.links_ns = now_ns, now_ns // so both are due
	record_tick(r, e, now_ns)
	if r.file != nil { record_stop(r, .Closed) }
	buffers_free(r)
}

// Call it after every poll.
record_tick :: proc(r: ^Recorder, e: ^endpoint.Endpoint, now_ns: i64) {
	if r.file == nil || now_ns < r.totals_ns { return }
	s := &e.stats
	total := [?]i64{i64(s.rx_packets), i64(s.rx_bytes), i64(s.tx_packets), i64(s.tx_bytes), i64(s.tx_full), i64(s.resent_frags), i64(s.resent_bytes)}
	#assert(size_of(total) == size_of(Total))
	r.totals_ns = now_ns + TOTALS_NS
	if !record_put(r, now_ns, 0, .Totals, false, 0, mem.slice_to_bytes(total[:])) { return }
	if now_ns < r.links_ns { return }
	r.links_ns = now_ns + LINKS_NS
	for i in 0 ..< len(e.conns) {
		h := endpoint.handle_of(e, i)
		l, ok := endpoint.link(e, h)
		if !ok { continue }
		body := transmute([size_of(l) / 8]i64)l
		if !record_put(r, now_ns, conn_key(h), .Link, false, 0, mem.slice_to_bytes(body[:])) { return }
	}
	record_flush(r) // so that a program that dies leaves all but the last second
}

@(private)
record_message :: proc(user: rawptr, m: endpoint.Tap_Message) {
	r := (^Recorder)(user)
	if r.file == nil { return }
	b: [MSG_BODY_MAX]u8
	body := m.data
	switch r.content[m.channel] {
	case .Snapshot, .Input:
	case .Size:
		endian.unchecked_put_u32le(b[:], u32(len(m.data)))
		body = b[:4]
	case .Messages:
		body = b[:messages_put(r, m.data, b[:])]
	}
	record_put(r, m.now_ns, conn_key(m.conn), .Message, m.sent, m.channel, body)
}

// A batch as its length, then u16 id and u32 bits for each message in it.
@(private)
messages_put :: proc(r: ^Recorder, data: []u8, b: []u8) -> (n: int) {
	assert(len(b) >= MSG_BODY_MAX)
	t := &r.codec.msgs
	endian.unchecked_put_u32le(b, u32(len(data)))
	n = 4
	rd := bits.reader(data)
	for _ in 0 ..< codec.MSG_BATCH_MAX {
		from := rd.pos
		if bits.get(&rd, 1) == 0 || rd.bad { break }
		peek := rd
		id := bits.get(&peek, uint(t.id_bits))
		arena := codec.Msg_Arena{buf = r.scratch[t.stride:]}
		ok := t.count > 0 && t.get(&rd, raw_data(r.scratch), &arena) == .None && !rd.bad
		endian.unchecked_put_u16le(b[n:], u16(id) if ok else NO_MESSAGE)
		endian.unchecked_put_u32le(b[n + 2:], u32(rd.pos - from if ok else len(data) * 8 - from))
		n += 6
		if !ok { break }
	}
	return
}

// False once the recording has stopped.
@(private)
record_put :: proc(r: ^Recorder, now_ns: i64, conn: u32, type: Record_Type, sent: bool, channel: int, body: []u8) -> bool {
	need := HEAD_BYTES + len(body)
	assert(r.file != nil && need <= len(r.buf))
	if type != .Stop && r.bytes + need + STOP_BYTES > r.max_bytes { record_stop(r, .Full); return false }
	if r.n + need > len(r.buf) { record_flush(r) or_return }
	us := now_ns / 1000
	dt := clamp(us - r.last_us, 0, i64(max(u32)))
	r.last_us = max(r.last_us, us)
	b := r.buf[r.n:]
	endian.unchecked_put_u32le(b, u32(dt))
	endian.unchecked_put_u32le(b[4:], conn)
	endian.unchecked_put_u32le(b[8:], u32(len(body)))
	b[12], b[13], b[14], b[15] = u8(type), u8(sent), u8(channel), 0
	copy(b[HEAD_BYTES:], body)
	r.n += need
	r.bytes += need
	return true
}

@(private)
record_flush :: proc(r: ^Recorder) -> bool {
	n := r.n
	r.n = 0
	if n == 0 { return true }
	if _, err := os.write(r.file, r.buf[:n]); err != nil { record_stop(r, .Error, err); return false }
	return true
}

// Writes the last record, but after an error, and closes the file.
@(private)
record_stop :: proc(r: ^Recorder, why: Stop_Reason, err: os.Error = nil) {
	assert(r.file != nil)
	err := err
	if why == .Full { transport.logf(r.log, .Warning, "wire: the recording stopped at its limit of %d bytes", r.max_bytes) }
	if why != .Error {
		if r.n + STOP_BYTES > len(r.buf) { _, err = os.write(r.file, r.buf[:r.n]); r.n = 0 }
		b := r.buf[r.n:][:STOP_BYTES]
		mem.zero_slice(b)
		b[8], b[12], b[HEAD_BYTES] = 1, u8(Record_Type.Stop), u8(why)
		if err == nil { _, err = os.write(r.file, r.buf[:r.n + STOP_BYTES]) }
	}
	if cerr := os.close(r.file); err == nil { err = cerr }
	if err != nil { transport.logf(r.log, .Error, "wire: the recording stopped, its file took no more: %v", err) }
	r.file, r.n = nil, 0
}

@(private)
buffers_free :: proc(r: ^Recorder) {
	delete(r.buf, r.allocator)
	delete(r.scratch, r.allocator)
	r.buf, r.scratch = nil, nil
}
