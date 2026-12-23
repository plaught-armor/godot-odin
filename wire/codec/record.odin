package codec

// The recorder: one more peer of the server, with no client behind it. Each tick it gets every
// change, in one packet of any size, and counts it as applied at once. So a Client that applies
// server_record's packets in order, from any full snapshot on, holds the server's state of each of
// those ticks. Its max_message must be recorder_bytes: a packet may pass the network's cap.

import "core:mem"
import "../transport"

Recorder :: struct {
	peer:      Peer,
	out:       []u8, // the packet, room for every slot of every kind
	full_each: int, // ticks from one full snapshot to the next
	last_full: u32,
	stats:     Stats, // its packets', apart from the server's
}

// The most bytes a packet of server_record takes: what a reader's client_init needs as max_message.
// Never under FLY_OP_BITS an id: a peer's in-flight list, and so the ops of its packet, are its
// max_message over that, and a small kind's spawn takes less.
recorder_bytes :: proc "contextless" (codec: ^Codec, max_n: []int) -> int {
	ids := 0
	for n in max_n { ids += n }
	return (max(max_bits(codec, max_n), ids * FLY_OP_BITS) + 7) / 8
}

// A full snapshot every full_each ticks: where a reader can start.
recorder_init :: proc(s: ^Server, r: ^Recorder, full_each: int) -> bool {
	assert(full_each > 0, "wire: codec.recorder_init: full_each below 1")
	r^ = {full_each = full_each}
	err: mem.Allocator_Error
	r.out, err = make([]u8, recorder_bytes(s.codec, s.max_n), s.allocator)
	if err != nil || !peer_init(s, &r.peer, max_message = len(r.out)) {
		transport.logf(s.log, .Error, "wire: codec.recorder_init: out of memory")
		delete(r.out, s.allocator)
		r^ = {}
		return false
	}
	return true
}

recorder_destroy :: proc(s: ^Server, r: ^Recorder) {
	peer_destroy(s, &r.peer)
	delete(r.out, s.allocator)
	r^ = {}
}

// The packet of the newest captured tick, once a tick, valid until the next call. On the main
// thread, with no range of the tick running or unreplayed.
@(require_results)
server_record :: proc(s: ^Server, r: ^Recorder) -> (pkt: []u8, full: bool) {
	p := &r.peer
	assert(p.acked < s.tick, "wire: codec.server_record: twice in a tick, or before the first capture")
	wk := main_worker(s)
	out, stats := wk.out, wk.stats
	wk.out, wk.stats = r.out, &r.stats
	defer wk.out, wk.stats = out, stats
	if s.tick - r.last_full >= u32(r.full_each) && !p.need_full { full_next(s, wk, p) }
	pkt, full = encode_one(s, wk, p)
	if p.want_grow { fm_grow_peer(s, p) }
	if full { r.last_full = s.tick }
	ok := ack_one(s, wk, p, {newest = s.tick})
	assert(ok && len(pkt) > 0, "wire: codec.server_record: its own packet refused")
	return
}
