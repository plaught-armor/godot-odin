package endpoint

import "core:math/rand"
import "core:testing"

// out_count against a plain account of which packets the peer has: every packet that the acks tell
// of is counted once it is 64 behind, as what it is, and none that they do not.
@(test)
test_link_out_count :: proc(t: ^testing.T) {
	N :: 4000
	rand.reset(77)
	for round in 0 ..< 40 {
		lose, silent := f32(round % 5) * 0.1, f32(round / 5) * 0.12 // of packets, and of acks
		cs: Chan_Set
		came: [N + 1]bool
		told: [N + 1]enum u8 {Nothing, Missing, Here} // by the acks while it was among the 64 newest
		skip := u64(round * 7 % 300)
		cs.out_skip = skip
		newest, prev: u64
		for seq in u64(1) ..= N {
			// Now and then an outage of the acks, longer than the window.
			quiet := seq / 200 % 4 == 3 && seq % 200 < 90
			if rand.float32() >= lose { came[seq], newest = true, seq }
			late := seq - min(seq, 1 + u64(rand.int_max(80)))
			if late > 0 && !came[late] && rand.int_max(20) == 0 { came[late] = true }
			if newest == 0 || quiet || rand.float32() < silent { continue }
			mask: u64
			for i in u64(1) ..= 64 { if i < newest && came[newest - i] { mask |= 1 << (i - 1) } }
			out_count(&cs, newest, mask)
			if newest > prev { cs.peer_top = newest }
			for i in u64(0) ..< min(64, newest) { told[newest - i] = .Here if came[newest - i] else .Missing }
			prev = newest
		}
		// The last window is still open. Move it out with an ack far on.
		acked, lost := cs.out_acked, cs.out_lost
		out_count(&cs, prev + 1000, 0)
		testing.expect(t, cs.out_acked + cs.out_lost - acked - lost <= 64)
		here, missing := 0, 0
		for v, seq in told {
			if u64(seq) <= skip { continue }
			switch v {
			case .Here: here += 1
			case .Missing: missing += 1
			case .Nothing:
			}
		}
		testing.expect_value(t, cs.out_acked, here)
		testing.expect_value(t, cs.out_lost, missing)
		testing.expect(t, here > 2000 && (missing > 100) == (lose > 0))
	}
}

// Every packet an ack tells of frees its place in the table of sent ones, whatever order the acks
// come in, and no other packet does.
@(test)
test_link_ack_frees :: proc(t: ^testing.T) {
	N :: 3000
	KEPT :: 256
	Ack :: struct {
		top, mask: u64,
	}
	rand.reset(78)
	for round in 0 ..< 30 {
		lose, silent := f32(round % 5) * 0.1, f32(round / 5) * 0.15 // of packets, and of acks
		sent: [KEPT]Sent
		cs := Chan_Set{sent = sent[:]}
		came, told: [N + 1]bool
		held: [40]Ack // acks under way, to come late and out of order
		newest: u64
		freed := 0
		for seq in u64(1) ..= N {
			sent[seq % KEPT].seq = seq
			if rand.float32() >= lose { came[seq], newest = true, seq }
			if late := seq - min(seq, 1 + u64(rand.int_max(80))); late > 0 && rand.int_max(20) == 0 { came[late] = true; newest = max(newest, late) }
			if newest == 0 || rand.float32() < silent { continue }
			ack := Ack{top = newest}
			for i in u64(1) ..= 64 { if i < newest && came[newest - i] { ack.mask |= 1 << (i - 1) } }
			if rand.int_max(3) == 0 {
				h := &held[rand.int_max(len(held))]
				ack, h^ = h^, ack
			}
			if ack.top == 0 { continue }
			ack_apply(&cs, ack.top, ack.mask, seq, 0, false)
			told[ack.top] = true
			for i in u64(1) ..= 64 { if ack.mask & (1 << (i - 1)) != 0 { told[ack.top - i] = true } }
			for back in 0 ..< min(KEPT, seq) {
				s := seq - back
				if !testing.expectf(t, sent[s % KEPT].seq == (0 if told[s] else s), "round %d: after packet %d, packet %d is %v", round, seq, s, told[s]) { return }
			}
		}
		for x in told { freed += int(x) }
		testing.expect(t, freed > N / 3)
	}
}

@(private)
Tapped :: struct {
	n:     [2][4]int, // by sent, channel
	bytes: [2]int,
	bad:   int, // not the pattern of its place
	conn:  Conn_Handle,
	order: [dynamic]int, // of the messages received: events seen before each
	rec:   ^Rec,
}

@(private)
tap_note :: proc(user: rawptr, m: Tap_Message) {
	x := (^Tapped)(user)
	x.n[int(m.sent)][m.channel] += 1
	x.bytes[int(m.sent)] += len(m.data)
	x.conn = m.conn
	if m.now_ns == 0 { x.bad += 1 }
	if !m.sent {
		append(&x.order, len(x.rec.msgs))
	}
}

// Both ends count the same packets and bytes, each sees the loss of its link, and a tap gets every
// message once, resent or not.
@(test)
test_link_counts :: proc(t: ^testing.T) {
	p: Pair
	cfg := Config{channels = CHANS[:]}
	testing.expect(t, pair_open(&p, cfg, cfg))
	defer pair_close(&p)
	testing.expect(t, pair_connect(t, &p))
	ts, tc := Tapped{rec = &p.rs}, Tapped{rec = &p.rc}
	defer { delete(ts.order); delete(tc.order) }
	p.s.tap, p.c.tap = {tap_note, &ts}, {tap_note, &tc}
	h, _ := server(&p.c)
	buf: [3 * FRAG_BYTES]u8
	N :: 400
	sent := 0
	for i in 0 ..< N {
		big := pattern(buf[:], i, 2 * FRAG_BYTES + 9 if i % 50 == 0 else 40)
		testing.expect_value(t, send(&p.c, h, 0, big, p.now), Send_Result.Ok)
		testing.expect_value(t, send(&p.c, h, 1, big[:20], p.now), Send_Result.Ok)
		testing.expect_value(t, send(&p.s, p.rs.conn, 1, big[:30], p.now), Send_Result.Ok)
		sent += len(big) + 20
		step(&p, 1, 16_000_000)
	}
	step(&p, 50)
	testing.expect_value(t, tc.n[1][0], N)
	testing.expect_value(t, tc.n[1][1], N)
	testing.expect_value(t, tc.bytes[1], sent)
	testing.expect_value(t, ts.n[0], tc.n[1])
	testing.expect_value(t, tc.n[0], ts.n[1])
	testing.expect_value(t, ts.bytes[0], sent)
	testing.expect_value(t, ts.conn, p.rs.conn)
	testing.expect_value(t, len(ts.order), 2 * N)
	for v, i in ts.order { testing.expect_value(t, v, i) } // each before its event
	a, aok := link(&p.c, h)
	b, bok := link(&p.s, p.rs.conn)
	testing.expect(t, aok && bok)
	testing.expect(t, a.tx_packets >= N && b.tx_packets >= N)
	testing.expect_value(t, b.rx_packets, a.tx_packets)
	testing.expect_value(t, b.rx_bytes, a.tx_bytes)
	testing.expect_value(t, a.rx_packets, b.tx_packets)
	testing.expect_value(t, a.rx_bytes, b.tx_bytes)
	testing.expect_value(t, p.c.stats.tx_bytes, a.tx_bytes)
	testing.expect_value(t, p.s.stats.rx_bytes, b.rx_bytes)
	testing.expect(t, a.tx_bytes > sent)
	testing.expect_value(t, a.tx_lost + b.tx_lost, 0)
	testing.expect(t, a.tx_acked > N - 80 && b.tx_acked > N - 80)
	testing.expect_value(t, a.rx_span, a.rx_packets)
	testing.expect_value(t, b.rx_span, b.rx_packets)
	into, out := link_loss({}, a)
	testing.expect(t, into == 0 && out == 0)
	_, ok := link(&p.c, {h.index, h.gen + 1})
	testing.expect(t, !ok)
	// A packet still open is not sent yet.
	testing.expect_value(t, send(&p.c, h, 1, pattern(buf[:], 0, 64), p.now), Send_Result.Ok)
	open, _ := link(&p.c, h)
	testing.expect_value(t, open.tx_packets, a.tx_packets)
	testing.expect_value(t, open.tx_bytes, a.tx_bytes)
	flush(&p.c, p.now)
	step(&p, 50)
	was, _ := link(&p.s, p.rs.conn)
	testing.expect(t, was.rx_packets > b.rx_packets && was.rx_span == was.rx_packets)
	// 63 missing in a row count as lost, 64 as an outage.
	for gap in ([?]int{63, 64}) {
		p.c.conns[conn_of(&p.c, h)].sess.tx_seq += u64(gap)
		testing.expect_value(t, send(&p.c, h, 1, pattern(buf[:], 0, 64), p.now), Send_Result.Ok)
		flush(&p.c, p.now)
		step(&p, 50)
		now, _ := link(&p.s, p.rs.conn)
		lost := (now.rx_span - was.rx_span) - (now.rx_packets - was.rx_packets)
		testing.expect_value(t, lost, gap if gap < 64 else 0)
		was = now
	}
	// The next connection in the slot starts at nothing.
	disconnect(&p.c, h, p.now)
	step(&p, 5)
	testing.expect(t, connect(&p.c, srv(&p), nil, p.now))
	step(&p, 10)
	h, ok = server(&p.c)
	testing.expect(t, ok)
	a, ok = link(&p.c, h)
	testing.expect(t, ok && a.tx_packets < 10 && a.rx_packets < 10 && a.tx_acked == 0 && a.tx_lost == 0)
}

// The loss each end reports is the loss there is, each way its own.
@(test)
test_link_loss :: proc(t: ^testing.T) {
	p: Pair
	scfg, ccfg := Config{channels = CHANS[:]}, Config{channels = CHANS[:]}
	// Each end drops what it sends.
	scfg.transport.cond = {enabled = true, loss_permille = 50, seed = 5}
	ccfg.transport.cond = {enabled = true, loss_permille = 200, seed = 6}
	testing.expect(t, pair_open(&p, scfg, ccfg))
	defer pair_close(&p)
	testing.expect(t, connect(&p.c, srv(&p), nil, p.now))
	step(&p, 3000)
	h, ok := server(&p.c)
	testing.expect(t, ok)
	if !ok { return }
	a0, _ := link(&p.c, h)
	b0, _ := link(&p.s, p.rs.conn)
	buf: [64]u8
	for i in 0 ..< 6000 {
		send(&p.c, h, 1, pattern(buf[:], i, 64), p.now)
		send(&p.s, p.rs.conn, 1, pattern(buf[:], i, 64), p.now)
		step(&p, 1, 16_000_000)
	}
	a, _ := link(&p.c, h)
	b, _ := link(&p.s, p.rs.conn)
	cin, cout := link_loss(a0, a)
	sin, sout := link_loss(b0, b)
	testing.expectf(t, abs(cout - 0.2) < 0.02 && abs(sin - 0.2) < 0.02, "client to server: %f sent, %f received", cout, sin)
	testing.expectf(t, abs(sout - 0.05) < 0.01 && abs(cin - 0.05) < 0.01, "server to client: %f sent, %f received", sout, cin)
}

// The round trip is known from unreliable traffic alone, and what a quiet peer waits before its next
// keepalive is not taken for one.
@(test)
test_link_rtt :: proc(t: ^testing.T) {
	p: Pair
	cfg := Config{channels = CHANS[:]}
	cfg.transport.cond = {enabled = true, latency_ns = 20_000_000, loss_permille = 50, seed = 7}
	testing.expect(t, pair_open(&p, cfg, cfg))
	defer pair_close(&p)
	testing.expect(t, connect(&p.c, srv(&p), nil, p.now))
	step(&p, 3000)
	h, ok := server(&p.c)
	testing.expect(t, ok)
	if !ok { return }
	testing.expect_value(t, rtt_ns(&p.c, h), RTT_INITIAL_NS)
	testing.expect_value(t, rtt_ns(&p.s, p.rs.conn), RTT_INITIAL_NS)
	buf: [64]u8
	// The client sends every 4 ms, the server every 16, each two packets to a flush.
	for i in 0 ..< 1000 {
		for _ in 0 ..< 2 {
			testing.expect_value(t, send(&p.c, h, 1, pattern(buf[:], i, 64), p.now), Send_Result.Ok)
			flush(&p.c, p.now)
			if i % 4 != 0 { continue }
			testing.expect_value(t, send(&p.s, p.rs.conn, 1, pattern(buf[:], i, 64), p.now), Send_Result.Ok)
			flush(&p.s, p.now)
		}
		step(&p, 1, 4_000_000)
	}
	// 40 ms, the wait for the peer's next packet, and up to a step at each end.
	c, s := rtt_ns(&p.c, h), rtt_ns(&p.s, p.rs.conn)
	testing.expectf(t, c >= 40_000_000 && c < 66_000_000, "the client measured %d ns", c)
	testing.expectf(t, s >= 40_000_000 && s < 54_000_000, "the server measured %d ns", s)
	// 30 s of keepalives, a second apart, but for the few packets still under way.
	step(&p, 100)
	c, s = rtt_ns(&p.c, h), rtt_ns(&p.s, p.rs.conn)
	step(&p, 30_000)
	testing.expect_value(t, rtt_ns(&p.c, h), c)
	testing.expect_value(t, rtt_ns(&p.s, p.rs.conn), s)
}
