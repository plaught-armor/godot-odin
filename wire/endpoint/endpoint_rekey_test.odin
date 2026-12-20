package endpoint

// Rekey: a receiver at rekey_at failed tags asks its peer to move the send key on, tries both keys
// through the switch and commits. Forgeries are fed straight to packet_in from the connection's
// own address, so they reach the tag check on every backend; the tests that hold or drop packets
// on a transport run on the Ring only.

import "core:encoding/endian"
import "core:testing"
import "../crypto"
import "../transport"

// Feeds n long-form packets with junk tags to connection ci of e, as if from its own address, at
// seqs off and up ahead of everything it has seen.
@(private = "file")
forge :: proc(e: ^Endpoint, ci: int, n: int, now: i64, off: u64 = 1 << 20) {
	c := &e.conns[ci]
	b: [80]u8
	base := c.sess.rx.top + off
	for i in 0 ..< n {
		for &x, j in b { x = u8(i * 31 + j * 17 + 5) }
		b[0] = DATA_MARK | HDR_LONG
		endian.unchecked_put_u32le(b[1:], c.id)
		endian.unchecked_put_u32le(b[5:], u32(base + u64(i)))
		d := transport.Datagram{buf = b[:], len = len(b), addr = c.addr}
		e.now = now
		packet_in(e, &d)
	}
}

// The receiver under test and its peer, the sender: the client's receive side or the server's.
@(private = "file")
sides :: proc(p: ^Pair, client_rx: bool) -> (r: ^Endpoint, rci: int, s: ^Endpoint, sci: int) {
	ci := conn_of(&p.s, p.rs.conn)
	if client_rx { return &p.c, 0, &p.s, ci }
	return &p.s, ci, &p.c, 0
}

// Takes the receiver to rekey_at with one forgery: it asks.
@(private = "file")
kick :: proc(t: ^testing.T, p: ^Pair, client_rx: bool) -> bool {
	r, rci, _, _ := sides(p, client_rx)
	c := &r.conns[rci]
	at := rekey_at(&c.sess)
	if c.auth_fails < at - 1 { c.auth_fails = at - 1 }
	forge(r, rci, 1, p.now)
	return testing.expect_value(t, c.rk.state, Rekey_State.Asked)
}

// Reliable traffic both ways, one message each way a step, checked in order at the end.
@(private = "file")
Flow :: struct {
	h:            Conn_Handle,
	cs, ss:       int, // sent by the client, by the server
	c0, s0:       int, // the first of them in p.rs.msgs, p.rc.msgs
}

@(private = "file")
flow_open :: proc(p: ^Pair) -> Flow {
	h, _ := server(&p.c)
	return {h = h, c0 = len(p.rs.msgs), s0 = len(p.rc.msgs)}
}

@(private = "file")
flow_step :: proc(p: ^Pair, f: ^Flow, n: int) {
	buf: [100]u8
	for _ in 0 ..< n {
		if send(&p.c, f.h, 0, pattern(buf[:], f.cs, len(buf)), p.now) == .Ok { f.cs += 1 }
		if send(&p.s, p.rs.conn, 0, pattern(buf[:], f.ss, len(buf)), p.now) == .Ok { f.ss += 1 }
		step(p, 1)
	}
}

@(private = "file")
flow_check :: proc(t: ^testing.T, p: ^Pair, f: ^Flow) -> bool {
	for spin := 0; spin < 5000 && (len(p.rs.msgs) - f.c0 < f.cs || len(p.rc.msgs) - f.s0 < f.ss); spin += 1 { step(p, 1) }
	ok := testing.expect_value(t, len(p.rs.msgs) - f.c0, f.cs)
	ok &= testing.expect_value(t, len(p.rc.msgs) - f.s0, f.ss)
	for m, i in p.rs.msgs[f.c0:] { if m.chan != 0 || len(m.data) != 100 || !is_pattern(m.data, i) { ok = false } }
	for m, i in p.rc.msgs[f.s0:] { if m.chan != 0 || len(m.data) != 100 || !is_pattern(m.data, i) { ok = false } }
	return testing.expect(t, ok, "a message was lost, reordered or changed")
}

// Steps with traffic until the receiver's switch is done.
@(private = "file")
switch_run :: proc(t: ^testing.T, p: ^Pair, f: ^Flow, client_rx: bool) -> bool {
	r, rci, _, _ := sides(p, client_rx)
	rekeys := r.stats.rekeys
	for spin := 0; spin < 10_000; spin += 1 {
		if r.conns[rci].rk.state == .None && r.stats.rekeys > rekeys { return true }
		flow_step(p, f, 1)
	}
	return testing.expectf(t, false, "the switch did not finish: %v", r.conns[rci].rk.state)
}

// The switch, both directions, every cipher and tag, three rounds each: every message arrives,
// the only failed tags are the forgeries, both keys stay in step with Noise's REKEY.
@(test)
test_rekey_switch :: proc(t: ^testing.T) {
	for cipher in ([?]crypto.Cipher{.ChaCha, .AES}) {
		for tag in ([?]int{8, 16}) {
			for client_rx in ([?]bool{false, true}) {
				p: Pair
				cfg := Config{channels = CHANS[:], cipher = cipher, tag = tag}
				if !testing.expect(t, pair_open(&p, cfg, cfg)) { pair_close(&p); return }
				if !testing.expect(t, pair_connect(t, &p)) { pair_close(&p); return }
				r, rci, s, sci := sides(&p, client_rx)
				rc, sc := &r.conns[rci], &s.conns[sci]
				limit := crypto.session_fail_limit(&rc.sess)
				when WIRE_REKEY_AT == 0 {
					testing.expect_value(t, rekey_at(&rc.sess), limit / 2)
					testing.expect_value(t, limit / 2, u64(1 << 25) if cipher == .AES && tag == 8 else u64(1 << 31))
				} else {
					testing.expect_value(t, rekey_at(&rc.sess), u64(WIRE_REKEY_AT))
				}
				f := flow_open(&p)
				flow_step(&p, &f, 20)
				for round in 1 ..= 3 {
					trials := r.stats.rekey_trials
					if !kick(t, &p, client_rx) { break }
					if !switch_run(t, &p, &f, client_rx) { break }
					testing.expect(t, r.stats.rekey_trials > trials) // the first packets under the next key were tried under both
					testing.expect_value(t, rc.sess.rx_epoch, u32(round))
					testing.expect_value(t, sc.sess.tx_epoch, u32(round))
					testing.expect_value(t, rc.auth_fails, 0) // the next key's count: nothing failed it
					// Each side's keys still pair: the peer's send under its moved key opens.
					flow_step(&p, &f, 1100)
				}
				flow_check(t, &p, &f)
				testing.expect_value(t, r.stats.rekeys, 3)
				testing.expect_value(t, s.stats.rekeys_tx, 3)
				testing.expect_value(t, r.stats.auth_failed, 3) // the three forgeries, nothing legit
				testing.expect_value(t, s.stats.auth_failed, 0)
				testing.expect_value(t, s.stats.rekeys, 0)
				testing.expect_value(t, r.stats.rekeys_tx, 0)
				testing.expect(t, r.stats.rekey_requests >= 3)
				testing.expect_value(t, r.stats.rekey_timeouts, 0)
				testing.expect_value(t, s.stats.rekey_refused, 0)
				testing.expect_value(t, s.stats.control_bad + r.stats.control_bad, 0)
				testing.expect_value(t, r.stats.integrity_closed + s.stats.integrity_closed, 0)
				testing.expect_value(t, conn_count(&p.s), 1)
				testing.expect_value(t, nlogged, 0)
				pair_close(&p)
			}
		}
	}
}

// Under loss, duplication and reorder, switches in both directions in turn: every message
// arrives, and the only failed tags anywhere are the forgeries (a legit packet under the next key
// that fails the current one never counts). The long header: the 5-bit short form misplaces a
// packet reordered more than SHORT_BEHIND, which then fails its tag like junk.
@(test)
test_rekey_conditioned :: proc(t: ^testing.T) {
	for cipher in ([?]crypto.Cipher{.ChaCha, .AES}) {
		p: Pair
		cond := transport.Conditioner_Config{enabled = true, loss_permille = 100, dup_permille = 50, latency_ns = 5_000_000, jitter_ns = 5_000_000, seed = 11}
		scfg := Config{channels = CHANS[:], cipher = cipher, header = .Long, chunks_per_conn = 2048, sent_packets = 2048}
		ccfg := scfg
		scfg.transport.cond = cond
		cond.seed = 12
		ccfg.transport.cond = cond
		if !testing.expect(t, pair_open(&p, scfg, ccfg)) { pair_close(&p); return }
		if !testing.expect(t, pair_connect(t, &p)) { pair_close(&p); return }
		f := flow_open(&p)
		flow_step(&p, &f, 50)
		for round in 0 ..< 6 {
			client_rx := round % 2 == 1
			if !kick(t, &p, client_rx) { break }
			if !switch_run(t, &p, &f, client_rx) { break }
			flow_step(&p, &f, 50)
		}
		flow_check(t, &p, &f)
		testing.expect(t, p.c.t.stats.cond_dropped > 0 && p.s.t.stats.cond_dropped > 0)
		for e in ([?]^Endpoint{&p.s, &p.c}) {
			testing.expect_value(t, e.stats.rekeys, 3)
			testing.expect_value(t, e.stats.rekeys_tx, 3)
			testing.expect_value(t, e.stats.auth_failed, 3)
			testing.expect_value(t, e.stats.rekey_timeouts, 0)
			testing.expect_value(t, e.stats.control_bad, 0)
		}
		testing.expect_value(t, p.s.conns[conn_of(&p.s, p.rs.conn)].sess.rx_epoch, 3)
		testing.expect_value(t, p.c.conns[0].sess.rx_epoch, 3)
		testing.expect_value(t, conn_count(&p.s), 1)
		testing.expect_value(t, nlogged, 0)
		pair_close(&p)
	}
}

// Packets under the next key that arrive out of order are tried under both keys and count
// nothing; a packet under the old key is refused untried while Settling and fails as junk after.
@(test)
test_rekey_reorder_and_old_key :: proc(t: ^testing.T) {
	if TEST_BACKEND != .Ring { return } // holds packets on the Ring
	p: Pair
	testing.expect(t, pair_open(&p, {channels = CHANS[:]}, {channels = CHANS[:]}))
	defer pair_close(&p)
	testing.expect(t, pair_connect(t, &p))
	warm(&p)
	step(&p, 5)
	old1 := capture(&p, false)
	old2 := capture(&p, false)
	defer delete(old1)
	defer delete(old2)
	testing.expect(t, old1 != nil && old2 != nil)
	ci := conn_of(&p.s, p.rs.conn)
	c := &p.s.conns[ci]
	msgs := len(p.rs.msgs)
	if !kick(t, &p, false) { return }
	fails, failed := c.auth_fails, p.s.stats.auth_failed
	// The server sends its request; the client moves and acks; two more under the next key.
	poll(&p.s, p.now)
	poll(&p.c, p.now)
	testing.expect_value(t, p.c.stats.rekeys_tx, 1)
	h, _ := server(&p.c)
	send(&p.c, h, 1, transmute([]u8)string("next1"), p.now)
	flush(&p.c, p.now)
	send(&p.c, h, 1, transmute([]u8)string("next2"), p.now)
	flush(&p.c, p.now)
	held: [dynamic][]u8
	defer { for b in held { delete(b) }; delete(held) }
	rx := transport.recv_batch(&p.s.t, p.now)
	for &d in rx { append(&held, slice_clone(d.buf[:d.len])) }
	transport.recv_done(&p.s.t)
	testing.expect_value(t, len(held), 3)
	trials := p.s.stats.rekey_trials
	#reverse for b in held { deliver(&p, b, {}) }
	testing.expect_value(t, c.rk.state, Rekey_State.Live)
	testing.expect_value(t, p.s.stats.rekey_trials - trials, 3)
	testing.expect_value(t, c.auth_fails, fails)
	testing.expect_value(t, c.rk.fails_next, 0)
	testing.expect_value(t, p.s.stats.auth_failed, failed)
	testing.expect_value(t, len(p.rs.msgs), msgs + 2)
	// Commit, then an old-key packet while Settling: refused untried.
	for spin := 0; c.rk.state != .Settling && spin < 2000; spin += 1 { step(&p, 1) }
	testing.expect_value(t, c.rk.state, Rekey_State.Settling)
	checks := p.s.stats.tag_checks
	deliver(&p, old1, {})
	testing.expect_value(t, p.s.stats.rekey_stale, 1)
	testing.expect_value(t, p.s.stats.tag_checks, checks)
	for spin := 0; c.rk.state != .None && spin < 2000; spin += 1 { step(&p, 1) }
	testing.expect_value(t, c.rk.state, Rekey_State.None)
	// After it: tried under the one key there is, and fails as junk would.
	failed = p.s.stats.auth_failed
	deliver(&p, old2, {})
	testing.expect_value(t, p.s.stats.auth_failed, failed + 1)
	testing.expect_value(t, len(p.rs.msgs), msgs + 2)
	testing.expect_value(t, p.s.stats.rekeys, 1)
	testing.expect_value(t, nlogged, 0)
}

@(private = "file")
slice_clone :: proc(b: []u8) -> []u8 {
	out := make([]u8, len(b))
	copy(out, b)
	return out
}

// Sends one control frame from e on connection ci, alone in its packet.
@(private = "file")
control_send :: proc(e: ^Endpoint, ci: int, data: []u8, now: i64, id: u16 = 0, count := 1) {
	flush(e, now)
	pkt_frame(e, ci, CONTROL_CHANNEL, id, data, 0, count, false)
	flush(e, now)
}

// The sender's side of a request: a replayed request packet is dropped by the replay window, a
// request for the epoch just left is a counted no-op, one for the current epoch within
// REKEY_MIN_NS of the last move is refused, and anything else on the control channel drops its
// packet and counts as control_bad. The game cannot send on the control channel.
@(test)
test_rekey_requests :: proc(t: ^testing.T) {
	if TEST_BACKEND != .Ring { return } // holds packets on the Ring
	p: Pair
	testing.expect(t, pair_open(&p, {channels = CHANS[:]}, {channels = CHANS[:]}))
	defer pair_close(&p)
	testing.expect(t, pair_connect(t, &p))
	f := flow_open(&p)
	flow_step(&p, &f, 20)
	ci := conn_of(&p.s, p.rs.conn)
	cc := &p.c.conns[0]
	if !kick(t, &p, false) { return }
	// The request, read off the client's transport, kept and then handled.
	poll(&p.s, p.now)
	req: [dynamic][]u8
	defer { for b in req { delete(b) }; delete(req) }
	rx := transport.recv_batch(&p.c.t, p.now)
	for &d in rx {
		append(&req, slice_clone(d.buf[:d.len]))
		p.c.now = p.now
		packet_in(&p.c, &d)
	}
	transport.recv_done(&p.c.t)
	testing.expect_value(t, p.c.stats.rekeys_tx, 1)
	testing.expect_value(t, cc.sess.tx_epoch, 1)
	st := p.c.stats
	epoch: [CONTROL_BYTES]u8
	epoch[0] = CONTROL_REKEY
	put :: proc(b: []u8, e: u32) { endian.unchecked_put_u32le(b[1:], e) }
	// Within REKEY_MIN_NS of the move: the current epoch is refused, the one before is a dup.
	put(epoch[:], 1)
	control_send(&p.s, ci, epoch[:], p.now)
	poll(&p.c, p.now)
	put(epoch[:], 0)
	control_send(&p.s, ci, epoch[:], p.now)
	poll(&p.c, p.now)
	testing.expect_value(t, p.c.stats.rekey_refused - st.rekey_refused, 1)
	testing.expect_value(t, p.c.stats.rekey_dup - st.rekey_dup, 1)
	// Bad frames: a future epoch, a short body, an unknown kind, a frame id, a fragment.
	put(epoch[:], 9)
	control_send(&p.s, ci, epoch[:], p.now)
	poll(&p.c, p.now)
	control_send(&p.s, ci, epoch[:4], p.now)
	poll(&p.c, p.now)
	put(epoch[:], 1)
	epoch[0] = 2
	control_send(&p.s, ci, epoch[:], p.now)
	poll(&p.c, p.now)
	epoch[0] = CONTROL_REKEY
	control_send(&p.s, ci, epoch[:], p.now, id = 1)
	poll(&p.c, p.now)
	control_send(&p.s, ci, epoch[:], p.now, count = 2)
	poll(&p.c, p.now)
	testing.expect_value(t, p.c.stats.control_bad - st.control_bad, 4)
	testing.expect_value(t, p.c.stats.bad_frames - st.bad_frames, 1) // a 5-byte fragment fails the frame parse first
	testing.expect_value(t, p.c.stats.rekeys_tx, 1)
	testing.expect_value(t, cc.sess.tx_epoch, 1)
	if !switch_run(t, &p, &f, false) { return }
	// The kept request packets again, after the switch: replayed, nothing moves.
	st = p.c.stats
	for b in req {
		d := transport.Datagram{buf = b, len = len(b), addr = cc.addr}
		packet_in(&p.c, &d)
	}
	testing.expect_value(t, p.c.stats.replayed - st.replayed, len(req))
	testing.expect_value(t, p.c.stats.rekeys_tx, 1)
	testing.expect_value(t, p.c.stats.rekey_dup, st.rekey_dup)
	when !ODIN_DEBUG {
		testing.expect_value(t, send(&p.c, f.h, int(CONTROL_CHANNEL), epoch[:], p.now), Send_Result.Bad_Channel)
	}
	flow_step(&p, &f, 20)
	flow_check(t, &p, &f)
	testing.expect_value(t, p.s.stats.auth_failed, 1)
	testing.expect_value(t, nlogged, 0)
}

// Drops everything the server sends for n steps (the client steps on, reading nothing), or until
// the server's switch times out.
@(private = "file")
step_deaf :: proc(p: ^Pair, n: int, until_timeout := false) {
	timeouts := p.s.stats.rekey_timeouts
	for _ in 0 ..< n {
		if until_timeout && p.s.stats.rekey_timeouts > timeouts { return }
		p.now += 1_000_000
		poll(&p.s, p.now)
		rx := transport.recv_batch(&p.c.t, p.now)
		_ = rx
		transport.recv_done(&p.c.t)
	}
}

// A switch whose next key never verifies: the receiver keeps the current key, stops trying the
// next one, keeps the next key's count, and asks again in a new window later. A lost request is
// sent again.
@(test)
test_rekey_timeout_and_lost_request :: proc(t: ^testing.T) {
	if TEST_BACKEND != .Ring { return } // drops packets on the Ring
	p: Pair
	testing.expect(t, pair_open(&p, {channels = CHANS[:]}, {channels = CHANS[:]}))
	defer pair_close(&p)
	testing.expect(t, pair_connect(t, &p))
	f := flow_open(&p)
	flow_step(&p, &f, 20)
	ci := conn_of(&p.s, p.rs.conn)
	c := &p.s.conns[ci]
	if !kick(t, &p, false) { return }
	fails := c.auth_fails
	forge(&p.s, ci, 5, p.now)
	testing.expect_value(t, c.auth_fails, fails + 5)
	testing.expect_value(t, c.rk.fails_next, 5)
	step_deaf(&p, 300)
	testing.expect_value(t, p.s.stats.rekey_timeouts, 1)
	testing.expect_value(t, c.rk.state, Rekey_State.None)
	testing.expect(t, !c.sess.next_ready)
	testing.expect_value(t, c.rk.fails_next, 5)
	testing.expect(t, p.s.stats.rekey_requests > 1)
	testing.expect_value(t, nlogged, 1)
	testing.expect(t, logs_have("saw no packet under the next key"))
	testing.expect_value(t, p.c.stats.rekeys_tx, 0)
	// The current key goes on: traffic through, nothing counted.
	failed := p.s.stats.auth_failed
	flow_step(&p, &f, 200)
	testing.expect_value(t, p.s.stats.auth_failed, failed)
	// Within REKEY_MIN_NS of the last window no new one opens; after it the next forgery opens
	// one, its request is lost once and sent again, and the switch finishes.
	forge(&p.s, ci, 1, p.now)
	testing.expect_value(t, c.rk.state, Rekey_State.None)
	flow_step(&p, &f, 1000)
	forge(&p.s, ci, 1, p.now)
	testing.expect_value(t, c.rk.state, Rekey_State.Asked)
	testing.expect_value(t, c.rk.windows, 2)
	reqs := p.s.stats.rekey_requests
	step_deaf(&p, 1)
	testing.expect_value(t, p.s.stats.rekey_requests, reqs + 1)
	if !switch_run(t, &p, &f, false) { return }
	testing.expect(t, p.s.stats.rekey_requests >= reqs + 2)
	testing.expect_value(t, p.c.stats.rekeys_tx, 1)
	testing.expect_value(t, p.s.stats.rekey_timeouts, 1)
	testing.expect_value(t, c.auth_fails, 5) // the next key's count, carried over the timeout
	flow_check(t, &p, &f)
	testing.expect_value(t, nlogged, 1)
}

// A peer that never moves its key: the receiver asks, times out, and closes at the cipher's hard
// limit as before; either key's count at the limit closes.
@(test)
test_rekey_hard_limit :: proc(t: ^testing.T) {
	if TEST_BACKEND != .Ring { return } // drops packets on the Ring
	for next in ([?]bool{false, true}) {
		p: Pair
		testing.expect(t, pair_open(&p, {channels = CHANS[:]}, {channels = CHANS[:]}))
		testing.expect(t, pair_connect(t, &p))
		ci := conn_of(&p.s, p.rs.conn)
		c := &p.s.conns[ci]
		limit := crypto.session_fail_limit(&c.sess)
		if !kick(t, &p, false) { pair_close(&p); return }
		step_deaf(&p, 5000, until_timeout = true)
		testing.expect_value(t, p.s.stats.rekey_timeouts, 1)
		step_deaf(&p, 1000)
		forge(&p.s, ci, 1, p.now) // a new window
		testing.expect_value(t, c.rk.state, Rekey_State.Asked)
		if next { c.rk.fails_next = limit - 2 } else { c.auth_fails = limit - 2 }
		forge(&p.s, ci, 1, p.now)
		testing.expect_value(t, p.s.stats.integrity_closed, 0)
		forge(&p.s, ci, 1, p.now)
		testing.expect_value(t, p.s.stats.integrity_closed, 1)
		testing.expect_value(t, conn_count(&p.s), 0)
		testing.expect_value(t, rec_count(&p.rs, .Disconnected), 1)
		testing.expect_value(t, nlogged, 2)
		testing.expect(t, logs_have("failed tag checks"))
		pair_close(&p)
	}
}

// A NAT rebind in the middle of a switch: the server follows the client to the new address under
// the next key, and the switch finishes.
@(test)
test_rekey_migration :: proc(t: ^testing.T) {
	if TEST_BACKEND != .Ring { return } // feeds packets from made-up addresses
	p: Pair
	testing.expect(t, pair_open(&p, {channels = CHANS[:]}, {channels = CHANS[:]}))
	defer pair_close(&p)
	testing.expect(t, pair_connect(t, &p))
	warm(&p)
	ci := conn_of(&p.s, p.rs.conn)
	c := &p.s.conns[ci]
	if !kick(t, &p, false) { return }
	for spin := 0; c.rk.state != .Live && spin < 100; spin += 1 { step(&p, 1) }
	testing.expect_value(t, c.rk.state, Rekey_State.Live)
	step(&p, 3)
	msgs := len(p.rs.msgs)
	moved := transport.Addr{port = 9}
	pl := capture(&p, true)
	defer delete(pl)
	testing.expect(t, pl != nil && pl[0] & HDR_LONG != 0)
	deliver(&p, pl, moved)
	testing.expect_value(t, p.s.stats.migrations, 1)
	testing.expect_value(t, c.addr, moved)
	testing.expect_value(t, len(p.rs.msgs), msgs + 1)
	// Back home (the Ring has one address a side): the old address on probation moves it back.
	pb := capture(&p, false)
	defer delete(pb)
	deliver(&p, pb, {})
	testing.expect_value(t, c.addr, transport.Addr{})
	f := flow_open(&p)
	if !switch_run(t, &p, &f, false) { return }
	flow_check(t, &p, &f)
	testing.expect_value(t, p.s.stats.auth_failed, 1)
	testing.expect_value(t, nlogged, 0)
}
