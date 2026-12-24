package endpoint

import "core:encoding/endian"
import "core:fmt"
import "core:math/rand"
import "core:mem"
import "core:slice"
import "core:strings"
import "core:testing"
import "core:time"
import "../transport"
import "../crypto"

@(private)
Msg :: struct {
	chan: int,
	data: []u8,
}

@(private)
Rec :: struct {
	kinds:   [dynamic]Event_Kind,
	msgs:    [dynamic]Msg,
	conn:    Conn_Handle,
	refuse:  Refuse_Reason,
	payload: []u8,
}

@(private)
rec_count :: proc(r: ^Rec, k: Event_Kind) -> int {
	n := 0
	for x in r.kinds { if x == k { n += 1 } }
	return n
}

@(private)
rec_free :: proc(r: ^Rec) {
	for m in r.msgs { delete(m.data) }
	delete(r.msgs)
	delete(r.kinds)
	delete(r.payload)
	r^ = {}
}

@(private)
record :: proc(user: rawptr, e: ^Endpoint, ev: Event) {
	r := (^Rec)(user)
	append(&r.kinds, ev.kind)
	#partial switch ev.kind {
	case .Connected:
		r.conn = ev.conn
		delete(r.payload)
		r.payload = slice.clone(ev.data)
	case .Message:
		append(&r.msgs, Msg{ev.channel, slice.clone(ev.data)})
	case .Refused:
		r.refuse = ev.refuse
	}
}

// Errors logged on this thread, so a test can check what was logged.
@(private, thread_local)
logged: [8]string

@(private, thread_local)
nlogged: int

// Info lines are kept for logs_have but not counted in nlogged: the once-per-process cipher line
// lands in whichever test opens an Auto endpoint first.
@(private, thread_local)
nall: int

@(private)
test_log :: proc(level: transport.Log_Level, msg: string) {
	if nall < len(logged) { logged[nall] = strings.clone(msg) }
	nall += 1
	if level != .Info { nlogged += 1 }
}

@(private)
logs_reset :: proc() {
	for s in logged[:min(nall, len(logged))] { delete(s) }
	nlogged, nall = 0, 0
}

@(private)
logs_have :: proc(parts: ..string) -> bool {
	outer: for s in logged[:min(nall, len(logged))] {
		for p in parts { if !strings.contains(s, p) { continue outer } }
		return true
	}
	return false
}

// The backend the Pair runs on: -define:WIRE_TEST_BACKEND=Udp or =Uring runs the suite over
// loopback sockets. Tests that need the Ring (its FIFO short form, a forged address) skip there.
WIRE_TEST_BACKEND :: #config(WIRE_TEST_BACKEND, "Ring")
#assert(WIRE_TEST_BACKEND == "Ring" || WIRE_TEST_BACKEND == "Udp" || WIRE_TEST_BACKEND == "Uring")
@(private)
TEST_BACKEND :: transport.Backend.Udp when WIRE_TEST_BACKEND == "Udp" else transport.Backend.Uring when WIRE_TEST_BACKEND == "Uring" else transport.Backend.Ring

@(private)
Pair :: struct {
	link:   transport.Ring_Link,
	s, c:   Endpoint,
	rs, rc: Rec,
	now:    i64,
	kp:     crypto.Keypair,
}

@(private)
pair_open :: proc(p: ^Pair, scfg, ccfg: Config) -> bool {
	transport.ring_link_init(&p.link, 512, transport.MTU_DEFAULT, context.allocator) or_return
	ok: bool
	p.kp, ok = crypto.keypair_generate()
	ok or_return
	p.now = 1_000_000_000
	s, c := scfg, ccfg
	s.role, c.role = .Server, .Client
	if TEST_BACKEND == .Ring {
		s.transport.backend, s.transport.link, s.transport.side = .Ring, &p.link, 0
		c.transport.backend, c.transport.link, c.transport.side = .Ring, &p.link, 1
	} else {
		lo := transport.addr4(127, 0, 0, 1, 0)
		s.transport.backend, s.transport.bind = TEST_BACKEND, lo
		c.transport.backend, c.transport.bind = TEST_BACKEND, lo
	}
	s.transport.log, c.transport.log = test_log, test_log
	if s.keypair == {} { s.keypair = p.kp }
	if c.server_public == {} { c.server_public = p.kp.public }
	s.on_event, s.user = record, &p.rs
	c.on_event, c.user = record, &p.rc
	open(&p.s, s, context.allocator) or_return
	open(&p.c, c, context.allocator) or_return
	return p.s.t.backend == TEST_BACKEND && p.c.t.backend == TEST_BACKEND // no fallback
}

// The server's address for connect: the zero Addr on the Ring.
@(private)
srv :: proc(p: ^Pair) -> transport.Addr {
	return {} if TEST_BACKEND == .Ring else transport.local(&p.s.t)
}

@(private)
pair_close :: proc(p: ^Pair) {
	close(&p.c, p.now)
	close(&p.s, p.now)
	transport.ring_link_destroy(&p.link, context.allocator)
	rec_free(&p.rs)
	rec_free(&p.rc)
	logs_reset()
}

@(private)
step :: proc(p: ^Pair, n: int, dt: i64 = 1_000_000) {
	for _ in 0 ..< n {
		p.now += dt
		poll(&p.c, p.now)
		poll(&p.s, p.now)
	}
}

@(private)
pair_connect :: proc(t: ^testing.T, p: ^Pair, payload: []u8 = nil) -> bool {
	if !connect(&p.c, srv(p), payload, p.now) { return false }
	for _ in 0 ..< 100 {
		step(p, 1)
		if _, ok := server(&p.c); ok && conn_count(&p.s) == 1 { return true }
	}
	return false
}

@(private)
CHANS := [?]Channel_Kind{.Reliable, .Unreliable, .Sequenced}

@(private)
pattern :: proc(buf: []u8, i, n: int) -> []u8 {
	b := buf[:n]
	for j in 0 ..< n { b[j] = u8(i * 7 + j * 13 + j >> 8) } // wraps: fill pattern
	return b
}

@(private)
is_pattern :: proc(b: []u8, i: int) -> bool {
	for j in 0 ..< len(b) { if b[j] != u8(i * 7 + j * 13 + j >> 8) { return false } } // wraps: fill pattern
	return true
}

@(private)
msg_size :: proc(i: int) -> int {
	switch i % 10 {
	case 0: return 0
	case 1: return 3000 + i % 700
	case 2: return FRAG_BYTES
	case 3: return FRAG_BYTES + 1
	case 4: return 20_000 + i % 50
	}
	return 1 + (i * 37) % 900
}

@(test)
test_endpoint_connect_and_send :: proc(t: ^testing.T) {
	for sec in Security {
		p: Pair
		cfg := Config{security = sec, channels = CHANS[:], prologue = transmute([]u8)string("game v1"), build_hash = 0xabcdef, chunks_per_conn = 512}
		testing.expect(t, pair_open(&p, cfg, cfg))
		hello := transmute([]u8)string("let me in")
		testing.expect(t, pair_connect(t, &p, hello))
		testing.expect_value(t, string(p.rs.payload), "let me in")
		h, _ := server(&p.c)
		buf: [MAX_MESSAGE]u8
		for i in 0 ..< 100 {
			testing.expect_value(t, send(&p.c, h, 0, pattern(buf[:], i, msg_size(i)), p.now), Send_Result.Ok)
			testing.expect_value(t, send(&p.s, p.rs.conn, 0, pattern(buf[:], i, msg_size(i)), p.now), Send_Result.Ok)
			if i % 10 == 9 { step(&p, 2) }
		}
		testing.expect_value(t, send(&p.c, h, 1, pattern(buf[:], 5, 30_000), p.now), Send_Result.Ok)
		testing.expect_value(t, send(&p.c, h, 2, pattern(buf[:], 6, 10), p.now), Send_Result.Ok)
		testing.expect_value(t, send(&p.c, h, 3, nil, p.now), Send_Result.Bad_Channel)
		testing.expect_value(t, send(&p.c, h, 1, buf[:], p.now), Send_Result.Ok)
		big: [MAX_MESSAGE + 1]u8
		testing.expect_value(t, send(&p.c, h, 0, big[:], p.now), Send_Result.Too_Big)
		step(&p, 20)
		got := 0
		for m in p.rs.msgs {
			if m.chan != 0 { continue }
			if len(m.data) != msg_size(got) || !is_pattern(m.data, got) { testing.fail_now(t, "reliable message differs") }
			got += 1
		}
		testing.expect_value(t, got, 100)
		testing.expect_value(t, len(p.rc.msgs), 100)
		testing.expect_value(t, len(p.rs.msgs), 103)
		testing.expect_value(t, len(p.rs.msgs[101].data), 10)
		testing.expect_value(t, len(p.rs.msgs[102].data), MAX_MESSAGE)
		testing.expect_value(t, nlogged, 0)
		disconnect(&p.c, h, p.now)
		step(&p, 3)
		testing.expect_value(t, rec_count(&p.rs, .Disconnected), 1)
		testing.expect_value(t, conn_count(&p.s), 0)
		pair_close(&p)
	}
}

@(test)
test_endpoint_reliable_under_loss :: proc(t: ^testing.T) {
	for sec in Security {
		p: Pair
		cond := transport.Conditioner_Config{enabled = true, loss_permille = 200, dup_permille = 50, latency_ns = 5_000_000, jitter_ns = 5_000_000, seed = 7}
		scfg := Config{security = sec, channels = CHANS[:], chunks_per_conn = 2048, sent_packets = 2048}
		ccfg := scfg
		scfg.transport.cond = cond
		cond.seed = 8
		ccfg.transport.cond = cond
		testing.expect(t, pair_open(&p, scfg, ccfg))
		testing.expect(t, pair_connect(t, &p))
		h, _ := server(&p.c)
		N :: 2000
		buf: [MAX_MESSAGE]u8
		sent := 0
		full := 0
		for iter := 0; iter < 200_000 && len(p.rs.msgs) < N; iter += 1 {
			for sent < N {
				r := send(&p.c, h, 0, pattern(buf[:], sent, msg_size(sent)), p.now)
				if r != .Ok {
					if r != .Window_Full && r != .No_Memory && r != .Table_Full { testing.fail_now(t, fmt.tprint("send:", r)) }
					full += 1
					break
				}
				sent += 1
			}
			step(&p, 1)
		}
		testing.expect_value(t, len(p.rs.msgs), N)
		for m, i in p.rs.msgs {
			if len(m.data) != msg_size(i) || !is_pattern(m.data, i) { testing.fail_now(t, fmt.tprint("message", i, "differs")) }
		}
		testing.expect(t, p.c.stats.resent_frags > 0)
		testing.expect(t, p.c.t.stats.cond_dropped > 0)
		testing.expect(t, full > 0)
		testing.expect_value(t, conn_count(&p.s), 1)
		// Everything acked: no chunk still held on the sender.
		step(&p, 2000)
		testing.expect_value(t, p.c.conns[0].cs.nfree, 2048)
		testing.expect_value(t, nlogged, 0)
		pair_close(&p)
	}
}

@(test)
test_endpoint_send_limits :: proc(t: ^testing.T) {
	p: Pair
	cfg := Config{channels = CHANS[:], chunks_per_conn = 512, sent_packets = 64}
	testing.expect(t, pair_open(&p, cfg, cfg))
	testing.expect(t, pair_connect(t, &p))
	h, _ := server(&p.c)
	buf: [MAX_MESSAGE]u8
	// The sent table holds 64 packets; one 64 KiB message takes MAX_FRAGS of them.
	testing.expect_value(t, send(&p.c, h, 0, buf[:], p.now), Send_Result.Ok)
	testing.expect_value(t, send(&p.c, h, 0, buf[:], p.now), Send_Result.Table_Full)
	step(&p, 5)
	testing.expect_value(t, send(&p.c, h, 0, buf[:], p.now), Send_Result.Ok)
	step(&p, 5)
	// WINDOW messages in flight, then refuse; the receiver is not polled so nothing is acked.
	n := 0
	for send(&p.c, h, 0, buf[:1], p.now) == .Ok {
		n += 1
		if n % 8 == 0 { flush(&p.c, p.now) }
		if n > WINDOW { break }
	}
	testing.expect_value(t, n, WINDOW)
	testing.expect_value(t, send(&p.c, h, 0, buf[:1], p.now), Send_Result.Window_Full)
	pair_close(&p)

	q: Pair
	small := Config{channels = CHANS[:], chunks_per_conn = 16}
	testing.expect(t, pair_open(&q, small, small))
	testing.expect(t, pair_connect(t, &q))
	h2, _ := server(&q.c)
	testing.expect_value(t, send(&q.c, h2, 0, buf[:17 * FRAG_BYTES], q.now), Send_Result.No_Memory)
	testing.expect_value(t, send(&q.c, h2, 0, buf[:16 * FRAG_BYTES], q.now), Send_Result.Ok)
	testing.expect_value(t, send(&q.c, h2, 0, buf[:1], q.now), Send_Result.No_Memory)
	step(&q, 10)
	testing.expect_value(t, send(&q.c, h2, 0, buf[:1], q.now), Send_Result.Ok)
	pair_close(&q)
}

@(test)
test_endpoint_unreliable_fragments :: proc(t: ^testing.T) {
	p: Pair
	scfg := Config{channels = CHANS[:], chunks_per_conn = 512}
	ccfg := scfg
	ccfg.transport.cond = {enabled = true, loss_permille = 30, seed = 3}
	testing.expect(t, pair_open(&p, scfg, ccfg))
	testing.expect(t, pair_connect(t, &p))
	h, _ := server(&p.c)
	buf: [MAX_MESSAGE]u8
	for i in 0 ..< 200 {
		testing.expect_value(t, send(&p.c, h, 1, pattern(buf[:], i, 5000 + i), p.now), Send_Result.Ok)
		step(&p, 1)
	}
	step(&p, 1500)
	delivered := 0
	for m in p.rs.msgs {
		i := len(m.data) - 5000
		if i < 0 || i >= 200 || !is_pattern(m.data, i) { testing.fail_now(t, "unreliable message differs") }
		delivered += 1
	}
	testing.expect(t, delivered > 100 && delivered < 200)
	testing.expect(t, p.s.stats.reasm_expired > 0)
	// Every slot expired: the receiver holds no chunk.
	testing.expect_value(t, p.s.conns[p.rs.conn.index].cs.nfree, 512)

	// Sequenced: an older message after a newer one is dropped.
	cs := &p.s.conns[p.rs.conn.index].cs
	before := len(p.rs.msgs)
	body: [64]u8
	for id in ([]u16{10, 12, 11, 12, 13}) {
		n := ACK_BYTES + put_frame_header(body[ACK_BYTES:], 2, id, 1, 0, 1) + 1
		chan_receive(&p.s, int(p.rs.conn.index), cs.rx_top + 1, body[:n])
	}
	testing.expect_value(t, len(p.rs.msgs) - before, 3)
	pair_close(&p)
}

@(test)
test_endpoint_timeouts :: proc(t: ^testing.T) {
	p: Pair
	cfg := Config{channels = CHANS[:]}
	testing.expect(t, pair_open(&p, cfg, cfg))
	// No server polling: the client gives up after HANDSHAKE_GIVE_UP_NS.
	testing.expect(t, connect(&p.c, srv(&p), nil, p.now))
	for _ in 0 ..< 600 {
		p.now += 10_000_000
		poll(&p.c, p.now)
	}
	testing.expect_value(t, rec_count(&p.rc, .Connect_Failed), 1)
	// Hellos sent: 0, 250, 750, 1750, 3750 ms.
	testing.expect_value(t, p.c.t.stats.tx_datagrams, 5)
	// Drop the stale hellos unread, then connect; the server stops hearing the client and times
	// it out, and so does the client.
	for rx := transport.recv_batch(&p.s.t, p.now); len(rx) > 0; rx = transport.recv_batch(&p.s.t, p.now) { transport.recv_done(&p.s.t) }
	testing.expect(t, pair_connect(t, &p))
	for _ in 0 ..< 300 {
		p.now += 50_000_000
		poll(&p.s, p.now)
	}
	testing.expect_value(t, rec_count(&p.rs, .Timed_Out), 1)
	// The client still has the server's keepalives queued; once read, it hears nothing more.
	poll(&p.c, p.now)
	p.now += TIMEOUT_NS
	poll(&p.c, p.now)
	testing.expect_value(t, rec_count(&p.rc, .Timed_Out), 1)
	// Keepalives keep an idle connection up.
	testing.expect(t, pair_connect(t, &p))
	step(&p, 300, 50_000_000)
	testing.expect_value(t, conn_count(&p.s), 1)
	_, ok := server(&p.c)
	testing.expect(t, ok)
	pair_close(&p)
}

@(test)
test_endpoint_mode_and_build_mismatch :: proc(t: ^testing.T) {
	{
		p: Pair
		testing.expect(t, pair_open(&p, {channels = CHANS[:]}, {channels = CHANS[:], security = .Plaintext}))
		testing.expect(t, !pair_connect(t, &p))
		testing.expect_value(t, rec_count(&p.rc, .Refused), 1)
		testing.expect_value(t, p.rc.refuse, Refuse_Reason.Mode_Mismatch)
		testing.expect_value(t, p.s.stats.refused_mode, 1)
		testing.expect(t, logs_have("refused a client whose security mode"))
		testing.expect(t, logs_have("refused this client's security mode"))
		pair_close(&p)
	}
	{
		p: Pair
		testing.expect(t, pair_open(&p, {channels = CHANS[:], build_hash = 0x1111}, {channels = CHANS[:], build_hash = 0x2222}))
		testing.expect(t, !pair_connect(t, &p))
		testing.expect_value(t, p.rc.refuse, Refuse_Reason.Build_Mismatch)
		testing.expect_value(t, p.s.stats.refused_build, 1)
		testing.expect(t, logs_have("2222", "1111", "refused a client built"))
		testing.expect(t, logs_have("2222", "1111", "refused this client's build"))
		pair_close(&p)
	}
}

// One schema built under two shuffle seeds: the build hashes differ (copies of the codec package's
// TEST_BUILD_HASH and SEED_BUILD_HASH), so the server refuses the other build at hello.
TEST_BUILD :: u64(0x512e084663973c5b)
SEED_BUILD :: u64(0x38c52d1687cb313f)

@(test)
test_endpoint_codec_seed_refused :: proc(t: ^testing.T) {
	testing.expect(t, TEST_BUILD != SEED_BUILD)
	p: Pair
	testing.expect(t, pair_open(&p, {channels = CHANS[:], build_hash = TEST_BUILD}, {channels = CHANS[:], build_hash = SEED_BUILD}))
	testing.expect(t, !pair_connect(t, &p))
	testing.expect_value(t, p.rc.refuse, Refuse_Reason.Build_Mismatch)
	testing.expect_value(t, p.s.stats.refused_build, 1)
	testing.expect(t, logs_have("refused a client built"))
	pair_close(&p)
}

// An on-path rewrite of the mode byte or the build hash in an encrypted hello: the header check
// refuses a rewritten mode, and a hash rewritten to the server's passes the header check but
// fails the handshake, because the client mixed its own hash into the Noise prologue.
@(test)
test_endpoint_hello_rewrite :: proc(t: ^testing.T) {
	p: Pair
	testing.expect(t, pair_open(&p, {channels = CHANS[:], build_hash = 5}, {channels = CHANS[:], build_hash = 6}))
	testing.expect(t, connect(&p.c, srv(&p), nil, p.now))
	hello := slice.clone(p.c.hello)
	defer delete(hello)
	d := transport.Datagram{buf = hello, len = len(hello)}
	hello[2] = u8(Security.Plaintext)
	endian_put_u64(hello[32:], 5)
	packet_in(&p.s, &d)
	testing.expect_value(t, p.s.stats.refused_mode, 1)
	hello[2] = u8(Security.Encrypted)
	hello[4] ~= 1 // a new client id, so the server does not take it as a repeat
	packet_in(&p.s, &d)
	testing.expect_value(t, p.s.stats.handshake_failed, 1)
	testing.expect_value(t, conn_count(&p.s), 0)
	// Unchanged, the hash mismatch is refused.
	copy(hello, p.c.hello)
	packet_in(&p.s, &d)
	testing.expect_value(t, p.s.stats.refused_build, 1)
	tx_flush(&p.s)
	pair_close(&p)
}

@(private)
endian_put_u64 :: proc(b: []u8, v: u64) {
	for i in 0 ..< 8 { b[i] = u8(v >> uint(8 * i)) }
}

// A flood of padded hellos from spoofed addresses: no reply is larger than its request, the
// limits and the cookie path engage, and a real client still connects.
@(test)
test_endpoint_spoof_flood :: proc(t: ^testing.T) {
	p: Pair
	testing.expect(t, pair_open(&p, {channels = CHANS[:], max_conns = 4}, {channels = CHANS[:]}))
	// The client side's transport is the wire: read the server's replies off it directly.
	r := rand.create(1)
	buf: [HELLO_BYTES]u8
	replies, reply_bytes, sent_bytes := 0, 0, 0
	for i in 0 ..< 20_000 {
		for &b in buf { b = u8(rand.uint32(rand.default_random_generator(&r))) }
		buf[0], buf[1], buf[2], buf[3] = WIRE_VERSION, u8(Packet_Type.Hello), u8(Security.Encrypted), u8(crypto.Cipher.ChaCha)
		endian_put_u64(buf[32:], 0)
		buf[28], buf[29], buf[30], buf[31] = 32, 0, shape_byte(&p.s), 0
		n := HELLO_BYTES if i % 5 != 0 else 600
		d := transport.Datagram{buf = buf[:], len = n}
		d.addr.ip[0], d.addr.ip[1], d.addr.ip[2] = 10, u8(i >> 8), u8(i) // wraps: low byte
		d.addr.port = u16(i)
		sent_bytes += n
		p.now += 10_000 // 100k hellos per second
		packet_in(&p.s, &d)
		tx_flush(&p.s)
		for rx := transport.recv_batch(&p.c.t, p.now); len(rx) > 0; rx = transport.recv_batch(&p.c.t, p.now) {
			for x in rx {
				if x.len > HELLO_BYTES { testing.fail_now(t, "a reply is larger than a hello") }
				replies += 1
				reply_bytes += x.len
			}
			transport.recv_done(&p.c.t)
		}
	}
	st := p.s.stats
	testing.expect_value(t, st.unpadded_hello, 4000)
	testing.expect(t, st.cookies_sent > 10_000)
	testing.expect(t, st.handshake_failed > 0 && st.handshake_failed < 1000)
	testing.expect_value(t, conn_count(&p.s), 0)
	testing.expect(t, reply_bytes * 10 < sent_bytes)
	// A real client while the server is under load: answered with a cookie, it comes back with it
	// and connects.
	p.s.global.tokens = 10
	p.s.global.last_ns = p.now + 1_000_000_000 // no refill during the connect
	testing.expect(t, pair_connect(t, &p))
	testing.expect(t, p.s.stats.cookies_sent > st.cookies_sent)
	testing.expect_value(t, nlogged, 0)
	pair_close(&p)
}

@(test)
test_endpoint_replay_and_spoof :: proc(t: ^testing.T) {
	if TEST_BACKEND != .Ring { return } // feeds packets from made-up addresses, or needs the Ring's FIFO short form
	p: Pair
	testing.expect(t, pair_open(&p, {channels = CHANS[:]}, {channels = CHANS[:]}))
	testing.expect(t, pair_connect(t, &p))
	h, _ := server(&p.c)
	data := transmute([]u8)string("once")
	send(&p.c, h, 1, data, p.now)
	flush(&p.c, p.now)
	rx := transport.recv_batch(&p.s.t, p.now)
	testing.expect_value(t, len(rx), 1)
	pkt := slice.clone(rx[0].buf[:rx[0].len])
	defer delete(pkt)
	transport.recv_done(&p.s.t)
	d := transport.Datagram{buf = pkt, len = len(pkt)}
	cp := slice.clone(pkt)
	defer delete(cp)
	packet_in(&p.s, &d)
	testing.expect_value(t, len(p.rs.msgs), 1)
	copy(pkt, cp)
	packet_in(&p.s, &d)
	testing.expect_value(t, p.s.stats.replayed, 1)
	// From another address: a short form finds no connection there; a long form may migrate,
	// so its tag is checked, and fails on the changed seq.
	cp[0] = cp[0] & ~u8(HDR_SEQ) | (cp[0] + 5) & HDR_SEQ
	if cp[0] & HDR_LONG != 0 { cp[5] += 5 }
	copy(pkt, cp)
	d.addr.port = 9
	packet_in(&p.s, &d)
	long := cp[0] & HDR_LONG != 0
	testing.expect_value(t, p.s.stats.auth_failed if long else p.s.stats.unknown_addr, 1)
	testing.expect_value(t, p.s.stats.migrations, 0)
	// Tampered: a new seq the tag does not cover.
	d.addr = {}
	copy(pkt, cp)
	packet_in(&p.s, &d)
	testing.expect_value(t, p.s.stats.auth_failed, 2 if long else 1)
	testing.expect_value(t, len(p.rs.msgs), 1)
	// The connection still works.
	send(&p.c, h, 1, data, p.now)
	step(&p, 2)
	testing.expect_value(t, len(p.rs.msgs), 2)
	pair_close(&p)
}

// Random bodies into the frame parser of a live plaintext connection: no crash, no chunk leaked,
// the connection still works. 100k cases.
@(test)
test_endpoint_frame_fuzz :: proc(t: ^testing.T) {
	p: Pair
	cfg := Config{security = .Plaintext, channels = CHANS[:], chunks_per_conn = 512}
	testing.expect(t, pair_open(&p, cfg, cfg))
	testing.expect(t, pair_connect(t, &p))
	ci := int(p.rs.conn.index)
	cs := &p.s.conns[ci].cs
	r := rand.create(2)
	g := rand.default_random_generator(&r)
	body: [transport.MTU_DEFAULT]u8
	start := time.tick_now()
	for i in 0 ..< 100_000 {
		n := ACK_BYTES + int(rand.uint32(g) % (transport.MTU_DEFAULT - DATA_HEADER_MAX - ACK_BYTES))
		for &b in body[:n] { b = u8(rand.uint32(g)) }
		mem_zero(body[:ACK_BYTES])
		// Mostly well-formed frame headers, so the cases reach storage and delivery.
		off := ACK_BYTES
		for off + FRAME_FRAG_HEADER < n && rand.uint32(g) % 4 != 0 {
			left := n - off - FRAME_FRAG_HEADER
			count := 1 + int(rand.uint32(g) % 4)
			k := min(left, FRAG_BYTES)
			index := int(rand.uint32(g)) % count
			if count > 1 && index < count - 1 && k < FRAG_BYTES { count, index = 1, 0 }
			id := u16(rand.uint32(g) % 300)
			off += put_frame_header(body[off:], u8(rand.uint32(g) % 3), id, k, index, count) + k
		}
		if off <= n && rand.uint32(g) % 2 == 0 { n = off }
		cs.rx_top = u64(i + 1)
		chan_receive(&p.s, ci, u64(i + 1), body[:n])
		if i % 1000 == 0 { p.now += 300_000_000; reasm_expire(&p.s, cs) }
	}
	elapsed := time.tick_since(start)
	testing.expectf(t, elapsed < 5 * time.Second, "fuzz took %v", elapsed)
	fmt.printfln("wire frame fuzz: 100000 cases in %v (bad_frames %d, no_memory %d, messages %d)", elapsed, p.s.stats.bad_frames, p.s.stats.no_memory, len(p.rs.msgs))
	testing.expect_value(t, conn_count(&p.s), 1)
	// Chunks still held belong to buffered reliable messages and live reassembly slots only.
	held := 0
	for i in 0 ..< cs.nchan {
		for &m in cs.chans[i].rx_msgs { if m.live { held += int(popcount(m.mask)) } }
	}
	for &m in cs.reasm { if m.live { held += int(popcount(m.mask)) } }
	testing.expect_value(t, cs.nfree + held, 512)
	pair_close(&p)
}

@(private)
mem_zero :: proc(b: []u8) { for &x in b { x = 0 } }

@(private)
popcount :: proc(x: u64) -> int {
	n := 0
	for v := x; v != 0; v &= v - 1 { n += 1 }
	return n
}

// A valid hello (a real Noise message 1, built as a client would) from a spoofed address that
// never answers the welcome. f is the client endpoint that builds it: p.c, or one of its own when
// p.c is connected.
@(private)
forge_hello :: proc(p: ^Pair, f: ^Endpoint, i: int, cookie_from: ^Endpoint = nil) -> bool {
	if !connect(f, {}, nil, p.now) { return false }
	hello := slice.clone(f.hello)
	defer delete(hello)
	client_id := f.conns[0].client_id
	conn_free(f, 0)
	d := transport.Datagram{buf = hello, len = len(hello)}
	d.addr.ip[0], d.addr.ip[1], d.addr.ip[2] = 10, u8(i >> 8), u8(i) // wraps: low byte
	d.addr.port = u16(1000 + i)
	if cookie_from != nil {
		epoch := u32(cookie_from.now / COOKIE_EPOCH_NS)
		endian_put_u64(hello[12:], u64(epoch))
		endian_put_u64(hello[16:], cookie_mac(cookie_from, d.addr, client_id, epoch))
	}
	p.now += 1_000_000
	p.s.now = p.now
	packet_in(&p.s, &d)
	tx_flush(&p.s)
	// The spoofed addresses never hear back: drop the server's replies off the wire.
	for rx := transport.recv_batch(&p.c.t, p.now); len(rx) > 0; rx = transport.recv_batch(&p.c.t, p.now) { transport.recv_done(&p.c.t) }
	return true
}

// A flood of valid hellos from spoofed addresses at the default config: the spoofers hold only
// pending slots, at most half of them, the game sees no Connected event for any, a real client
// still connects, and the pending slots expire.
@(test)
test_endpoint_valid_hello_flood :: proc(t: ^testing.T) {
	for sec in Security {
		p: Pair
		testing.expect(t, pair_open(&p, {channels = CHANS[:], security = sec}, {channels = CHANS[:], security = sec}))
		for i in 0 ..< 300 { testing.expect(t, forge_hello(&p, &p.c, i)) }
		st := p.s.stats
		testing.expect_value(t, p.s.npending, 32)
		testing.expect_value(t, rec_count(&p.rs, .Connected), 0)
		testing.expect_value(t, conn_count(&p.s), 0)
		testing.expect(t, st.cookies_sent > 200)
		testing.expect_value(t, st.conns_full, 0)
		// A real client, under load: it echoes its cookie and connects.
		testing.expect(t, pair_connect(t, &p))
		testing.expect_value(t, rec_count(&p.rs, .Connected), 1)
		testing.expect(t, p.s.stats.cookies_sent > st.cookies_sent)
		// The spoofed slots expire; the real connection stays.
		step(&p, 60, 100_000_000)
		testing.expect_value(t, p.s.npending, 0)
		testing.expect_value(t, p.s.stats.pending_expired, 32)
		testing.expect_value(t, conn_count(&p.s), 1)
		testing.expect_value(t, rec_count(&p.rs, .Connected), 1)
		testing.expect_value(t, rec_count(&p.rs, .Timed_Out), 0)
		testing.expect_value(t, nlogged, 0)
		pair_close(&p)
	}
}

// With no slot free, a hello takes the oldest pending slot, never a confirmed one; a hello whose
// message 1 fails evicts nobody.
@(test)
test_endpoint_pending_eviction :: proc(t: ^testing.T) {
	p: Pair
	testing.expect(t, pair_open(&p, {channels = CHANS[:], max_conns = 2}, {channels = CHANS[:]}))
	testing.expect(t, pair_connect(t, &p)) // slot 0, confirmed
	// The forger: a client endpoint on a link of its own, used only to build hellos.
	link: transport.Ring_Link
	testing.expect(t, transport.ring_link_init(&link, 16, transport.MTU_DEFAULT, context.allocator))
	f: Endpoint
	fcfg := Config{role = .Client, channels = CHANS[:], server_public = p.kp.public}
	fcfg.transport.backend, fcfg.transport.link, fcfg.transport.side, fcfg.transport.log = .Ring, &link, 1, test_log
	testing.expect(t, open(&f, fcfg, context.allocator))
	defer { close(&f, p.now); transport.ring_link_destroy(&link, context.allocator) }
	testing.expect(t, forge_hello(&p, &f, 1, &p.s)) // slot 1, pending
	testing.expect_value(t, p.s.npending, 1)
	first := p.s.conns[1].id
	// A garbage hello with a valid cookie: its message 1 fails, so the pending slot stays.
	{
		hello := make([]u8, HELLO_BYTES)
		defer delete(hello)
		hello[0], hello[1], hello[2], hello[3] = WIRE_VERSION, u8(Packet_Type.Hello), u8(Security.Encrypted), u8(crypto.Cipher.ChaCha)
		endian_put_u64(hello[4:], 77)
		hello[28], hello[30] = 64, shape_byte(&p.s)
		d := transport.Datagram{buf = hello, len = len(hello)}
		d.addr.ip[0], d.addr.port = 11, 5
		epoch := u32(p.s.now / COOKIE_EPOCH_NS)
		endian_put_u64(hello[12:], u64(epoch))
		endian_put_u64(hello[16:], cookie_mac(&p.s, d.addr, 77, epoch))
		packet_in(&p.s, &d)
		testing.expect_value(t, p.s.stats.handshake_failed, 1)
		testing.expect_value(t, p.s.stats.pending_evicted, 0)
		testing.expect_value(t, p.s.conns[1].id, first)
	}
	// A valid hello with a cookie takes the pending slot.
	testing.expect(t, forge_hello(&p, &f, 2, &p.s))
	testing.expect_value(t, p.s.stats.pending_evicted, 1)
	testing.expect_value(t, p.s.npending, 1)
	testing.expect(t, p.s.conns[1].id != first)
	testing.expect_value(t, conn_count(&p.s), 1)
	testing.expect_value(t, p.s.stats.conns_full, 0)
	testing.expect_value(t, rec_count(&p.rs, .Connected), 1)
	pair_close(&p)
}

// A forged welcome (right client id and address, a body that fails to decrypt) before the real
// one: the client keeps its handshake and connects on the real welcome.
@(test)
test_endpoint_forged_welcome :: proc(t: ^testing.T) {
	p: Pair
	testing.expect(t, pair_open(&p, {channels = CHANS[:]}, {channels = CHANS[:]}))
	testing.expect(t, connect(&p.c, srv(&p), nil, p.now))
	w: [WELCOME_MAX]u8
	w[0], w[1], w[2], w[3] = WIRE_VERSION, u8(Packet_Type.Welcome), u8(Security.Encrypted), u8(p.c.conns[0].cipher)
	endian_put_u64(w[4:], p.c.conns[0].client_id)
	for &b in w[WELCOME_HEADER:] { b = 0x5a }
	d := transport.Datagram{buf = w[:], len = len(w), addr = p.c.conns[0].addr}
	packet_in(&p.c, &d)
	testing.expect_value(t, p.c.stats.handshake_failed, 1)
	for _ in 0 ..< 100 {
		step(&p, 1)
		if _, ok := server(&p.c); ok && conn_count(&p.s) == 1 { break }
	}
	_, ok := server(&p.c)
	testing.expect(t, ok)
	testing.expect_value(t, conn_count(&p.s), 1)
	testing.expect_value(t, rec_count(&p.rc, .Connect_Failed), 0)
	pair_close(&p)
}

// crypto.Cipher tests ----------------------------------------------------------------------------------

// A pinned server refuses the other pinned cipher, both ways: Refused with Cipher_Mismatch, both
// sides count it and log it.
@(test)
test_endpoint_cipher_mismatch :: proc(t: ^testing.T) {
	for pins in ([?][2]crypto.Cipher{{.ChaCha, .AES}, {.AES, .ChaCha}}) {
		p: Pair
		testing.expect(t, pair_open(&p, {channels = CHANS[:], cipher = pins[0]}, {channels = CHANS[:], cipher = pins[1]}))
		testing.expect(t, !pair_connect(t, &p))
		testing.expect_value(t, rec_count(&p.rc, .Refused), 1)
		testing.expect_value(t, p.rc.refuse, Refuse_Reason.Cipher_Mismatch)
		testing.expect_value(t, p.s.stats.refused_cipher, 1)
		testing.expect_value(t, p.c.stats.refused_cipher, 1)
		testing.expect_value(t, conn_count(&p.s), 0)
		testing.expect(t, logs_have("refused a client offering", crypto.cipher_name(pins[1]), crypto.cipher_name(pins[0])))
		testing.expect(t, logs_have("the server takes only", "pinned"))
		testing.expect_value(t, nlogged, 2)
		pair_close(&p)
	}
}

// Auto on both sides agrees, on what this CPU supports; an Auto server takes a client pinned to
// ChaCha (what an Auto client without AES-NI offers).
@(test)
test_endpoint_cipher_auto_agree :: proc(t: ^testing.T) {
	want, _ := crypto.cipher_resolve(.Auto, crypto.aes_hw())
	for pin in ([?]crypto.Cipher{.Auto, .ChaCha}) {
		p: Pair
		testing.expect(t, pair_open(&p, {channels = CHANS[:]}, {channels = CHANS[:], cipher = pin}))
		testing.expect(t, pair_connect(t, &p))
		h, _ := server(&p.c)
		expect := want if pin == .Auto else .ChaCha
		testing.expect_value(t, conn_cipher(&p.c, h), expect)
		testing.expect_value(t, conn_cipher(&p.s, p.rs.conn), expect)
		testing.expect_value(t, p.s.stats.refused_cipher, 0)
		testing.expect_value(t, nlogged, 0)
		pair_close(&p)
	}
}

// An Auto server without AES-NI (forced through the resolve hook) refuses an AES-256-GCM offer
// and names ChaCha: an Auto client retries once and connects on ChaCha; a pinned AES client fails.
@(test)
test_endpoint_cipher_no_hw_server :: proc(t: ^testing.T) {
	for pin in ([?]crypto.Cipher{.Auto, .AES}) {
		p: Pair
		testing.expect(t, pair_open(&p, {channels = CHANS[:]}, {channels = CHANS[:], cipher = pin}))
		p.s.offer, p.s.takes = crypto.cipher_resolve(.Auto, false)
		p.c.offer, _ = crypto.cipher_resolve(pin, true)
		testing.expect_value(t, p.c.offer, crypto.Cipher.AES)
		ok := pair_connect(t, &p)
		testing.expect_value(t, p.s.stats.refused_cipher, 1)
		testing.expect_value(t, p.c.stats.refused_cipher, 1)
		if pin == .Auto {
			testing.expect(t, ok)
			h, _ := server(&p.c)
			testing.expect_value(t, conn_cipher(&p.c, h), crypto.Cipher.ChaCha)
			testing.expect_value(t, conn_cipher(&p.s, p.rs.conn), crypto.Cipher.ChaCha)
			testing.expect(t, logs_have("retrying once with ChaCha20-Poly1305"))
			testing.expect_value(t, nlogged, 0) // the server is Auto: no error; the retry is Info
		} else {
			testing.expect(t, !ok)
			testing.expect_value(t, p.rc.refuse, Refuse_Reason.Cipher_Mismatch)
			testing.expect(t, logs_have("the server takes only ChaCha20-Poly1305", "pinned"))
			testing.expect_value(t, nlogged, 1)
		}
		pair_close(&p)
	}
}

@(private)
forge_refuse :: proc(p: ^Pair, named: u8) {
	b: [REFUSE_PACKET]u8
	b[0], b[1], b[2], b[3] = WIRE_VERSION, u8(Packet_Type.Refuse), u8(Security.Encrypted), u8(Refuse_Reason.Cipher_Mismatch)
	endian_put_u64(b[4:], p.c.conns[0].client_id)
	b[20] = named
	d := transport.Datagram{buf = b[:], len = len(b)}
	packet_in(&p.c, &d)
}

// Forged cipher refuses: one naming no known cipher, or the cipher the client offered, is
// ignored; one naming the other cipher moves an Auto client once, and a second is not followed.
// Either way the real welcome connects.
@(test)
test_endpoint_cipher_forged_refuse :: proc(t: ^testing.T) {
	if TEST_BACKEND != .Ring { return } // feeds packets from made-up addresses, or needs the Ring's FIFO short form
	{
		p: Pair
		testing.expect(t, pair_open(&p, {channels = CHANS[:]}, {channels = CHANS[:]}))
		testing.expect(t, connect(&p.c, srv(&p), nil, p.now))
		offer := p.c.conns[0].cipher
		forge_refuse(&p, 0)
		forge_refuse(&p, 9)
		forge_refuse(&p, u8(offer))
		testing.expect_value(t, p.c.stats.refuse_ignored, 3)
		testing.expect_value(t, p.c.stats.refused_cipher, 0)
		testing.expect_value(t, p.c.conns[0].state, Conn_State.Connecting)
		for _ in 0 ..< 100 {
			step(&p, 1)
			if conn_count(&p.s) == 1 { break }
		}
		h, ok := server(&p.c)
		testing.expect(t, ok)
		testing.expect_value(t, conn_cipher(&p.c, h), offer)
		testing.expect_value(t, nlogged, 0)
		pair_close(&p)
	}
	{
		// A forged refuse naming the other cipher: the Auto client moves to it (speed only).
		p: Pair
		testing.expect(t, pair_open(&p, {channels = CHANS[:]}, {channels = CHANS[:]}))
		p.c.offer = .AES
		testing.expect(t, connect(&p.c, srv(&p), nil, p.now))
		forge_refuse(&p, u8(crypto.Cipher.ChaCha))
		testing.expect_value(t, p.c.conns[0].cipher, crypto.Cipher.ChaCha)
		testing.expect(t, p.c.conns[0].retried)
		forge_refuse(&p, u8(crypto.Cipher.AES)) // not followed: the client fails rather than loop
		testing.expect_value(t, rec_count(&p.rc, .Refused), 1)
		testing.expect(t, logs_have("already retried once"))
		pair_close(&p)
	}
}

// An on-path rewrite of the offer: the server reads message 1 under the other suite and
// prologue, and the handshake fails. A welcome whose echo is not the offer is dropped before
// the handshake is touched, and the real welcome still connects.
@(test)
test_endpoint_cipher_rewrite :: proc(t: ^testing.T) {
	if TEST_BACKEND != .Ring { return } // feeds packets from made-up addresses, or needs the Ring's FIFO short form
	p: Pair
	testing.expect(t, pair_open(&p, {channels = CHANS[:]}, {channels = CHANS[:]}))
	p.s.offer, p.s.takes = crypto.cipher_resolve(.Auto, true)
	p.c.offer = .AES
	testing.expect(t, connect(&p.c, srv(&p), nil, p.now))
	hello := slice.clone(p.c.hello)
	defer delete(hello)
	hello[3] = u8(crypto.Cipher.ChaCha)
	d := transport.Datagram{buf = hello, len = len(hello)}
	p.s.now = p.now
	packet_in(&p.s, &d)
	testing.expect_value(t, p.s.stats.handshake_failed, 1)
	testing.expect_value(t, p.s.npending, 0)
	// a welcome echoing the wrong cipher
	saved := p.c.conns[0].hs
	w: [WELCOME_MAX]u8
	w[0], w[1], w[2], w[3] = WIRE_VERSION, u8(Packet_Type.Welcome), u8(Security.Encrypted), u8(crypto.Cipher.ChaCha)
	endian_put_u64(w[4:], p.c.conns[0].client_id)
	dw := transport.Datagram{buf = w[:], len = len(w)}
	packet_in(&p.c, &dw)
	testing.expect_value(t, p.c.stats.bad_cipher, 1)
	testing.expect_value(t, p.c.stats.handshake_failed, 0)
	testing.expect(t, mem.compare_ptrs(&saved, &p.c.conns[0].hs, size_of(saved)) == 0)
	for _ in 0 ..< 100 {
		step(&p, 1)
		if conn_count(&p.s) == 1 { break }
	}
	h, ok := server(&p.c)
	testing.expect(t, ok)
	testing.expect_value(t, conn_cipher(&p.c, h), crypto.Cipher.AES)
	testing.expect_value(t, nlogged, 0)
	pair_close(&p)
}

// Plaintext ignores the cipher setting: byte 3 goes out as 0, and a Plaintext server drops a
// hello with anything else there.
@(test)
test_endpoint_cipher_plaintext :: proc(t: ^testing.T) {
	p: Pair
	cfg := Config{security = .Plaintext, channels = CHANS[:], cipher = .AES}
	testing.expect(t, pair_open(&p, cfg, cfg))
	testing.expect(t, connect(&p.c, srv(&p), nil, p.now))
	testing.expect_value(t, p.c.hello[3], 0)
	hello := slice.clone(p.c.hello)
	defer delete(hello)
	hello[3] = u8(crypto.Cipher.ChaCha)
	d := transport.Datagram{buf = hello, len = len(hello)}
	p.s.now = p.now
	packet_in(&p.s, &d)
	testing.expect_value(t, p.s.stats.bad_cipher, 1)
	testing.expect_value(t, p.s.npending, 0)
	for _ in 0 ..< 100 {
		step(&p, 1)
		if conn_count(&p.s) == 1 { break }
	}
	h, ok := server(&p.c)
	testing.expect(t, ok)
	testing.expect_value(t, conn_cipher(&p.c, h), crypto.Cipher.Auto)
	testing.expect_value(t, nlogged, 0)
	pair_close(&p)
}

// Random data packets with a valid header for a live connection, under each cipher: every one
// fails its tag, nothing crashes, the replay window does not move, and the connection still works.
@(test)
test_endpoint_cipher_packet_fuzz :: proc(t: ^testing.T) {
	for cipher in ([?]crypto.Cipher{.ChaCha, .AES}) {
		p: Pair
		cfg := Config{channels = CHANS[:], cipher = cipher}
		testing.expect(t, pair_open(&p, cfg, cfg))
		testing.expect(t, pair_connect(t, &p))
		ci := int(p.rs.conn.index)
		c := &p.s.conns[ci]
		testing.expect_value(t, c.cipher, cipher)
		r := rand.create(u64(cipher))
		g := rand.default_random_generator(&r)
		buf: [transport.MTU_DEFAULT]u8
		N :: 20_000
		top := c.cs.rx_top
		checks, trials := p.s.stats.tag_checks, p.s.stats.rekey_trials
		for _ in 0 ..< N {
			n := LONG_HEADER + ACK_BYTES + crypto.TAG_BYTES + int(rand.uint32(g) % (transport.MTU_DEFAULT - LONG_HEADER - ACK_BYTES - crypto.TAG_BYTES))
			for &b in buf[:n] { b = u8(rand.uint32(g)) }
			seq := c.sess.rx.top + 1 + u64(rand.uint32(g) % 1000)
			buf[0] = DATA_MARK | HDR_LONG | u8(seq & HDR_SEQ)
			endian.unchecked_put_u32le(buf[1:], c.id)
			endian.unchecked_put_u32le(buf[5:], u32(seq))
			d := transport.Datagram{buf = buf[:n], len = n, addr = c.addr}
			packet_in(&p.s, &d)
		}
		testing.expect_value(t, p.s.stats.auth_failed, N)
		// Each one tried under both keys once a switch is on (a small WIRE_REKEY_AT).
		testing.expect_value(t, p.s.stats.tag_checks - checks, N + p.s.stats.rekey_trials - trials)
		testing.expect_value(t, p.s.stats.rekey_trials - trials > 0, WIRE_REKEY_AT != 0 && WIRE_REKEY_AT < N)
		testing.expect_value(t, c.cs.rx_top, top)
		h, _ := server(&p.c)
		data := [?]u8{1, 2, 3}
		send(&p.c, h, 0, data[:], p.now)
		step(&p, 3)
		testing.expect_value(t, len(p.rs.msgs), 1)
		testing.expect_value(t, nlogged, 0)
		pair_close(&p)
	}
}

// Header forms, migration, toggles ---------------------------------------------------------------

// Sends one unreliable message from the client and takes the packet off the server's transport
// before the server sees it. long forces the long form through the migration timer.
@(private)
capture :: proc(p: ^Pair, long: bool) -> []u8 {
	h, _ := server(&p.c)
	c := &p.c.conns[0]
	c.last_long_ns = p.now - 10_000_000_000 if long else p.now
	c.last_recv_ns = p.now
	buf: [8]u8
	endian.unchecked_put_u64le(buf[:], u64(c.sess.tx_seq))
	send(&p.c, h, 1, buf[:], p.now)
	flush(&p.c, p.now)
	rx := transport.recv_batch(&p.s.t, p.now)
	if len(rx) != 1 { return nil }
	pkt := slice.clone(rx[0].buf[:rx[0].len])
	transport.recv_done(&p.s.t)
	return pkt
}

// Feeds a copy of pkt to the server as if it came from addr.
@(private)
deliver :: proc(p: ^Pair, pkt: []u8, addr: transport.Addr) {
	b := slice.clone(pkt)
	defer delete(b)
	d := transport.Datagram{buf = b, len = len(b), addr = addr}
	p.s.now = p.now
	packet_in(&p.s, &d)
}

// Ack traffic both ways, so the client has a peer_top and may use the short form.
@(private)
warm :: proc(p: ^Pair) {
	h, _ := server(&p.c)
	for _ in 0 ..< 4 {
		send(&p.c, h, 0, transmute([]u8)string("warm"), p.now)
		send(&p.s, p.rs.conn, 0, transmute([]u8)string("warm"), p.now)
		step(p, 3)
	}
}

@(private)
server_addr_of :: proc(p: ^Pair) -> transport.Addr {
	a, _ := conn_addr(&p.s, p.rs.conn)
	return a
}

@(test)
test_endpoint_migration :: proc(t: ^testing.T) {
	if TEST_BACKEND != .Ring { return } // feeds packets from made-up addresses, or needs the Ring's FIFO short form
	p: Pair
	testing.expect(t, pair_open(&p, {channels = CHANS[:]}, {channels = CHANS[:]}))
	defer pair_close(&p)
	testing.expect(t, pair_connect(t, &p))
	warm(&p)
	home := transport.Addr{}
	moved := transport.Addr{port = 9}
	msgs := len(p.rs.msgs)
	// A short form from a new address names no connection there.
	ps := capture(&p, false)
	defer delete(ps)
	testing.expect_value(t, ps[0] & HDR_LONG, 0)
	deliver(&p, ps, moved)
	testing.expect_value(t, p.s.stats.unknown_addr, 1)
	deliver(&p, ps, home)
	// A replayed long form from a new address does not migrate, and costs no tag check.
	pl := capture(&p, true)
	defer delete(pl)
	testing.expect(t, pl[0] & HDR_LONG != 0)
	deliver(&p, pl, home)
	checks := p.s.stats.tag_checks
	deliver(&p, pl, moved)
	testing.expect_value(t, p.s.stats.replayed, 1)
	testing.expect_value(t, p.s.stats.tag_checks, checks)
	// A junk tag from a new address: one tag check, no migration.
	pj := capture(&p, true)
	defer delete(pj)
	pj[len(pj) - 1] ~= 1
	deliver(&p, pj, moved)
	testing.expect_value(t, p.s.stats.auth_failed, 1)
	pj[len(pj) - 1] ~= 1
	deliver(&p, pj, home)
	// An older seq from a new address, unseen but behind the top: no migration.
	po := capture(&p, true)
	defer delete(po)
	pn := capture(&p, true)
	defer delete(pn)
	deliver(&p, pn, home)
	deliver(&p, po, moved)
	testing.expect_value(t, p.s.stats.wrong_addr, 1)
	deliver(&p, po, home)
	testing.expect_value(t, p.s.stats.migrations, 0)
	testing.expect_value(t, len(p.rs.msgs), msgs + 5)
	// A newer long form with a good tag migrates, on probation.
	pm := capture(&p, true)
	defer delete(pm)
	deliver(&p, pm, moved)
	testing.expect_value(t, p.s.stats.migrations, 1)
	testing.expect_value(t, server_addr_of(&p), moved)
	ci := conn_of(&p.s, p.rs.conn)
	testing.expect(t, p.s.conns[ci].probation)
	// The unconfirmed address gets nothing but the probe; the rest goes home.
	data: [64]u8
	for _ in 0 ..< 8 {
		send(&p.s, p.rs.conn, 1, data[:], p.now)
		pkt_end(&p.s)
		testing.expect_value(t, p.s.txb[p.s.txn - 1].addr, home)
	}
	p.now += PROBE_FIRST_NS
	p.s.now = p.now
	send(&p.s, p.rs.conn, 1, data[:], p.now) // still open when the probe goes out
	open := p.s.txn
	probe_tick(&p.s, ci)
	testing.expect_value(t, p.s.stats.probes, 1)
	testing.expect_value(t, p.s.txb[p.s.txn - 1].addr, moved)
	testing.expect_value(t, p.s.txb[p.s.txn - 2].addr, home)
	testing.expect(t, p.s.txn >= open)
	// Packets from the new address that do not ack the probe confirm nothing, the short form too.
	for _ in 0 ..< 2 {
		pn2 := capture(&p, false)
		defer delete(pn2)
		testing.expect_value(t, pn2[0] & HDR_LONG, 0)
		deliver(&p, pn2, moved)
		testing.expect(t, p.s.conns[ci].probation)
	}
	probe_tick(&p.s, ci)
	testing.expect_value(t, p.s.stats.probes, 1) // not before its time
	// The ack of the probe confirms: the short form works there, not at home.
	flush(&p.s, p.now)
	poll(&p.c, p.now)
	pc := capture(&p, false)
	defer delete(pc)
	deliver(&p, pc, moved)
	testing.expect(t, !p.s.conns[ci].probation)
	pz := capture(&p, false)
	defer delete(pz)
	deliver(&p, pz, home)
	testing.expect_value(t, p.s.stats.unknown_addr, 2)
	deliver(&p, pz, moved)
	testing.expect_value(t, len(p.rs.msgs), msgs + 10)
	st := p.s.stats
	testing.expect_value(t, st.tag_checks - st.auth_failed, st.rx_packets)
	// Nothing was lost, and the seqs that the probe skipped do not look like it.
	for _ in 0 ..< 200 {
		send(&p.s, p.rs.conn, 1, data[:], p.now)
		flush(&p.s, p.now)
		poll(&p.c, p.now)
		pk := capture(&p, false)
		defer delete(pk)
		deliver(&p, pk, moved)
	}
	l, _ := link(&p.s, p.rs.conn)
	testing.expect(t, l.tx_acked > 100)
	testing.expect_value(t, l.tx_lost, 0)
	testing.expect_value(t, nlogged, 0)
}

// An on-path attacker relays a genuine packet from its own address before the real one arrives.
// The connection moves to the attacker on probation, the real copy is a replay, and the client's
// next packet from home moves it back.
@(test)
test_endpoint_migration_replay_first :: proc(t: ^testing.T) {
	if TEST_BACKEND != .Ring { return } // feeds packets from made-up addresses, or needs the Ring's FIFO short form
	p: Pair
	testing.expect(t, pair_open(&p, {channels = CHANS[:]}, {channels = CHANS[:]}))
	defer pair_close(&p)
	testing.expect(t, pair_connect(t, &p))
	warm(&p)
	home := transport.Addr{}
	attacker := transport.Addr{port = 66}
	msgs := len(p.rs.msgs)
	pl := capture(&p, true)
	defer delete(pl)
	deliver(&p, pl, attacker)
	testing.expect_value(t, p.s.stats.migrations, 1)
	deliver(&p, pl, home)
	testing.expect_value(t, p.s.stats.replayed, 1)
	ps := capture(&p, false)
	defer delete(ps)
	deliver(&p, ps, home)
	testing.expect_value(t, p.s.stats.migrations_reverted, 1)
	testing.expect_value(t, server_addr_of(&p), home)
	ci := conn_of(&p.s, p.rs.conn)
	testing.expect(t, !p.s.conns[ci].probation)
	// The attacker's address no longer routes.
	pa := capture(&p, false)
	defer delete(pa)
	deliver(&p, pa, attacker)
	testing.expect_value(t, p.s.stats.unknown_addr, 1)
	deliver(&p, pa, home)
	testing.expect_value(t, len(p.rs.msgs), msgs + 3)
	testing.expect_value(t, nlogged, 0)
}

@(test)
test_endpoint_migration_off :: proc(t: ^testing.T) {
	p: Pair
	testing.expect(t, pair_open(&p, {channels = CHANS[:], migrate_ms = -1}, {channels = CHANS[:], migrate_ms = -1}))
	defer pair_close(&p)
	testing.expect(t, pair_connect(t, &p))
	warm(&p)
	// The client's timers are off: a quiet second still sends the short form.
	p.now += 2_000_000_000
	pl := capture(&p, true)
	defer delete(pl)
	testing.expect_value(t, pl[0] & HDR_LONG, 0)
	// The server does not follow a long form to a new address.
	p.c.conns[0].cs.peer_top = 0 // the next packet goes out long
	pm := capture(&p, false)
	defer delete(pm)
	testing.expect(t, pm[0] & HDR_LONG != 0)
	deliver(&p, pm, {port = 9})
	testing.expect_value(t, p.s.stats.wrong_addr, 1)
	testing.expect_value(t, p.s.stats.migrations, 0)
}

@(test)
test_endpoint_config_mismatch :: proc(t: ^testing.T) {
	cases := [?][2]Config{
		{{channels = CHANS[:], tag = 8}, {channels = CHANS[:], tag = 16}},
		{{channels = CHANS[:], tag = 16}, {channels = CHANS[:], tag = 8}},
		{{channels = CHANS[:], header = .Long}, {channels = CHANS[:]}},
		{{channels = CHANS[:]}, {channels = CHANS[:], header = .Long}},
	}
	for c in cases {
		p: Pair
		testing.expect(t, pair_open(&p, c[0], c[1]))
		testing.expect(t, !pair_connect(t, &p))
		testing.expect_value(t, p.rc.refuse, Refuse_Reason.Config_Mismatch)
		testing.expect_value(t, p.s.stats.refused_config, 1)
		testing.expect(t, logs_have("refused a client whose tag and header"))
		testing.expect(t, logs_have("refused this client's tag and header"))
		testing.expect_value(t, nlogged, 2)
		pair_close(&p)
	}
	// Bad values fail at open.
	e: Endpoint
	for c in ([?]Config{{tag = 12}, {migrate_ms = -2}, {header = Header(5)}}) {
		cfg := c
		cfg.channels, cfg.transport.log = CHANS[:], test_log
		testing.expect(t, !open(&e, cfg, context.allocator))
	}
	testing.expect_value(t, nlogged, 3)
	logs_reset()
}

// Every tag and header setting carries messages, with the forms the settings ask for.
@(test)
test_endpoint_tag_and_header :: proc(t: ^testing.T) {
	if TEST_BACKEND != .Ring { return } // feeds packets from made-up addresses, or needs the Ring's FIFO short form
	for tag in ([?]int{8, 16}) {
		for hdr in Header {
			p: Pair
			cfg := Config{channels = CHANS[:], tag = tag, header = hdr}
			testing.expect(t, pair_open(&p, cfg, cfg))
			testing.expect(t, pair_connect(t, &p))
			warm(&p)
			testing.expect_value(t, crypto.session_tag_bytes(&p.c.conns[0].sess), tag)
			pk := capture(&p, false)
			testing.expect_value(t, pk[0] & HDR_LONG != 0, hdr == .Long)
			hl := LONG_HEADER if hdr == .Long else SHORT_HEADER
			// header, ack, an unreliable frame of 8 bytes, the tag
			testing.expect_value(t, len(pk), hl + ACK_BYTES + FRAME_HEADER + 8 + tag)
			msgs := len(p.rs.msgs)
			deliver(&p, pk, {})
			testing.expect_value(t, len(p.rs.msgs), msgs + 1)
			delete(pk)
			testing.expect_value(t, nlogged, 0)
			pair_close(&p)
		}
	}
}

// Forged short packets at every seq position and around the window: each is dropped, at most
// one tag check each, and the connection still works.
@(test)
test_endpoint_short_forgery :: proc(t: ^testing.T) {
	if TEST_BACKEND != .Ring { return } // feeds packets from made-up addresses, or needs the Ring's FIFO short form
	p: Pair
	testing.expect(t, pair_open(&p, {channels = CHANS[:]}, {channels = CHANS[:]}))
	defer pair_close(&p)
	testing.expect(t, pair_connect(t, &p))
	warm(&p)
	r := rand.create(7)
	gen := rand.default_random_generator(&r)
	pk: [SHORT_HEADER + ACK_BYTES + 12 + crypto.SHORT_TAG_BYTES]u8
	st := p.s.stats
	for bits in 0 ..< 32 {
		for &b in pk { b = u8(rand.uint32(gen)) }
		pk[0] = DATA_MARK | u8(bits)
		deliver(&p, pk[:], {})
	}
	testing.expect_value(t, p.s.stats.rx_packets, st.rx_packets)
	testing.expect_value(t, p.s.stats.tag_checks - p.s.stats.auth_failed, st.tag_checks - st.auth_failed)
	testing.expect(t, p.s.stats.tag_checks - st.tag_checks <= 32)
	msgs := len(p.rs.msgs)
	pg := capture(&p, false)
	defer delete(pg)
	deliver(&p, pg, {})
	testing.expect_value(t, len(p.rs.msgs), msgs + 1)
}

// Each cipher closes at its own limit: 2^32 failed tags for ChaCha, 2^26 for AES-GCM cut to 8.
@(test)
test_endpoint_integrity_limit :: proc(t: ^testing.T) {
	if TEST_BACKEND != .Ring { return } // feeds packets from made-up addresses, or needs the Ring's FIFO short form
	limits := [?]struct{cipher: crypto.Cipher, limit: u64, name: string}{
		{.ChaCha, crypto.CHACHA_8_FAIL_LIMIT, "ChaCha20-Poly1305"},
		{.AES, crypto.AES_GCM_8_FAIL_LIMIT, "AES-256-GCM"},
	}
	#assert(crypto.AES_GCM_8_FAIL_LIMIT == 1 << 26 && crypto.CHACHA_8_FAIL_LIMIT == 1 << 32)
	for l in limits {
		p: Pair
		cfg := Config{channels = CHANS[:], cipher = l.cipher}
		testing.expect(t, pair_open(&p, cfg, cfg))
		defer pair_close(&p)
		testing.expect(t, pair_connect(t, &p))
		warm(&p)
		ci := conn_of(&p.s, p.rs.conn)
		testing.expect_value(t, crypto.session_fail_limit(&p.s.conns[ci].sess), l.limit)
		p.s.conns[ci].auth_fails = l.limit - 2
		for _ in 0 ..< 2 {
			pk := capture(&p, false)
			pk[len(pk) - 1] ~= 1
			deliver(&p, pk, {})
			delete(pk)
		}
		testing.expect_value(t, p.s.stats.integrity_closed, 1)
		testing.expect_value(t, rec_count(&p.rs, .Disconnected), 1)
		testing.expect_value(t, conn_count(&p.s), 0)
		testing.expectf(t, logs_have("failed tag checks", l.name, "8-byte"), "%v", l.cipher)
		testing.expect_value(t, nlogged, 1)
		tx_flush(&p.s)
		step(&p, 3)
		testing.expect_value(t, rec_count(&p.rc, .Disconnected), 1)
		logs_reset()
	}
}

// Plaintext picks its header by link: the 1-byte form on the FIFO Ring, the long form (32 seq
// bits) where packets can reorder (here the Ring with the conditioner, as on UDP). The long form
// places a packet at its true seq however late; one more than the replay window behind is
// dropped as replayed, never taken at a wrong seq (the 2-byte form it replaced took one more
// than 8168 late as a newer one). A short form there is dropped.
@(test)
test_endpoint_plaintext_forms :: proc(t: ^testing.T) {
	if TEST_BACKEND != .Ring { return } // feeds packets from made-up addresses, or needs the Ring's FIFO short form
	{
		p: Pair
		cfg := Config{channels = CHANS[:], security = .Plaintext}
		testing.expect(t, pair_open(&p, cfg, cfg))
		testing.expect_value(t, p.s.form, Header_Form.Short)
		pair_close(&p)
	}
	p: Pair
	cfg := Config{channels = CHANS[:], security = .Plaintext}
	cfg.transport.cond = {enabled = true}
	testing.expect(t, pair_open(&p, cfg, cfg))
	defer pair_close(&p)
	testing.expect_value(t, p.s.form, Header_Form.Long)
	testing.expect_value(t, p.c.form, Header_Form.Long)
	testing.expect(t, pair_connect(t, &p))
	warm(&p)
	pkts: [40][]u8
	for &x in pkts { x = capture(&p, false) }
	defer for x in pkts { delete(x) }
	testing.expect_value(t, len(pkts[0]), LONG_HEADER + ACK_BYTES + FRAME_HEADER + 8)
	testing.expect(t, pkts[0][0] & HDR_LONG != 0, "not the long form")
	// Newest first, then the rest in order: each is up to 39 behind the top.
	msgs := len(p.rs.msgs)
	deliver(&p, pkts[39], {})
	for x in pkts[:39] { deliver(&p, x, {}) }
	testing.expect_value(t, len(p.rs.msgs), msgs + 40)
	for i in 0 ..< 40 {
		m := p.rs.msgs[msgs + i]
		x := pkts[39 if i == 0 else i - 1]
		want := endian.unchecked_get_u64le(x[len(x) - 8:])
		testing.expect_value(t, endian.unchecked_get_u64le(m.data), want)
	}
	testing.expect_value(t, p.s.stats.bad_seq, 0)
	// A packet that went into the window with its seq read as 5 bits: dropped, untaken.
	{
		x := slice.clone(pkts[0])
		defer delete(x)
		x[0] &~= HDR_LONG
		copy(x[SHORT_HEADER:], pkts[0][LONG_HEADER:])
		msgs = len(p.rs.msgs)
		deliver(&p, x[:len(x) - (LONG_HEADER - SHORT_HEADER)], {})
		testing.expect_value(t, p.s.stats.bad_seq, 1)
		testing.expect_value(t, len(p.rs.msgs), msgs)
	}
	// One packet held back while 1100, 8200 and 100,000 newer ones arrive: past the replay
	// window, each is dropped as replayed, and no message arrives at a wrong seq.
	for depth in ([?]int{1100, 8200, 100_000}) {
		old := capture(&p, false)
		defer delete(old)
		for _ in 0 ..< depth {
			x := capture(&p, false)
			deliver(&p, x, {})
			delete(x)
		}
		replayed := p.s.stats.replayed
		msgs = len(p.rs.msgs)
		deliver(&p, old, {})
		testing.expectf(t, p.s.stats.replayed == replayed + 1, "%d late: not refused", depth)
		testing.expectf(t, len(p.rs.msgs) == msgs, "%d late: taken", depth)
	}
	testing.expect_value(t, p.s.stats.bad_seq, 1)
	testing.expect_value(t, nlogged, 0)
}

// Plaintext over a reordering link: genuine packets shuffled and duplicated. Each is placed at its
// own seq, every message arrives once, and each duplicate is counted as a replay.
@(test)
test_endpoint_plaintext_reorder_fuzz :: proc(t: ^testing.T) {
	if TEST_BACKEND != .Ring { return } // feeds packets from made-up addresses, or needs the Ring's FIFO short form
	p: Pair
	cfg := Config{channels = CHANS[:], security = .Plaintext}
	cfg.transport.cond = {enabled = true}
	testing.expect(t, pair_open(&p, cfg, cfg))
	defer pair_close(&p)
	testing.expect(t, pair_connect(t, &p))
	warm(&p)
	r := rand.create(11)
	gen := rand.default_random_generator(&r)
	N :: 2000
	pkts := make([][]u8, N)
	defer { for x in pkts { delete(x) }; delete(pkts) }
	for &x in pkts { x = capture(&p, false) }
	order := make([dynamic]int, 0, 2 * N)
	defer delete(order)
	dups := 0
	for i in 0 ..< N {
		append(&order, i)
		if rand.uint32(gen) % 4 == 0 { append(&order, i); dups += 1 }
	}
	// Shuffle within blocks of 400, so nothing lands near the replay window's edge.
	for b := 0; b < len(order); b += 400 {
		blk := order[b:min(b + 400, len(order))]
		for i := len(blk) - 1; i > 0; i -= 1 {
			j := int(rand.uint32(gen) % u32(i + 1))
			blk[i], blk[j] = blk[j], blk[i]
		}
	}
	st := p.s.stats
	msgs := len(p.rs.msgs)
	for i in order { deliver(&p, pkts[i], {}) }
	testing.expect_value(t, len(p.rs.msgs) - msgs, N)
	testing.expect_value(t, p.s.stats.replayed - st.replayed, dups)
	testing.expect_value(t, p.s.stats.bad_seq, st.bad_seq)
	seen := make([]bool, N)
	defer delete(seen)
	first := endian.unchecked_get_u64le(pkts[0][len(pkts[0]) - 8:])
	for m in p.rs.msgs[msgs:] {
		k := int(endian.unchecked_get_u64le(m.data) - first)
		if k < 0 || k >= N || seen[k] { testing.fail_now(t, "a message arrived twice or at the wrong seq") }
		seen[k] = true
	}
	testing.expect_value(t, nlogged, 0)
}
