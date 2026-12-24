#+build linux
package meet

import "core:log"
import "core:mem"
import "core:strings"
import "core:testing"
import "core:time"
import "../crypto"
import "../endpoint"
import "../token"
import "../transport"

// One meet server, one host and some joining players over loopback sockets, on a clock of their own.

@(private)
MS :: 1_000_000
// The backend of the games' endpoints: -define:WIRE_TEST_BACKEND=Uring for the other one.
WIRE_TEST_BACKEND :: #config(WIRE_TEST_BACKEND, "Udp")
@(private)
GAME_BACKEND :: transport.Backend.Uring when WIRE_TEST_BACKEND == "Uring" else transport.Backend.Udp
@(private)
BUILD :: 0x1234
@(private)
GAME_CHANS := [?]endpoint.Channel_Kind{.Reliable}
@(private)
LO4 :: transport.Addr{ip = {0 = 127, 3 = 1}}
@(private)
LO6 :: transport.Addr{ip = {15 = 1}, v6 = true}
@(private)
ANY6 :: transport.Addr{v6 = true}

@(private, thread_local)
nerrors: int
@(private, thread_local)
last_error: [256]u8

@(private)
test_log :: proc(level: transport.Log_Level, msg: string) {
	if level != .Error { return }
	nerrors += 1
	last_error = {}
	copy(last_error[:], msg)
}

@(private)
logged :: proc(part: string) -> bool { return strings.contains(string(last_error[:]), part) }

@(private)
Got :: struct {
	kind:   endpoint.Event_Kind,
	conn:   endpoint.Conn_Handle,
	text:   [32]u8, // of a message, a payload or a token
	n:      int,
	player: u64,
}

@(private)
Game :: struct {
	e:        endpoint.Endpoint,
	m:        Client,
	events:   [dynamic]Event,
	got:      [dynamic]Got,
	close_on: Maybe(Event_Kind), // the client closes itself in this event's callback
}

@(private)
Net :: struct {
	server:    Server,
	cfg:       Server_Config,
	host:      Game,
	joins:     [3]Game,
	now:       i64,
	token_key: token.Key,
}

@(private)
on_meet :: proc(user: rawptr, c: ^Client, ev: Event) {
	g := (^Game)(user)
	append(&g.events, ev)
	if g.close_on == ev.kind { close(c) }
}

@(private)
on_game :: proc(user: rawptr, e: ^endpoint.Endpoint, ev: endpoint.Event) {
	g := (^Game)(user)
	x := Got{kind = ev.kind, conn = ev.conn, player = ev.player}
	x.n = copy(x.text[:], ev.token if len(ev.token) > 0 else ev.data)
	append(&g.got, x)
}

@(private)
event_count :: proc(g: ^Game, k: Event_Kind) -> (n: int) {
	for ev in g.events { if ev.kind == k { n += 1 } }
	return
}

@(private)
got_count :: proc(g: ^Game, k: endpoint.Event_Kind) -> (n: int) {
	for x in g.got { if x.kind == k { n += 1 } }
	return
}

@(private)
last_event :: proc(g: ^Game) -> Event { return g.events[len(g.events) - 1] if len(g.events) > 0 else {} }

// Opens the meet server (on :: unless cfg says otherwise) and the host's endpoint and client.
@(private)
net_open :: proc(n: ^Net, cfg: Server_Config = {}, host_bind := LO4, ticket: ^token.Ticket = nil) -> bool {
	n.now, n.cfg, nerrors = 1_000_000_000, cfg, 0
	if n.cfg.transport.bind == {} { n.cfg.transport.bind = ANY6 }
	n.cfg.transport.backend, n.cfg.transport.log = .Udp, test_log
	if n.cfg.keypair == {} { n.cfg.keypair = crypto.keypair_generate() or_return }
	server_open(&n.server, n.cfg, n.now) or_return
	return host_open(n, host_bind, ticket)
}

@(private)
host_open :: proc(n: ^Net, bind: transport.Addr, ticket: ^token.Ticket = nil) -> bool {
	k := crypto.keypair_generate() or_return
	n.token_key = token.key_generate()
	endpoint.open(&n.host.e, {
		role = .Server, build_hash = BUILD, keypair = k, channels = GAME_CHANS[:], tokens = true, token_key = n.token_key,
		transport = {backend = GAME_BACKEND, bind = bind, log = test_log}, on_event = on_game, user = &n.host,
	}, context.allocator) or_return
	return open(&n.host.m, &n.host.e, {role = .Host, server = server_at(n, bind.v6), server_public = n.cfg.keypair.public, ticket = ticket, on_event = on_meet, user = &n.host}, n.now)
}

@(private)
server_at :: proc(n: ^Net, v6: bool) -> transport.Addr {
	a := LO6 if v6 else LO4
	a.port = server_port(&n.server)
	return a
}

// A player's endpoint and client, asking for `code`. Its game connects to the host's public key, which
// the ticket carries.
@(private)
join_open :: proc(n: ^Net, i: int, code: Code, bind := LO4, build: u64 = BUILD, payload := "", ticket: ^token.Ticket = nil) -> bool {
	g := &n.joins[i]
	endpoint.open(&g.e, {
		role = .Client, build_hash = build, channels = GAME_CHANS[:],
		transport = {backend = GAME_BACKEND, bind = bind, log = test_log}, on_event = on_game, user = g,
	}, context.allocator) or_return
	return open(&g.m, &g.e, {role = .Join, server = server_at(n, bind.v6), server_public = n.cfg.keypair.public, code = code, payload = transmute([]u8)payload, ticket = ticket, on_event = on_meet, user = g}, n.now)
}

@(private)
game_close :: proc(n: ^Net, g: ^Game) {
	close(&g.m)
	if len(g.e.conns) > 0 { endpoint.close(&g.e, n.now) }
	delete(g.events)
	delete(g.got)
	g^ = {}
}

@(private)
net_close :: proc(n: ^Net) {
	for &g in n.joins { game_close(n, &g) }
	game_close(n, &n.host)
	if len(n.server.guests) > 0 { server_close(&n.server) }
}

@(private)
step :: proc(n: ^Net, ms: int, tick := 5) {
	for _ in 0 ..< ms / tick {
		n.now += i64(tick) * MS
		if len(n.server.guests) > 0 { server_poll(&n.server, n.now) }
		if len(n.host.e.conns) > 0 { endpoint.poll(&n.host.e, n.now); poll(&n.host.m, n.now) }
		for &g in n.joins { if len(g.e.conns) > 0 { endpoint.poll(&g.e, n.now); poll(&g.m, n.now) } }
	}
}

// Both sides send one message and get the other's.
@(private)
talk :: proc(t: ^testing.T, n: ^Net, i: int, loc := #caller_location) {
	g := &n.joins[i]
	h, ok := endpoint.server(&g.e)
	if !testing.expect(t, ok, "not connected", loc = loc) { return }
	hello := [2]u8{'j', u8('0' + i)}
	clear(&n.host.got)
	clear(&g.got)
	testing.expect_value(t, endpoint.send(&g.e, h, 0, hello[:], n.now), endpoint.Send_Result.Ok, loc = loc)
	step(n, 100)
	found := false
	for &x in n.host.got {
		if x.kind != .Message || string(x.text[:x.n]) != string(hello[:]) { continue }
		found = true
		back := [2]u8{'h', u8('0' + i)}
		testing.expect_value(t, endpoint.send(&n.host.e, x.conn, 0, back[:], n.now), endpoint.Send_Result.Ok, loc = loc)
	}
	testing.expect(t, found, "the host got no message", loc = loc)
	step(n, 100)
	testing.expect(t, len(g.got) == 1 && g.got[0].kind == .Message && g.got[0].text[0] == 'h' && g.got[0].text[1] == u8('0' + i), "the player got no answer", loc = loc)
}

// Codes and packets ------------------------------------------------------------------------------

@(test)
test_code_text :: proc(t: ^testing.T) {
	for c in ([?]Code{1, 31, 32, 1 << CODE_BITS - 1, 0x2AAAAAAA, 0x15555555}) {
		text := code_text(c)
		back, ok := code_parse(string(text[:]))
		testing.expect(t, ok && back == c)
	}
	first, last := code_text(1), code_text(1 << CODE_BITS - 1)
	testing.expect_value(t, string(first[:]), "000001")
	testing.expect_value(t, string(last[:]), "ZZZZZZ")
	Case :: struct { text, same: string }
	for x in ([?]Case{{"abc-def", "ABCDEF"}, {" ab cd ef ", "ABCDEF"}, {"OIL000", "011000"}, {"oil00z", "01100Z"}}) {
		a, ok1 := code_parse(x.text)
		b, ok2 := code_parse(x.same)
		testing.expect(t, ok1 && ok2 && a == b)
	}
	for bad in ([?]string{"", "ABCDE", "ABCDEFG", "ABCDEU", "ABCDE!", "ABCDE\x00", "ABCD\xc3\xa9", "000000", "------"}) {
		_, ok := code_parse(bad)
		testing.expectf(t, !ok, "%q was read as a code", bad)
	}
}

// Any changed byte, another length or another key: not a punch packet of this pair.
@(test)
test_punch_packet :: proc(t: ^testing.T) {
	key := [PAIR_KEY_BYTES]u8{0 = 1, 15 = 9}
	other := key
	other[7] = 1
	want := Punch{.Pong, u8(Role.Join), 0x8877665544332211, 0x0102030405060708}
	b := punch_put(want, &key)
	p, ok := punch_read(b[:])
	testing.expect(t, ok && p == want && punch_ok(b[:], &key) && !punch_ok(b[:], &other))
	for i in 0 ..< PUNCH_BYTES {
		for bit in 0 ..< uint(8) {
			c := b
			c[i] ~= 1 << bit
			_, read := punch_read(c[:])
			testing.expect(t, !read || !punch_ok(c[:], &key))
		}
	}
	for n in 0 ..< PUNCH_BYTES {
		_, read := punch_read(b[:n])
		testing.expect(t, !read)
	}
}

@(test)
test_budget :: proc(t: ^testing.T) {
	end := End{budget = 1000, budget_ns = 0}
	testing.expect(t, budget_take(&end, 1000, 1000, 0))
	testing.expect(t, !budget_take(&end, 1, 1000, 0))
	// A tenth of a second gives a hundred bytes, however often it is asked in between.
	for i in 1 ..= 99 { testing.expect(t, !budget_take(&end, 101, 1000, i64(i) * MS)) }
	testing.expect(t, budget_take(&end, 100, 1000, 100 * MS) && !budget_take(&end, 1, 1000, 100 * MS))
	// Never more than one second's worth, a clock that goes back gives nothing, and 0 is nothing at all.
	testing.expect(t, !budget_take(&end, 1001, 1000, 1 << 60) && budget_take(&end, 1000, 1000, 1 << 60))
	testing.expect(t, !budget_take(&end, 1, 1000, 0))
	none: End
	testing.expect(t, !budget_take(&none, 1, 0, 1 << 60) && budget_take(&none, 0, 0, 1 << 60))
	big := End{}
	testing.expect(t, budget_take(&big, int(max(i32)), int(max(i32)), 1 << 62))
}

// Meeting ----------------------------------------------------------------------------------------

// A host gets a code, and two players join with it directly. The first one's payload arrives.
@(test)
test_meet_direct :: proc(t: ^testing.T) {
	n := new(Net)
	defer free(n)
	defer net_close(n)
	if !testing.expect(t, net_open(n)) { return }
	step(n, 100)
	if !testing.expect_value(t, last_event(&n.host).kind, Event_Kind.Room) { return }
	code := last_event(&n.host).code
	testing.expect(t, code != 0)
	for i in 0 ..< 2 {
		if !testing.expect(t, join_open(n, i, code, payload = "ship")) { return }
		step(n, 400)
		ev := last_event(&n.joins[i])
		testing.expect(t, len(n.joins[i].events) == 1 && ev.kind == .Found && !ev.relay)
		if testing.expect(t, len(n.host.got) > 0) {
			x := &n.host.got[len(n.host.got) - 1]
			testing.expect(t, x.kind == .Connected && string(x.text[:x.n]) == "ship")
		}
		talk(t, n, i)
	}
	talk(t, n, 0)
	testing.expect_value(t, n.server.stats.pairs, 2)
	testing.expect_value(t, n.server.stats.relay_packets, 0)
	testing.expect_value(t, len(n.host.events), 1)
	// The players' own connections to the meet server are over, and so are the pairs in time.
	testing.expect_value(t, endpoint.conn_count(&n.server.e), 1)
	step(n, 21_000)
	testing.expect_value(t, n.host.m.npeers + n.joins[0].m.npeers + n.joins[1].m.npeers, 0)
	for p in n.server.pairs { testing.expect_value(t, p.id, 0) }
	talk(t, n, 0)
	testing.expectf(t, nerrors == 0, "%d errors, the last %q", nerrors, string(last_error[:]))
}

// The host has only IPv4 and the players only IPv6, so nothing but the relay is left. The host sees each
// player at another address. It goes on for longer than an unused pair lasts, and ends after they left.
@(test)
test_meet_relay :: proc(t: ^testing.T) {
	n := new(Net)
	defer free(n)
	defer net_close(n)
	if !testing.expect(t, net_open(n)) { return }
	step(n, 100)
	code := last_event(&n.host).code
	for i in 0 ..< 2 {
		if !testing.expect(t, join_open(n, i, code, bind = LO6)) { return }
	}
	step(n, 900)
	testing.expect_value(t, len(n.joins[0].events), 0) // not before RELAY_AFTER_NS
	step(n, 600)
	for i in 0 ..< 2 {
		ev := last_event(&n.joins[i])
		testing.expect(t, len(n.joins[i].events) == 1 && ev.kind == .Found && ev.relay)
		talk(t, n, i)
	}
	testing.expect_value(t, endpoint.conn_count(&n.host.e), 2)
	testing.expect(t, n.host.e.conns[0].addr != n.host.e.conns[1].addr)
	step(n, 60_000, 20)
	talk(t, n, 0)
	talk(t, n, 1)
	testing.expect_value(t, len(n.server.relay.flows), 4)
	testing.expect_value(t, n.host.m.npeers, 2)
	st := n.server.stats
	testing.expect_value(t, st.relay_bound, 4)
	testing.expect_value(t, st.relay_bad + st.relay_limited + st.relay_unsent, 0)
	for i in 0 ..< 2 { game_close(n, &n.joins[i]) }
	step(n, 60_000, 20)
	testing.expect_value(t, len(n.server.relay.flows), 0)
	testing.expect_value(t, n.host.m.npeers, 0)
	testing.expect_value(t, endpoint.conn_count(&n.host.e), 0)
	testing.expectf(t, nerrors == 0, "%d errors, the last %q", nerrors, string(last_error[:]))
}

// Without a relay and without a direct way: No_Path, after GIVE_UP_NS, once.
@(test)
test_meet_no_path :: proc(t: ^testing.T) {
	n := new(Net)
	defer free(n)
	defer net_close(n)
	if !testing.expect(t, net_open(n, {relay_ports = -1})) { return }
	step(n, 100)
	if !testing.expect(t, join_open(n, 0, last_event(&n.host).code, bind = LO6)) { return }
	step(n, 9_900)
	testing.expect_value(t, len(n.joins[0].events), 0)
	step(n, 20_000)
	testing.expect(t, len(n.joins[0].events) == 1 && last_event(&n.joins[0]).kind == .No_Path)
	testing.expect_value(t, n.host.m.npeers, 0)
	testing.expect_value(t, len(n.joins[0].got), 0)
}

@(private)
refused :: proc(t: ^testing.T, n: ^Net, i: int, why: Refusal, loc := #caller_location) {
	step(n, 300)
	g := &n.joins[i]
	testing.expect(t, len(g.events) == 1 && last_event(g).kind == .Refused, loc = loc)
	testing.expect_value(t, last_event(g).why, why, loc = loc)
	game_close(n, g)
}

@(test)
test_meet_refusals :: proc(t: ^testing.T) {
	n := new(Net)
	defer free(n)
	defer net_close(n)
	if !testing.expect(t, net_open(n)) { return }
	step(n, 100)
	code := last_event(&n.host).code
	testing.expect(t, join_open(n, 0, code ~ 1 if code != 1 else 2))
	refused(t, n, 0, .No_Room)
	testing.expect(t, join_open(n, 0, code, build = BUILD + 1))
	refused(t, n, 0, .Build_Mismatch)
	close(&n.host.m) // the host closes its room; its endpoint stays
	step(n, 100)
	testing.expect(t, join_open(n, 0, code))
	refused(t, n, 0, .No_Room)
	testing.expect_value(t, n.server.stats.refused[.No_Room], 2)
	testing.expectf(t, nerrors == 0, "%d errors, the last %q", nerrors, string(last_error[:]))
	game_close(n, &n.host)
	server_close(&n.server)
	testing.expect(t, join_open(n, 0, code))
	step(n, 30_000, 20)
	testing.expect(t, len(n.joins[0].events) == 1 && last_event(&n.joins[0]).kind == .Unreachable)
}

// The most pairs a room and a server can have.
@(test)
test_meet_full :: proc(t: ^testing.T) {
	n := new(Net)
	defer free(n)
	defer net_close(n)
	if !testing.expect(t, net_open(n, {max_pairs = 2})) { return }
	step(n, 100)
	code := last_event(&n.host).code
	for i in 0 ..< 2 { testing.expect(t, join_open(n, i, code)) }
	step(n, 300)
	testing.expect(t, join_open(n, 2, code))
	refused(t, n, 2, .Server_Full)
	step(n, 21_000)
	testing.expect(t, join_open(n, 2, code))
	step(n, 300)
	testing.expect_value(t, last_event(&n.joins[2]).kind, Event_Kind.Found)
	// A room's own limit, on a server with place for more.
	big: Server
	c := n.cfg
	c.max_pairs = 2 * ROOM_PAIRS
	c.relay_ports = 3
	if !testing.expect(t, server_open(&big, c, n.now)) { return }
	defer server_close(&big)
	for i in 0 ..< ROOM_PAIRS {
		p, why := pair_new(&big, 7)
		testing.expect(t, why == .None && p.port == (i32(i) if i < 3 else -1))
	}
	_, why := pair_new(&big, 7)
	testing.expect_value(t, why, Refusal.Room_Busy)
	p, why2 := pair_new(&big, 8)
	testing.expect(t, why2 == .None && p.port == 0)
}

// Tickets from a login server, for hosts and for players. The player's number and data reach the host.
@(test)
test_meet_tickets :: proc(t: ^testing.T) {
	unix_now :: proc() -> i64 { return 1_000_000 }
	n := new(Net)
	defer free(n)
	defer net_close(n)
	login := token.key_generate()
	k, _ := crypto.keypair_generate()
	cfg := Server_Config{keypair = k, host_tickets = true, join_tickets = true, token_key = login, unix_now = unix_now}
	if !testing.expect(t, net_open(n, cfg)) { return }
	step(n, 100)
	testing.expect(t, last_event(&n.host).kind == .Refused && last_event(&n.host).why == .Ticket_Missing)
	step(n, 60_000, 20) // it does not try again
	testing.expect_value(t, len(n.host.events), 1)
	game_close(n, &n.host)
	data := "blue"
	host_ticket, _ := token.issue(&login, k.public, 1, 1_000_100)
	if !testing.expect(t, host_open(n, LO4, &host_ticket)) { return }
	step(n, 100)
	code := last_event(&n.host).code
	if !testing.expect_value(t, last_event(&n.host).kind, Event_Kind.Room) { return }
	wrong_key := token.key_generate()
	forged, _ := token.issue(&wrong_key, k.public, 2, 1_000_100)
	old, _ := token.issue(&login, k.public, 2, 999_999)
	good, _ := token.issue(&login, k.public, 2, 1_000_100, transmute([]u8)data)
	Case :: struct { ticket: ^token.Ticket, why: Refusal }
	for x in ([?]Case{{nil, .Ticket_Missing}, {&forged, .Ticket_Bad}, {&old, .Ticket_Expired}, {&host_ticket, .Ticket_Used}}) {
		testing.expect(t, join_open(n, 0, code, ticket = x.ticket))
		refused(t, n, 0, x.why)
	}
	// A wrong code does not use the ticket up.
	testing.expect(t, join_open(n, 0, code ~ 1 if code != 1 else 2, ticket = &good))
	refused(t, n, 0, .No_Room)
	testing.expect(t, join_open(n, 0, code, ticket = &good))
	step(n, 300)
	testing.expect_value(t, last_event(&n.joins[0]).kind, Event_Kind.Found)
	if testing.expect_value(t, len(n.host.got), 1) {
		x := &n.host.got[0]
		testing.expect(t, x.kind == .Connected && x.player == 2 && string(x.text[:x.n]) == data)
	}
	testing.expect(t, join_open(n, 1, code, ticket = &good))
	refused(t, n, 1, .Ticket_Used)
}

// The meet server goes away and comes back with the same key: the host gets its code back by itself, and a
// player who is in stays in. A stranger who asks for that code does not get it.
@(test)
test_meet_server_restart :: proc(t: ^testing.T) {
	n := new(Net)
	defer free(n)
	defer net_close(n)
	if !testing.expect(t, net_open(n)) { return }
	step(n, 100)
	code := last_event(&n.host).code
	testing.expect(t, join_open(n, 0, code))
	step(n, 300)
	port := server_port(&n.server)
	server_close(&n.server)
	step(n, 200)
	testing.expect(t, len(n.host.events) == 2 && last_event(&n.host).kind == .Unreachable)
	step(n, 40_000)
	talk(t, n, 0)
	n.cfg.transport.bind.port = port
	if !testing.expect(t, server_open(&n.server, n.cfg, n.now)) { return }
	step(n, 40_000)
	ev := last_event(&n.host)
	testing.expect(t, ev.kind == .Room && ev.code == code)
	testing.expect(t, n.server.stats.resumed == 1 && n.server.stats.rooms == 1)
	testing.expect(t, join_open(n, 1, code))
	step(n, 300)
	talk(t, n, 1)
	talk(t, n, 0)
	// Another host with a made-up proof gets another code, and with a proof of its own for a code that
	// has since gone to someone else too.
	n.server.guests[5].conn = {5, 99} // no such connection to answer
	thief := Host_Msg{kind = u8(Msg_Kind.Host), token_key = token.key_generate(), code = u32le(code)}
	testing.expect_value(t, host_in(&n.server, 5, &thief), Refusal.Server_Full)
	testing.expect_value(t, n.server.stats.resumed, 1)
	thief.secret = room_secret(&n.server, code, host_id_of(&n.server, &thief.token_key))
	testing.expect_value(t, host_in(&n.server, 5, &thief), Refusal.Server_Full)
	testing.expect(t, code_find(&n.server, code) >= 0 && n.server.stats.resumed == 1)
	step(n, 100)
	testing.expect_value(t, endpoint.conn_count(&n.server.e), 1)
}

// One raw socket of a player that talks to a relay port by hand.
@(private)
Raw :: struct { t: transport.Transport, got: [dynamic][PUNCH_BYTES]u8 }

@(private)
raw_open :: proc(r: ^Raw) -> bool { return transport.open(&r.t, {backend = .Udp, bind = LO4, log = test_log}, context.allocator) }

@(private)
raw_close :: proc(r: ^Raw) { transport.close(&r.t); delete(r.got) }

@(private)
raw_send :: proc(r: ^Raw, n: ^Net, port: u16, b: []u8) {
	to := LO4
	to.port = port
	tx := transport.tx_begin(&r.t, 1)
	tx[0].len, tx[0].addr, tx[0].local = copy(tx[0].buf, b), to, {}
	assert(transport.send_batch(&r.t, 1, n.now) == 1)
	server_poll(&n.server, n.now)
}

// What has come, the first PUNCH_BYTES of each datagram.
@(private)
raw_recv :: proc(r: ^Raw, n: ^Net) -> [][PUNCH_BYTES]u8 {
	clear(&r.got)
	for d in transport.recv_batch(&r.t, n.now) {
		b: [PUNCH_BYTES]u8
		copy(b[:], d.buf[:d.len])
		append(&r.got, b)
	}
	transport.recv_done(&r.t)
	return r.got[:]
}

// Proves r's address to the relay as this side of p.
@(private)
raw_bind :: proc(t: ^testing.T, r: ^Raw, n: ^Net, p: ^Pair, role: Role, loc := #caller_location) {
	port := n.server.relay.ports[p.port].number
	ping := punch_put({.Ping, u8(role), p.id, 5}, &p.key)
	raw_send(r, n, port, ping[:])
	got := raw_recv(r, n)
	if !testing.expect_value(t, len(got), 1, loc = loc) { return }
	q, ok := punch_read(got[0][:])
	testing.expect(t, ok && q.stage == .Ping && q.role == ROLE_RELAY && punch_ok(got[0][:], &p.key), loc = loc)
	pong := punch_put({.Pong, u8(role), p.id, q.nonce}, &p.key)
	raw_send(r, n, port, pong[:])
	testing.expect(t, p.ends[role].bound && p.ends[role].addr.port == transport.local(&r.t).port, loc = loc)
	testing.expect_value(t, len(raw_recv(r, n)), 0, loc = loc)
}

// The relay sends to an address only after that has proved itself, and only within its rate.
@(test)
test_relay_proof :: proc(t: ^testing.T) {
	n := new(Net)
	defer free(n)
	defer net_close(n)
	if !testing.expect(t, net_open(n, {relay_ports = 2, relay_rate = 1000})) { return }
	s := &n.server
	a, b, x: Raw
	if !testing.expect(t, raw_open(&a) && raw_open(&b) && raw_open(&x)) { return }
	defer { raw_close(&a); raw_close(&b); raw_close(&x) }
	p, _ := pair_new(s, 1)
	port := s.relay.ports[p.port].number
	data := [100]u8{0 = endpoint.WIRE_VERSION, 1 = 3, 99 = 7}
	// Unknown: data, a Ping with a wrong key, one for no such pair, one that says it is the relay's, one at
	// another port, and a Pong that answers nothing.
	raw_send(&a, n, port, data[:])
	testing.expect_value(t, s.stats.relay_unknown, 1)
	wrong := p.key
	wrong[0] ~= 1
	pings := [?][PUNCH_BYTES]u8{
		punch_put({.Ping, 0, p.id, 5}, &wrong), punch_put({.Ping, 0, p.id + 1, 5}, &p.key), punch_put({.Ping, 0, p.id | 0xFFFF, 5}, &p.key),
		punch_put({.Ping, ROLE_RELAY, p.id, 5}, &p.key),
	}
	for &q in pings { raw_send(&a, n, port, q[:]) }
	fine := punch_put({.Ping, 0, p.id, 5}, &p.key)
	raw_send(&a, n, s.relay.ports[1].number, fine[:])
	testing.expect_value(t, s.stats.relay_bad, 5)
	guess := punch_put({.Pong, 0, p.id, 5}, &p.key)
	raw_send(&a, n, port, guess[:])
	testing.expect(t, len(raw_recv(&a, n)) == 0 && s.stats.relay_bound == 0 && len(s.relay.flows) == 0)
	// The nonce for one address is of no use to another.
	raw_send(&a, n, port, fine[:])
	q, _ := punch_read(raw_recv(&a, n)[0][:])
	stolen := punch_put({.Pong, 0, p.id, q.nonce}, &p.key)
	raw_send(&x, n, port, stolen[:])
	testing.expect_value(t, s.stats.relay_bound, 0)
	// One side bound: nothing goes anywhere yet. Both: everything does, as it is.
	raw_bind(t, &a, n, p, .Host)
	raw_send(&a, n, port, data[:])
	testing.expect_value(t, s.stats.relay_packets, 0)
	raw_bind(t, &b, n, p, .Join)
	raw_send(&a, n, port, data[:])
	got := raw_recv(&b, n)
	testing.expect(t, len(got) == 1 && string(got[0][:]) == string(data[:PUNCH_BYTES]) && s.stats.relay_bytes == 100)
	raw_send(&b, n, port, data[:])
	testing.expect_value(t, len(raw_recv(&a, n)), 1)
	raw_send(&x, n, port, data[:])
	testing.expect_value(t, len(raw_recv(&a, n)) + len(raw_recv(&b, n)), 0)
	// A thousand bytes a second: nine more, and then none until time has passed.
	for _ in 0 ..< 12 { raw_send(&a, n, port, data[:]) }
	testing.expect(t, len(raw_recv(&b, n)) == 9 && s.stats.relay_limited == 3)
	n.now += 200 * MS
	for _ in 0 ..< 3 { raw_send(&a, n, port, data[:]) }
	testing.expect(t, len(raw_recv(&b, n)) == 2 && s.stats.relay_limited == 4)
}

// A side that moves to another address takes its place with it; the old address is then unknown. An address
// that goes over to another pair leaves the old one. A pair that ends takes both of its addresses along.
@(test)
test_relay_moves :: proc(t: ^testing.T) {
	n := new(Net)
	defer free(n)
	defer net_close(n)
	if !testing.expect(t, net_open(n, {relay_ports = 1})) { return }
	s := &n.server
	a, b, x: Raw
	if !testing.expect(t, raw_open(&a) && raw_open(&b) && raw_open(&x)) { return }
	defer { raw_close(&a); raw_close(&b); raw_close(&x) }
	p, _ := pair_new(s, 1)
	other, _ := pair_new(s, 2) // of another room, on the same port
	testing.expect(t, p.port == 0 && other.port == 0)
	port := s.relay.ports[0].number
	raw_bind(t, &a, n, p, .Host)
	raw_bind(t, &b, n, p, .Join)
	data := [40]u8{0 = endpoint.WIRE_VERSION, 1 = 3}
	raw_bind(t, &x, n, p, .Join)
	raw_send(&a, n, port, data[:])
	testing.expect(t, len(raw_recv(&x, n)) == 1 && len(raw_recv(&b, n)) == 0 && len(s.relay.flows) == 2)
	raw_send(&b, n, port, data[:])
	testing.expect_value(t, len(raw_recv(&a, n)), 0)
	raw_bind(t, &x, n, other, .Host)
	testing.expect(t, !p.ends[.Join].bound && len(s.relay.flows) == 2)
	raw_send(&a, n, port, data[:])
	testing.expect_value(t, len(raw_recv(&x, n)), 0)
	id := p.id
	n.now += RELAY_IDLE_NS - 1
	server_poll(s, n.now)
	testing.expect_value(t, p.id, id)
	n.now += SWEEP_NS + 1
	server_poll(s, n.now)
	testing.expect(t, p.id == 0 && other.id == 0 && len(s.relay.flows) == 0)
	raw_send(&a, n, port, data[:])
	testing.expect_value(t, len(raw_recv(&b, n)) + len(raw_recv(&x, n)), 0)
}

// A connection that sends something else than a game does is closed: an unknown message, one of the wrong
// length, a second one, or none at all in time.
@(test)
test_server_bad_messages :: proc(t: ^testing.T) {
	n := new(Net)
	defer free(n)
	defer net_close(n)
	if !testing.expect(t, net_open(n)) { return }
	e := &n.joins[0].e
	join := Join_Msg{kind = u8(Msg_Kind.Join), code = 1}
	host := Host_Msg{kind = u8(Msg_Kind.Host)} // no token key: answered, with Bad_Message
	jb, hb := (^[size_of(Join_Msg)]u8)(&join), (^[size_of(Host_Msg)]u8)(&host)
	for msg, i in ([?][]u8{{u8(Msg_Kind.Room)}, {0}, {200}, jb[:len(jb) - 1], hb[:len(hb) - 1], jb[:], hb[:], nil}) {
		testing.expect(t, endpoint.open(e, {
			role = .Client, build_hash = PROTOCOL, server_public = n.cfg.keypair.public, channels = CHANNELS[:],
			transport = {backend = .Udp, bind = LO4, log = test_log},
		}, context.allocator))
		testing.expect(t, endpoint.connect(e, server_at(n, false), nil, n.now))
		run :: proc(n: ^Net, e: ^endpoint.Endpoint, ms: int) {
			for _ in 0 ..< ms / 10 { n.now += 10 * MS; server_poll(&n.server, n.now); endpoint.poll(e, n.now) }
		}
		run(n, e, 1000)
		h, ok := endpoint.server(e)
		testing.expect(t, ok)
		bad := n.server.stats.bad_messages
		if msg != nil { testing.expect_value(t, endpoint.send(e, h, 0, msg, n.now), endpoint.Send_Result.Ok) }
		run(n, e, 100)
		if i == 5 || i == 6 { // a good one, so only the second is too much
			testing.expect_value(t, n.server.stats.bad_messages, bad)
			testing.expect_value(t, endpoint.send(e, h, 0, msg, n.now), endpoint.Send_Result.Ok)
			run(n, e, 100)
		}
		testing.expect_value(t, n.server.stats.bad_messages, bad + int(msg != nil))
		run(n, e, 15_000 if msg == nil else 0)
		testing.expect_value(t, endpoint.conn_count(&n.server.e), 0) // the host is never polled here
		_, ok = endpoint.server(e)
		testing.expect(t, !ok)
		endpoint.close(e, n.now)
	}
	testing.expect(t, n.server.stats.refused[.No_Room] == 1 && n.server.stats.refused[.Bad_Message] == 1)
}

// The game may close its client in any of its events.
@(test)
test_meet_close_in_event :: proc(t: ^testing.T) {
	n := new(Net)
	defer free(n)
	defer net_close(n)
	if !testing.expect(t, net_open(n)) { return }
	step(n, 100)
	code := last_event(&n.host).code
	n.joins[0].close_on = .Found
	testing.expect(t, join_open(n, 0, code))
	step(n, 300)
	testing.expect_value(t, len(n.joins[0].events), 1)
	talk(t, n, 0)
	n.joins[1].close_on = .Refused
	testing.expect(t, join_open(n, 1, code ~ 1 if code != 1 else 2))
	step(n, 300)
	testing.expect_value(t, len(n.joins[1].events), 1)
	n.host.close_on = .Unreachable
	server_close(&n.server)
	step(n, 300)
	testing.expect_value(t, len(n.host.events), 2)
	talk(t, n, 0)
}

// Fails allocation number `at` (from 1), and counts what is live.
@(private = "file")
Oom :: struct { track: mem.Tracking_Allocator, n, at: int }

@(private = "file")
oom_proc :: proc(data: rawptr, mode: mem.Allocator_Mode, size, alignment: int, old: rawptr, old_size: int, loc := #caller_location) -> ([]byte, mem.Allocator_Error) {
	o := (^Oom)(data)
	#partial switch mode { // the others allocate nothing
	case .Alloc, .Alloc_Non_Zeroed, .Resize, .Resize_Non_Zeroed:
		if size > 0 {
			o.n += 1
			if o.n == o.at { return nil, .Out_Of_Memory }
		}
	}
	return mem.tracking_allocator_proc(&o.track, mode, size, alignment, old, old_size, loc)
}

// Every allocation of server_open and of open fails in turn: it says so, and leaves nothing behind.
@(test)
test_meet_out_of_memory :: proc(t: ^testing.T) {
	n := new(Net)
	defer free(n)
	defer net_close(n)
	if !testing.expect(t, net_open(n)) { return }
	close(&n.host.m)
	s, c := new(Server), new(Client)
	defer { free(s); free(c) }
	for what in 0 ..< 2 {
		at := 1
		for ; at < 100; at += 1 {
			o := Oom{at = at}
			mem.tracking_allocator_init(&o.track, context.allocator)
			o.track.bad_free_callback = mem.tracking_allocator_bad_free_callback_add_to_array
			defer mem.tracking_allocator_destroy(&o.track)
			nerrors = 0
			ok: bool
			if what == 0 {
				cfg := n.cfg
				cfg.max_conns, cfg.max_pairs, cfg.relay_ports, cfg.host_tickets, cfg.token_key = 4, 4, 2, true, {0 = 1}
				if ok = server_open(s, cfg, n.now, {oom_proc, &o}); ok { server_close(s) }
			} else {
				if ok = open(c, &n.host.e, {role = .Host, server = server_at(n, false), server_public = n.cfg.keypair.public}, n.now, {oom_proc, &o}); ok { close(c) }
			}
			hit := o.n >= at
			testing.expectf(t, ok != hit && (nerrors > 0) == hit, "%d: allocation %d: ok %v, %d errors", what, at, ok, nerrors)
			testing.expect(t, len(o.track.allocation_map) == 0 && len(o.track.bad_free_array) == 0)
			testing.expect(t, n.host.e.side.on_packet == nil)
			if !hit { break }
		}
		testing.expect(t, at >= 3 && at < 100)
	}
}

// What a wrong setup says.
@(test)
test_meet_bad_config :: proc(t: ^testing.T) {
	n := new(Net)
	defer free(n)
	defer net_close(n)
	if !testing.expect(t, net_open(n)) { return }
	at, public := server_at(n, false), n.cfg.keypair.public
	c := new(Client)
	defer free(c)
	Case :: struct { e: ^endpoint.Endpoint, cfg: Config, says: string }
	closed := new(endpoint.Endpoint)
	defer free(closed)
	closed.t.log = test_log
	plain, player := new(endpoint.Endpoint), new(endpoint.Endpoint)
	defer { free(plain); free(player) }
	k, _ := crypto.keypair_generate()
	sock := transport.Config{backend = GAME_BACKEND, bind = LO4, log = test_log}
	testing.expect(t, endpoint.open(plain, {role = .Server, keypair = k, channels = GAME_CHANS[:], transport = sock}, context.allocator))
	defer endpoint.close(plain, n.now)
	testing.expect(t, endpoint.open(player, {role = .Client, channels = GAME_CHANS[:], transport = sock}, context.allocator))
	defer endpoint.close(player, n.now)
	long: [endpoint.MAX_HELLO_PAYLOAD_TICKET + 1]u8
	for x in ([?]Case{
		{closed, {role = .Host, server = at, server_public = public}, "must be open"},
		{&n.host.e, {role = .Host, server = at, server_public = public}, "no Side yet"},
		{plain, {role = .Join, server = at, server_public = public, code = 1}, "must be open"},
		{plain, {role = .Host, server = at, server_public = public}, "connect tokens"},
		{player, {role = .Join, server = at, server_public = public}, "code 0"},
		{player, {role = .Join, server = at, server_public = public, code = 1 << CODE_BITS}, "bad config"},
		{player, {role = .Join, server = at, server_public = public, code = 1, payload = long[:]}, "bad config"},
	}) {
		nerrors = 0
		testing.expect(t, !open(c, x.e, x.cfg, n.now))
		testing.expectf(t, nerrors == 1 && logged(x.says), "%d errors, the last %q, wanted %q", nerrors, string(last_error[:]), x.says)
	}
	s := new(Server)
	defer free(s)
	for bad in ([?]Server_Config{
		{transport = {backend = .Uring}}, {max_conns = -1}, {max_pairs = 1 << 16 + 1}, {relay_ports = ROOM_PAIRS + 1}, {relay_port = 65530, relay_ports = 7},
		{relay_rate = -1}, {host_tickets = true}, {token_key = token.key_generate()},
	}) {
		b := bad
		b.keypair = k
		b.transport.log = test_log
		if b.transport.backend != .Uring { b.transport.backend = .Udp }
		nerrors = 0
		testing.expect(t, !server_open(s, b, n.now) && nerrors == 1)
	}
}

MEET_BENCH :: #config(MEET_BENCH, false)

// 64 players in two rooms over the relay, a packet each way in every round: all of them arrive. With
// MEET_BENCH also what the relay costs for each packet, system calls included:
//   odin test wire/meet -o:speed -define:MEET_BENCH=true -define:ODIN_TEST_NAMES=meet.test_relay_many
@(test)
test_relay_many :: proc(t: ^testing.T) {
	PAIRS, ROUNDS, SIZE :: 64, 2000 when MEET_BENCH else 3, 200
	n := new(Net)
	defer free(n)
	defer net_close(n)
	if !testing.expect(t, net_open(n, {relay_rate = 100_000_000})) { return }
	raws := make([]Raw, 2 * PAIRS)
	defer { for &r in raws { raw_close(&r) }; delete(raws) }
	ports: [PAIRS]u16
	for i in 0 ..< PAIRS {
		p, why := pair_new(&n.server, u64(1 + i % 2))
		if !testing.expect_value(t, why, Refusal.None) { return }
		ports[i] = n.server.relay.ports[p.port].number
		for role in Role {
			r := &raws[2 * i + int(role)]
			if !testing.expect(t, raw_open(r)) { return }
			raw_bind(t, r, n, p, role)
		}
	}
	data := [SIZE]u8{0 = endpoint.WIRE_VERSION, 1 = 3}
	spent: time.Duration
	got := 0
	for _ in 0 ..< ROUNDS {
		n.now += MS
		for &r, i in raws {
			tx := transport.tx_begin(&r.t, 1)
			tx[0].len, tx[0].addr, tx[0].local = copy(tx[0].buf, data[:]), LO4, {}
			tx[0].addr.port = ports[i / 2]
			assert(transport.send_batch(&r.t, 1, n.now) == 1)
		}
		start := time.tick_now()
		server_wait(&n.server, 0)
		server_poll(&n.server, n.now)
		spent += time.tick_since(start)
		for &r in raws { got += len(raw_recv(&r, n)) }
	}
	testing.expect_value(t, got, 2 * PAIRS * ROUNDS)
	if MEET_BENCH { log.infof("relay: %.0f ns a packet of %d bytes", f64(spent) / f64(got), SIZE) }
}
