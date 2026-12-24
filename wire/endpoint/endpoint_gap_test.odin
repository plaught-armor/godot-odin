package endpoint

import "base:runtime"
import "core:c/libc"
import "core:encoding/endian"
import "core:testing"
import "core:thread"
import "../crypto"
import "../transport"

// The checks of the endpoint that no other test would miss: each test here fails when its check is
// taken out.

@(private = "file", thread_local)
draws: int

// A random source that gives only zeros, or a value at last, comes to an end.
@(test)
test_client_id_draw :: proc(t: ^testing.T) {
	draws = 0
	testing.expect_value(t, client_id_draw(proc(dst: []u8) {
		draws += 1
		dst[0] = u8(draws > 1000) // a draw without end ends here
	}), 0)
	testing.expect_value(t, draws, CONN_ID_TRIES)
	draws = 0
	testing.expect_value(t, client_id_draw(proc(dst: []u8) {
		draws += 1
		mem_zero(dst)
		if draws == CONN_ID_TRIES { dst[0] = 7 }
	}), 7)
}

// The hello limits hold their numbers: the burst at once, then the rate, at the defaults.
@(test)
test_hello_limits :: proc(t: ^testing.T) {
	p: Pair
	testing.expect(t, pair_open(&p, {channels = CHANS[:]}, {channels = CHANS[:]}))
	defer pair_close(&p)
	c := p.s.cfg
	for k in ([2][4]int{{c.hello_rate, c.hello_burst, 4, 8}, {c.global_rate, c.global_burst, 1000, 200}}) {
		b: Bucket
		now := i64(1) << 50 // long after the clock's zero, so the bucket is full
		taken := 0
		for _ in 0 ..< 2 * k[3] { taken += int(bucket_take(&b, k[0], k[1], now)) }
		testing.expect_value(t, taken, k[3])
		taken = 0
		for _ in 0 ..< 10_000 { // 10 s, a try each millisecond and another at the same time
			now += 1_000_000
			taken += int(bucket_take(&b, k[0], k[1], now)) + int(bucket_take(&b, k[0], k[1], now))
		}
		testing.expectf(t, abs(taken - 10 * k[2]) <= 1, "%d taken in 10 s at %d a second", taken, k[2])
	}
}

@(private = "file")
hand :: proc(e: ^Endpoint, b: []u8, now: i64) {
	d := transport.Datagram{buf = b, len = len(b)}
	e.now = now
	packet_in(e, &d)
}

// An answer to a connecting client that names another client id, a cookie packet too short for its
// cookie, and a welcome with an id that is no u32 or is 0.
@(test)
test_client_answers :: proc(t: ^testing.T) {
	if TEST_BACKEND != .Ring { return } // the answers come from the zero address
	p: Pair
	testing.expect(t, pair_open(&p, {channels = CHANS[:], security = .Plaintext}, {channels = CHANS[:], security = .Plaintext}))
	defer pair_close(&p)
	c := &p.c.conns[0]
	b: [WELCOME_HEADER + 8]u8
	b[0], b[1], b[2] = WIRE_VERSION, u8(Packet_Type.Welcome), u8(Security.Plaintext)

	testing.expect(t, connect(&p.c, {}, nil, p.now))
	endian.unchecked_put_u64le(b[4:], c.client_id ~ 1)
	endian.unchecked_put_u64le(b[12:], 5)
	hand(&p.c, b[:], p.now)
	testing.expect_value(t, p.c.stats.unknown_conn, 1)
	testing.expect_value(t, c.state, Conn_State.Connecting)

	endian.unchecked_put_u64le(b[4:], c.client_id)
	b[1] = u8(Packet_Type.Cookie)
	hand(&p.c, b[:12], p.now)
	testing.expect_value(t, p.c.stats.short, 1)
	testing.expect_value(t, c.state, Conn_State.Connecting)

	b[1] = u8(Packet_Type.Welcome)
	for id, i in ([2]u64{0, 1 << 32}) {
		if i > 0 { testing.expect(t, connect(&p.c, {}, nil, p.now)) } // the slot is free again
		endian.unchecked_put_u64le(b[4:], c.client_id)
		endian.unchecked_put_u64le(b[12:], id)
		hand(&p.c, b[:], p.now)
		testing.expect_value(t, p.c.stats.bad_welcome, i + 1)
		testing.expect_value(t, rec_count(&p.rc, .Connect_Failed), i + 1)
		testing.expect_value(t, nlogged, i + 1)
		testing.expect_value(t, c.state, Conn_State.Free)
	}
	testing.expect_value(t, rec_count(&p.rc, .Connected), 0)
}

// A refused client may connect again, and a server says once, not per client, why it refuses.
@(test)
test_refused :: proc(t: ^testing.T) {
	p: Pair
	testing.expect(t, pair_open(&p, {channels = CHANS[:], build_hash = 1}, {channels = CHANS[:], build_hash = 2}))
	for i in 0 ..< 2 {
		testing.expect(t, connect(&p.c, srv(&p), nil, p.now))
		for _ in 0 ..< 100 { if rec_count(&p.rc, .Refused) > i { break }; step(&p, 1) }
		testing.expect_value(t, rec_count(&p.rc, .Refused), i + 1)
		testing.expect_value(t, p.rc.refuse, Refuse_Reason.Build_Mismatch)
		testing.expect_value(t, p.c.conns[0].state, Conn_State.Free)
	}
	pair_close(&p)

	for ccfg in ([2]Config{{channels = CHANS[:], build_hash = 2}, {channels = CHANS[:], tag = crypto.TAG_BYTES}}) {
		q: Pair
		testing.expect(t, pair_open(&q, {channels = CHANS[:]}, ccfg))
		for i in 0 ..< 3 { testing.expect(t, forge_hello(&q, &q.c, i)) } // the client reads no answer
		testing.expect_value(t, q.s.stats.refused_build + q.s.stats.refused_config, 3)
		testing.expect_value(t, nlogged, 1)
		pair_close(&q)
	}
}

// Packets of a type that never comes to this side, or that there is not, are counted.
@(test)
test_bad_type :: proc(t: ^testing.T) {
	p: Pair
	testing.expect(t, pair_open(&p, {channels = CHANS[:]}, {channels = CHANS[:]}))
	defer pair_close(&p)
	b: [HELLO_BYTES]u8
	b[0] = WIRE_VERSION
	for typ, i in ([6]u8{u8(Packet_Type.Cookie), u8(Packet_Type.Welcome), u8(Packet_Type.Refuse), u8(Packet_Type.Data), u8(Packet_Type.Disconnect), 200}) {
		b[1] = typ
		hand(&p.s, b[:], p.now)
		testing.expect_value(t, p.s.stats.bad_type, i + 1)
	}
	b[1] = u8(Packet_Type.Hello)
	hand(&p.c, b[:], p.now)
	testing.expect_value(t, p.c.stats.bad_type, 1)
}

// A cookie works in the epoch it was made in and in the one after, no longer.
@(test)
test_cookie_epochs :: proc(t: ^testing.T) {
	p: Pair
	testing.expect(t, pair_open(&p, {channels = CHANS[:]}, {channels = CHANS[:]}))
	defer pair_close(&p)
	a := transport.addr4(10, 0, 0, 1, 1000)
	cookie: [COOKIE_BYTES]u8
	endian.unchecked_put_u32le(cookie[:], 5)
	endian.unchecked_put_u64le(cookie[4:], cookie_mac(&p.s, a, 77, 5))
	for want, epoch in ([9]bool{5 = true, 6 = true}) {
		p.s.now = i64(epoch) * COOKIE_EPOCH_NS
		testing.expectf(t, cookie_valid(&p.s, a, 77, cookie[:]) == want, "a cookie of epoch 5 in epoch %d", epoch)
	}
	p.s.now = p.now
}

// A frame that ends inside its header, and one of a whole message longer than a fragment.
@(test)
test_frame_edges :: proc(t: ^testing.T) {
	b: [FRAME_HEADER + FRAG_BYTES + 1]u8
	f: Frame
	b[1] = 1
	for n in 0 ..< FRAME_FRAG_HEADER {
		off := 0
		testing.expectf(t, !frame_next(b[:n], &off, 1, &f) && off == 0, "a fragment frame of %d bytes", n)
	}
	b[1] = 0
	for n in ([2]int{FRAG_BYTES, FRAG_BYTES + 1}) {
		off := 0
		endian.unchecked_put_u16le(b[4:], u16(n))
		testing.expectf(t, frame_next(b[:], &off, 1, &f) == (n <= FRAG_BYTES), "a whole message of %d bytes", n)
	}
}

// Every entry of the server's address table leads to a connected client that has that address, now
// or as the one it falls back to; n of them.
@(private = "file")
expect_addrs :: proc(t: ^testing.T, e: ^Endpoint, n: int, loc := #caller_location) {
	have := 0
	for k, i in e.addrs.keys {
		if k == 0 { continue }
		have += 1
		c := &e.conns[e.addrs.vals[i]]
		ok := c.state == .Connected && (k == addr_key(e, c.addr) || (c.probation && k == addr_key(e, c.old_addr)))
		testing.expectf(t, ok, "an address leads to connection %d, which does not have it", e.addrs.vals[i], loc = loc)
	}
	testing.expect_value(t, have, n, loc = loc)
}

// A client that moves leaves no entry of an address it no longer has: after a move back, a second
// move, a confirmed one, and its end in the middle of one.
@(test)
test_address_entries :: proc(t: ^testing.T) {
	if TEST_BACKEND != .Ring { return } // the server's packets reach the client whatever address it has
	p: Pair
	testing.expect(t, pair_open(&p, {channels = CHANS[:]}, {channels = CHANS[:]}))
	defer pair_close(&p)
	testing.expect(t, pair_connect(t, &p))
	warm(&p)
	home := server_addr_of(&p)
	b, d := transport.addr4(10, 0, 0, 1, 1000), transport.addr4(10, 0, 0, 2, 1000)
	come :: proc(t: ^testing.T, p: ^Pair, from: transport.Addr) { // twice: the second one enters the address
		for _ in 0 ..< 2 {
			pkt := capture(p, true)
			testing.expect(t, pkt != nil)
			deliver(p, pkt, from)
			delete(pkt)
		}
		testing.expect(t, server_addr_of(p) == from)
	}
	c := &p.s.conns[conn_of(&p.s, p.rs.conn)]
	expect_addrs(t, &p.s, 1)
	come(t, &p, b)
	expect_addrs(t, &p.s, 2)
	come(t, &p, home)
	testing.expect(t, !c.probation)
	expect_addrs(t, &p.s, 1)
	come(t, &p, b)
	come(t, &p, d)
	expect_addrs(t, &p.s, 2)

	p.now += PROBE_FIRST_NS
	poll(&p.s, p.now)
	testing.expect_value(t, p.s.stats.probes, 1)
	poll(&p.c, p.now)
	for len(transport.recv_batch(&p.s.t, p.now)) > 0 { transport.recv_done(&p.s.t) } // the answer comes from d
	come(t, &p, d)
	testing.expect(t, !c.probation)
	expect_addrs(t, &p.s, 1)

	come(t, &p, b)
	expect_addrs(t, &p.s, 2)
	disconnect(&p.s, p.rs.conn, p.now)
	expect_addrs(t, &p.s, 0)
}

// The id table against a plain list, with keys that share their low bits, at the table's end too.
@(test)
test_id_table :: proc(t: ^testing.T) {
	tab: Id_Table
	testing.expect(t, id_table_init(&tab, 8, context.allocator))
	defer id_table_destroy(&tab, context.allocator)
	size := u64(len(tab.keys))
	held: [24]int // by key number: 0 is not in the table
	key_of :: proc(k: int, size: u64) -> u64 { return u64(k / 4 + 1) * size + (size - 2 + u64(k % 4)) % size }
	x, n := u32(1), 0
	for step in 1 ..= 20_000 {
		x = x * 1664525 + 1013904223 // wraps: a linear congruential generator
		k := int(x >> 16) % len(held)
		if held[k] != 0 {
			id_table_remove(&tab, key_of(k, size))
			held[k] = 0
			n -= 1
		} else if n < 8 {
			id_table_insert(&tab, key_of(k, size), step)
			held[k] = step
			n += 1
		} else {
			id_table_remove(&tab, key_of(k, size)) // not there: takes nothing away
		}
		taken := 0
		for v in tab.keys { taken += int(v != 0) }
		if !testing.expect_value(t, taken, n) { return }
		for v, i in held {
			want := v if v != 0 else -1
			if !testing.expectf(t, id_table_find(&tab, key_of(i, size)) == want, "step %d, key %d", step, i) { return }
		}
	}
}

// The old receive key goes, and the switch ends, at their limits and not before: by time, and by
// packets.
@(test)
test_rekey_window_edges :: proc(t: ^testing.T) {
	for by_time in ([2]bool{true, false}) {
		p: Pair
		testing.expect(t, pair_open(&p, {channels = CHANS[:]}, {channels = CHANS[:]}))
		testing.expect(t, pair_connect(t, &p))
		ci := conn_of(&p.s, p.rs.conn)
		c := &p.s.conns[ci]
		rk := &c.rk
		p.s.now = p.now
		rekey_ask(&p.s, ci)
		testing.expect_value(t, rk.state, Rekey_State.Asked)
		c.sess.rx.top += 2 * crypto.REPLAY_BITS // room for the switch to lie behind it
		rk.state, rk.live_ns, rk.hi = .Live, p.now, c.sess.rx.top
		for after in ([2]Rekey_State{.Settling, .None}) {
			before := rk.state
			if by_time { p.s.now += REKEY_STRAGGLE_NS - 1 } else { rk.hi = c.sess.rx.top - (crypto.REPLAY_BITS - 1) }
			rekey_tick(&p.s, ci)
			testing.expect_value(t, rk.state, before)
			if by_time { p.s.now += 1 } else { rk.hi -= 1 }
			rekey_tick(&p.s, ci)
			testing.expect_value(t, rk.state, after)
			testing.expect_value(t, p.s.stats.rekeys, 1)
		}
		pair_close(&p)
	}
}

// A disconnect packet carries its reason.
@(test)
test_disconnect_reason :: proc(t: ^testing.T) {
	if TEST_BACKEND != .Ring { return }
	p: Pair
	testing.expect(t, pair_open(&p, {channels = CHANS[:], security = .Plaintext}, {channels = CHANS[:], security = .Plaintext}))
	defer pair_close(&p)
	testing.expect(t, pair_connect(t, &p))
	for len(transport.recv_batch(&p.c.t, p.now)) > 0 { transport.recv_done(&p.c.t) }
	for why in Disconnect_Reason {
		send_disconnect(&p.s, conn_of(&p.s, p.rs.conn), why)
		tx_flush(&p.s)
		rx := transport.recv_batch(&p.c.t, p.now)
		testing.expect_value(t, len(rx), DISCONNECT_COPIES)
		for d in rx {
			testing.expect(t, d.buf[0] & HDR_DISCONNECT != 0)
			testing.expect_value(t, Disconnect_Reason(d.buf[d.len - 1]), why)
		}
		transport.recv_done(&p.c.t)
	}
}

// A reliable message goes again 10 ms after the round trip it should have been acked in, and an
// unfinished unreliable one goes at its limit.
@(test)
test_channel_timers :: proc(t: ^testing.T) {
	p: Pair
	testing.expect(t, pair_open(&p, {channels = CHANS[:]}, {channels = CHANS[:]}))
	defer pair_close(&p)
	testing.expect(t, pair_connect(t, &p))
	h, _ := server(&p.c)
	cs := &p.c.conns[0].cs
	testing.expect_value(t, send(&p.c, h, 0, transmute([]u8)string("again"), p.now), Send_Result.Ok)
	cs.srtt_ns = 40_000_000
	p.c.now = p.now + 60_000_000 - 1
	chan_resend(&p.c, 0)
	testing.expect_value(t, p.c.stats.resent_frags, 0)
	p.c.now += 1
	chan_resend(&p.c, 0)
	testing.expect_value(t, p.c.stats.resent_frags, 1)

	data: [FRAG_BYTES]u8
	cs = &p.s.conns[conn_of(&p.s, p.rs.conn)].cs
	nfree := cs.nfree
	p.s.now = p.now
	reasm_add(&p.s, cs, &{chan = 1, frag = true, id = 1, index = 0, count = 2, data = data[:]})
	p.s.now += REASM_EXPIRE_NS - 1
	reasm_expire(&p.s, cs)
	testing.expect_value(t, cs.nfree, nfree - 1)
	p.s.now += 1
	reasm_expire(&p.s, cs)
	testing.expect_value(t, cs.nfree, nfree)
	testing.expect_value(t, p.s.stats.reasm_expired, 1)
	p.s.now = p.now
}

// A fragment that needs a chunk throws out older messages until one gives its chunk: the oldest may
// hold none.
@(test)
test_reasm_drops_on :: proc(t: ^testing.T) {
	p: Pair
	testing.expect(t, pair_open(&p, {channels = CHANS[:]}, {channels = CHANS[:]}))
	defer pair_close(&p)
	testing.expect(t, pair_connect(t, &p))
	cs := &p.s.conns[conn_of(&p.s, p.rs.conn)].cs
	data: [FRAG_BYTES]u8
	last: u16
	for cs.nfree > 0 { last, _ = chunk_take(cs) }
	for id in u16(1) ..= 3 {
		p.s.now += 1
		reasm_add(&p.s, cs, &{chan = 1, frag = true, id = id, index = 0, count = 2, data = data[:]})
		if id == 1 { cs.chunk_free[0], cs.nfree = last, 1 } // the first found no chunk
	}
	live := 0
	for m in cs.reasm {
		if !m.live { continue }
		live += 1
		testing.expect(t, m.id == 3 && m.mask == 1)
	}
	testing.expect_value(t, live, 1)
}

// What a trap is to the test runner.
@(private = "file")
TRAP :: i32(libc.SIGILL)

// A server opened on another thread. A test that uses it ends in the trap, so it comes from the heap
// and stays.
@(private = "file")
opened_elsewhere :: proc(t: ^testing.T) -> ^Endpoint {
	Far :: struct {
		link: transport.Ring_Link,
		e:    Endpoint,
		ok:   bool,
	}
	x := new(Far, runtime.heap_allocator())
	th := thread.create_and_start_with_data(x, proc(data: rawptr) {
		x := (^Far)(data)
		a := runtime.heap_allocator()
		kp, _ := crypto.keypair_generate()
		x.ok = transport.ring_link_init(&x.link, 64, transport.MTU_DEFAULT, a)
		x.ok = x.ok && open(&x.e, {role = .Server, channels = CHANS[:], keypair = kp, transport = {backend = .Ring, link = &x.link}}, a)
	})
	thread.destroy(th)
	testing.expect(t, x.ok)
	return &x.e
}

// An endpoint used from another thread than the one that opened it stops the program, in a debug
// build: example/build.sh runs these two with -debug.
when ODIN_DEBUG && !testing.INLINE {
	@(test)
	test_other_thread_poll :: proc(t: ^testing.T) {
		e := opened_elsewhere(t)
		testing.expect_signal(t, TRAP)
		poll(e, 1)
	}

	@(test)
	test_other_thread_close :: proc(t: ^testing.T) {
		e := opened_elsewhere(t)
		testing.expect_signal(t, TRAP)
		close(e, 1)
	}
}
