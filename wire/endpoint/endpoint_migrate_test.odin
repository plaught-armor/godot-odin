package endpoint

import "core:encoding/endian"
import "core:testing"
import "../crypto"
import "../transport"

// Address changes over real sockets: a server, two clients (v honest, m hostile) and a stranger's
// socket, all on one clock. m's packets can be handed to the server as from any address.
@(private = "file")
Trio :: struct {
	s, v, m:  Endpoint,
	far:      transport.Transport, // the stranger
	now:      i64,
	n:        int, // connections made
	gone:     int, // Disconnected events on the server
	hv, hm:   Conn_Handle, // the server's handles
	at_s:     u64, // reliable messages from v, in order
	at_v:     u64, // reliable messages to v, in order
	big_v:    int, // large sequenced messages to v
	at_m:     int, // messages to m
	bad:      int, // out of order
	spoofed:  int, // bytes handed over as from the stranger
}

@(private = "file")
on_server :: proc(user: rawptr, e: ^Endpoint, ev: Event) {
	x := (^Trio)(user)
	#partial switch ev.kind {
	case .Connected:
		if x.n == 0 { x.hv = ev.conn } else { x.hm = ev.conn }
		x.n += 1
	case .Disconnected, .Timed_Out:
		x.gone += 1
	case .Message:
		if ev.conn == x.hv && ev.channel == 0 { numbered(x, &x.at_s, ev.data) }
	}
}

@(private = "file")
on_v :: proc(user: rawptr, e: ^Endpoint, ev: Event) {
	x := (^Trio)(user)
	if ev.kind != .Message { return }
	if ev.channel == 0 { numbered(x, &x.at_v, ev.data) }
	if ev.channel == 2 { x.big_v += int(is_pattern(ev.data, 5)) }
}

@(private = "file")
on_m :: proc(user: rawptr, e: ^Endpoint, ev: Event) {
	x := (^Trio)(user)
	if ev.kind == .Message { x.at_m += 1 }
}

@(private = "file")
numbered :: proc(x: ^Trio, at: ^u64, data: []u8) {
	if len(data) != 8 || endian.unchecked_get_u64le(data) != at^ { x.bad += 1 }
	at^ += 1
}

@(private = "file")
trio_open :: proc(t: ^testing.T, x: ^Trio, tag := 0, cond := transport.Conditioner_Config{}) -> bool {
	kp, _ := crypto.keypair_generate()
	x.now = 1_000_000_000
	tc := transport.Config{backend = .Udp, bind = transport.addr4(127, 0, 0, 1, 0), log = test_log, cond = cond}
	s := Config{channels = CHANS[:], transport = tc, tag = tag, role = .Server, keypair = kp, on_event = on_server, user = x}
	v := Config{channels = CHANS[:], transport = tc, tag = tag, role = .Client, server_public = kp.public, on_event = on_v, user = x}
	m := v
	m.on_event = on_m
	ok := open(&x.s, s, context.allocator) && open(&x.v, v, context.allocator) && open(&x.m, m, context.allocator)
	ok = ok && transport.open(&x.far, tc, context.allocator)
	ok = ok && connect(&x.v, transport.local(&x.s.t), nil, x.now)
	for i := 0; ok && x.n < 1 && i < 200; i += 1 { tick(x, 1_000_000) }
	ok = ok && connect(&x.m, transport.local(&x.s.t), nil, x.now)
	for i := 0; ok && x.n < 2 && i < 200; i += 1 { tick(x, 1_000_000) }
	for _ in 0 ..< 5 { tick(x, 1_000_000) }
	return testing.expect(t, ok) && testing.expect_value(t, x.n, 2)
}

@(private = "file")
trio_close :: proc(x: ^Trio) {
	close(&x.v, x.now)
	close(&x.m, x.now)
	close(&x.s, x.now)
	transport.close(&x.far)
	logs_reset()
}

@(private = "file")
tick :: proc(x: ^Trio, dt: i64 = 16_000_000) {
	x.now += dt
	poll(&x.v, x.now)
	poll(&x.m, x.now)
	poll(&x.s, x.now)
}

// An empty long-form packet m seals, acking top and mask, handed to the server as from `from`.
@(private = "file")
spoof :: proc(x: ^Trio, from: transport.Addr, top: u64 = 0, mask: u64 = 0) {
	flush(&x.m, x.now)
	c := &x.m.conns[0]
	c.last_long_ns = min(i64) / 2
	was_top, was_mask := c.cs.rx_top, c.cs.rx_mask
	if top != 0 { c.cs.rx_top, c.cs.rx_mask = top, mask }
	pkt_begin(&x.m, 0, .Data)
	d := x.m.op.d
	pkt_end(&x.m)
	c.cs.rx_top, c.cs.rx_mask = was_top, was_mask
	b: [2048]u8
	n := copy(b[:], d.buf[:d.len])
	x.m.txn -= 1 // it never leaves from m's own address
	x.spoofed += n
	dg := transport.Datagram{buf = b[:], len = n, addr = from}
	x.s.now = x.now
	packet_in(&x.s, &dg)
}

// What the stranger's socket got since the last call.
@(private = "file")
far_take :: proc(x: ^Trio) -> (packets, bytes: int) {
	for {
		rx := transport.recv_batch(&x.far, x.now)
		if len(rx) == 0 { return }
		for d in rx { packets += 1; bytes += d.len }
		transport.recv_done(&x.far)
	}
}

// A hostile client names a stranger's address as its own, again and again, while the server streams
// to it. The stranger gets a few probes and none of the stream, and fewer bytes than were spent.
@(test)
test_migrate_reflect :: proc(t: ^testing.T) {
	for back in ([?]bool{false, true}) { // whether the client also comes home every second tick
		x: Trio
		defer trio_close(&x)
		if !trio_open(t, &x) { return }
		far := transport.local(&x.far)
		home, _ := conn_addr(&x.s, x.hm)
		c := &x.s.conns[conn_of(&x.s, x.hm)]
		b: [1000]u8
		packets, bytes := 0, 0
		at_m := x.at_m
		for k in 0 ..< 200 {
			for _ in 0 ..< 3 { testing.expect_value(t, send(&x.s, x.hm, 1, b[:], x.now), Send_Result.Ok) }
			x.now += 16_000_000
			spoof(&x, home if back && k % 2 == 0 else far)
			poll(&x.s, x.now)
			if k % 8 == 7 {
				p, n := far_take(&x)
				packets, bytes = packets + p, bytes + n
				poll(&x.m, x.now) // takes the stream; what it sends home is dropped below
				for rx := transport.recv_batch(&x.s.t, x.now); len(rx) > 0; rx = transport.recv_batch(&x.s.t, x.now) { transport.recv_done(&x.s.t) }
			}
		}
		most := 33 if back else 6 // one each PROBE_FIRST_NS, or the gap doubling over 3.2 s
		testing.expect_value(t, packets, x.s.stats.probes)
		testing.expectf(t, packets > 0 && packets <= most, "%d probes, at most %d", packets, most)
		testing.expectf(t, bytes < x.spoofed, "%d bytes to the stranger for %d spent", bytes, x.spoofed)
		testing.expect(t, c.probation && c.addr == far && c.old_addr == home)
		testing.expectf(t, x.at_m - at_m >= 570, "%d of 600 messages came home", x.at_m - at_m)
		testing.expect_value(t, x.gone, 0)
		testing.expect_value(t, nlogged, 0)
	}
}

// What an ack does while a probe is out, by the seq it names and the address it comes from.
@(test)
test_migrate_ack :: proc(t: ^testing.T) {
	Then :: enum { Closed, Waits, Confirmed, Home, Third }
	Case :: struct {
		name: string,
		from: int, // 0 the stranger's address (on probation), 1 home, 2 a third one
		at:   int, // the ack's top: 0 the probe, 1 a skipped seq, 2 below the block, 3 past it, 4 64 past the probe
		mask: int, // the seq its mask names: 0 none, 1 the probe, 2 a skipped one
		then: Then,
	}
	cases := [?]Case{
		{"the probe", 0, 0, 0, .Confirmed},
		{"the probe by the mask", 0, 3, 1, .Confirmed},
		{"the probe by the mask's last bit", 0, 4, 1, .Confirmed},
		{"nothing of the block, below", 0, 2, 0, .Waits},
		{"nothing of the block, past", 0, 3, 0, .Waits},
		{"a skipped one", 0, 1, 0, .Closed},
		{"a skipped one by the mask", 0, 3, 2, .Closed},
		{"the probe and a skipped one", 0, 0, 2, .Closed},
		{"a skipped one, from home", 1, 1, 0, .Closed},
		{"a skipped one, from a third address", 2, 1, 0, .Closed},
		{"the probe, from home", 1, 0, 0, .Home},
		{"the probe, from a third address", 2, 0, 0, .Third},
	}
	for k in cases {
		x: Trio
		defer trio_close(&x)
		if !trio_open(t, &x) { return }
		far := transport.local(&x.far)
		third := transport.addr4(127, 0, 0, 1, 9)
		home, _ := conn_addr(&x.s, x.hm)
		c := &x.s.conns[conn_of(&x.s, x.hm)]
		spoof(&x, far)
		testing.expect(t, c.probation && c.probe_lo == 0)
		below := c.sess.tx_seq
		x.now += PROBE_FIRST_NS
		poll(&x.s, x.now)
		testing.expect_value(t, x.s.stats.probes, 1)
		testing.expect_value(t, c.probe_lo, below + 1)
		testing.expect(t, c.probe_seq >= c.probe_lo && c.probe_seq < c.probe_lo + PROBE_SKIP)
		testing.expect_value(t, c.sess.tx_seq, below + PROBE_SKIP)
		c.probe_seq = c.probe_lo + PROBE_SKIP - 10 // where a mask past the block still reaches it
		b: [8]u8
		for _ in 0 ..< 3 { send(&x.s, x.hm, 1, b[:], x.now); flush(&x.s, x.now) }
		past := c.probe_lo + PROBE_SKIP
		top := [5]u64{c.probe_seq, c.probe_seq + 3, below, past, c.probe_seq + 64}[k.at]
		named := [3]u64{0, c.probe_seq, c.probe_seq - 5}[k.mask]
		mask := u64(1) << (top - named - 1) if named != 0 else 0
		spoof(&x, [3]transport.Addr{far, home, third}[k.from], top, mask)
		open := conn_of(&x.s, x.hm) >= 0
		then := Then.Closed
		if open {
			switch {
			case c.probation && c.addr == far: then = .Waits
			case c.probation && c.addr == third: then = .Third
			case c.addr == far: then = .Confirmed
			case c.addr == home: then = .Home
			}
			testing.expectf(t, (c.probe_lo != 0) == (then == .Waits), "%s: probe state kept", k.name)
			testing.expectf(t, c.probe_due == c.probation, "%s: probe due %v", k.name, c.probe_due)
			// A move starts the wait between probes over.
			testing.expectf(t, (c.probe_gap == PROBE_FIRST_NS) == (then == .Third || then == .Home), "%s: gap %d", k.name, c.probe_gap)
		}
		testing.expectf(t, then == k.then, "%s: %v, want %v", k.name, then, k.then)
		closed := int(k.then == .Closed)
		testing.expect_value(t, x.s.stats.probe_guessed, closed)
		testing.expect_value(t, x.gone, closed)
		testing.expect_value(t, nlogged, closed)
		if then == .Third {
			// The first probe's block no longer counts: the ack of a seq it skipped does nothing.
			spoof(&x, third, below + 1)
			testing.expect(t, conn_of(&x.s, x.hm) >= 0 && c.probation && c.addr == third)
		}
	}
}

// One probe: with no send slot it waits and takes no seq; it leaves the ack that is due and the
// keepalive to the packets that go home; the next needs a packet from the new address; and its
// place in its block cannot be guessed.
@(test)
test_migrate_probe :: proc(t: ^testing.T) {
	x: Trio
	defer trio_close(&x)
	if !trio_open(t, &x) { return }
	far, ci := transport.local(&x.far), conn_of(&x.s, x.hm)
	c := &x.s.conns[ci]
	spoof(&x, far)
	x.now += PROBE_FIRST_NS
	flush(&x.s, x.now)
	below, last := c.sess.tx_seq, c.last_send_ns
	c.cs.ack_due = true
	l0, _ := link(&x.s, x.hm)
	slots := x.s.t.tx
	x.s.t.tx = nil
	probe_tick(&x.s, ci)
	x.s.t.tx = slots
	testing.expect(t, x.s.stats.probes == 0 && c.sess.tx_seq == below && c.probe_lo == 0 && c.probe_due)
	probe_tick(&x.s, ci)
	testing.expect(t, x.s.stats.probes == 1 && c.probe_lo == below + 1)
	testing.expect(t, c.cs.ack_due && c.last_send_ns == last)
	l1, _ := link(&x.s, x.hm)
	testing.expect_value(t, l1.tx_packets, l0.tx_packets + 1) // not the seqs its block skips
	for _ in 0 ..< 100 {
		x.now += 16_000_000
		poll(&x.s, x.now)
	}
	packets, _ := far_take(&x)
	testing.expect_value(t, packets, 1)
	testing.expect_value(t, x.s.stats.probes, 1)
	least, most := u64(PROBE_SKIP), u64(0)
	for i in 0 ..< 16 {
		spoof(&x, far)
		c.probe_gap = 0
		probe_tick(&x.s, ci)
		testing.expect_value(t, x.s.stats.probes, i + 2)
		at := c.probe_seq - c.probe_lo
		least, most = min(least, at), max(most, at)
	}
	testing.expectf(t, most < PROBE_SKIP && most - least > 16, "probes at %d to %d of their blocks", least, most)
	testing.expect(t, x.gone == 0 && nlogged == 0)
}

// A client's socket gets a new port in the middle of a game (what a NAT does): the server follows
// after one probe, the short form works from the new address at once, and every reliable message
// arrives once, in order, both ways. Also with 16-byte tags, with loss, with a server that sends
// large snapshots alone, and with a rekey that either side asks for while the move is unconfirmed.
@(test)
test_migrate_rebind :: proc(t: ^testing.T) {
	Case :: struct {
		name:  string,
		tag:   int,
		loss:  int,
		big:   bool,
		rekey: int, // who asks on probation: 0 nobody, 1 the server, 2 the client
	}
	cases := [?]Case{
		{name = "plain"},
		{name = "tag 16", tag = 16},
		{name = "loss", loss = 200},
		{name = "large snapshots", big = true},
		{name = "large snapshots, loss", big = true, loss = 50},
		{name = "server's rekey", rekey = 1},
		{name = "client's rekey", rekey = 2},
		{name = "server's rekey, tag 16, loss", rekey = 1, tag = 16, loss = 200},
		{name = "client's rekey, tag 16, loss", rekey = 2, tag = 16, loss = 200},
	}
	for k in cases { if !rebind(t, k.name, k.tag, k.loss, k.big, k.rekey) { return } }
}

@(private = "file")
rebind :: proc(t: ^testing.T, name: string, tag, loss: int, big: bool, rekey: int) -> bool {
	x: Trio
	defer trio_close(&x)
	cond := transport.Conditioner_Config{enabled = true, seed = 5, capacity = 4096}
	if !trio_open(t, &x, tag, cond if loss > 0 else {}) { return false }
	transport.conditioner_set_rates(&x.s.t, loss, 0)
	transport.conditioner_set_rates(&x.v.t, loss, 0)
	c := &x.s.conns[conn_of(&x.s, x.hv)]
	h, _ := server(&x.v)
	sent: u64
	snap: [12_000]u8
	pattern(snap[:], 5, len(snap))
	unknown, since := 0, 0 // unknown_addr when the server moved, and ticks from there to the confirm
	big_v := 0 // large messages received when it was confirmed
	asked := false
	for k in 0 ..< 600 {
		if k == 100 {
			cfg := x.v.cfg.transport
			transport.close(&x.v.t)
			testing.expect(t, transport.open(&x.v.t, cfg, context.allocator))
			transport.conditioner_set_rates(&x.v.t, loss, 0)
		}
		if k < 350 {
			b: [8]u8
			endian.unchecked_put_u64le(b[:], sent)
			testing.expect_value(t, send(&x.v, h, 0, b[:], x.now), Send_Result.Ok)
			if big {
				testing.expect_value(t, send(&x.s, x.hv, 2, snap[:], x.now), Send_Result.Ok)
			} else {
				testing.expect_value(t, send(&x.s, x.hv, 0, b[:], x.now), Send_Result.Ok)
			}
			sent += 1
		}
		was := x.s.stats.migrations
		tick(&x)
		if x.s.stats.migrations > was { unknown = x.s.stats.unknown_addr }
		if c.probation { since += 1 }
		if c.probation || x.s.stats.migrations == 0 { big_v = x.big_v }
		if c.probation && rekey != 0 && !asked {
			asked = true
			e, ci := &x.s, conn_of(&x.s, x.hv)
			if rekey == 2 { e, ci = &x.v, 0 }
			e.conns[ci].auth_fails = rekey_at(&e.conns[ci].sess) - 1
			forge(e, ci, 1, x.now)
			testing.expect_value(t, e.conns[ci].rk.state, Rekey_State.Asked)
		}
	}
	st := &x.s.stats
	ok := x.at_s == sent && (x.at_v == sent || big) && x.bad == 0 && x.gone == 0 && nlogged == 0
	ok &&= st.migrations == 1 && st.migrations_reverted == 0 && st.probe_guessed == 0
	ok &&= !c.probation && c.addr == transport.local(&x.v.t)
	if loss == 0 {
		// Short forms came from the new port before the client noticed, and none after the move.
		ok &&= st.probes == 1 && since > 0 && since <= 3 && unknown > 0 && st.unknown_addr == unknown
	} else {
		ok &&= st.probes >= 1 && st.probes <= 5 && since > 0 && since < 200
	}
	if big { ok &&= x.big_v - big_v > 100 }
	if rekey != 0 { ok &&= asked && (st if rekey == 1 else &x.v.stats).rekeys == 1 }
	return testing.expectf(
		t, ok, "%s: %d sent, server got %d, client %d and %d large (%d before the confirm), bad %d, gone %d, logged %d, moves %d, back %d, probes %d, guessed %d, %d ticks on probation %v, unknown %d then %d, rekeys %d %d",
		name, sent, x.at_s, x.at_v, x.big_v, big_v, x.bad, x.gone, nlogged, st.migrations, st.migrations_reverted, st.probes, st.probe_guessed, since, c.probation, unknown, st.unknown_addr, st.rekeys, x.v.stats.rekeys,
	)
}

// A round trip of 300 ms, longer than the 200 ms between the first two probes: the first one's ack
// comes too late, the wait outgrows the round trip, and the second one's confirms.
@(test)
test_migrate_slow :: proc(t: ^testing.T) {
	if TEST_BACKEND != .Ring { return } // the server's record of the old address is made up
	p: Pair
	cond := transport.Conditioner_Config{enabled = true, latency_ns = 150_000_000, seed = 3, capacity = 8192}
	testing.expect(t, pair_open(&p, {channels = CHANS[:], transport = {cond = cond}}, {channels = CHANS[:], transport = {cond = cond}}))
	defer pair_close(&p)
	testing.expect(t, connect(&p.c, srv(&p), nil, p.now))
	for i := 0; i < 200 && len(p.rs.kinds) == 0; i += 1 { step(&p, 1, 16_000_000) }
	testing.expect_value(t, conn_count(&p.s), 1)
	h, _ := server(&p.c)
	ci := conn_of(&p.s, p.rs.conn)
	c := &p.s.conns[ci]
	b: [8]u8
	for _ in 0 ..< 100 { send(&p.c, h, 1, b[:], p.now); step(&p, 1, 16_000_000) }
	// The Ring has one address a side: the server believes in another, so the client's is new.
	addr_remove(&p.s, ci, c.addr)
	c.addr = transport.Addr{port = 77}
	addr_insert(&p.s, ci)
	moved, confirmed: i64
	for _ in 0 ..< 300 {
		send(&p.c, h, 1, b[:], p.now)
		step(&p, 1, 16_000_000)
		if moved == 0 && c.probation { moved = p.now }
		if moved != 0 && confirmed == 0 && !c.probation { confirmed = p.now }
	}
	testing.expect(t, moved != 0 && confirmed != 0 && c.addr == {})
	testing.expectf(t, confirmed - moved < 800_000_000, "confirmed after %d ms", (confirmed - moved) / 1_000_000)
	testing.expect_value(t, p.s.stats.probes, 2)
	testing.expect_value(t, p.s.stats.migrations, 1)
	testing.expect_value(t, nlogged, 0)
}

// A hostile client names a silent player's address as its own, twenty times over four seconds: the
// player's table entry stays, so its short forms count from the first one after the silence.
@(test)
test_migrate_steal :: proc(t: ^testing.T) {
	x: Trio
	defer trio_close(&x)
	if !trio_open(t, &x) { return }
	ci, hi := conn_of(&x.s, x.hv), conn_of(&x.s, x.hm)
	va := x.s.conns[ci].addr
	sent := numbers(t, &x, 0, 50)
	unknown, failed := x.s.stats.unknown_addr, x.s.stats.auth_failed
	for i in 0 ..< 250 { // the player's program hangs: it neither reads nor sends
		x.now += 16_000_000
		poll(&x.m, x.now)
		poll(&x.s, x.now)
		if i % 12 == 0 {
			spoof(&x, va)
			testing.expect(t, x.s.conns[hi].probation && x.s.conns[hi].addr == va)
			testing.expect_value(t, addr_find(&x.s, va), ci)
		}
	}
	sent = numbers(t, &x, sent, 300)
	for _ in 0 ..< 50 { tick(&x) }
	testing.expect(t, x.at_s == sent && x.at_v == sent && x.bad == 0 && x.gone == 0)
	testing.expect_value(t, x.s.stats.unknown_addr, unknown)
	testing.expect_value(t, x.s.stats.auth_failed, failed)
	testing.expect(t, addr_find(&x.s, va) == ci && !x.s.conns[ci].probation && x.s.conns[ci].addr == va)
	testing.expect_value(t, nlogged, 0)
}

// A client's new port was that of a client that went away without a word: the dead connection
// keeps the entry until a probe's ack confirms the new owner, and its end takes nothing with it.
@(test)
test_migrate_inherit :: proc(t: ^testing.T) {
	x: Trio
	defer trio_close(&x)
	if !trio_open(t, &x) { return }
	ci, di := conn_of(&x.s, x.hv), conn_of(&x.s, x.hm)
	c := &x.s.conns[ci]
	sent := numbers(t, &x, 0, 50)
	cfg, dead := x.v.cfg.transport, x.m.cfg.transport
	cfg.bind = transport.local(&x.m.t)
	transport.close(&x.v.t)
	transport.close(&x.m.t)
	testing.expect(t, transport.open(&x.m.t, dead, context.allocator)) // so that m can close at the end
	testing.expect(t, transport.open(&x.v.t, cfg, context.allocator))
	held, taken := 0, 0 // ticks on probation with the entry the dead one's, and at the confirm
	h, _ := server(&x.v)
	for _ in 0 ..< 1000 {
		b: [8]u8
		endian.unchecked_put_u64le(b[:], sent)
		testing.expect_value(t, send(&x.v, h, 0, b[:], x.now), Send_Result.Ok)
		testing.expect_value(t, send(&x.s, x.hv, 0, b[:], x.now), Send_Result.Ok)
		sent += 1
		x.now += 16_000_000
		poll(&x.v, x.now)
		was := c.probation
		poll(&x.s, x.now)
		if c.probation {
			held += int(addr_find(&x.s, cfg.bind) == di)
		} else if was {
			taken += int(addr_find(&x.s, cfg.bind) == ci && conn_of(&x.s, x.hm) == di)
		}
	}
	for _ in 0 ..< 50 { x.now += 16_000_000; poll(&x.v, x.now); poll(&x.s, x.now) }
	testing.expectf(t, held > 0 && held < 40 && taken == 1, "held %d ticks, taken %d", held, taken)
	testing.expectf(t, x.at_s == sent && x.at_v == sent && x.bad == 0, "%d sent, server got %d, client %d", sent, x.at_s, x.at_v)
	testing.expect(t, x.gone == 1 && conn_of(&x.s, x.hm) < 0 && conn_of(&x.s, x.hv) == ci)
	testing.expect(t, addr_find(&x.s, cfg.bind) == ci && c.addr == cfg.bind)
}

// A connection whose entry another one took, and then left, gets it back with its first long form.
@(test)
test_migrate_heal :: proc(t: ^testing.T) {
	x: Trio
	defer trio_close(&x)
	if !trio_open(t, &x) { return }
	ci := conn_of(&x.s, x.hv)
	va := x.s.conns[ci].addr
	sent := numbers(t, &x, 0, 50)
	addr_remove(&x.s, ci, va)
	unknown := x.s.stats.unknown_addr
	sent = numbers(t, &x, sent, 200)
	for _ in 0 ..< 50 { tick(&x) }
	testing.expect_value(t, addr_find(&x.s, va), ci)
	testing.expect(t, x.at_s == sent && x.at_v == sent && x.bad == 0 && x.gone == 0 && nlogged == 0)
	lost := x.s.stats.unknown_addr - unknown
	testing.expectf(t, lost > 0 && lost <= SHORT_AHEAD + 1, "%d short forms lost", lost)
}

// n ticks with one numbered reliable message each way between v and the server, from number at on.
@(private = "file")
numbers :: proc(t: ^testing.T, x: ^Trio, at: u64, n: int) -> u64 {
	h, _ := server(&x.v)
	for i in 0 ..< n {
		b: [8]u8
		endian.unchecked_put_u64le(b[:], at + u64(i))
		testing.expect_value(t, send(&x.v, h, 0, b[:], x.now), Send_Result.Ok)
		testing.expect_value(t, send(&x.s, x.hv, 0, b[:], x.now), Send_Result.Ok)
		tick(x)
	}
	return at + u64(n)
}
