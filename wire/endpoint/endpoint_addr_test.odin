#+build linux
package endpoint

// Which of a machine's addresses a server answers from, and which addresses a client can dial. On
// loopback every address in 127.0.0.0/8 is the machine's own, and the kernel answers from 127.0.0.1
// unless told otherwise.

import "core:testing"
import "../crypto"
import "../transport"

@(private = "file")
Host :: struct {
	s, a, b: Endpoint,
	now:     i64,
	h:       [2]Conn_Handle,
	n:       int, // connections made
	up:      int, // messages the server got
	down:    [2]int, // messages a and b got
}

@(private = "file")
on_server :: proc(user: rawptr, e: ^Endpoint, ev: Event) {
	x := (^Host)(user)
	#partial switch ev.kind {
	case .Connected: x.h[x.n] = ev.conn; x.n += 1
	case .Message:   x.up += 1
	}
}

@(private = "file")
on_client :: proc(user: rawptr, e: ^Endpoint, ev: Event) {
	x := (^Host)(user)
	if ev.kind == .Message { x.down[int(e == &x.b)] += 1 }
}

@(private = "file")
v6 :: proc(first, last: u8) -> transport.Addr { return {ip = {0 = first, 1 = 0x80 if first == 0xfe else 0, 15 = last}, v6 = true} }

@(private = "file")
ANY4 :: transport.Addr{}
@(private = "file")
ANY6 :: transport.Addr{v6 = true}

@(private = "file")
host_open :: proc(x: ^Host, server, client: transport.Addr, backend := transport.Backend.Udp) -> bool {
	kp, _ := crypto.keypair_generate()
	x.now = 1_000_000_000
	s := Config{channels = CHANS[:], role = .Server, keypair = kp, on_event = on_server, user = x}
	s.transport = {backend = backend, bind = server, gso = true, gro = true, log = test_log}
	c := Config{channels = CHANS[:], role = .Client, server_public = kp.public, on_event = on_client, user = x}
	c.transport = {backend = .Udp, bind = client, log = test_log}
	return open(&x.s, s, context.allocator) && open(&x.a, c, context.allocator) && open(&x.b, c, context.allocator)
}

@(private = "file")
host_close :: proc(x: ^Host) {
	close(&x.a, x.now); close(&x.b, x.now); close(&x.s, x.now)
	logs_reset()
}

@(private = "file")
tick :: proc(x: ^Host) {
	x.now += 1_000_000
	poll(&x.a, x.now); poll(&x.b, x.now); poll(&x.s, x.now)
}

// Connects one client and waits for it.
@(private = "file")
dial :: proc(x: ^Host, c: ^Endpoint, to: transport.Addr) -> bool {
	to := to
	to.port = transport.local(&x.s.t).port
	connect(c, to, nil, x.now) or_return
	was := x.n
	for i := 0; x.n == was && i < 500; i += 1 { tick(x) }
	return x.n == was + 1
}

// Two clients dial two addresses of a server bound to the wildcard one: both connect, and each gets
// its stream from the address it dialled, though one batch carries both.
@(test)
test_answer_address :: proc(t: ^testing.T) {
	for backend in ([?]transport.Backend{.Udp, .Uring}) {
		for server in ([?]transport.Addr{ANY4, ANY6}) { // on ::, the IPv4 clients come as ::ffff:127.0.0.x
			x: Host
			defer host_close(&x)
			if !testing.expect(t, host_open(&x, server, ANY4, backend)) { return }
			testing.expect_value(t, x.s.t.backend, backend)
			ok := dial(&x, &x.a, transport.addr4(127, 0, 0, 2, 0))
			ok = dial(&x, &x.b, transport.addr4(127, 0, 0, 3, 0)) && ok
			if !testing.expectf(t, ok, "%v, server on v6 %v: %d of 2 clients connected", backend, server.v6, x.n) { continue }
			d: [1000]u8
			for _ in 0 ..< 100 {
				for h in x.h { for _ in 0 ..< 3 { send(&x.s, h, 1, d[:], x.now) } }
				hc, _ := server_handle(&x.a)
				send(&x.a, hc, 1, d[:], x.now)
				tick(&x)
			}
			for _ in 0 ..< 3 { tick(&x) }
			testing.expect_value(t, x.down, [2]int{300, 300})
			testing.expect_value(t, x.up, 100)
			testing.expect_value(t, x.s.t.stats.tx_dropped, 0)
			testing.expect_value(t, x.a.stats.wrong_addr + x.b.stats.wrong_addr, 0)
			testing.expect_value(t, nlogged, 0)
		}
	}
}

@(private = "file")
server_handle :: proc(e: ^Endpoint) -> (Conn_Handle, bool) { return server(e) }

// While a connection is on probation, the probe leaves from the address the new packet came to and
// everything else still goes the old way; a packet from home brings the old pair back.
@(test)
test_answer_address_moves :: proc(t: ^testing.T) {
	x: Host
	defer host_close(&x)
	far: transport.Transport
	defer transport.close(&far)
	if !testing.expect(t, host_open(&x, ANY4, ANY4) && transport.open(&far, {backend = .Udp, bind = transport.addr4(127, 0, 0, 1, 0)}, context.allocator)) { return }
	if !testing.expect(t, dial(&x, &x.a, transport.addr4(127, 0, 0, 2, 0))) { return }
	c := &x.s.conns[conn_of(&x.s, x.h[0])]
	home, via := c.addr, c.local
	testing.expect_value(t, via, transport.Local{ip = {0 = 127, 3 = 2}})
	other := transport.Local{ip = {0 = 127, 3 = 4}}
	hand :: proc(x: ^Host, from: transport.Addr, via: transport.Local) { // a's next packet, long form
		flush(&x.a, x.now)
		x.a.conns[0].last_long_ns = min(i64) / 2
		pkt_begin(&x.a, 0, .Data)
		d := x.a.op.d
		pkt_end(&x.a)
		x.a.txn -= 1
		g := d^
		g.addr, g.local = from, via
		x.s.now = x.now
		packet_in(&x.s, &g)
	}
	hand(&x, transport.local(&far), other)
	testing.expect(t, c.probation && c.local == other && c.old_local == via)
	d: [100]u8
	send(&x.s, x.h[0], 1, d[:], x.now)
	x.now += 1_000_000
	poll(&x.s, x.now)
	poll(&x.a, x.now)
	testing.expect_value(t, x.down[0], 1)
	testing.expect_value(t, x.a.stats.wrong_addr, 0)
	rx := transport.recv_batch(&far, x.now)
	if testing.expect_value(t, len(rx), 1) { testing.expect_value(t, rx[0].addr, transport.addr4(127, 0, 0, 4, transport.local(&x.s.t).port)) }
	transport.recv_done(&far)
	hand(&x, home, via)
	testing.expect(t, !c.probation && c.addr == home && c.local == via)
	// The server's own address changed under the connection: the client's next packet shows the new one.
	hand(&x, home, other)
	testing.expect(t, !c.probation && c.local == other)
	testing.expect_value(t, nlogged, 0)
}

// A client on :: reaches IPv4 and IPv6 servers; what a socket cannot reach is refused at once.
@(test)
test_dial_address :: proc(t: ^testing.T) {
	lo4 := transport.addr4(127, 0, 0, 1, 0)
	Case :: struct { name: string, server, client, to: transport.Addr, ok: bool }
	for c in ([?]Case {
		{"IPv6 to IPv6", ANY6, ANY6, v6(0, 1), true},
		{"IPv6 socket to an IPv4 server", ANY4, ANY6, lo4, true},
		{"IPv4 socket to an IPv6 server's IPv4 address", ANY6, ANY4, lo4, true},
		{"IPv4 socket to an IPv6 address", ANY6, ANY4, v6(0, 1), false},
		{"socket on ::1 to an IPv4 address", ANY4, v6(0, 1), lo4, false},
		{"link-local", ANY6, ANY6, v6(0xfe, 1), false},
	}) {
		x: Host
		defer host_close(&x)
		if !testing.expectf(t, host_open(&x, c.server, c.client), "%s: open failed", c.name) { continue }
		if c.ok {
			testing.expectf(t, dial(&x, &x.a, c.to), "%s: not connected", c.name)
			testing.expectf(t, nlogged == 0, "%s: %d log lines", c.name, nlogged)
		} else {
			testing.expectf(t, !connect(&x.a, c.to, nil, x.now), "%s: connect took it", c.name)
			testing.expectf(t, nlogged == 1, "%s: %d log lines, not 1", c.name, nlogged)
			testing.expectf(t, x.a.conns[0].state == .Free, "%s: the slot is not free", c.name)
		}
	}
}
