package endpoint

import "core:math/rand"
import "core:slice"
import "core:testing"
import "../transport"

// Floods of valid hellos from spoofed addresses, which never answer, against one real client.

// A packet on its way between the real client and the server.
@(private)
Flood_Packet :: struct {
	at:        i64,
	to_server: bool,
	buf:       []u8,
	addr:      transport.Addr,
}

// Where the server sees the real client.
@(private)
flood_client_addr :: proc() -> (a: transport.Addr) {
	a.ip[0], a.ip[1], a.ip[2], a.ip[3], a.port = 77, 1, 2, 3, 5555
	return
}

// A client endpoint on a link of its own, used only to build hellos.
@(private)
Forger :: struct {
	link: transport.Ring_Link,
	e:    Endpoint,
}

@(private)
forger_open :: proc(t: ^testing.T, f: ^Forger, p: ^Pair) {
	testing.expect(t, transport.ring_link_init(&f.link, 16, transport.MTU_DEFAULT, context.allocator))
	cfg := Config{role = .Client, channels = CHANS[:], server_public = p.kp.public}
	cfg.transport.backend, cfg.transport.link, cfg.transport.side, cfg.transport.log = .Ring, &f.link, 1, test_log
	testing.expect(t, open(&f.e, cfg, context.allocator))
}

@(private)
forger_close :: proc(f: ^Forger, now: i64) {
	close(&f.e, now)
	transport.ring_link_destroy(&f.link, context.allocator)
}

// A valid hello in the context allocator, and its client id.
@(private)
forger_hello :: proc(t: ^testing.T, f: ^Forger, now: i64) -> (hello: []u8, client_id: u64) {
	if !connect(&f.e, {}, nil, now) { testing.fail_now(t, "cannot build a hello") }
	client_id = f.e.conns[0].client_id
	hello = slice.clone(f.e.hello)
	conn_free(&f.e, 0)
	return
}

// Marks `n` slots of the server confirmed, or free again.
@(private)
slots_fake :: proc(e: ^Endpoint, n: int, state: Conn_State) {
	for &c in e.conns[:n] { c.state = state }
	e.nconfirmed += n if state == .Connected else -n
}

// Whether the real client, `RTT` away, connects within 5 s while `rate` spoofed hellos a second
// arrive, each from an address of its own, or all from the client's own IP. `confirmed` of the
// server's `max_conns` slots are taken.
@(private)
flood_run :: proc(t: ^testing.T, max_conns, confirmed, rate: int, same_ip: bool, seed: u64) -> (connected: bool, st: Stats) {
	STEP :: 1_000_000
	RTT :: 100_000_000
	p: Pair
	testing.expect(t, pair_open(&p, {channels = CHANS[:], max_conns = max_conns}, {channels = CHANS[:]}))
	defer pair_close(&p)
	f: Forger
	forger_open(t, &f, &p)
	defer forger_close(&f, p.now)
	slots_fake(&p.s, confirmed, .Connected)
	defer slots_fake(&p.s, confirmed, .Free)
	r := rand.create(seed)
	gen := rand.default_random_generator(&r)
	on_way: [dynamic]Flood_Packet
	defer { for x in on_way { delete(x.buf) }; delete(on_way) }
	testing.expect(t, connect(&p.c, srv(&p), nil, p.now))
	forged := 0
	for end := p.now + 5_000_000_000; p.now < end && !connected; {
		p.now += STEP
		p.s.now, p.c.now = p.now, p.now
		n := rate / 1000 + int(rand.int_max(1000, gen) < rate % 1000)
		for _ in 0 ..< n {
			forged += 1
			hello, _ := forger_hello(t, &f, p.now)
			defer delete(hello)
			d := transport.Datagram{buf = hello, len = len(hello)}
			d.addr.ip[0], d.addr.ip[1], d.addr.ip[2], d.addr.ip[3] = 10, u8(forged >> 16), u8(forged >> 8), u8(forged)
			if same_ip { d.addr.ip = flood_client_addr().ip }
			d.addr.port = u16(6000 + forged % 50000)
			packet_in(&p.s, &d)
			tx_flush(&p.s)
			// The answers go to the spoofed addresses.
			for len(transport.recv_batch(&p.c.t, p.now)) > 0 { transport.recv_done(&p.c.t) }
		}
		for i := 0; i < len(on_way); {
			x := on_way[i]
			if x.at > p.now { i += 1; continue }
			ordered_remove(&on_way, i)
			defer delete(x.buf)
			d := transport.Datagram{buf = x.buf, len = len(x.buf), addr = x.addr}
			if x.to_server {
				d.addr = flood_client_addr()
				packet_in(&p.s, &d)
				tx_flush(&p.s)
				flood_take(&on_way, &p.c.t, p.now, p.now + RTT / 2, false)
			} else {
				packet_in(&p.c, &d)
				tx_flush(&p.c)
			}
		}
		poll(&p.c, p.now)
		flush(&p.c, p.now)
		flood_take(&on_way, &p.s.t, p.now, p.now + RTT / 2, true)
		connected = rec_count(&p.rs, .Connected) > 0
	}
	return connected, p.s.stats
}

// Moves what `t` received into `on_way`, to arrive at `at`.
@(private)
flood_take :: proc(on_way: ^[dynamic]Flood_Packet, t: ^transport.Transport, now, at: i64, to_server: bool) {
	for rx := transport.recv_batch(t, now); len(rx) > 0; rx = transport.recv_batch(t, now) {
		for y in rx { append(on_way, Flood_Packet{at, to_server, slice.clone(y.buf[:y.len]), y.addr}) }
		transport.recv_done(t)
	}
}

// With few slots free the server asks for cookies as soon as half of the free ones are pending, so
// spoofed hellos cannot take the slot of a client whose welcome is on its way.
@(test)
test_flood_few_slots_free :: proc(t: ^testing.T) {
	if TEST_BACKEND != .Ring { return } // answers go to made-up addresses
	for confirmed in ([?]int{0, 40, 60, 63}) {
		for seed in 1 ..= 5 {
			connected, st := flood_run(t, 64, confirmed, 300, false, u64(seed))
			testing.expectf(t, connected, "%d of 64 slots confirmed, seed %d: the client did not connect", confirmed, seed)
			if confirmed > 0 { testing.expect(t, st.cookies_sent > 0) }
			testing.expect_value(t, st.conns_full, 0)
		}
	}
	testing.expect_value(t, nlogged, 0)
}

// A server with every slot confirmed answers Full at once, not a cookie, however empty its
// global bucket is.
@(test)
test_flood_full_server :: proc(t: ^testing.T) {
	if TEST_BACKEND != .Ring { return } // answers go to made-up addresses
	p: Pair
	testing.expect(t, pair_open(&p, {channels = CHANS[:], max_conns = 4}, {channels = CHANS[:]}))
	defer pair_close(&p)
	slots_fake(&p.s, 4, .Connected)
	defer slots_fake(&p.s, 4, .Free)
	p.s.global = {last_ns = p.now + 1_000_000_000}
	f: Forger
	forger_open(t, &f, &p)
	defer forger_close(&f, p.now)
	hello, _ := forger_hello(t, &f, p.now)
	defer delete(hello)
	d := transport.Datagram{buf = hello, len = len(hello), addr = flood_client_addr()}
	p.s.now = p.now
	packet_in(&p.s, &d)
	tx_flush(&p.s)
	rx := transport.recv_batch(&p.c.t, p.now)
	if testing.expect_value(t, len(rx), 1) {
		testing.expect_value(t, Packet_Type(rx[0].buf[1]), Packet_Type.Refuse)
		testing.expect_value(t, Refuse_Reason(rx[0].buf[3]), Refuse_Reason.Full)
	}
	transport.recv_done(&p.c.t)
	testing.expect_value(t, p.s.stats.conns_full, 1)
	testing.expect_value(t, p.s.stats.cookies_sent, 0)
}

// The count of confirmed slots follows a connection in and out: a server of one slot is full while
// its client is there and takes a new one once it left.
@(test)
test_flood_confirmed_count :: proc(t: ^testing.T) {
	p: Pair
	testing.expect(t, pair_open(&p, {channels = CHANS[:], max_conns = 1}, {channels = CHANS[:]}))
	defer pair_close(&p)
	for _ in 0 ..< 3 {
		testing.expect(t, pair_connect(t, &p))
		testing.expect_value(t, p.s.nconfirmed, 1)
		h, ok := server(&p.c)
		testing.expect(t, ok)
		disconnect(&p.c, h, p.now)
		step(&p, 5)
		testing.expect_value(t, conn_count(&p.s), 0)
		testing.expect_value(t, p.s.nconfirmed, 0)
	}
	testing.expect_value(t, p.s.stats.conns_full, 0)
}
