package codec

// Ack folds and encodes over ranges of clients, for a tick split across threads. Each thread
// takes one Worker (worker_init) and a range of peers no other thread has; while the ranges run,
// the server and every other peer are read only (a debug build counts the running ranges in the
// server, atomically). Then the main thread calls worker_replay on each
// worker in range order, which applies the hold counts and stats the ranges changed as the serial
// calls would have: the server ends bit-identical to server_ack then server_encode on each of the
// same peers in the same order. The server's allocator must be safe to call from those threads (the
// heap and the engine's are): a packet buffer or a log can grow there. The in-flight mask tables
// never grow there: worker_replay grows the ones that asked.

import "base:intrinsics"
import "core:mem"
import "../endpoint"
import "../transport"

// Makes a worker's scratch, sized for s. Free it with worker_destroy before server_destroy.
worker_init :: proc(s: ^Server, wk: ^Worker) -> bool {
	assert(len(s.codec.kinds) <= KINDS_MAX, "wire: codec.worker_init: more than KINDS_MAX kinds")
	wk^ = {}
	if !worker_scratch(s, wk) {
		worker_free(wk)
		return false
	}
	sum_n := s.view.sum_n
	lanes := 0
	for kd, k in s.codec.kinds { lanes += kd.fields * s.max_n[k] }
	errs: [6]mem.Allocator_Error
	wk.scratch, errs[0] = make([]Kind_Scratch, len(s.max_n), s.allocator)
	wk.lists, errs[1] = make([]u32, 3 * sum_n, s.allocator)
	wk.words, errs[2] = make([]u64, sum_n + len(s.bits), s.allocator)
	wk.out, errs[3] = make([]u8, endpoint.MAX_MESSAGE, s.allocator)
	wk.log, errs[4] = make([dynamic]u32, 0, sum_n, s.allocator)
	wk.lanes, errs[5] = make([]u32, lanes, s.allocator)
	for e in errs {
		if e != nil {
			worker_free(wk)
			return false
		}
	}
	la, at, ln := 0, 0, 0
	for n, k in s.max_n {
		f := s.codec.kinds[k].fields
		wk.scratch[k] = {s = wk.lists[la:][:n], d = wk.lists[la + n:][:n], c = wk.lists[la + 2 * n:][:n], masks = wk.words[at:][:n], lanes = wk.lanes[ln:][:f * n]}
		la += 3 * n
		ln += f * n
		at += n
	}
	wk.bits = wk.words[at:]
	wk.stats = &wk.own
	return true
}

worker_destroy :: proc(wk: ^Worker) {
	if wk.allocator.procedure != nil { worker_free(wk) }
}

// For each of peers in turn, on this thread with wk: folds acks[i] into peers[i] as server_ack
// does (an ack whose newest is 0 is none, and acks nil is none for every peer), then encodes it as
// server_encode does, while the peer is in cache. Its packet goes to the peer's pkt (nil for none,
// valid until its next encode) and pkt_full; a refused ack is counted, as in server_ack. False
// when a peer's packet buffer or wk's log could not grow: wk.failed is that peer's index in
// peers, the peers after it were not stepped (nor was that one, when it was the log), and the tick
// should stop. The hold counts are right all the same: worker_replay as ever.
server_step_range :: proc(s: ^Server, peers: []^Peer, acks: []Ack, wk: ^Worker) -> bool {
	assert(!wk.direct, "wire: codec.server_step_range: give it a worker from worker_init")
	assert(acks == nil || len(acks) == len(peers), "wire: codec.server_step_range: one ack per peer")
	wk.stats = &wk.own
	wk.range = peers
	when ODIN_DEBUG {
		intrinsics.atomic_add(&s.view.ranges, 1)
		if !wk.ranged { intrinsics.atomic_add(&s.view.unreplayed, 1) }
		wk.ranged = true
	}
	ok := true
	for p, i in peers {
		stepped := log_room(wk, p)
		if stepped {
			if acks != nil && acks[i].newest != 0 { ack_one(s, wk, p, acks[i]) }
			stepped = encode_into(s, wk, p)
		}
		if !stepped {
			wk.failed = i
			ok = false
			break
		}
	}
	when ODIN_DEBUG { intrinsics.atomic_sub(&s.view.ranges, 1) }
	return ok
}

// One peer's encode into its own buffer; false when the buffer could not grow.
@(private)
encode_into :: proc(s: ^Server, wk: ^Worker, p: ^Peer) -> bool {
	pkt, full := encode_one(s, wk, p)
	p.pkt, p.pkt_full = nil, full
	if pkt != nil {
		if len(p.out) < len(pkt) {
			delete(p.out, p.allocator)
			err: mem.Allocator_Error
			p.out, err = make([]u8, max(256, 1 << uint(64 - intrinsics.count_leading_zeros(u64(len(pkt) - 1)))), p.allocator)
			if err != nil {
				p.out = nil
				return false
			}
		}
		copy(p.out, pkt)
		p.pkt = p.out[:len(pkt)]
	}
	return true
}

// On the main thread, after the ranges: applies wk's hold changes and stats to s, in the order
// the range made them, grows the in-flight mask tables its peers asked to, and empties wk for the
// next one.
worker_replay :: proc(s: ^Server, wk: ^Worker) {
	assert(!wk.direct, "wire: codec.worker_replay: give it a worker from worker_init")
	holds := s.view.holds
	#no_bounds_check for e in wk.log {
		k, id := int(e >> 25 & 63), e & (1 << 25 - 1)
		if e >> 31 != 0 {
			hold_dec_now(s, k, id)
		} else {
			assert(holds[k][id] < max(u16), "wire: codec: more than 65535 clients hold one id")
			holds[k][id] += 1
		}
	}
	clear(&wk.log)
	for p in wk.range { if p.want_grow { fm_grow_peer(s, p) } }
	when ODIN_DEBUG {
		if wk.ranged { intrinsics.atomic_sub(&s.view.unreplayed, 1) }
		wk.ranged = false
	}
	wk.range = nil
	m := &s.view.main
	for &c, i in wk.refs {
		m.refs[i] += c
		c = 0
	}
	m.stale += wk.stale
	wk.stale = 0
	o := &wk.own
	st := &s.stats
	st.fulls += o.fulls
	st.deltas += o.deltas
	st.fragmented += o.fragmented
	st.bytes_out += o.bytes_out
	st.acks += o.acks
	st.bad_acks += o.bad_acks
	st.too_old += o.too_old
	st.owned_late += o.owned_late
	if o.owned_late > 0 { transport.logf(s.log, .Error, "wire: codec: %d owned ops could not go this tick", o.owned_late) }
	o^ = {}
	wk.failed = -1
}
