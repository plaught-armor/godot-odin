package endpoint

import "core:encoding/endian"
import "core:math/rand"
import "core:testing"
import "../transport"

// How many chunks are named other than exactly once, by the free list or by a held message.
@(private = "file")
chunks_misowned :: proc(cs: ^Chan_Set) -> int {
	seen: [4096]u8
	for k in cs.chunk_free[:cs.nfree] { seen[k] += 1 }
	hold :: proc(seen: []u8, m: ^Held_Msg, all: bool) {
		if !m.live { return }
		for f in 0 ..< int(m.nfrag) { if all || m.mask & (u64(1) << uint(f)) != 0 { seen[m.chunks[f]] += 1 } }
	}
	for &ch in cs.chans[:cs.nchan] {
		for &m in ch.rx_msgs { hold(seen[:], &m, false) }
		for &m in ch.tx_msgs { hold(seen[:], &m, true) }
	}
	for &m in cs.reasm { hold(seen[:], &m, false) }
	bad := 0
	for n in seen[:len(cs.chunk_free)] { if n != 1 { bad += 1 } }
	return bad
}

// One frame from the client on channel chan, as a hostile client could write it.
@(private = "file")
raw :: proc(p: ^Pair, id: int, data: []u8, chan: u8 = 0, frag := 0, count := 1) {
	pkt_frame(&p.c, 0, chan, u16(id), data, frag, count, false) // wraps: sequence space
}

// Ids past the window in a packet that also moves the window: refused whole, so pass 2 never stores
// a frame pass 1 did not count.
@(test)
test_chan_id_past_window :: proc(t: ^testing.T) {
	p: Pair
	testing.expect(t, pair_open(&p, {channels = CHANS[:]}, {channels = CHANS[:]}))
	defer pair_close(&p)
	testing.expect(t, pair_connect(t, &p))
	cs := &p.s.conns[conn_of(&p.s, p.rs.conn)].cs
	b: [100]u8
	for id in 10 ..< 136 { raw(&p, id, b[:]) }
	step(&p, 3)
	testing.expect_value(t, cs.nfree, MAX_FRAGS) // the reserve: the rest found no chunk
	flush(&p.c, p.now)
	raw(&p, 0, b[:])
	raw(&p, 256, b[:])
	raw(&p, 7, b[:10], 1, 1, 2)
	raw(&p, 2, b[:])
	step(&p, 3)
	testing.expect_value(t, p.s.stats.bad_frames, 1)
	testing.expect_value(t, len(p.rs.msgs), 0)
	testing.expect_value(t, chunks_misowned(cs), 0)
	testing.expect_value(t, nlogged, 0)
}

// The window's edges: base + 255 is the last good id, base + 256 and base + 0x7FFF are refused,
// base + 0x8000 and base - 1 are old ones, dropped without a word.
@(test)
test_chan_window_edges :: proc(t: ^testing.T) {
	Edge :: struct { d: int, bad: int, used: int }
	for base in ([2]int{0, 3}) {
		for x in ([?]Edge{{255, 0, 1}, {256, 1, 0}, {0x7FFF, 1, 0}, {0x8000, 0, 0}, {0xFFFF, 0, 0}}) {
			p: Pair
			testing.expect(t, pair_open(&p, {channels = CHANS[:]}, {channels = CHANS[:]}))
			defer pair_close(&p)
			testing.expect(t, pair_connect(t, &p))
			cs := &p.s.conns[conn_of(&p.s, p.rs.conn)].cs
			b: [10]u8
			for id in 0 ..< base { raw(&p, id, b[:]) }
			raw(&p, 0, b[:0], 1) // something else in the packet, in front of the edge
			flush(&p.c, p.now)
			raw(&p, base + x.d, b[:])
			step(&p, 3)
			testing.expectf(t, len(p.rs.msgs) == base + 1, "base %d d %d: %d messages", base, x.d, len(p.rs.msgs))
			testing.expectf(t, p.s.stats.bad_frames == x.bad, "base %d d %d: bad_frames %d", base, x.d, p.s.stats.bad_frames)
			testing.expectf(t, len(cs.chunk_free) - cs.nfree == x.used, "base %d d %d: %d chunks held", base, x.d, len(cs.chunk_free) - cs.nfree)
			testing.expect_value(t, chunks_misowned(cs), 0)
		}
	}
}

// Answers every message with reliable sends until the endpoint refuses one.
@(private = "file")
Greedy :: struct {
	rec:  Rec,
	sent: int,
	last: Send_Result,
}

// A callback that fills the pool while the rest of its packet still has to be stored: the sends stop
// where the packet's own chunks start, and every message of the packet arrives.
@(test)
test_chan_callback_fills_pool :: proc(t: ^testing.T) {
	p: Pair
	testing.expect(t, pair_open(&p, {channels = CHANS[:], chunks_per_conn = 16}, {channels = CHANS[:]}))
	defer pair_close(&p)
	testing.expect(t, pair_connect(t, &p))
	g: Greedy
	defer rec_free(&g.rec)
	p.s.cfg.user = &g
	p.s.cfg.on_event = proc(user: rawptr, e: ^Endpoint, ev: Event) {
		g := (^Greedy)(user)
		record(&g.rec, e, ev)
		if ev.kind != .Message { return }
		d: [100]u8
		for {
			g.last = send(e, ev.conn, 0, d[:], e.now)
			if g.last != .Ok { break }
			g.sent += 1
		}
	}
	h, _ := server(&p.c)
	for i in 0 ..< 8 {
		b := [1]u8{u8(i)}
		testing.expect_value(t, send(&p.c, h, 0, b[:], p.now), Send_Result.Ok)
	}
	flush(&p.c, p.now)
	poll(&p.s, p.now)
	cs := &p.s.conns[conn_of(&p.s, p.rs.conn)].cs
	testing.expect_value(t, g.last, Send_Result.No_Memory)
	testing.expect_value(t, g.sent, 16)
	testing.expect_value(t, len(g.rec.msgs), 8)
	for m, i in g.rec.msgs { testing.expect_value(t, m.data[0], u8(i)) }
	testing.expect_value(t, chunks_misowned(cs), 0)
	testing.expect_value(t, nlogged, 0)
}

// Chunk pool stalls --------------------------------------------------------------------------

// Everything still held for reliable messages after a quiet end: nothing may be.
@(private = "file")
expect_drained :: proc(t: ^testing.T, e: ^Endpoint, conn: Conn_Handle, loc := #caller_location) {
	cs := &e.conns[conn_of(e, conn)].cs
	testing.expect_value(t, cs.nfree, len(cs.chunk_free), loc = loc)
	testing.expect_value(t, cs.tx_drain, 0, loc = loc)
	testing.expect_value(t, cs.rx_big, 0, loc = loc)
	testing.expect_value(t, chunks_misowned(cs), 0, loc = loc)
}

// Sends size bytes on channel chan until refused; returns how many went.
@(private = "file")
fill :: proc(e: ^Endpoint, h: Conn_Handle, chan, size: int, now: i64) -> int {
	@(thread_local) buf: [MAX_MESSAGE]u8
	for n := 0; ; n += 1 { if send(e, h, chan, buf[:size], now) != .Ok { return n } }
}

// Both sides fill their pools with unacked sends in the same tick, then a fragmented message from
// each has to get through. sizes: what the pools are filled with.
@(test)
test_chan_both_full :: proc(t: ^testing.T) {
	Case :: struct { chunks, a, b, big: int }
	for x in ([?]Case{
		{128, 1000, 1000, 50_000}, // full of small sends when the fragmented ones start
		{128, 1000, 60_000, 60_000}, // one side small, the other fragmented
		{128, 60_000, 60_000, 60_000}, // both fragmented in the same tick
		{128, 2000, 2000, 60_000},
		{128, 1, 2000, 60_000},
		{16, 1000, 1000, 8 * FRAG_BYTES},
		{16, 8 * FRAG_BYTES, 8 * FRAG_BYTES, 8 * FRAG_BYTES},
		{16, 10, 2000, 8 * FRAG_BYTES},
	}) {
		p: Pair
		cfg := Config{channels = CHANS[:], chunks_per_conn = x.chunks}
		testing.expect(t, pair_open(&p, cfg, cfg))
		defer pair_close(&p)
		testing.expect(t, pair_connect(t, &p))
		h, _ := server(&p.c)
		n := fill(&p.c, h, 0, x.a, p.now)
		m := fill(&p.s, p.rs.conn, 0, x.b, p.now)
		testing.expect(t, n > 0 && m > 0)
		big := make([]u8, x.big)
		defer delete(big)
		cdone, sdone := false, false
		for _ in 0 ..< 5000 {
			if !cdone { cdone = send(&p.c, h, 0, big, p.now) == .Ok; if cdone { n += 1 } }
			if !sdone { sdone = send(&p.s, p.rs.conn, 0, big, p.now) == .Ok; if sdone { m += 1 } }
			step(&p, 1)
		}
		testing.expectf(t, cdone && sdone, "%v: fragmented sends taken: client %v server %v", x, cdone, sdone)
		testing.expectf(t, len(p.rs.msgs) == n && len(p.rc.msgs) == m, "%v: server got %d of %d, client %d of %d", x, len(p.rs.msgs), n, len(p.rc.msgs), m)
		expect_drained(t, &p.s, p.rs.conn)
		expect_drained(t, &p.c, h)
	}
}

// One lost packet, then steady one-way traffic: what comes after the gap fills the receiver's pool,
// and the resent head has to get in all the same.
@(test)
test_chan_one_loss :: proc(t: ^testing.T) {
	for x in ([?][2]int{{4, 100}, {20, 100}, {9, 1000}, {20, 1000}, {3, 3000}}) {
		p: Pair
		cfg := Config{channels = CHANS[:]}
		testing.expect(t, pair_open(&p, cfg, cfg))
		defer pair_close(&p)
		testing.expect(t, pair_connect(t, &p))
		h, _ := server(&p.c)
		buf: [3000]u8
		b := buf[:x[1]]
		testing.expect_value(t, send(&p.c, h, 0, b, p.now), Send_Result.Ok)
		flush(&p.c, p.now)
		transport.recv_batch(&p.s.t, p.now)
		transport.recv_done(&p.s.t)
		sent := 1
		for _ in 0 ..< 400 {
			for _ in 0 ..< x[0] { if send(&p.c, h, 0, b, p.now) == .Ok { sent += 1 } }
			step(&p, 1)
		}
		step(&p, 5000)
		testing.expectf(t, len(p.rs.msgs) == sent, "%v: %d of %d", x, len(p.rs.msgs), sent)
		expect_drained(t, &p.s, p.rs.conn)
	}
}

// Both sides hold a fragmented message whose short last fragment shares a packet with small sends of
// another channel, and those small sends have the rest of the pool. The fragments get in only once
// the small sends are acked, so these must not wait for the packet they share.
@(test)
test_chan_shared_packet :: proc(t: ^testing.T) {
	p: Pair
	cfg := Config{channels = RELS[:2], chunks_per_conn = 16}
	testing.expect(t, pair_open(&p, cfg, cfg))
	defer pair_close(&p)
	testing.expect(t, pair_connect(t, &p))
	h, _ := server(&p.c)
	b: [7 * FRAG_BYTES + 10]u8
	for i in 0 ..< 2 {
		e, to := &p.c if i == 0 else &p.s, h if i == 0 else p.rs.conn
		testing.expect_value(t, send(e, to, 0, b[:], p.now), Send_Result.Ok)
		testing.expect_value(t, fill(e, to, 1, 10, p.now), 8)
	}
	step(&p, 2000)
	testing.expect_value(t, len(p.rs.msgs), 9)
	testing.expect_value(t, len(p.rc.msgs), 9)
	expect_drained(t, &p.s, p.rs.conn)
	expect_drained(t, &p.c, h)
}

// One side sends small messages without end. Neither the peer's fragmented message nor its own may
// starve. (With its pool full of them its own cannot get in: that is for the sender to see to.)
@(test)
test_chan_small_without_end :: proc(t: ^testing.T) {
	for ms in ([?]i64{1, 7, 20}) { for rate in ([?]int{2, 1000}) {
		p: Pair
		cfg := Config{channels = CHANS[:]}
		cfg.transport.cond = {enabled = true, latency_ns = ms * 1_000_000, seed = 1, capacity = 8192}
		testing.expect(t, pair_open(&p, cfg, cfg))
		defer pair_close(&p)
		testing.expect(t, pair_connect(t, &p))
		h, _ := server(&p.c)
		@(thread_local) big: [MAX_MESSAGE]u8
		small: [10]u8
		peers, mine, got_peers, got_mine := false, false, false, false
		for i in 0 ..< 300 {
			for _ in 0 ..< rate { if send(&p.c, h, 0, small[:], p.now) != .Ok { break } }
			if i >= 100 && !peers { peers = send(&p.s, p.rs.conn, 0, big[:], p.now) == .Ok }
			if i >= 200 && !mine { mine = send(&p.c, h, 0, big[:], p.now) == .Ok }
			if i == 200 { got_peers = len(p.rc.msgs) == 1 }
			step(&p, 1, 5_000_000)
		}
		for m in p.rs.msgs { got_mine |= len(m.data) == MAX_MESSAGE }
		testing.expectf(t, got_peers, "%d ms, %d a tick: the peer's message is not in after 100 ticks (taken %v)", ms, rate, peers)
		testing.expectf(t, got_mine || rate == 1000, "%d ms, %d a tick: our own is not in after 100 ticks (taken %v)", ms, rate, mine)
	} }
}

@(private = "file")
RELS := [MAX_CHANNELS]Channel_Kind{0 ..< MAX_CHANNELS = .Reliable}

// Two channels whose fragmented heads arrive interleaved, in a pool that holds one and a half: the
// first keeps the reserve until it is whole, then the other has it.
@(test)
test_chan_reserve_turns :: proc(t: ^testing.T) {
	p: Pair
	testing.expect(t, pair_open(&p, {channels = RELS[:2], chunks_per_conn = 16}, {channels = RELS[:2], chunks_per_conn = 64}))
	defer pair_close(&p)
	testing.expect(t, pair_connect(t, &p))
	h, _ := server(&p.c)
	cs := &p.s.conns[conn_of(&p.s, p.rs.conn)].cs
	b: [8 * FRAG_BYTES]u8
	// Frames ahead of both heads take what is not reserved.
	for id in 1 ..= 6 { for c in 0 ..< 2 { raw(&p, id, b[:10], u8(c)) } }
	flush(&p.c, p.now)
	step(&p, 1)
	testing.expect_value(t, cs.nfree, 8)
	for f in 0 ..< 8 { for c in 0 ..< 2 { raw(&p, 0, b[:FRAG_BYTES], u8(c), f, 8) } }
	flush(&p.c, p.now)
	step(&p, 1)
	testing.expect_value(t, len(p.rs.msgs), 5) // channel 0's head and the four stored behind it
	testing.expect_value(t, cs.rx_big, 2)
	for f in 0 ..< 8 { raw(&p, 0, b[:FRAG_BYTES], 1, f, 8) }
	step(&p, 1)
	testing.expect_value(t, len(p.rs.msgs), 10)
	testing.expect_value(t, cs.rx_big, 0)
	testing.expect_value(t, chunks_misowned(cs), 0)

	// The holder's connection closes halfway: the next one in the slot starts with a whole pool.
	for f in 0 ..< 3 { raw(&p, 5, b[:FRAG_BYTES], 1, f, 8) }
	step(&p, 1)
	testing.expect_value(t, cs.rx_big, 2)
	slot := conn_of(&p.s, p.rs.conn)
	disconnect(&p.c, h, p.now)
	step(&p, 5)
	testing.expect_value(t, conn_count(&p.s), 0)
	testing.expect(t, pair_connect(t, &p))
	testing.expect_value(t, conn_of(&p.s, p.rs.conn), slot)
	expect_drained(t, &p.s, p.rs.conn)
}

// When the chunks run out the oldest unreliable reassembly makes room: for a newer one, and for
// the reliable head.
@(test)
test_reasm_makes_room :: proc(t: ^testing.T) {
	p: Pair
	testing.expect(t, pair_open(&p, {channels = CHANS[:], chunks_per_conn = 16}, {channels = CHANS[:]}))
	defer pair_close(&p)
	testing.expect(t, pair_connect(t, &p))
	cs := &p.s.conns[conn_of(&p.s, p.rs.conn)].cs
	b: [FRAG_BYTES]u8
	for f in 0 ..< 12 { raw(&p, 1, b[:], 1, f, 13) } // never finished
	step(&p, 2)
	testing.expect_value(t, cs.nfree, 4)
	for f in 0 ..< 13 { raw(&p, 2, b[:], 1, f, 13) }
	step(&p, 2)
	testing.expect_value(t, len(p.rs.msgs), 1)
	testing.expect_value(t, p.s.stats.reasm_dropped, 1)
	testing.expect_value(t, cs.nfree, 16)
	for f in 0 ..< 16 { raw(&p, 3, b[:], 1, f, 17) }
	step(&p, 2)
	testing.expect_value(t, cs.nfree, 0)
	for f in 0 ..< 8 { raw(&p, 0, b[:], 0, f, 8) }
	step(&p, 2)
	testing.expect_value(t, len(p.rs.msgs), 2)
	testing.expect_value(t, p.s.stats.reasm_dropped, 2)
	testing.expect_value(t, p.s.stats.no_memory, 0)
	testing.expect_value(t, cs.nfree, 16)
	testing.expect_value(t, chunks_misowned(cs), 0)
}

// A side of the storm: what it sent and got per channel.
@(private = "file")
Storm :: struct {
	sent, got: [MAX_CHANNELS]u32,
	bad:       int,
	reply:     int, // percent of messages answered from the callback
	kinds:     []Channel_Kind,
	big:       int, // most fragments in a message
}

@(private = "file")
storm_send :: proc(x: ^Storm, e: ^Endpoint, h: Conn_Handle, now: i64) -> bool {
	@(thread_local) buf: [MAX_MESSAGE]u8
	c := rand.int_max(len(x.kinds))
	n := 4 + rand.int_max(60)
	switch rand.int_max(4) {
	case 0: n = 4 + rand.int_max(FRAG_BYTES - 3)
	case 1: if x.big > 1 { n = min(MAX_MESSAGE, (1 + rand.int_max(x.big - 1)) * FRAG_BYTES + 1 + rand.int_max(FRAG_BYTES)) }
	}
	endian.unchecked_put_u32le(buf[:], x.sent[c])
	buf[n - 1] = u8(x.sent[c]) if n > 4 else buf[n - 1]
	if send(e, h, c, buf[:n], now) != .Ok { return false }
	if x.kinds[c] == .Reliable { x.sent[c] += 1 }
	return true
}

@(private = "file")
storm_event :: proc(user: rawptr, e: ^Endpoint, ev: Event) {
	x := (^Storm)(user)
	if ev.kind == .Disconnected || ev.kind == .Timed_Out { x.bad += 1 }
	if ev.kind != .Message { return }
	if x.kinds[ev.channel] == .Reliable {
		if endian.unchecked_get_u32le(ev.data) != x.got[ev.channel] { x.bad += 1 }
		x.got[ev.channel] += 1
	}
	if rand.int_max(100) < x.reply { storm_send(x, e, ev.conn, e.now) }
}

// Random pools, channels, sizes and loss, with sends from callbacks: both sides fill up in the same
// tick, keep sending for a while, then stop. Every reliable message must arrive, in order.
@(test)
test_chan_storm :: proc(t: ^testing.T) {
	CASES :: #config(WIRE_STORM_CASES, 60)
	SEED :: #config(WIRE_STORM_SEED, 0)
	pools := [?]int{2, 3, 8, 16, 17, 40, 64, 128, 128, 300}
	for case_n in 0 ..< CASES {
		rand.reset(u64(SEED + case_n))
		kinds := RELS
		nchan := 1 + rand.int_max(MAX_CHANNELS)
		for &k in kinds[1:] { if rand.int_max(4) == 0 { k = Channel_Kind(rand.int_max(2)) } }
		sp, cp := rand.choice(pools[:]), rand.choice(pools[:])
		if rand.int_max(2) == 0 { cp = sp }
		cond := transport.Conditioner_Config{enabled = true, loss_permille = rand.int_max(3) * 100, dup_permille = 20, latency_ns = i64(1 + rand.int_max(40)) * 1_000_000, jitter_ns = 3_000_000, seed = u64(SEED + case_n + 1), capacity = 8192}
		p: Pair
		defer pair_close(&p)
		scfg := Config{channels = kinds[:nchan], chunks_per_conn = sp}
		ccfg := Config{channels = kinds[:nchan], chunks_per_conn = cp}
		scfg.transport.cond, ccfg.transport.cond = cond, cond
		if !testing.expect(t, pair_open(&p, scfg, ccfg)) { return }
		ok := false
		for _ in 0 ..< 20 {
			connect(&p.c, srv(&p), nil, p.now) // gives up after 5 s, which loss alone can cause
			for _ in 0 ..< 6_000 {
				step(&p, 1)
				ci := conn_of(&p.s, p.rs.conn)
				ok = p.c.conns[0].state == .Connected && ci >= 0 && p.s.conns[ci].id == p.c.conns[0].id
				if ok { break }
			}
			if ok { break }
		}
		if !testing.expectf(t, ok, "case %d: no connection", case_n) { return }
		hc, _ := server(&p.c)
		hs := p.rs.conn
		big := max(1, min(MAX_FRAGS, sp / 2, cp / 2))
		reply := rand.int_max(3) * 40
		xs, xc: Storm
		xs = {kinds = kinds[:nchan], big = big, reply = reply}
		xc = xs
		p.s.cfg.on_event, p.s.cfg.user = storm_event, &xs
		p.c.cfg.on_event, p.c.cfg.user = storm_event, &xc
		scs, ccs := &p.s.conns[conn_of(&p.s, hs)].cs, &p.c.conns[conn_of(&p.c, hc)].cs
		for _ in 0 ..< 200 { storm_send(&xc, &p.c, hc, p.now); storm_send(&xs, &p.s, hs, p.now) }
		rate := rand.int_max(6)
		mis := 0
		for _ in 0 ..< 100 {
			for _ in 0 ..< rate { storm_send(&xc, &p.c, hc, p.now); storm_send(&xs, &p.s, hs, p.now) }
			step(&p, 1, 5_000_000)
			mis += chunks_misowned(scs) + chunks_misowned(ccs)
		}
		xs.reply, xc.reply = 0, 0
		for _ in 0 ..< 30_000 {
			step(&p, 1, 5_000_000)
			if xs.got == xc.sent && xc.got == xs.sent && scs.nfree == sp && ccs.nfree == cp { break }
		}
		good := xs.got == xc.sent && xc.got == xs.sent && xs.bad + xc.bad + mis == 0
		testing.expectf(t, good, "case %d pools %d %d chans %v big %d loss %d: client sent %v server got %v, server sent %v client got %v, bad %d %d, misowned %d",
			case_n, sp, cp, kinds[:nchan], big, cond.loss_permille, xc.sent[:nchan], xs.got[:nchan], xs.sent[:nchan], xc.got[:nchan], xs.bad, xc.bad, mis)
		testing.expectf(t, scs.nfree == sp && ccs.nfree == cp && scs.tx_drain + ccs.tx_drain + scs.rx_big + ccs.rx_big == 0, "case %d: free %d of %d, %d of %d", case_n, scs.nfree, sp, ccs.nfree, cp)
		if !good { return }
	}
}

// A packet of which one frame is delivered and the next finds no chunk is not acked. Sent again, it
// delivers only what was missing.
@(test)
test_chan_half_stored :: proc(t: ^testing.T) {
	p: Pair
	testing.expect(t, pair_open(&p, {channels = RELS[:2], chunks_per_conn = 16}, {channels = RELS[:2]}))
	defer pair_close(&p)
	testing.expect(t, pair_connect(t, &p))
	cs := &p.s.conns[conn_of(&p.s, p.rs.conn)].cs
	b: [FRAG_BYTES]u8
	for id in 1 ..= 8 { raw(&p, id, b[:10], 1) } // all that may be stored ahead of channel 1's head
	flush(&p.c, p.now)
	step(&p, 1)
	testing.expect_value(t, cs.nfree, 8)
	top := cs.rx_top
	twice :: proc(p: ^Pair) {
		one, two := [1]u8{1}, [1]u8{2}
		raw(p, 0, one[:], 0)
		raw(p, 9, two[:], 1)
		flush(&p.c, p.now)
		poll(&p.s, p.now)
	}
	twice(&p)
	testing.expect_value(t, len(p.rs.msgs), 1)
	testing.expect_value(t, p.s.stats.no_memory, 1)
	testing.expect_value(t, cs.rx_top, top)
	testing.expect(t, !cs.ack_due)
	raw(&p, 0, b[:10], 1) // the gap closes, nine messages go out and room comes back
	flush(&p.c, p.now)
	poll(&p.s, p.now)
	testing.expect_value(t, len(p.rs.msgs), 10)
	top = cs.rx_top
	twice(&p)
	testing.expect_value(t, len(p.rs.msgs), 11)
	testing.expect_value(t, p.rs.msgs[0].chan, 0)
	testing.expect_value(t, p.rs.msgs[10].chan, 1)
	testing.expect_value(t, p.rs.msgs[10].data[0], 2)
	testing.expect_value(t, cs.rx_top, top + 1)
	testing.expect_value(t, chunks_misowned(cs), 0)
}

// A callback closes the connection in the middle of a packet: nothing more of it is delivered or
// stored, whether the message came straight from the packet or out of the pool.
@(test)
test_chan_close_in_packet :: proc(t: ^testing.T) {
	for stored in ([2]bool{false, true}) {
		p: Pair
		testing.expect(t, pair_open(&p, {channels = CHANS[:]}, {channels = CHANS[:]}))
		defer pair_close(&p)
		testing.expect(t, pair_connect(t, &p))
		ci := conn_of(&p.s, p.rs.conn)
		cs := &p.s.conns[ci].cs
		b: [10]u8
		if stored { raw(&p, 1, b[:]); raw(&p, 2, b[:]); raw(&p, 5, b[:]); step(&p, 1) }
		p.s.cfg.on_event = proc(user: rawptr, e: ^Endpoint, ev: Event) {
			r := (^Rec)(user)
			record(r, e, ev)
			if ev.kind == .Message && len(r.msgs) == 2 { disconnect(e, ev.conn, e.now) }
		}
		raw(&p, 0, b[:])
		raw(&p, 3, b[:])
		raw(&p, 1, b[:])
		raw(&p, 0, b[:], 1)
		raw(&p, 9, b[:])
		flush(&p.c, p.now)
		poll(&p.s, p.now)
		testing.expect_value(t, len(p.rs.msgs), 2)
		testing.expect_value(t, conn_count(&p.s), 0)
		testing.expect_value(t, cs.nfree, len(cs.chunk_free))
		testing.expect_value(t, cs.rx_top, 0)
		testing.expect(t, !cs.ack_due)
		testing.expect_value(t, chunks_misowned(cs), 0)
	}
}
