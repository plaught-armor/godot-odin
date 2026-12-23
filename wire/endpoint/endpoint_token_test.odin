package endpoint

import "core:slice"
import "core:testing"
import "../crypto"
import "../token"
import "../transport"

// Connect tokens: who gets in, who does not, and what a copied or forged one costs.

UNIX_START :: 1_800_000_000

@(private = "file", thread_local)
unix_test: i64

@(private = "file")
unix_test_now :: proc() -> i64 { return unix_test }

@(private = "file")
Door :: struct {
	p:   Pair,
	key: token.Key,
}

// A server that takes only clients with a token, and a client.
@(private = "file")
door_open :: proc(t: ^testing.T, d: ^Door, security := Security.Encrypted, table := 0, max_conns := 0) {
	unix_test = UNIX_START
	d.key = token.key_generate()
	s := Config{channels = CHANS[:], security = security, tokens = true, token_key = d.key, token_table = table, max_conns = max_conns, unix_now = unix_test_now}
	testing.expect(t, pair_open(&d.p, s, {channels = CHANS[:], security = security}))
}

@(private = "file")
door_ticket :: proc(t: ^testing.T, d: ^Door, player: u64, life: i64 = 60, data: string = "") -> token.Ticket {
	ticket, ok := token.issue(&d.key, d.p.s.cfg.keypair.public, player, unix_test + life, transmute([]u8)data)
	testing.expect(t, ok)
	return ticket
}

// Connects the Pair's client with this ticket and runs until it is in, refused, or 200 steps went by.
@(private = "file")
door_enter :: proc(t: ^testing.T, d: ^Door, ticket: ^token.Ticket, payload: []u8 = nil) -> (in_: bool) {
	p := &d.p
	clear(&p.rc.kinds)
	p.now += 2_000_000_000 // the per-IP bucket fills again
	testing.expect(t, connect(&p.c, srv(p), payload, p.now, ticket))
	for _ in 0 ..< 200 {
		step(p, 1)
		if len(p.rc.kinds) > 0 { break }
	}
	step(p, 3)
	_, in_ = server(&p.c)
	return
}

@(private = "file")
door_leave :: proc(d: ^Door) {
	if h, ok := server(&d.p.c); ok { disconnect(&d.p.c, h, d.p.now) }
	step(&d.p, 5)
}

// What the server's Connected event said, for a server whose on_event is seen_record.
@(private = "file", thread_local)
seen_player: u64
@(private = "file", thread_local)
seen_token: [token.DATA_MAX]u8
@(private = "file", thread_local)
seen_len: int

@(private = "file")
seen_record :: proc(user: rawptr, e: ^Endpoint, ev: Event) {
	if ev.kind == .Connected { seen_player, seen_len = ev.player, copy(seen_token[:], ev.token) }
	record(user, e, ev)
}

@(test)
test_token_connect :: proc(t: ^testing.T) {
	for security in Security {
		d: Door
		door_open(t, &d, security)
		defer pair_close(&d.p)
		d.p.s.cfg.on_event = seen_record
		d.p.c.cfg.server_public = {} // the ticket names the server
		ticket := door_ticket(t, &d, 0xfeed_0000_0001, data = "team=blue")
		full: [MAX_HELLO_PAYLOAD_TICKET + 1]u8
		for &b, i in full { b = u8(i & 0xff) }
		testing.expect(t, !connect(&d.p.c, srv(&d.p), full[:], d.p.now, &ticket), "a payload that does not fit was taken")
		testing.expect(t, door_enter(t, &d, &ticket, full[:MAX_HELLO_PAYLOAD_TICKET]))
		testing.expect(t, slice.equal(d.p.rs.payload, full[:MAX_HELLO_PAYLOAD_TICKET]))
		testing.expect_value(t, seen_player, 0xfeed_0000_0001)
		testing.expect_value(t, string(seen_token[:seen_len]), "team=blue")
		player, ok := conn_player(&d.p.s, d.p.rs.conn)
		testing.expect(t, ok && player == 0xfeed_0000_0001)
		testing.expect(t, d.p.c.ticket == {} && !d.p.c.has_ticket, "the client still holds the ticket")
		testing.expect(t, d.p.s.grants[d.p.rs.conn.index].secret == {}, "the server still holds the secret")
		h, _ := server(&d.p.c)
		testing.expect_value(t, send(&d.p.c, h, 0, transmute([]u8)string("hi"), d.p.now), Send_Result.Ok)
		step(&d.p, 5)
		testing.expect(t, len(d.p.rs.msgs) == 1 && string(d.p.rs.msgs[0].data) == "hi")
		door_leave(&d)
		_, ok = conn_player(&d.p.s, d.p.rs.conn)
		testing.expect(t, !ok)
		testing.expect_value(t, nlogged, 0)
	}
}

// Each kind of bad token has its reason on the client, its counter and its log lines, and takes no
// slot and no place in the used table.
@(test)
test_token_refused :: proc(t: ^testing.T) {
	Kind :: enum {Missing, Forged, Other_Key, Other_Server, Expired, Expires_Now, Lives_Long, Used}
	for security in Security {
		for kind in Kind {
			d: Door
			door_open(t, &d, security)
			defer pair_close(&d.p)
			ticket := door_ticket(t, &d, 7)
			want := Refuse_Reason.Token_Bad
			switch kind {
			case .Missing: want = .Token_Missing
			case .Forged: ticket.sealed[100] ~= 1
			case .Other_Key:
				other := token.key_generate()
				ticket, _ = token.issue(&other, d.p.kp.public, 7, unix_test + 60)
			case .Other_Server:
				server := ticket.server
				ticket, _ = token.issue(&d.key, crypto.Key{0 = 9}, 7, unix_test + 60)
				ticket.server = server
			case .Expired: ticket, want = door_ticket(t, &d, 7, -5), .Token_Expired
			case .Expires_Now: ticket, want = door_ticket(t, &d, 7, 0), .Token_Expired
			case .Lives_Long: ticket = door_ticket(t, &d, 7, token.LIFE_MAX_S + 1)
			case .Used:
				testing.expect(t, door_enter(t, &d, &ticket))
				door_leave(&d)
				want = .Token_Used
			}
			before := rec_count(&d.p.rs, .Connected)
			for _ in 0 ..< 2 {
				testing.expectf(t, !door_enter(t, &d, nil if kind == .Missing else &ticket), "%v, %v: let in", security, kind)
				testing.expectf(t, rec_count(&d.p.rc, .Refused) == 1 && d.p.rc.refuse == want, "%v, %v: refused with %v, not %v", security, kind, d.p.rc.refuse, want)
			}
			testing.expect_value(t, rec_count(&d.p.rs, .Connected), before)
			testing.expect_value(t, d.p.s.npending, 0)
			st := d.p.s.stats
			n := st.token_missing + st.token_bad + st.token_expired + st.token_used + st.token_full
			testing.expect_value(t, n, 2)
			#partial switch want {
			case .Token_Missing: testing.expect_value(t, st.token_missing, 2)
			case .Token_Expired: testing.expect_value(t, st.token_expired, 2)
			case .Token_Used:    testing.expect_value(t, st.token_used, 2)
			case:                testing.expect_value(t, st.token_bad, 2)
			}
			testing.expect_value(t, nlogged, 3) // the server once, the client each time
			testing.expect(t, logs_have("wire: the server") && logs_have("wire: refused"))
		}
	}
}

// The longest life is let in, and a ticket for a server that takes none is refused as such.
@(test)
test_token_edges :: proc(t: ^testing.T) {
	d: Door
	door_open(t, &d)
	defer pair_close(&d.p)
	ticket := door_ticket(t, &d, max(u64), token.LIFE_MAX_S)
	testing.expect(t, door_enter(t, &d, &ticket))
	p: Pair
	testing.expect(t, pair_open(&p, {channels = CHANS[:]}, {channels = CHANS[:]}))
	defer pair_close(&p)
	ticket.server = p.kp.public
	testing.expect(t, connect(&p.c, srv(&p), nil, p.now, &ticket))
	step(&p, 5)
	testing.expect(t, rec_count(&p.rc, .Refused) == 1 && p.rc.refuse == .Config_Mismatch)
	testing.expect(t, logs_have("the server refused", "connect token"))
	testing.expect(t, pair_connect(t, &p), "the client cannot connect without a ticket after one failed")
	_, ok := conn_player(&p.s, p.rs.conn)
	testing.expect(t, !ok)
}

@(test)
test_token_config :: proc(t: ^testing.T) {
	key := token.key_generate()
	bad := [?][2]Config {
		{{tokens = true}, {}},
		{{token_key = key}, {}},
		{{}, {tokens = true, token_key = key}},
		{{}, {token_key = key}},
	}
	for &c in bad {
		p: Pair
		c[0].channels, c[1].channels = CHANS[:], CHANS[:]
		testing.expect(t, !pair_open(&p, c[0], c[1]))
		testing.expect_value(t, nlogged, 1)
		pair_close(&p)
	}
}

// A client the server names another cipher to builds its hello again, with the same ticket.
@(test)
test_token_cipher_retry :: proc(t: ^testing.T) {
	d: Door
	door_open(t, &d)
	defer pair_close(&d.p)
	d.p.s.offer, d.p.s.takes = .ChaCha, {.ChaCha}
	d.p.c.offer = .AES
	ticket := door_ticket(t, &d, 7)
	testing.expect(t, door_enter(t, &d, &ticket))
	h, _ := server(&d.p.c)
	testing.expect_value(t, conn_cipher(&d.p.c, h), crypto.Cipher.ChaCha)
}

// A client of its own address beside the Pair's, whose packets are carried by hand.
@(private = "file")
Guest :: struct {
	link: transport.Ring_Link,
	e:    Endpoint,
	far:  transport.Transport, // the link's other end
	rec:  Rec,
	addr: transport.Addr,
}

@(private = "file")
guest_open :: proc(t: ^testing.T, g: ^Guest, host: u8) {
	testing.expect(t, transport.ring_link_init(&g.link, 64, transport.MTU_DEFAULT, context.allocator))
	cfg := Config{role = .Client, channels = CHANS[:], on_event = record, user = &g.rec}
	cfg.transport.backend, cfg.transport.link, cfg.transport.side, cfg.transport.log = .Ring, &g.link, 1, test_log
	testing.expect(t, open(&g.e, cfg, context.allocator))
	far := cfg.transport
	far.side = 0
	testing.expect(t, transport.open(&g.far, far, context.allocator))
	g.addr.ip[0], g.addr.ip[3], g.addr.port = 10, host, 5000
}

@(private = "file")
guest_close :: proc(g: ^Guest, now: i64) {
	close(&g.e, now)
	transport.close(&g.far)
	transport.ring_link_destroy(&g.link, context.allocator)
	rec_free(&g.rec)
}

@(private = "file")
guest_feed :: proc(p: ^Pair, buf: []u8, from: transport.Addr) {
	d := transport.Datagram{buf = buf, len = len(buf), addr = from}
	p.s.now = p.now
	packet_in(&p.s, &d)
	tx_flush(&p.s)
}

// Feeds a copied hello, and drops the answer: it goes to the copier, and guests_step would hand it to
// the client that made the hello.
@(private = "file")
thief_feed :: proc(p: ^Pair, hello: []u8, from: transport.Addr) {
	guest_feed(p, hello, from)
	for len(transport.recv_batch(&p.c.t, p.now)) > 0 { transport.recv_done(&p.c.t) }
}

// One step: every guest's packets reach the server, and the server's reach every guest, which drops
// the ones for others. The Pair's own client must be idle: its end of the link is the guests'.
@(private = "file")
guests_step :: proc(p: ^Pair, guests: []^Guest) {
	p.now += 1_000_000
	for g in guests {
		poll(&g.e, p.now)
		flush(&g.e, p.now)
		for rx := transport.recv_batch(&g.far, p.now); len(rx) > 0; rx = transport.recv_batch(&g.far, p.now) {
			for y in rx { guest_feed(p, y.buf[:y.len], g.addr) }
			transport.recv_done(&g.far)
		}
	}
	poll(&p.s, p.now)
	for rx := transport.recv_batch(&p.c.t, p.now); len(rx) > 0; rx = transport.recv_batch(&p.c.t, p.now) {
		for y in rx {
			for g in guests {
				b: [transport.MTU_DEFAULT]u8 // opening a packet decrypts it in place
				d := transport.Datagram{buf = b[:], len = copy(b[:], y.buf[:y.len])}
				g.e.now = p.now
				packet_in(&g.e, &d)
				tx_flush(&g.e)
			}
		}
		transport.recv_done(&p.c.t)
	}
}

// Two clients with one token, both welcomed before either confirms: one gets in.
@(test)
test_token_two_pending :: proc(t: ^testing.T) {
	if TEST_BACKEND != .Ring { return } // carries packets from made-up addresses by hand
	d: Door
	door_open(t, &d)
	defer pair_close(&d.p)
	a, b: Guest
	guest_open(t, &a, 1)
	guest_open(t, &b, 2)
	defer { guest_close(&a, d.p.now); guest_close(&b, d.p.now) }
	ticket := door_ticket(t, &d, 7)
	testing.expect(t, connect(&a.e, {}, nil, d.p.now, &ticket) && connect(&b.e, {}, nil, d.p.now, &ticket))
	most := 0
	for _ in 0 ..< 20 {
		guests_step(&d.p, {&a, &b})
		most = max(most, d.p.s.npending)
	}
	testing.expect_value(t, most, 2)
	testing.expect_value(t, conn_count(&d.p.s), 1)
	testing.expect_value(t, rec_count(&d.p.rs, .Connected), 1)
	testing.expect_value(t, d.p.s.stats.token_used, 1)
	testing.expect_value(t, d.p.s.npending, 0)
	testing.expect(t, rec_count(&a.rec, .Disconnected) + rec_count(&b.rec, .Disconnected) == 1)
}

// Someone who copies a hello off the network sends it first, from an address of its own: it gets a
// welcome it cannot read, and the player still gets in. Afterwards the copy is refused.
@(test)
test_token_copied_hello :: proc(t: ^testing.T) {
	if TEST_BACKEND != .Ring { return } // carries packets from made-up addresses by hand
	d: Door
	door_open(t, &d)
	defer pair_close(&d.p)
	a: Guest
	guest_open(t, &a, 1)
	defer guest_close(&a, d.p.now)
	thief := a.addr
	thief.ip[3] = 2
	ticket := door_ticket(t, &d, 7)
	testing.expect(t, connect(&a.e, {}, nil, d.p.now, &ticket))
	copied := slice.clone(a.e.hello)
	defer delete(copied)
	thief_feed(&d.p, copied, thief)
	testing.expect_value(t, d.p.s.npending, 1)
	for _ in 0 ..< 20 { guests_step(&d.p, {&a}) }
	testing.expect_value(t, rec_count(&d.p.rs, .Connected), 1)
	testing.expect_value(t, rec_count(&a.rec, .Connected), 1)
	thief_feed(&d.p, copied, thief) // the same address: its pending welcome again
	testing.expect_value(t, d.p.s.stats.token_used, 0)
	thief.port += 1
	thief_feed(&d.p, copied, thief)
	testing.expect_value(t, d.p.s.stats.token_used, 1)
	testing.expect_value(t, d.p.s.npending, 1)
	for _ in 0 ..< int(PENDING_TIMEOUT_NS / 1_000_000) + 10 { guests_step(&d.p, {&a}) }
	testing.expect_value(t, d.p.s.npending, 0)
	testing.expect_value(t, conn_count(&d.p.s), 1)
	testing.expect_value(t, rec_count(&d.p.rs, .Connected), 1)
}

// A token without its secret is worth nothing: the thief's handshake fails, before a slot is taken.
@(test)
test_token_stolen :: proc(t: ^testing.T) {
	d: Door
	door_open(t, &d)
	defer pair_close(&d.p)
	ticket := door_ticket(t, &d, 7)
	stolen := ticket
	crypto.random_bytes(stolen.secret[:])
	testing.expect(t, connect(&d.p.c, srv(&d.p), nil, d.p.now, &stolen))
	step(&d.p, 5)
	testing.expect_value(t, d.p.s.stats.handshake_failed, 1)
	testing.expect_value(t, d.p.s.npending, 0)
	conn_free(&d.p.c, 0)
	testing.expect(t, door_enter(t, &d, &ticket), "the player's own token was spent by the thief")
}

// A full table lets nobody in until a token in it has expired, and TOKEN_KEEP_S more: a second
// connection with the same token could still confirm until then.
@(test)
test_token_table_full :: proc(t: ^testing.T) {
	d: Door
	door_open(t, &d, table = 2)
	defer pair_close(&d.p)
	for i in 0 ..< 2 {
		ticket := door_ticket(t, &d, u64(i), i64(60 + 100 * i))
		testing.expect(t, door_enter(t, &d, &ticket))
		door_leave(&d)
	}
	testing.expect_value(t, nlogged, 0)
	third := door_ticket(t, &d, 3, 600)
	testing.expect(t, !door_enter(t, &d, &third) && d.p.rc.refuse == .Full)
	testing.expect_value(t, d.p.s.stats.token_full, 1)
	testing.expect(t, logs_have("all 2 places"))
	unix_test += 60 + TOKEN_KEEP_S - 1
	testing.expect(t, !door_enter(t, &d, &third) && d.p.rc.refuse == .Full)
	unix_test += 1
	testing.expect(t, door_enter(t, &d, &third))
	door_leave(&d)
	testing.expect(t, !door_enter(t, &d, &third) && d.p.rc.refuse == .Token_Used)
}

// Hellos with forged tokens, each from an address of its own, take no slot, ask for no cookie and
// leave the global limit alone, so a player with a token gets in at once in the middle of them.
@(test)
test_token_forged_flood :: proc(t: ^testing.T) {
	if TEST_BACKEND != .Ring { return } // answers go to made-up addresses
	d: Door
	door_open(t, &d, max_conns = 4)
	defer pair_close(&d.p)
	a: Guest
	guest_open(t, &a, 1)
	defer guest_close(&a, d.p.now)
	forged := door_ticket(t, &d, 7)
	forged.sealed[60] ~= 0x80
	testing.expect(t, connect(&a.e, {}, nil, d.p.now, &forged))
	hello := slice.clone(a.e.hello)
	defer delete(hello)
	conn_free(&a.e, 0)
	N :: 20_000
	ticket := door_ticket(t, &d, 8)
	for i in 0 ..< N {
		from := transport.Addr{port = 6000}
		from.ip[0], from.ip[1], from.ip[2], from.ip[3] = 11, u8(i >> 16), u8(i >> 8 & 0xff), u8(i & 0xff)
		guest_feed(&d.p, hello, from)
		if i == N / 2 { testing.expect(t, connect(&a.e, {}, nil, d.p.now, &ticket)) }
		if i % 100 == 0 { guests_step(&d.p, {&a}) }
	}
	st := d.p.s.stats
	testing.expect_value(t, rec_count(&a.rec, .Connected), 1)
	testing.expect_value(t, conn_count(&d.p.s), 1)
	testing.expectf(t, st.token_bad + st.hello_limited + st.cookies_sent == N, "%v", st)
	testing.expect(t, st.token_bad > N / 2 && st.global_limited == 0 && st.handshake_failed == 0)
	testing.expect_value(t, nlogged, 1)
}
