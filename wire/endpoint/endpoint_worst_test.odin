#+build linux
package endpoint

// Worst cases over real sockets (-define:WIRE_TEST_BACKEND=Udp or =Uring; every test here skips
// on the Ring): a junk flood with legit traffic through it, the spoofed failed-tag attack on a
// connection's integrity limit, a ring fault under load and io_uring unavailable at open.

import "core:fmt"
import "core:sys/linux"
import "core:testing"
import "core:time"
import "../crypto"
import "../transport"

// The full-length floods: minutes each.
WIRE_LONG_TESTS :: #config(WIRE_LONG_TESTS, false)

// One kind of junk, each dropped by exactly one counter before any state changes.
@(private = "file")
Junk :: enum u8 {
	Short, // 1..11 bytes, no data mark: Stats.short
	Bad_Version, // a handshake byte 0 that is not WIRE_VERSION: bad_version
	Bad_Type, // WIRE_VERSION, a type the server never takes: bad_type
	Unknown_Addr, // short-form data from an address no connection has: unknown_addr
	Unknown_Conn, // long-form data naming an id no connection has: unknown_conn
	Forged, // long-form data naming the real id, ahead of its seqs, with a wrong tag: auth_failed
}

@(private = "file")
Attacker :: struct {
	t:    transport.Transport,
	to:   transport.Addr,
	id:   u32, // the real connection's id
	base: u32, // Forged seqs start here, ahead of every seq the connection has seen
	n:    int, // junk sent, the index of the next one
	sent: [Junk]int,
}

@(private = "file")
attacker_open :: proc(t: ^testing.T, a: ^Attacker, p: ^Pair) -> bool {
	cfg := transport.Config{backend = .Udp, bind = transport.addr4(127, 0, 0, 1, 0), tx_slots = 64}
	if !testing.expect(t, transport.open(&a.t, cfg, context.allocator)) { return false }
	a.to = srv(p)
	a.id = p.c.conns[0].id
	ci := id_table_find(&p.s.ids, u64(a.id))
	if !testing.expect(t, ci >= 0) { return false }
	a.base = u32(p.s.conns[ci].sess.rx.top) + 1 << 20
	return true
}

// Sends n junk datagrams of kind k, or cycling through every kind when k is nil. Returns how many
// the kernel took.
@(private = "file")
junk_send :: proc(a: ^Attacker, n: int, k: Maybe(Junk) = nil) -> int {
	tx := transport.tx_begin(&a.t, n)
	kinds: [64]Junk
	for &d, j in tx {
		i := a.n + j
		kind := k.? or_else Junk(i % len(Junk))
		kinds[j] = kind
		d.addr = a.to
		for x in 0 ..< 300 { d.buf[x] = u8(i * 31 + x * 17) }
		p := d.buf
		switch kind {
		case .Short:
			d.len = 1 + i % 11
			p[0] = WIRE_VERSION
		case .Bad_Version:
			d.len = 12 + i % 100
			p[0] = WIRE_VERSION - 1
		case .Bad_Type:
			d.len = 12 + i % 100
			p[0] = WIRE_VERSION
			types := [3]u8{u8(Packet_Type.Welcome), u8(Packet_Type.Data), 0x7f}
			p[1] = types[i % 3]
		case .Unknown_Addr:
			d.len = 40 + i % 200
			p[0] = DATA_MARK | u8(i) & HDR_SEQ
		case .Unknown_Conn:
			d.len = 60 + i % 200
			p[0] = DATA_MARK | HDR_LONG
			put_u32(p[1:], a.id ~ (u32(i) * 2654435761 | 1))
		case .Forged:
			d.len = 60 + i % 200
			p[0] = DATA_MARK | HDR_LONG
			put_u32(p[1:], a.id)
			put_u32(p[5:], a.base + u32(i))
		}
	}
	sent := transport.send_batch(&a.t, len(tx), 0)
	for j in 0 ..< sent { a.sent[kinds[j]] += 1 }
	a.n += len(tx)
	return sent
}

@(private = "file")
put_u32 :: proc(b: []u8, v: u32) {
	b[0], b[1], b[2], b[3] = u8(v), u8(v >> 8), u8(v >> 16), u8(v >> 24)
}

@(private = "file")
server_drops :: proc(p: ^Pair) -> int {
	q, _ := transport.kernel_queue(&p.s.t)
	return q.drops
}

// Sends `total` reliable messages from the client, `per` a step, while `junk` junk datagrams a
// step go to the server; steps until all are delivered, in order and intact. Returns the wall time.
@(private = "file")
legit_run :: proc(t: ^testing.T, p: ^Pair, a: ^Attacker, total, per, junk: int) -> (time.Duration, bool) {
	h, _ := server(&p.c)
	buf: [200]u8
	first := len(p.rs.msgs)
	start := time.tick_now()
	next := 0
	for spin := 0; len(p.rs.msgs) - first < total; spin += 1 {
		if spin > 100 * total { testing.fail_now(t, "legit messages were not delivered") }
		for _ in 0 ..< per {
			if next == total { break }
			if send(&p.c, h, 0, pattern(buf[:], next, len(buf)), p.now) != .Ok { break }
			next += 1
		}
		if junk > 0 { junk_send(a, junk) }
		step(p, 1)
	}
	took := time.tick_since(start)
	ok := true
	for m, i in p.rs.msgs[first:] {
		if m.chan != 0 || !is_pattern(m.data, i) || len(m.data) != len(buf) { ok = false }
	}
	return took, ok
}

// W6: junk of every kind, mixed with legit reliable traffic over real sockets. Each kind lands in
// exactly its counter; replays and cut copies of the client's own packets, re-sent from its
// address, land in replayed and short; nothing reaches a counter it should not; every message is
// delivered; and the legit rate with and without the junk is printed.
@(test)
test_worst_junk_flood :: proc(t: ^testing.T) {
	if TEST_BACKEND == .Ring { return }
	p: Pair
	if !testing.expect(t, pair_open(&p, {channels = CHANS[:]}, {channels = CHANS[:]})) { pair_close(&p); return }
	defer pair_close(&p)
	if !testing.expect(t, pair_connect(t, &p)) { return }
	a: Attacker
	if !attacker_open(t, &a, &p) { return }
	defer transport.close(&a.t)
	drops0 := server_drops(&p)

	// Replays and cut copies: the client's packets, read off the server's socket and handled, then
	// sent again raw from the client's socket, whole and cut to 12 bytes.
	h, _ := server(&p.c)
	buf: [64]u8
	replays := 0
	for r in 0 ..< 50 {
		send(&p.c, h, 0, pattern(buf[:], r, 64), p.now)
		flush(&p.c, p.now)
		caps: [8][transport.MTU_DEFAULT]u8
		lens: [8]int
		ncap := 0
		for spin := 0; ncap == 0 && spin < 100000; spin += 1 {
			rx := transport.recv_batch(&p.s.t, p.now)
			for &d in rx {
				if ncap < len(caps) {
					copy(caps[ncap][:], d.buf[:d.len])
					lens[ncap] = d.len
					ncap += 1
				}
				packet_in(&p.s, &d)
			}
			transport.recv_done(&p.s.t)
		}
		if !testing.expect(t, ncap > 0) { return }
		st0 := p.s.stats
		tx := transport.tx_begin(&p.c.t, 2 * ncap)
		for i in 0 ..< ncap {
			copy(tx[2 * i].buf, caps[i][:lens[i]])
			tx[2 * i].len, tx[2 * i].addr = lens[i], srv(&p)
			copy(tx[2 * i + 1].buf, caps[i][:12])
			tx[2 * i + 1].len, tx[2 * i + 1].addr = 12, srv(&p)
		}
		testing.expect_value(t, transport.send_batch(&p.c.t, 2 * ncap, 0), 2 * ncap)
		for spin := 0; p.s.stats.replayed - st0.replayed < ncap && spin < 100000; spin += 1 { poll(&p.s, p.now) }
		testing.expect_value(t, p.s.stats.replayed - st0.replayed, ncap)
		testing.expect_value(t, p.s.stats.short - st0.short, ncap)
		replays += ncap
		step(&p, 1)
	}
	testing.expect_value(t, len(p.rs.msgs), 50)

	// The legit rate alone, then with junk through it.
	TOTAL :: 16_000
	clean, clean_ok := legit_run(t, &p, &a, TOTAL, 8, 0)
	testing.expect(t, clean_ok)
	st0 := p.s.stats
	dirty, dirty_ok := legit_run(t, &p, &a, TOTAL, 8, 64)
	testing.expect(t, dirty_ok)
	// The last junk sent arrives within a few polls.
	want := a.sent[.Short] + a.sent[.Bad_Version] + a.sent[.Bad_Type] + a.sent[.Unknown_Addr] + a.sent[.Unknown_Conn] + a.sent[.Forged]
	got :: proc(st, st0: Stats) -> int {
		return st.short - st0.short + st.bad_version - st0.bad_version + st.bad_type - st0.bad_type + st.unknown_addr - st0.unknown_addr + st.unknown_conn - st0.unknown_conn + st.auth_failed - st0.auth_failed
	}
	for spin := 0; got(p.s.stats, st0) < want && spin < 100000; spin += 1 { poll(&p.s, p.now) }
	drops := server_drops(&p) - drops0
	st := p.s.stats
	fmt.printfln("W6 junk flood over %v: %d junk sent (%v), kernel drops %d; %d replays and %d cut copies; legit %d msgs: %.0f msgs/s clean, %.0f msgs/s under junk (this thread sends the junk too)",
		TEST_BACKEND, want, a.sent, drops, replays, replays, TOTAL,
		f64(TOTAL) / time.duration_seconds(clean), f64(TOTAL) / time.duration_seconds(dirty))
	testing.expect_value(t, drops, 0)
	testing.expect_value(t, st.short - st0.short, a.sent[.Short])
	testing.expect_value(t, st.bad_version - st0.bad_version, a.sent[.Bad_Version])
	testing.expect_value(t, st.bad_type - st0.bad_type, a.sent[.Bad_Type])
	testing.expect_value(t, st.unknown_addr - st0.unknown_addr, a.sent[.Unknown_Addr])
	testing.expect_value(t, st.unknown_conn - st0.unknown_conn, a.sent[.Unknown_Conn])
	testing.expect_value(t, st.auth_failed - st0.auth_failed, a.sent[.Forged])
	testing.expect_value(t, st.replayed, replays)
	testing.expect_value(t, st.bad_seq, 0)
	testing.expect_value(t, st.wrong_addr, 0)
	testing.expect_value(t, st.bad_frames, 0)
	testing.expect_value(t, st.no_memory, 0)
	testing.expect_value(t, st.migrations, 0)
	testing.expect_value(t, st.integrity_closed, 0)
	testing.expect_value(t, conn_count(&p.s), 1)
	testing.expect_value(t, rec_count(&p.rc, .Disconnected) + rec_count(&p.rc, .Timed_Out), 0)
	testing.expect_value(t, nlogged, 0)
}

// W7: the spoofed failed-tag attack. Anyone on the path who reads a long-form header has the
// connection id, and each forgery naming it counts as a failed tag on the current key. At
// rekey_at (half the cipher's limit) the server asks the client to move its send key on, so the
// flood never reaches the limit: legit traffic goes on through it, intact, across every switch.
// Default build: the count is set just below rekey_at partway in (ChaCha's 2^31 takes hours);
// -define:WIRE_REKEY_AT=n: rekeys come from the flood alone; -define:WIRE_LONG_TESTS=true: the
// full 2^25-forgery AES-GCM-8 flood, real rekey_at. Then the hard limit still closes, once, with
// one error. Only the server's side: a client takes data from its server's address alone, which
// a socket here cannot send from (the Ring tests spoof the client).
@(private = "file")
st0_rekeys :: #force_inline proc(st: Stats) -> bool { return st.rekey_requests == 0 }

@(test)
test_worst_fail_limit :: proc(t: ^testing.T) {
	if TEST_BACKEND == .Ring { return }
	ciphers := [?]crypto.Cipher{.AES} when WIRE_LONG_TESTS else [?]crypto.Cipher{.ChaCha, .AES}
	for cipher in ciphers {
		p: Pair
		cfg := Config{channels = CHANS[:], cipher = cipher}
		if !testing.expect(t, pair_open(&p, cfg, cfg)) { pair_close(&p); return }
		if !testing.expect(t, pair_connect(t, &p)) { pair_close(&p); return }
		a: Attacker
		if !attacker_open(t, &a, &p) { pair_close(&p); return }
		ci := id_table_find(&p.s.ids, u64(a.id))
		c := &p.s.conns[ci]
		testing.expect_value(t, c.sess.cipher, cipher)
		limit := crypto.session_fail_limit(&c.sess)
		at := rekey_at(&c.sess)
		K := int(at) + 1 << 20 when WIRE_LONG_TESTS else 200_000
		BATCHES :: 16 // of 64 forgeries a step, a server poll after each
		DT :: 20_000_000 // a step: 1024 forgeries and a message each way in 20 ms
		drops0 := server_drops(&p)
		h, _ := server(&p.c)
		buf: [100]u8
		sent, first := 0, len(p.rs.msgs)
		start := time.tick_now()
		for a.n < K {
			when WIRE_REKEY_AT == 0 && !WIRE_LONG_TESTS {
				if a.n >= K / 4 && c.auth_fails < at - 1000 && st0_rekeys(p.s.stats) { c.auth_fails = at - 1000 }
			}
			for _ in 0 ..< BATCHES {
				if a.n == K { break }
				junk_send(&a, min(64, K - a.n), Junk.Forged)
				poll(&p.s, p.now)
			}
			if send(&p.c, h, 0, pattern(buf[:], sent, len(buf)), p.now) == .Ok { sent += 1 }
			step(&p, 1, DT)
		}
		for spin := 0; p.s.stats.auth_failed < a.sent[.Forged] && spin < 1_000_000; spin += 1 { poll(&p.s, p.now) }
		took := time.tick_since(start)
		for spin := 0; len(p.rs.msgs) - first < sent && spin < 10_000; spin += 1 { step(&p, 1, DT) }
		drops := server_drops(&p) - drops0
		st := p.s.stats
		rate := f64(st.auth_failed) / time.duration_seconds(took)
		fmt.printfln("W7 %v over %v: %d forgeries taken in %v (%.0f/s), kernel drops %d; rekey_at %d (limit %d, %d-byte tags), %.0f s (%.2f hours) at that rate; %d rekeys, %d requests, %d trial opens, %d stale; %d legit msgs through",
			cipher, TEST_BACKEND, st.auth_failed, took, rate, drops, at, limit, crypto.session_tag_bytes(&c.sess), f64(at) / rate, f64(at) / rate / 3600,
			st.rekeys, st.rekey_requests, st.rekey_trials, st.rekey_stale, sent)
		testing.expect_value(t, drops, 0)
		testing.expect_value(t, st.auth_failed, a.sent[.Forged])
		testing.expect(t, st.rekeys >= 1)
		testing.expect_value(t, p.c.stats.rekeys_tx, st.rekeys)
		testing.expect_value(t, st.rekey_timeouts, 0)
		testing.expect_value(t, st.integrity_closed, 0)
		// A small WIRE_REKEY_AT is reached faster than REKEY_MIN_NS lets switches come.
		testing.expect(t, c.auth_fails < (limit if WIRE_REKEY_AT != 0 else at))
		testing.expect_value(t, len(p.rs.msgs) - first, sent)
		for m, i in p.rs.msgs[first:] {
			if m.chan != 0 || len(m.data) != len(buf) || !is_pattern(m.data, i) { testing.fail_now(t, "a legit message differs") }
		}
		testing.expect_value(t, conn_count(&p.s), 1)
		testing.expect_value(t, nlogged, 0)
		// From just below the hard limit: the last forgeries close the connection, once, with one
		// error, rekey asked or not.
		c.auth_fails = limit - 10
		junk_send(&a, 10, Junk.Forged)
		for spin := 0; p.s.stats.integrity_closed == 0 && spin < 100000; spin += 1 { poll(&p.s, p.now) }
		testing.expect_value(t, p.s.stats.integrity_closed, 1)
		testing.expect_value(t, conn_count(&p.s), 0)
		testing.expect_value(t, rec_count(&p.rs, .Disconnected), 1)
		testing.expect_value(t, nlogged, 1)
		testing.expect(t, logs_have("failed tag checks"))
		transport.close(&a.t)
		pair_close(&p)
	}
}

// W9: a fatal ring error on each side in turn, under junk load with reliable traffic both ways:
// each transport goes on as .Udp on its socket, with one error each, the connection stays up and
// every message arrives.
@(test)
test_worst_endpoint_fault :: proc(t: ^testing.T) {
	if TEST_BACKEND != .Uring { return }
	p: Pair
	if !testing.expect(t, pair_open(&p, {channels = CHANS[:]}, {channels = CHANS[:]})) { pair_close(&p); return }
	defer pair_close(&p)
	if !testing.expect(t, pair_connect(t, &p)) { return }
	a: Attacker
	if !attacker_open(t, &a, &p) { return }
	defer transport.close(&a.t)
	h, _ := server(&p.c)
	sh := p.rs.conn
	buf: [300]u8
	STEPS :: 3000
	cs, ss := 0, 0
	for i in 0 ..< STEPS {
		for _ in 0 ..< 4 {
			if send(&p.c, h, 0, pattern(buf[:], cs, len(buf)), p.now) == .Ok { cs += 1 }
			if send(&p.s, sh, 0, pattern(buf[:], ss, len(buf)), p.now) == .Ok { ss += 1 }
		}
		junk_send(&a, 32, Junk.Unknown_Addr)
		if i == STEPS / 3 {
			transport.uring_fail(&p.s.t, "an endpoint test under load", linux.Errno.EIO)
			testing.expect_value(t, p.s.t.backend, transport.Backend.Udp)
		}
		if i == 2 * STEPS / 3 {
			transport.uring_fail(&p.c.t, "an endpoint test under load", linux.Errno.EIO)
			testing.expect_value(t, p.c.t.backend, transport.Backend.Udp)
		}
		step(&p, 1)
	}
	for spin := 0; (len(p.rs.msgs) < cs || len(p.rc.msgs) < ss) && spin < 10000; spin += 1 { step(&p, 1) }
	fmt.printfln("W9 endpoint fault under load: %d client and %d server messages, %d junk", cs, ss, a.n)
	testing.expect_value(t, len(p.rs.msgs), cs)
	testing.expect_value(t, len(p.rc.msgs), ss)
	for m, i in p.rs.msgs { if !is_pattern(m.data, i) { testing.fail_now(t, "a client message was changed") } }
	for m, i in p.rc.msgs { if !is_pattern(m.data, i) { testing.fail_now(t, "a server message was changed") } }
	testing.expect_value(t, conn_count(&p.s), 1)
	testing.expect_value(t, rec_count(&p.rc, .Disconnected) + rec_count(&p.rc, .Timed_Out), 0)
	testing.expect_value(t, rec_count(&p.rs, .Disconnected) + rec_count(&p.rs, .Timed_Out), 0)
	testing.expect_value(t, nlogged, 2)
	testing.expect(t, logs_have("io_uring failed at an endpoint test under load"))
}

// W10: io_uring unavailable at each setup step: both endpoints open, each logs one error naming
// the step, runs on .Udp, and they connect and talk.
@(test)
test_worst_endpoint_no_uring :: proc(t: ^testing.T) {
	if TEST_BACKEND != .Uring { return }
	for st in transport.Uring_Step.Setup ..= transport.Uring_Step.Arm {
		p: Pair
		transport.uring_fail_at = st
		pair_open(&p, {channels = CHANS[:]}, {channels = CHANS[:]})
		transport.uring_fail_at = .None
		testing.expect_value(t, p.s.t.backend, transport.Backend.Udp)
		testing.expect_value(t, p.c.t.backend, transport.Backend.Udp)
		testing.expect_value(t, nlogged, 2)
		testing.expect(t, logs_have("io_uring setup step", fmt.tprint(st), ".Udp"))
		if testing.expect(t, pair_connect(t, &p)) {
			h, _ := server(&p.c)
			send(&p.c, h, 0, transmute([]u8)string("over udp"), p.now)
			for spin := 0; len(p.rs.msgs) == 0 && spin < 1000; spin += 1 { step(&p, 1) }
			testing.expect_value(t, len(p.rs.msgs), 1)
		}
		pair_close(&p)
	}
}
