#+build linux
package endpoint

// Hostile and refused datagrams over loopback sockets: a server and two clients.

import "core:testing"
import "../transport"
import "../crypto"

@(private = "file")
Trio :: struct {
	s, a, b: Endpoint,
	now: i64,
	up, down: int, // unreliable messages the server got, and client b got
	h: [2]Conn_Handle,
	kp: crypto.Keypair,
	n: int,
}

@(private = "file")
on_server :: proc(user: rawptr, e: ^Endpoint, ev: Event) {
	x := (^Trio)(user)
	#partial switch ev.kind {
	case .Connected: x.h[x.n] = ev.conn; x.n += 1
	case .Message:   x.up += 1
	}
}

@(private = "file")
on_b :: proc(user: rawptr, e: ^Endpoint, ev: Event) {
	if ev.kind == .Message { (^Trio)(user).down += 1 }
}

@(private = "file")
tick :: proc(x: ^Trio, dt: i64) {
	x.now += dt
	poll(&x.a, x.now); poll(&x.b, x.now); poll(&x.s, x.now)
}

@(private = "file")
trio_open :: proc(t: ^testing.T, x: ^Trio, backend: transport.Backend) -> bool {
	x.kp, _ = crypto.keypair_generate()
	x.now = 1_000_000_000
	base := Config{channels = CHANS[:]}
	base.transport.backend, base.transport.bind = .Udp, transport.addr4(127, 0, 0, 1, 0)
	s := base
	s.role, s.keypair, s.on_event, s.user = .Server, x.kp, on_server, x
	s.transport.backend = backend
	c := base
	c.role, c.server_public = .Client, x.kp.public
	open(&x.s, s, context.allocator) or_return
	open(&x.a, c, context.allocator) or_return
	c.on_event, c.user = on_b, x
	open(&x.b, c, context.allocator) or_return
	connect(&x.a, transport.local(&x.s.t), nil, x.now) or_return
	for _ in 0 ..< 200 { tick(x, 1_000_000); if x.n == 1 { break } }
	connect(&x.b, transport.local(&x.s.t), nil, x.now) or_return
	for _ in 0 ..< 200 { tick(x, 1_000_000); if x.n == 2 { break } }
	return testing.expect_value(t, x.n, 2) && testing.expect_value(t, x.s.t.backend, backend)
}

// 600 ticks at 60 Hz: client b sends one message, the server one to each client in one batch.
@(private = "file")
run :: proc(x: ^Trio) -> (up, down: int) {
	d: [50]u8
	u0, d0 := x.up, x.down
	hb, _ := server(&x.b)
	for _ in 0 ..< 600 {
		send(&x.b, hb, 1, d[:], x.now)
		send(&x.s, x.h[0], 1, d[:], x.now)
		send(&x.s, x.h[1], 1, d[:], x.now)
		flush(&x.s, x.now)
		tick(x, 16_000_000)
	}
	return x.up - u0, x.down - d0
}

// count empty datagrams to the server from o, a stranger.
@(private = "file")
empties_send :: proc(t: ^testing.T, o: ^transport.Transport, x: ^Trio, count: int) {
	for sent := 0; sent < count; {
		tx := transport.tx_begin(o, min(count - sent, 64))
		for &g in tx { g.len, g.addr = 0, transport.local(&x.s.t) }
		testing.expect_value(t, transport.send_batch(o, len(tx), 0), len(tx))
		sent += len(tx)
	}
}

// 128 empty datagrams once, which is more than a batch, must not cost either client a message.
// Then 128 in front of every message: one poll must get past them to it.
@(private = "file")
empties_case :: proc(t: ^testing.T, backend: transport.Backend) {
	x: Trio
	if !trio_open(t, &x, backend) { return }
	defer { close(&x.a, x.now); close(&x.b, x.now); close(&x.s, x.now); logs_reset() }
	o: transport.Transport
	if !testing.expect(t, transport.open(&o, {backend = .Udp, bind = transport.addr4(127, 0, 0, 1, 0)}, context.allocator)) { return }
	defer transport.close(&o)
	empties_send(t, &o, &x, 128)
	up, down := run(&x)
	testing.expect_value(t, up, 600)
	testing.expect_value(t, down, 600)

	d: [50]u8
	hb, _ := server(&x.b)
	late := 0
	for _ in 0 ..< 100 {
		x.now += 16_000_000
		empties_send(t, &o, &x, 128)
		send(&x.b, hb, 1, d[:], x.now)
		poll(&x.b, x.now)
		got := x.up
		poll(&x.s, x.now)
		late += int(x.up != got + 1)
	}
	testing.expect_value(t, late, 0)
}

@(test) test_net_empties_uring :: proc(t: ^testing.T) { empties_case(t, .Uring) }
@(test) test_net_empties_udp :: proc(t: ^testing.T) { empties_case(t, .Udp) }

// A client whose address the kernel refuses to send to (port 0: the transport drops it on receive,
// so the test hands the packet to the endpoint) must not cost the other client its packets, which
// share the send batch.
@(test)
test_net_refused_address :: proc(t: ^testing.T) {
	x: Trio
	if !trio_open(t, &x, .Udp) { return }
	defer { close(&x.a, x.now); close(&x.b, x.now); close(&x.s, x.now); logs_reset() }
	flush(&x.a, x.now)
	for _ in 0 ..< 2 {
		x.a.conns[0].last_long_ns = min(i64) / 2
		pkt_begin(&x.a, 0, .Data)
		d := x.a.op.d
		pkt_end(&x.a)
		b: [2048]u8
		n := copy(b[:], d.buf[:d.len])
		x.a.txn -= 1
		dg := transport.Datagram{buf = b[:], len = n, addr = transport.addr4(127, 0, 0, 1, 0)}
		x.s.now = x.now
		packet_in(&x.s, &dg)
	}
	dropped := x.s.t.stats.tx_dropped
	up, down := run(&x)
	testing.expect_value(t, up, 600)
	testing.expect_value(t, down, 600)
	testing.expect(t, x.s.t.stats.tx_dropped > dropped) // the server did send to port 0
}
