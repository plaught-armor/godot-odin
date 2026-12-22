package endpoint

import "core:testing"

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
	pkt_frame(&p.c, 0, chan, u16(id), data, frag, count, false)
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
	for id in 10 ..< 136 { raw(&p, id, b[:]) } // 126 of the 128 chunks
	step(&p, 3)
	testing.expect_value(t, cs.nfree, 2)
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
	testing.expect_value(t, cs.rx_need, 0)
	testing.expect_value(t, chunks_misowned(cs), 0)
	testing.expect_value(t, nlogged, 0)
}
