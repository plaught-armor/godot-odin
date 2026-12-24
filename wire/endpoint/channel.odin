package endpoint

// Channels: the messages inside a data packet.
//
// A data packet's plaintext is an ack block, then frames:
//
//   ack     u64 ack_top    highest packet seq received from the peer (0: none yet)
//           u64 ack_mask   bit i set: packet ack_top - 1 - i was received too
//   frame   u8  channel    index into the endpoint's channel list
//           u8  flags      bit 0: fragment; other bits must be 0
//           u16 msg id     per channel, wraps
//           u16 len        payload bytes in this frame
//           [fragment only] u8 index, u8 count
//           payload
//
// All integers little-endian. A message of up to FRAG_BYTES goes in one frame; a longer one
// (up to MAX_MESSAGE) is split into FRAG_BYTES pieces, the last one shorter, each in its own
// frame. A full fragment frame fills one transport.MTU_DEFAULT packet exactly.
//
// Kinds:
//   .Unreliable  delivered as it arrives, duplicates and all; fragments reassemble in one of
//                REASM_SLOTS slots per connection, freed after REASM_EXPIRE_NS.
//   .Sequenced   like .Unreliable, but a message older than the newest delivered one is dropped.
//   .Reliable    ordered and resent until acked. Acks are per packet: the sender keeps a sent
//                packet table (seq -> the channel, msg id and fragment of each reliable frame in
//                it) and a packet ack marks those fragments delivered. An unacked fragment is
//                resent after 1.25 RTT + 10 ms. At most WINDOW messages are in flight per channel.
//
// Memory is fixed at open. Message bytes live in a per-connection chunk pool
// (chunks_per_conn chunks of FRAG_BYTES): a reliable message holds its chunks until acked on the
// sender and until delivered in order on the receiver; a fragmented unreliable message holds
// them until it completes or expires. Send refuses (Send_Result) instead of growing anything.
//
// The receiver checks every frame of a packet before it acts on any, and drops the whole packet
// (counted in Stats.bad_frames) when one is malformed. A packet is acked only when every
// reliable frame in it was delivered or stored, so an ack always means delivered or buffered. What
// finds no chunk (Stats.no_memory) comes again on resend; the rest of its packet still counts.

import "base:intrinsics"
import "core:encoding/endian"
import "core:mem"
import "../transport"
import "../crypto"

Channel_Kind :: enum u8 {
	Unreliable,
	Sequenced,
	Reliable,
}

MAX_CHANNELS :: 8
// Channel index CONTROL_CHANNEL is wire's own, never a game channel: its frames carry control
// messages. The only one is a rekey request, CONTROL_BYTES of payload: u8 CONTROL_REKEY, u32 the
// receive epoch the asker opens with now (crypto.Session.rx_epoch). Not fragmented, msg id 0.
CONTROL_CHANNEL :: u8(0xFF)
CONTROL_REKEY :: u8(1)
CONTROL_BYTES :: 5
#assert(MAX_CHANNELS <= int(CONTROL_CHANNEL))
WINDOW :: 256
MAX_MESSAGE :: 65536
ACK_BYTES :: 16
FRAME_HEADER :: 6
FRAME_FRAG_HEADER :: 8
// Fills one transport.MTU_DEFAULT packet: header, ack block, fragment frame header, payload, tag.
FRAG_BYTES :: transport.MTU_DEFAULT - DATA_HEADER_MAX - ACK_BYTES - FRAME_FRAG_HEADER - crypto.TAG_BYTES
MAX_FRAGS :: (MAX_MESSAGE + FRAG_BYTES - 1) / FRAG_BYTES
MAX_REFS :: 16 // reliable frames one packet can carry
REASM_SLOTS :: 8
REASM_EXPIRE_NS :: 1_000_000_000
RTT_INITIAL_NS :: 100_000_000
// A peer whose packets come this close together acks each of ours soon enough to time it.
RTT_BUSY_NS :: 50_000_000

#assert(MAX_FRAGS < 64) // fragment masks are one u64

Send_Result :: enum u8 {
	Ok,
	Not_Connected, // the handle names no live connection
	Bad_Channel,
	Too_Big, // over MAX_MESSAGE
	Window_Full, // WINDOW reliable messages unacked on this channel
	Table_Full, // the sent packet table has no room for this message's packets
	No_Memory, // the connection's chunk pool is out of chunks
	Tx_Full, // the transport had no datagram to write into
}

@(private)
Ref :: struct {
	chan: u8,
	frag: u8,
	msg:  u16,
}

@(private)
Sent :: struct {
	seq:     u64,
	sent_ns: i64,
	nrefs:   u8,
	refs:    [MAX_REFS]Ref,
}

// One message held in chunks: a reliable message on either side, or an unreliable one being
// reassembled.
@(private)
Held_Msg :: struct {
	live:     bool,
	chan:     u8,
	nfrag:    u8,
	drains:   bool, // sender: one fragment, and no fragmented message was ahead of it (see reserve_size)
	id:       u16,
	last_len: u16, // bytes in the last fragment
	mask:     u64, // sender: fragments acked; receiver: fragments stored
	when_ns:  i64, // sender: last (re)send; receiver: first fragment, for expiry
	chunks:   [MAX_FRAGS]u16,
}

@(private)
Chan :: struct {
	kind:     Channel_Kind,
	tx_id:    u16, // next msg id to send (.Reliable: next new message)
	tx_base:  u16, // .Reliable: oldest unacked msg id
	tx_big:   u16, // .Reliable: fragmented messages not yet acked
	rx_next:  u16, // .Reliable: next msg id to deliver
	rx_last:  u16, // .Sequenced: newest delivered
	rx_have:  bool,
	tx_msgs:  []Held_Msg, // .Reliable: WINDOW
	rx_msgs:  []Held_Msg, // .Reliable: WINDOW
}

// Per-connection channel state, carved from one block at open.
@(private)
Chan_Set :: struct {
	chans:      [MAX_CHANNELS]Chan,
	nchan:      int,
	chunk_mem:  []u8,
	chunk_free: []u16,
	nfree:      int,
	reasm:      [REASM_SLOTS]Held_Msg,
	sent:       []Sent, // pow2
	srtt_ns:    i64,
	sent_at:    [64]u32, // when our packet seq left, by seq % 64, in 1024 ns
	peer_top:   u64, // highest of our packet seqs the peer acked
	rx_top:     u64, // highest packet seq received
	rx_mask:    u64,
	ack_due:    bool, // a packet with a reliable frame arrived since our last packet
	tx_drain:   int, // chunks held by our sends that drain
	out_seen:   u64, // bit i: the peer acked our packet peer_top - i
	out_skip:   u64, // our packets up to this one do not count in out_acked and out_lost
	out_acked:  int, // see Link.tx_acked
	out_lost:   int,
	rx_big:     int, // 1 + the channel whose head message holds the reserve, 0 for none (see reserve_left)
}

@(private)
chan_bytes :: proc(kinds: []Channel_Kind, chunks, sent: int) -> int {
	n := chunks * FRAG_BYTES + chunks * size_of(u16) + sent * size_of(Sent)
	for k in kinds { if k == .Reliable { n += 2 * WINDOW * size_of(Held_Msg) } }
	return n
}

@(private)
chan_init :: proc(cs: ^Chan_Set, kinds: []Channel_Kind, chunks, sent: int, block: []u8) {
	cs^ = {}
	cs.nchan = len(kinds)
	off := 0
	take :: proc(block: []u8, off: ^int, $T: typeid, n: int) -> []T {
		p := mem.align_forward_int(off^, align_of(T))
		s := mem.slice_data_cast([]T, block[p:][:n * size_of(T)])
		off^ = p + n * size_of(T)
		return s
	}
	for k, i in kinds {
		cs.chans[i].kind = k
		if k == .Reliable {
			cs.chans[i].tx_msgs = take(block, &off, Held_Msg, WINDOW)
			cs.chans[i].rx_msgs = take(block, &off, Held_Msg, WINDOW)
		}
	}
	cs.sent = take(block, &off, Sent, sent)
	cs.chunk_free = take(block, &off, u16, chunks)
	cs.chunk_mem = block[off:][:chunks * FRAG_BYTES]
	for i in 0 ..< chunks { cs.chunk_free[i] = u16(chunks - 1 - i) }
	cs.nfree = chunks
	cs.srtt_ns = RTT_INITIAL_NS
}

@(private)
chan_reset :: proc(cs: ^Chan_Set) {
	kinds: [MAX_CHANNELS]Channel_Kind
	for i in 0 ..< cs.nchan { kinds[i] = cs.chans[i].kind }
	for i in 0 ..< cs.nchan {
		c := &cs.chans[i]
		tx, rx := c.tx_msgs, c.rx_msgs
		mem.zero_slice(tx)
		mem.zero_slice(rx)
		c^ = {kind = kinds[i], tx_msgs = tx, rx_msgs = rx}
	}
	mem.zero_slice(cs.sent)
	n := len(cs.chunk_free)
	for i in 0 ..< n { cs.chunk_free[i] = u16(n - 1 - i) }
	cs.nfree = n
	cs.reasm = {}
	cs.srtt_ns, cs.peer_top, cs.rx_top, cs.rx_mask, cs.ack_due = RTT_INITIAL_NS, 0, 0, 0, false
	cs.tx_drain, cs.rx_big = 0, 0
	cs.out_seen, cs.out_skip, cs.out_acked, cs.out_lost = 0, 0, 0, 0
}

@(private)
chunk :: #force_inline proc "contextless" (cs: ^Chan_Set, i: u16) -> []u8 {
	return cs.chunk_mem[int(i) * FRAG_BYTES:][:FRAG_BYTES]
}

@(private)
chunk_take :: #force_inline proc "contextless" (cs: ^Chan_Set) -> (u16, bool) {
	if cs.nfree == 0 { return 0, false }
	cs.nfree -= 1
	return cs.chunk_free[cs.nfree], true
}

// Sender messages hold all nfrag chunks; receiver messages hold the chunks whose mask bit is set.
@(private)
held_release :: proc "contextless" (cs: ^Chan_Set, m: ^Held_Msg, all: bool) {
	if !m.live { return }
	for f in 0 ..< int(m.nfrag) {
		if all || m.mask & (u64(1) << uint(f)) != 0 {
			cs.chunk_free[cs.nfree] = m.chunks[f]
			cs.nfree += 1
		}
	}
	m.live = false
}

@(private)
held_len :: #force_inline proc "contextless" (m: ^Held_Msg) -> int {
	return (int(m.nfrag) - 1) * FRAG_BYTES + int(m.last_len)
}

@(private)
held_gather :: proc "contextless" (cs: ^Chan_Set, m: ^Held_Msg, dst: []u8) -> []u8 {
	n := held_len(m)
	for f in 0 ..< int(m.nfrag) {
		k := FRAG_BYTES if f < int(m.nfrag) - 1 else int(m.last_len)
		copy(dst[f * FRAG_BYTES:][:k], chunk(cs, m.chunks[f])[:k])
	}
	return dst[:n]
}

@(private)
put_frame_header :: #force_inline proc "contextless" (dst: []u8, chan: u8, id: u16, n: int, frag, count: int) -> int {
	dst[0] = chan
	dst[1] = 1 if count > 1 else 0
	endian.unchecked_put_u16le(dst[2:], id)
	endian.unchecked_put_u16le(dst[4:], u16(n))
	if count > 1 {
		dst[6] = u8(frag)
		dst[7] = u8(count)
		return FRAME_FRAG_HEADER
	}
	return FRAME_HEADER
}

// Acks ---------------------------------------------------------------------------------------

// The receive side of packet acks: record that packet seq arrived.
@(private)
ack_note :: proc "contextless" (cs: ^Chan_Set, seq: u64) {
	if seq > cs.rx_top {
		d := seq - cs.rx_top
		// Odin defines a shift by the full width as 0, so d == 64 keeps only the old top's bit.
		cs.rx_mask = 0 if cs.rx_top == 0 || d > 64 else (cs.rx_mask << d) | (u64(1) << (d - 1))
		cs.rx_top = seq
	} else if seq < cs.rx_top && cs.rx_top - seq <= 64 {
		cs.rx_mask |= u64(1) << (cs.rx_top - seq - 1)
	}
}

// Counts our packets that leave the 64 newest up to the one the peer acked, as acked or lost. When
// ack_top moves on by more than 64, those between were never in an ack that came: they do not count.
// Returns the acked packets that no ack told of before, bit i for ack_top - i; all of an older ack's.
@(private)
out_count :: proc "contextless" (cs: ^Chan_Set, ack_top, ack_mask: u64) -> (fresh: u64) {
	seen := ack_mask << 1 | 1 // drops the packet 64 back, already counted
	if ack_top < cs.peer_top { return seen } // the last ack counted what this one tells
	d := ack_top - cs.peer_top
	if d > 0 {
		n := min(d, 64)
		gone := cs.out_seen >> (64 - n) // the n that leave, the newest in the lowest bit
		newest := i64(cs.peer_top + n) - 64
		if k := u64(clamp(newest - i64(cs.out_skip), 0, i64(n))); k > 0 {
			acked := int(intrinsics.count_ones(gone & (max(u64) >> (64 - k))))
			cs.out_acked += acked
			cs.out_lost += int(k) - acked
		}
		cs.out_seen = cs.out_seen << d // 0 from 64 on
	}
	fresh = seen &~ cs.out_seen
	cs.out_seen |= seen
	return
}

// A round trip sample from the first ack of our packet ack_top. The peer answers a reliable frame at
// its next poll. Any other packet waits for the next one the peer sends, so it is a sample only
// while the peer is busy: between keepalives it would measure the wait.
// wraps: sent_at holds the low bits of a time, and the difference is taken in them
@(private)
rtt_sample :: proc "contextless" (cs: ^Chan_Set, ack_top, tx_seq: u64, now_ns: i64, busy: bool) {
	sample: i64
	if e := &cs.sent[ack_top & u64(len(cs.sent) - 1)]; e.seq == ack_top {
		sample = now_ns - e.sent_ns
	} else if busy && tx_seq - ack_top < len(cs.sent_at) {
		sample = i64(sent_time(now_ns) - cs.sent_at[ack_top % len(cs.sent_at)]) << 10
	} else {
		return
	}
	cs.srtt_ns += (clamp(sample, 0, TIMEOUT_NS) - cs.srtt_ns) / 8
}

@(private)
sent_time :: #force_inline proc "contextless" (now_ns: i64) -> u32 { return u32(u64(now_ns) >> 10 & 0xFFFF_FFFF) }

// The send side: the peer acked packet ack_top and those in ack_mask, of ours up to tx_seq. Frees
// acked reliable fragments and messages, and takes an RTT sample (see rtt_sample for busy).
@(private)
ack_apply :: proc(cs: ^Chan_Set, ack_top, ack_mask, tx_seq: u64, now_ns: i64, busy: bool) {
	if ack_top == 0 { return }
	fresh := out_count(cs, ack_top, ack_mask)
	if ack_top > cs.peer_top {
		rtt_sample(cs, ack_top, tx_seq, now_ns, busy)
		cs.peer_top = ack_top
	}
	// Most packets that arrive tell of one or two of ours, or none.
	for left := fresh; left != 0; left &= left - 1 {
		i := intrinsics.count_trailing_zeros(left)
		if i >= ack_top { break }
		sent_acked(cs, ack_top - i)
	}
	if ack_mask >> 63 != 0 && ack_top > 64 { sent_acked(cs, ack_top - 64) } // past what fresh holds
}

// Our packet seq arrived: so did its reliable frames. Nothing when that is known.
@(private)
sent_acked :: #force_inline proc "contextless" (cs: ^Chan_Set, seq: u64) {
	e := &cs.sent[seq & u64(len(cs.sent) - 1)]
	if e.seq != seq { return }
	for r in e.refs[:e.nrefs] { ref_acked(cs, r) }
	e.nrefs = 0
	e.seq = 0
}

@(private)
ref_acked :: proc "contextless" (cs: ^Chan_Set, r: Ref) {
	c := &cs.chans[r.chan]
	m := &c.tx_msgs[r.msg % WINDOW]
	if !m.live || m.id != r.msg { return }
	m.mask |= u64(1) << uint(r.frag)
	if m.mask != (u64(1) << uint(m.nfrag)) - 1 { return }
	held_release(cs, m, true)
	if m.nfrag > 1 { c.tx_big -= 1 }
	if m.drains { cs.tx_drain -= 1 }
	for c.tx_base != c.tx_id && !c.tx_msgs[c.tx_base % WINDOW].live { c.tx_base += 1 }
}

// Whether the sent table slot for packet seq can take a new entry: free, or holding a packet
// the peer can no longer ack (more than 64 behind its newest ack).
@(private)
sent_usable :: #force_inline proc "contextless" (cs: ^Chan_Set, seq: u64) -> bool {
	e := &cs.sent[seq & u64(len(cs.sent) - 1)]
	return e.seq == 0 || e.nrefs == 0 || e.seq + 64 < cs.peer_top
}

// Receive --------------------------------------------------------------------------------------

@(private)
Frame :: struct {
	chan:   u8,
	frag:   bool,
	id:     u16,
	index:  u8,
	count:  u8,
	data:   []u8,
}

@(private)
frame_next :: proc "contextless" (p: []u8, off: ^int, nchan: int, f: ^Frame) -> (ok: bool) {
	rest := p[off^:]
	if len(rest) < FRAME_HEADER { return false }
	f.chan, f.frag = rest[0], rest[1] == 1
	if (int(f.chan) >= nchan && f.chan != CONTROL_CHANNEL) || rest[1] > 1 { return false }
	f.id = endian.unchecked_get_u16le(rest[2:])
	n := int(endian.unchecked_get_u16le(rest[4:]))
	h := FRAME_HEADER
	f.index, f.count = 0, 1
	if f.frag {
		if len(rest) < FRAME_FRAG_HEADER { return false }
		f.index, f.count = rest[6], rest[7]
		h = FRAME_FRAG_HEADER
		if f.count < 2 || int(f.count) > MAX_FRAGS || f.index >= f.count { return false }
		if f.index < f.count - 1 {
			if n != FRAG_BYTES { return false }
		} else if n < 1 || n > FRAG_BYTES { return false }
	} else if n > FRAG_BYTES { return false }
	if len(rest) < h + n { return false }
	f.data = rest[h:][:n]
	off^ += h + n
	return true
}

// newer: a is after b in u16 sequence space.
@(private)
newer :: #force_inline proc "contextless" (a, b: u16) -> bool {
	return a != b && a - b < 0x8000 // wraps: sequence space
}

// Send -----------------------------------------------------------------------------------------

@(private)
frag_count :: #force_inline proc "contextless" (n: int) -> int {
	return max(1, (n + FRAG_BYTES - 1) / FRAG_BYTES)
}

@(private)
frag_piece :: #force_inline proc "contextless" (data: []u8, f: int) -> []u8 {
	lo := f * FRAG_BYTES
	return data[lo:min(lo + FRAG_BYTES, len(data))]
}

@(private)
chan_send :: proc(e: ^Endpoint, ci: int, chan: int, data: []u8) -> Send_Result {
	conn := &e.conns[ci]
	cs := &conn.cs
	ch := &cs.chans[chan]
	nfrag := frag_count(len(data))
	if ch.kind != .Reliable {
		id := ch.tx_id
		ch.tx_id += 1 // wraps: sequence space
		for f in 0 ..< nfrag {
			if r := pkt_frame(e, ci, u8(chan), id, frag_piece(data, f), f, nfrag, false); r != .Ok { return r }
		}
		return .Ok
	}
	if ch.tx_id - ch.tx_base >= WINDOW { return .Window_Full } // wraps: sequence space
	if cs.nfree < nfrag { return .No_Memory }
	drains := nfrag == 1 && ch.tx_big == 0
	if !drains || cs.rx_big != 0 {
		// Leave the reserve free (see reserve_size). What drains counts as free until the peer's
		// fragmented head is waiting for it.
		have := cs.nfree
		if cs.rx_big == 0 { have += cs.tx_drain }
		if have < nfrag + min(reserve_left(cs), len(cs.chunk_free) - nfrag) { return .No_Memory }
	}
	// Every packet this message may need must have a usable sent table slot: the open packet (or
	// the next one) and one more per fragment, for when a packet fills up.
	first := conn.sess.tx_seq + 1
	if e.op.d != nil && e.op.ci == ci { first = e.op.seq }
	for k in 0 ..= u64(nfrag) {
		if !sent_usable(cs, first + k) { return .Table_Full }
	}
	id := ch.tx_id
	m := &ch.tx_msgs[id % WINDOW]
	m^ = {live = true, chan = u8(chan), nfrag = u8(nfrag), drains = drains, id = id, when_ns = e.now}
	m.last_len = u16(len(data) - (nfrag - 1) * FRAG_BYTES)
	for f in 0 ..< nfrag {
		k, _ := chunk_take(cs)
		m.chunks[f] = k
		copy(chunk(cs, k), frag_piece(data, f))
	}
	ch.tx_id += 1 // wraps: sequence space
	if nfrag > 1 { ch.tx_big += 1 }
	if drains { cs.tx_drain += 1 }
	// The message is stored: a frame that does not go out now goes out on resend.
	gen := conn.gen
	for f in 0 ..< nfrag {
		if pkt_frame(e, ci, u8(chan), id, held_piece(cs, m, f), f, nfrag, true) != .Ok { break }
	}
	return .Ok if conn.gen == gen else .Not_Connected
}

@(private)
held_piece :: #force_inline proc "contextless" (cs: ^Chan_Set, m: ^Held_Msg, f: int) -> []u8 {
	n := FRAG_BYTES if f < int(m.nfrag) - 1 else int(m.last_len)
	return chunk(cs, m.chunks[f])[:n]
}

// Resends every unacked fragment of reliable messages last sent 1.25 RTT + 10 ms ago. What drains
// and what may not go in packets of their own (see reserve_size).
@(private)
chan_resend :: proc(e: ^Endpoint, ci: int) {
	conn := &e.conns[ci]
	cs := &conn.cs
	gen := conn.gen
	wait := cs.srtt_ns * 5 / 4 + 10_000_000
	first, drains := true, false // the kind of message the open packet carries
	for i in 0 ..< cs.nchan {
		ch := &cs.chans[i]
		if ch.kind != .Reliable { continue }
		for id := ch.tx_base; id != ch.tx_id; id += 1 { // wraps: sequence space
			m := &ch.tx_msgs[id % WINDOW]
			if !m.live || m.id != id || e.now - m.when_ns < wait { continue }
			m.when_ns = e.now
			if first || m.drains != drains {
				if e.op.nrefs > 0 { pkt_end(e) }
				first, drains = false, m.drains
			}
			for f in 0 ..< int(m.nfrag) {
				if m.mask & (u64(1) << uint(f)) != 0 { continue }
				piece := held_piece(cs, m, f)
				if pkt_frame(e, ci, u8(i), id, piece, f, int(m.nfrag), true) != .Ok || conn.gen != gen { return }
				e.stats.resent_frags += 1
				e.stats.resent_bytes += len(piece)
			}
		}
	}
}

// Receive --------------------------------------------------------------------------------------

// The reserve: chunks kept for the head message (rx_next) of one reliable channel at a time, so a
// fragmented message can always complete. Without it two peers that fill their pools with unacked
// fragmented sends could not take in each other's, and so would never ack.
//
// A one-fragment head needs no chunk, it is delivered straight from the packet. So a send of one
// fragment with only such sends ahead of it in its channel always gets acked in the end: it drains,
// and its chunk counts as free for what follows. The rest leaves the reserve free: frames ahead of
// the head, always; our own sends that may not drain; and every send while the peer's head is known
// to be fragmented. Resends keep what drains out of packets with the rest (chan_resend): one frame
// without a chunk leaves its whole packet unacked. Unreliable reassembly may use the reserve,
// because the head can throw it out.
//
// A message of more than reserve_size fragments, possible only in a pool under 2 * MAX_FRAGS
// chunks, has no such guarantee.
@(private)
reserve_size :: #force_inline proc "contextless" (cs: ^Chan_Set) -> int {
	return min(MAX_FRAGS, len(cs.chunk_free) / 2)
}

// The part of the reserve its holder has not filled yet.
@(private)
reserve_left :: proc "contextless" (cs: ^Chan_Set) -> int {
	n := reserve_size(cs)
	if cs.rx_big == 0 { return n }
	ch := &cs.chans[cs.rx_big - 1]
	m := &ch.rx_msgs[ch.rx_next % WINDOW]
	return max(n, int(m.nfrag)) - int(intrinsics.count_ones(m.mask))
}

// Whether channel ch's head message is fragmented, as far as we have seen.
@(private)
head_big :: #force_inline proc "contextless" (ch: ^Chan) -> bool {
	if ch.kind != .Reliable { return false }
	m := &ch.rx_msgs[ch.rx_next % WINDOW]
	return m.live && m.nfrag > 1
}

// Channel c's head message is out: the next one is the head. The reserve passes on, in turn, to
// the next channel whose head is fragmented.
@(private)
head_advance :: proc "contextless" (cs: ^Chan_Set, c: int) {
	cs.chans[c].rx_next += 1 // wraps: sequence space
	if cs.rx_big == c + 1 {
		cs.rx_big = 0
		for i in 1 ..= cs.nchan {
			k := (c + i) % cs.nchan
			if head_big(&cs.chans[k]) { cs.rx_big = k + 1; return }
		}
	} else if cs.rx_big == 0 && head_big(&cs.chans[c]) {
		cs.rx_big = c + 1
	}
}

// Stores reliable frame f, whose id is in the window. False when there is no chunk for it: the
// packet must not be acked then. A fragment is remembered even so (the message is live with an
// empty mask), which is how our sends learn that the peer's head is fragmented.
@(private)
rel_store :: proc(e: ^Endpoint, cs: ^Chan_Set, f: ^Frame) -> bool {
	c := int(f.chan)
	ch := &cs.chans[c]
	m := &ch.rx_msgs[f.id % WINDOW]
	if m.live {
		if m.nfrag != f.count || m.mask & (u64(1) << uint(f.index)) != 0 { return true }
	} else if f.count > 1 {
		m^ = {live = true, chan = f.chan, nfrag = f.count, id = f.id}
		if cs.rx_big == 0 && f.id == ch.rx_next { cs.rx_big = c + 1 }
	}
	if cs.rx_big == c + 1 && f.id == ch.rx_next {
		for cs.nfree == 0 && reasm_drop_oldest(e, cs, nil) {}
		if cs.nfree == 0 { return false }
	} else if cs.nfree <= reserve_left(cs) {
		return false
	}
	if !m.live { m^ = {live = true, chan = f.chan, nfrag = 1, id = f.id} }
	k, _ := chunk_take(cs)
	m.chunks[f.index] = k
	copy(chunk(cs, k), f.data)
	m.mask |= u64(1) << uint(f.index)
	if f.index == f.count - 1 { m.last_len = u16(len(f.data)) }
	return true
}

// One message for the game. The callback may end the connection.
@(private)
message_in :: #force_inline proc(e: ^Endpoint, ci, channel: int, data: []u8) {
	h := handle_of(e, ci)
	if e.tap.on_message != nil && !e.closing {
		e.tap.on_message(e.tap.user, {conn = h, channel = channel, data = data, now_ns = e.now})
	}
	emit(e, {kind = .Message, conn = h, channel = channel, data = data})
}

// One decrypted data packet body: the ack block, then frames. busy: see rtt_sample.
@(private)
chan_receive :: proc(e: ^Endpoint, ci: int, seq: u64, body: []u8, busy := false) {
	conn := &e.conns[ci]
	cs := &conn.cs
	ack_top := endian.unchecked_get_u64le(body)
	ack_mask := endian.unchecked_get_u64le(body[8:])
	if ack_top > conn.sess.tx_seq { e.stats.bad_ack += 1; return }
	frames := body[ACK_BYTES:]
	// Pass 1: every frame well formed. A reliable id past the window is not one an honest peer
	// sends: it never has more than WINDOW messages open past the last one we delivered.
	reliable := false
	f: Frame
	for off := 0; off < len(frames); {
		if !frame_next(frames, &off, cs.nchan, &f) { e.stats.bad_frames += 1; return }
		if f.chan == CONTROL_CHANNEL {
			if !control_valid(&conn.sess, &f) { e.stats.control_bad += 1; return }
			continue
		}
		ch := &cs.chans[f.chan]
		if ch.kind == .Reliable {
			if d := f.id - ch.rx_next; d >= WINDOW && d < 0x8000 { e.stats.bad_frames += 1; return } // wraps: sequence space
			reliable = true
		}
	}
	// The acks count even when the frames find no room: they may free the very chunks that lack.
	ack_apply(cs, ack_top, ack_mask, conn.sess.tx_seq, e.now, busy)
	// Pass 2: store and deliver, frame by frame. A callback may send, which takes chunks, or end the
	// connection: stop when gen moves.
	gen := conn.gen
	stored := true
	for off := 0; off < len(frames); {
		frame_next(frames, &off, cs.nchan, &f)
		if f.chan == CONTROL_CHANNEL {
			rekey_answer(e, ci, endian.unchecked_get_u32le(f.data[1:]))
			if conn.gen != gen { return }
			continue
		}
		ch := &cs.chans[f.chan]
		switch ch.kind {
		case .Reliable:
			if f.id - ch.rx_next < WINDOW { // wraps: sequence space
				if f.id == ch.rx_next && f.count == 1 && !ch.rx_msgs[f.id % WINDOW].live {
					head_advance(cs, int(f.chan))
					message_in(e, ci, int(f.chan), f.data)
					if conn.gen != gen { return }
				} else if !rel_store(e, cs, &f) {
					e.stats.no_memory += 1
					stored = false
				}
			}
			// Deliver what is now in order.
			for {
				m := &ch.rx_msgs[ch.rx_next % WINDOW]
				if !m.live || m.mask != (u64(1) << uint(m.nfrag)) - 1 { break }
				msg := held_gather(cs, m, e.scratch)
				held_release(cs, m, false)
				head_advance(cs, int(f.chan))
				message_in(e, ci, int(f.chan), msg)
				if conn.gen != gen { return }
			}
		case .Unreliable, .Sequenced:
			msg := f.data
			if f.count > 1 {
				ok: bool
				if msg, ok = reasm_add(e, cs, &f); !ok { continue }
			}
			if ch.kind == .Sequenced {
				if ch.rx_have && !newer(f.id, ch.rx_last) { continue }
				ch.rx_have, ch.rx_last = true, f.id
			}
			message_in(e, ci, int(f.chan), msg)
			if conn.gen != gen { return }
		}
	}
	// Acked only when every reliable frame is delivered or stored. The ack block is written when a
	// packet is sealed, so a reply still open carries this one.
	if stored {
		ack_note(cs, seq)
		if reliable { cs.ack_due = true }
	}
}

// A control frame is a well-formed rekey request: unfragmented, msg id 0, CONTROL_BYTES, and the
// epoch the sender seals under now or the one before (a request it already answered).
@(private)
control_valid :: proc "contextless" (s: ^crypto.Session, f: ^Frame) -> bool {
	if f.frag || f.id != 0 || len(f.data) != CONTROL_BYTES || f.data[0] != CONTROL_REKEY { return false }
	epoch := endian.unchecked_get_u32le(f.data[1:])
	return epoch == s.tx_epoch || (s.tx_epoch > 0 && epoch == s.tx_epoch - 1)
}

// Frees the oldest reassembly but not; false when there is no other.
@(private)
reasm_drop_oldest :: proc "contextless" (e: ^Endpoint, cs: ^Chan_Set, but: ^Held_Msg) -> bool {
	old: ^Held_Msg
	for &m in cs.reasm {
		if m.live && &m != but && (old == nil || m.when_ns < old.when_ns) { old = &m }
	}
	if old == nil { return false }
	held_release(cs, old, false)
	e.stats.reasm_dropped += 1
	return true
}

// Adds an unreliable fragment; returns the whole message (in e.scratch) once complete. When its
// slots or the chunks run out, the oldest other reassembly goes.
@(private)
reasm_add :: proc(e: ^Endpoint, cs: ^Chan_Set, f: ^Frame) -> ([]u8, bool) {
	m, free: ^Held_Msg
	for &r in cs.reasm {
		if !r.live { free = &r } else if r.chan == f.chan && r.id == f.id { m = &r; break }
	}
	if m == nil {
		if free == nil {
			reasm_drop_oldest(e, cs, nil)
			for &r in cs.reasm { if !r.live { free = &r } }
		}
		m = free
		m^ = {live = true, chan = f.chan, nfrag = f.count, id = f.id, when_ns = e.now}
	} else if m.nfrag != f.count {
		e.stats.reasm_dropped += 1
		return nil, false
	}
	bit := u64(1) << uint(f.index)
	if m.mask & bit != 0 { return nil, false }
	for cs.nfree == 0 && reasm_drop_oldest(e, cs, m) {}
	if cs.nfree == 0 { e.stats.reasm_dropped += 1; return nil, false }
	k, _ := chunk_take(cs)
	m.chunks[f.index] = k
	copy(chunk(cs, k), f.data)
	m.mask |= bit
	if f.index == f.count - 1 { m.last_len = u16(len(f.data)) }
	if m.mask != (u64(1) << uint(m.nfrag)) - 1 { return nil, false }
	msg := held_gather(cs, m, e.scratch)
	held_release(cs, m, false)
	return msg, true
}

@(private)
reasm_expire :: proc(e: ^Endpoint, cs: ^Chan_Set) {
	for &m in cs.reasm {
		if m.live && e.now - m.when_ns >= REASM_EXPIRE_NS {
			held_release(cs, &m, false)
			e.stats.reasm_expired += 1
		}
	}
}
